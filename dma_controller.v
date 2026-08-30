`timescale 1ns / 1ps

module dma_controller #(
    parameter C_M_AXI_ID_WIDTH     = 4,
    parameter C_M_AXI_ADDR_WIDTH   = 32,
    parameter C_M_AXI_DATA_WIDTH   = 32,
    parameter C_APB_ADDR_WIDTH     = 32,
    parameter C_APB_DATA_WIDTH     = 32,
    parameter FIFO_DEPTH           = 64
)(
    input  wire                             clk,
    input  wire                             rst_n,

    input  wire                             psel,
    input  wire                             penable,
    input  wire                             pwrite,
    input  wire [C_APB_ADDR_WIDTH-1:0]      paddr,
    input  wire [C_APB_DATA_WIDTH-1:0]      pwdata,
    output reg  [C_APB_DATA_WIDTH-1:0]      prdata,
    output wire                             pready,
    output wire                             pslverr,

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

    output wire [C_M_AXI_DATA_WIDTH-1:0]    m_axi_wdata,
    output wire [(C_M_AXI_DATA_WIDTH/8)-1:0]m_axi_wstrb,
    output wire                             m_axi_wlast,
    output wire                             m_axi_wvalid,
    input  wire                             m_axi_wready,

    input  wire [C_M_AXI_ID_WIDTH-1:0]      m_axi_bid,
    input  wire [1:0]                       m_axi_bresp,
    input  wire                             m_axi_bvalid,
    output wire                             m_axi_bready,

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

    input  wire [C_M_AXI_ID_WIDTH-1:0]      m_axi_rid,
    input  wire [C_M_AXI_DATA_WIDTH-1:0]    m_axi_rdata,
    input  wire [1:0]                       m_axi_rresp,
    input  wire                             m_axi_rlast,
    input  wire                             m_axi_rvalid,
    output wire                             m_axi_rready,

    output reg                              interrupt,
    output wire                             status_busy_out,
    output wire                             status_done_out,
    output wire                             status_error_out
);

    assign pready  = 1'b1;
    assign pslverr = 1'b0;

    reg [31:0] reg_src_addr;
    reg [31:0] reg_dst_addr;
    reg [31:0] reg_transfer_len;
    reg [31:0] reg_burst_config;
    reg [31:0] reg_ctrl;
    reg [31:0] reg_status;

    assign status_busy_out  = reg_status[0];
    assign status_done_out  = reg_status[1];
    assign status_error_out = reg_status[2];

    wire [2:0] config_transfer_size = reg_burst_config[10:8];
    wire [7:0] config_burst_len     = (reg_burst_config[7:0] == 8'd0) ? 8'd16 : reg_burst_config[7:0];

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            reg_src_addr     <= 32'h00000000;
            reg_dst_addr     <= 32'h00000000;
            reg_transfer_len <= 32'd0;
            reg_burst_config <= {21'd0, 3'b010, 8'd16};
            reg_ctrl         <= 32'd0;
        end else begin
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

    reg [C_M_AXI_DATA_WIDTH-1:0] fifo_mem [0:FIFO_DEPTH-1];
    reg [5:0] fifo_wr_ptr;
    reg [5:0] fifo_rd_ptr;
    reg [6:0] fifo_count;

    wire fifo_full  = (fifo_count == FIFO_DEPTH);
    wire fifo_empty = (fifo_count == 0);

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
    reg [7:0]  current_chunk_beats;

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
            user_burst_size     <= 3'b010;
            user_wdata          <= 32'd0;
            fifo_wr_ptr         <= 6'd0;
            fifo_rd_ptr         <= 6'd0;
            fifo_count          <= 7'd0;
            reg_status          <= 32'd0;
            interrupt           <= 1'b0;
        end else begin
            user_start_write <= 1'b0;
            user_start_read  <= 1'b0;

            if (user_rdata_valid) begin
                fifo_mem[fifo_wr_ptr] <= user_rdata;
                fifo_wr_ptr           <= (fifo_wr_ptr + 1'b1) % FIFO_DEPTH;
                fifo_count            <= fifo_count + 1'b1;
            end

            if (user_wdata_req && !fifo_empty) begin
                fifo_rd_ptr <= (fifo_rd_ptr + 1'b1) % FIFO_DEPTH;
                fifo_count  <= fifo_count - 1'b1;
                user_wdata  <= fifo_mem[(fifo_rd_ptr + 1'b1) % FIFO_DEPTH];
            end

            case (dma_state)
                DMA_IDLE: begin
                    interrupt <= 1'b0;
                    if (reg_ctrl[0] && (reg_transfer_len > 0)) begin
                        cur_src_addr    <= reg_src_addr;
                        cur_dst_addr    <= reg_dst_addr;
                        remaining_beats <= reg_transfer_len;
                        reg_status      <= 32'h00000001;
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
                    user_burst_len  <= current_chunk_beats - 1'b1;
                    user_burst_size <= config_transfer_size;
                    dma_state       <= DMA_WAIT_READ;
                end

                DMA_WAIT_READ: begin
                    if (user_error) begin
                        reg_status <= 32'h00000004;
                        dma_state  <= DMA_IDLE;
                    end else if (user_read_done) begin
                        user_wdata  <= fifo_mem[fifo_rd_ptr];
                        dma_state   <= DMA_ISSUE_WRITE;
                    end
                end

                DMA_ISSUE_WRITE: begin
                    user_start_write <= 1'b1;
                    user_addr        <= cur_dst_addr;
                    user_burst_len   <= current_chunk_beats - 1'b1;
                    user_burst_size  <= config_transfer_size;
                    dma_state        <= DMA_WAIT_WRITE;
                end

                DMA_WAIT_WRITE: begin
                    if (user_error) begin
                        reg_status <= 32'h00000004;
                        dma_state  <= DMA_IDLE;
                    end else if (user_write_done) begin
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
                    reg_status <= 32'h00000002;
                    interrupt  <= 1'b1;
                    dma_state  <= DMA_IDLE;
                end

                default: dma_state <= DMA_IDLE;
            endcase
        end
    end

endmodule
