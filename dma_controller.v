//=============================================================================
// Module: dma_controller
// Description: Full AXI4 DMA Controller with APB Slave Register Interface,
//              internal FIFO buffer, burst chunking engine (up to 256 beats
//              partitioned into <=16-beat AXI bursts), and interrupt generator.
//=============================================================================
`timescale 1ns / 1ps

module dma_controller #(
    parameter C_M_AXI_ID_WIDTH     = 4,
    parameter C_M_AXI_ADDR_WIDTH   = 32,
    parameter C_M_AXI_DATA_WIDTH   = 32,
    parameter C_APB_ADDR_WIDTH     = 32,
    parameter C_APB_DATA_WIDTH     = 32,
    parameter FIFO_DEPTH           = 64
)(
    // Global Clock & Reset
    input  wire                             clk,
    input  wire                             rst_n,

    // APB Slave Configuration Interface
    input  wire                             psel,
    input  wire                             penable,
    input  wire                             pwrite,
    input  wire [C_APB_ADDR_WIDTH-1:0]      paddr,
    input  wire [C_APB_DATA_WIDTH-1:0]      pwdata,
    output reg  [C_APB_DATA_WIDTH-1:0]      prdata,
    output wire                             pready,
    output wire                             pslverr,

    // AXI4 Full Master - Write Address Channel (AW)
    output wire [C_M_AXI_ID_WIDTH-1:0]      m_axi_awid,
    output wire [C_M_AXI_ADDR_WIDTH-1:0]    m_axi_awaddr,
    output wire [7:0]                       m_axi_awlen,
    output wire [2:0]                       m_axi_awsize,
    output wire [1:0]                       m_axi_awburst,
    output wire [1:0]                       m_axi_awlock,
    output wire [3:0]                       m_axi_awcache,
    output wire [2:0]                       m_axi_awprot,
    output wire                             m_axi_awvalid,
    input  wire                             m_axi_awready,

    // AXI4 Full Master - Write Data Channel (W)
    output wire [C_M_AXI_DATA_WIDTH-1:0]    m_axi_wdata,
    output wire [(C_M_AXI_DATA_WIDTH/8)-1:0]m_axi_wstrb,
    output wire                             m_axi_wlast,
    output wire                             m_axi_wvalid,
    input  wire                             m_axi_wready,

    // AXI4 Full Master - Write Response Channel (B)
    input  wire [C_M_AXI_ID_WIDTH-1:0]      m_axi_bid,
    input  wire [1:0]                       m_axi_bresp,
    input  wire                             m_axi_bvalid,
    output wire                             m_axi_bready,

    // AXI4 Full Master - Read Address Channel (AR)
    output wire [C_M_AXI_ID_WIDTH-1:0]      m_axi_arid,
    output wire [C_M_AXI_ADDR_WIDTH-1:0]    m_axi_araddr,
    output wire [7:0]                       m_axi_arlen,
    output wire [2:0]                       m_axi_arsize,
    output wire [1:0]                       m_axi_arburst,
    output wire [1:0]                       m_axi_arlock,
    output wire [3:0]                       m_axi_arcache,
    output wire [2:0]                       m_axi_arprot,
    output wire                             m_axi_arvalid,
    input  wire                             m_axi_arready,

    // AXI4 Full Master - Read Data Channel (R)
    input  wire [C_M_AXI_ID_WIDTH-1:0]      m_axi_rid,
    input  wire [C_M_AXI_DATA_WIDTH-1:0]    m_axi_rdata,
    input  wire [1:0]                       m_axi_rresp,
    input  wire                             m_axi_rlast,
    input  wire                             m_axi_rvalid,
    output wire                             m_axi_rready,

    // Interrupt & Status Output
    output reg                              interrupt,
    output wire                             status_busy_out,
    output wire                             status_done_out,
    output wire                             status_error_out
);

    assign pready  = 1'b1;
    assign pslverr = 1'b0;

    // APB Memory-Mapped Registers:
    // 0x00 : SRC_ADDR
    // 0x04 : DST_ADDR
    // 0x08 : TRANSFER_LEN (total beats to transfer: 1 to 256)
    // 0x0C : BURST_CONFIG [7:0]=max burst length (2, 4, 8, 16 beats), [10:8]=beat transfer size (0=8-bit, 1=16-bit, 2=32-bit)
    // 0x10 : CTRL (bit 0: Start, bit 1: Soft Reset)
    // 0x14 : STATUS (bit 0: Busy, bit 1: Done, bit 2: Error)
    reg [31:0] reg_src_addr;
    reg [31:0] reg_dst_addr;
    reg [31:0] reg_transfer_len;
    reg [31:0] reg_burst_config;
    reg [31:0] reg_ctrl;
    reg [31:0] reg_status;

    assign status_busy_out  = reg_status[0];
    assign status_done_out  = reg_status[1];
    assign status_error_out = reg_status[2];

    wire [2:0] config_transfer_size = reg_burst_config[10:8]; // 0=8-bit, 1=16-bit, 2=32-bit
    wire [7:0] config_burst_len     = (reg_burst_config[7:0] == 8'd0) ? 8'd16 : reg_burst_config[7:0];

    // APB Write Register Access
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            reg_src_addr     <= 32'h00000000;
            reg_dst_addr     <= 32'h00000000;
            reg_transfer_len <= 32'd0;
            reg_burst_config <= {21'd0, 3'b010, 8'd16}; // default 32-bit size (3'b010), 16 beats
            reg_ctrl         <= 32'd0;
        end else begin
            // Clear start pulse after it's registered
            if (reg_ctrl[0])
                reg_ctrl[0] <= 1'b0;

            if (psel && penable && pwrite) begin
                case (paddr[7:0])
                    8'h00: reg_src_addr     <= pwdata;
                    8'h04: reg_dst_addr     <= pwdata;
                    8'h08: reg_transfer_len <= pwdata;
                    8'h0C: reg_burst_config <= pwdata;
                    8'h10: reg_ctrl         <= pwdata;
                endcase
            end
        end
    end

    // APB Read Register Access
    always @(*) begin
        prdata = 32'h00000000;
        if (psel && !pwrite) begin
            case (paddr[7:0])
                8'h00: prdata = reg_src_addr;
                8'h04: prdata = reg_dst_addr;
                8'h08: prdata = reg_transfer_len;
                8'h0C: prdata = reg_burst_config;
                8'h10: prdata = reg_ctrl;
                8'h14: prdata = reg_status;
                default: prdata = 32'h00000000;
            endcase
        end
    end

    // =========================================================================
    // INTERNAL DATA FIFO (Stores burst beats between Read & Write)
    // =========================================================================
    reg [C_M_AXI_DATA_WIDTH-1:0] fifo_mem [0:FIFO_DEPTH-1];
    reg [5:0] fifo_wr_ptr;
    reg [5:0] fifo_rd_ptr;
    reg [6:0] fifo_count;

    wire fifo_full  = (fifo_count == FIFO_DEPTH);
    wire fifo_empty = (fifo_count == 0);

    // =========================================================================
    // AXI MASTER INSTANTIATION & INTERCONNECT SIGNALS
    // =========================================================================
    reg                             user_start_write;
    reg                             user_start_read;
    reg  [C_M_AXI_ADDR_WIDTH-1:0]   user_addr;
    reg  [7:0]                      user_burst_len;
    reg  [2:0]                      user_burst_size;
    reg  [C_M_AXI_DATA_WIDTH-1:0]   user_wdata;
    wire [C_M_AXI_DATA_WIDTH-1:0]   user_rdata;
    wire                            user_wdata_req;
    wire                            user_rdata_valid;
    wire                            user_write_done;
    wire                            user_read_done;
    wire                            user_error;

    axi_full_master #(
        .C_M_AXI_ID_WIDTH(C_M_AXI_ID_WIDTH),
        .C_M_AXI_ADDR_WIDTH(C_M_AXI_ADDR_WIDTH),
        .C_M_AXI_DATA_WIDTH(C_M_AXI_DATA_WIDTH)
    ) axi_master_inst (
        .m_axi_aclk(clk),
        .m_axi_aresetn(rst_n),
        .user_start_write(user_start_write),
        .user_start_read(user_start_read),
        .user_addr(user_addr),
        .user_burst_len(user_burst_len),
        .user_burst_size(user_burst_size),
        .user_wdata(user_wdata),
        .user_rdata(user_rdata),
        .user_wdata_req(user_wdata_req),
        .user_rdata_valid(user_rdata_valid),
        .user_write_done(user_write_done),
        .user_read_done(user_read_done),
        .user_error(user_error),

        .m_axi_awid(m_axi_awid),
        .m_axi_awaddr(m_axi_awaddr),
        .m_axi_awlen(m_axi_awlen),
        .m_axi_awsize(m_axi_awsize),
        .m_axi_awburst(m_axi_awburst),
        .m_axi_awlock(m_axi_awlock),
        .m_axi_awcache(m_axi_awcache),
        .m_axi_awprot(m_axi_awprot),
        .m_axi_awvalid(m_axi_awvalid),
        .m_axi_awready(m_axi_awready),

        .m_axi_wdata(m_axi_wdata),
        .m_axi_wstrb(m_axi_wstrb),
        .m_axi_wlast(m_axi_wlast),
        .m_axi_wvalid(m_axi_wvalid),
        .m_axi_wready(m_axi_wready),

        .m_axi_bid(m_axi_bid),
        .m_axi_bresp(m_axi_bresp),
        .m_axi_bvalid(m_axi_bvalid),
        .m_axi_bready(m_axi_bready),

        .m_axi_arid(m_axi_arid),
        .m_axi_araddr(m_axi_araddr),
        .m_axi_arlen(m_axi_arlen),
        .m_axi_arsize(m_axi_arsize),
        .m_axi_arburst(m_axi_arburst),
        .m_axi_arlock(m_axi_arlock),
        .m_axi_arcache(m_axi_arcache),
        .m_axi_arprot(m_axi_arprot),
        .m_axi_arvalid(m_axi_arvalid),
        .m_axi_arready(m_axi_arready),

        .m_axi_rid(m_axi_rid),
        .m_axi_rdata(m_axi_rdata),
        .m_axi_rresp(m_axi_rresp),
        .m_axi_rlast(m_axi_rlast),
        .m_axi_rvalid(m_axi_rvalid),
        .m_axi_rready(m_axi_rready)
    );

    // =========================================================================
    // DMA TRANSFER CHUNKING & EXECUTION ENGINE
    // =========================================================================
    localparam DMA_IDLE       = 3'd0,
               DMA_CALC_CHUNK = 3'd1,
               DMA_ISSUE_READ = 3'd2,
               DMA_WAIT_READ  = 3'd3,
               DMA_ISSUE_WRITE= 3'd4,
               DMA_WAIT_WRITE = 3'd5,
               DMA_COMPLETE   = 3'd6;

    reg [2:0]  dma_state;
    reg [31:0] cur_src_addr;
    reg [31:0] cur_dst_addr;
    reg [31:0] remaining_beats;
    reg [7:0]  current_chunk_beats; // number of beats in current burst (1 to 16)

    // Calculate maximum chunk for AXI burst
    function [7:0] calc_burst_len;
        input [31:0] remain;
        input [31:0] bsize;
        reg [31:0] max_b;
        begin
            max_b = (bsize > 0 && bsize <= 16) ? bsize : 32'd16;
            if (remain >= max_b)
                calc_burst_len = max_b[7:0];
            else
                calc_burst_len = remain[7:0];
        end
    endfunction

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            dma_state           <= DMA_IDLE;
            cur_src_addr        <= 32'd0;
            cur_dst_addr        <= 32'd0;
            remaining_beats     <= 32'd0;
            current_chunk_beats <= 8'd0;
            user_start_write    <= 1'b0;
            user_start_read     <= 1'b0;
            user_addr           <= 32'd0;
            user_burst_len      <= 8'd0;
            user_wdata          <= 32'd0;
            fifo_wr_ptr         <= 6'd0;
            fifo_rd_ptr         <= 6'd0;
            fifo_count          <= 7'd0;
            reg_status          <= 32'd0; // idle
            interrupt           <= 1'b0;
        end else begin
            // Default pulse signals
            user_start_write <= 1'b0;
            user_start_read  <= 1'b0;

            // FIFO write on incoming read data beat
            if (user_rdata_valid) begin
                fifo_mem[fifo_wr_ptr] <= user_rdata;
                fifo_wr_ptr           <= (fifo_wr_ptr + 1'b1) % FIFO_DEPTH;
                fifo_count            <= fifo_count + 1'b1;
            end

            // FIFO read when write beat accepted
            if (user_wdata_req && !fifo_empty) begin
                fifo_rd_ptr <= (fifo_rd_ptr + 1'b1) % FIFO_DEPTH;
                fifo_count  <= fifo_count - 1'b1;
                user_wdata  <= fifo_mem[(fifo_rd_ptr + 1'b1) % FIFO_DEPTH];
            end

            // Main DMA FSM
            case (dma_state)
                DMA_IDLE: begin
                    interrupt <= 1'b0;
                    if (reg_ctrl[0] && (reg_transfer_len > 0)) begin
                        cur_src_addr    <= reg_src_addr;
                        cur_dst_addr    <= reg_dst_addr;
                        remaining_beats <= reg_transfer_len;
                        reg_status      <= 32'h00000001; // Busy = 1, Done = 0, Error = 0
                        fifo_wr_ptr     <= 6'd0;
                        fifo_rd_ptr     <= 6'd0;
                        fifo_count      <= 7'd0;
                        dma_state       <= DMA_CALC_CHUNK;
                    end
                end

                DMA_CALC_CHUNK: begin
                    if (remaining_beats == 0) begin
                        dma_state <= DMA_COMPLETE;
                    end else begin
                        current_chunk_beats <= calc_burst_len(remaining_beats, config_burst_len);
                        dma_state           <= DMA_ISSUE_READ;
                    end
                end

                DMA_ISSUE_READ: begin
                    user_start_read <= 1'b1;
                    user_addr       <= cur_src_addr;
                    user_burst_len  <= current_chunk_beats - 1'b1; // AXI len is beats-1
                    user_burst_size <= config_transfer_size;
                    dma_state       <= DMA_WAIT_READ;
                end

                DMA_WAIT_READ: begin
                    if (user_error) begin
                        reg_status <= 32'h00000004; // Error
                        dma_state  <= DMA_IDLE;
                    end else if (user_read_done) begin
                        // Prepare first beat for write from FIFO
                        user_wdata  <= fifo_mem[fifo_rd_ptr];
                        dma_state   <= DMA_ISSUE_WRITE;
                    end
                end

                DMA_ISSUE_WRITE: begin
                    user_start_write <= 1'b1;
                    user_addr        <= cur_dst_addr;
                    user_burst_len   <= current_chunk_beats - 1'b1; // AXI len is beats-1
                    user_burst_size  <= config_transfer_size;
                    dma_state        <= DMA_WAIT_WRITE;
                end

                DMA_WAIT_WRITE: begin
                    if (user_error) begin
                        reg_status <= 32'h00000004; // Error
                        dma_state  <= DMA_IDLE;
                    end else if (user_write_done) begin
                        // Advance pointers based on beat size (1 byte, 2 bytes, 4 bytes)
                        if (config_transfer_size == 3'b000) begin
                            cur_src_addr <= cur_src_addr + current_chunk_beats;
                            cur_dst_addr <= cur_dst_addr + current_chunk_beats;
                        end else if (config_transfer_size == 3'b001) begin
                            cur_src_addr <= cur_src_addr + (current_chunk_beats << 1);
                            cur_dst_addr <= cur_dst_addr + (current_chunk_beats << 1);
                        end else begin
                            cur_src_addr <= cur_src_addr + (current_chunk_beats << 2);
                            cur_dst_addr <= cur_dst_addr + (current_chunk_beats << 2);
                        end
                        remaining_beats <= remaining_beats - current_chunk_beats;
                        dma_state       <= DMA_CALC_CHUNK;
                    end
                end

                DMA_COMPLETE: begin
                    reg_status <= 32'h00000002; // Done = 1, Busy = 0
                    interrupt  <= 1'b1;
                    dma_state  <= DMA_IDLE;
                end

                default: dma_state <= DMA_IDLE;
            endcase
        end
    end

endmodule
