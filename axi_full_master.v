//=============================================================================
// Module: axi_full_master
// Description: Full AXI4 Master supporting INCR bursts (up to 16 beats),
//              5 independent channels, and in-order response processing.
//=============================================================================
`timescale 1ns / 1ps

module axi_full_master #(
    parameter C_M_AXI_ID_WIDTH     = 4,
    parameter C_M_AXI_ADDR_WIDTH   = 32,
    parameter C_M_AXI_DATA_WIDTH   = 32
)(
    // Global Clock and Reset
    input  wire                             m_axi_aclk,
    input  wire                             m_axi_aresetn,

    // User Control Interface
    input  wire                             user_start_write,
    input  wire                             user_start_read,
    input  wire [C_M_AXI_ADDR_WIDTH-1:0]    user_addr,
    input  wire [7:0]                       user_burst_len,  // 0 = 1 beat, 15 = 16 beats (AXI standard len = beats-1)
    input  wire [2:0]                       user_burst_size, // 3'b000=8-bit, 3'b001=16-bit, 3'b010=32-bit
    input  wire [C_M_AXI_DATA_WIDTH-1:0]    user_wdata,
    output wire [C_M_AXI_DATA_WIDTH-1:0]    user_rdata,
    output wire                             user_wdata_req,  // Request next write beat
    output wire                             user_rdata_valid,// Valid read beat received
    output wire                             user_write_done,
    output wire                             user_read_done,
    output reg                              user_error,

    // Write Address Channel (AW)
    output reg  [C_M_AXI_ID_WIDTH-1:0]      m_axi_awid,
    output reg  [C_M_AXI_ADDR_WIDTH-1:0]    m_axi_awaddr,
    output reg  [7:0]                       m_axi_awlen,     // Burst length: 0 to 15
    output reg  [2:0]                       m_axi_awsize,    // 3'b010 for 4 bytes (32-bit)
    output reg  [1:0]                       m_axi_awburst,   // 2'b01 for INCR
    output reg  [1:0]                       m_axi_awlock,
    output reg  [3:0]                       m_axi_awcache,
    output reg  [2:0]                       m_axi_awprot,
    output reg                              m_axi_awvalid,
    input  wire                             m_axi_awready,

    // Write Data Channel (W)
    output reg  [C_M_AXI_DATA_WIDTH-1:0]    m_axi_wdata,
    output reg  [(C_M_AXI_DATA_WIDTH/8)-1:0]m_axi_wstrb,
    output reg                              m_axi_wlast,
    output reg                              m_axi_wvalid,
    input  wire                             m_axi_wready,

    // Write Response Channel (B)
    input  wire [C_M_AXI_ID_WIDTH-1:0]      m_axi_bid,
    input  wire [1:0]                       m_axi_bresp,
    input  wire                             m_axi_bvalid,
    output reg                              m_axi_bready,

    // Read Address Channel (AR)
    output reg  [C_M_AXI_ID_WIDTH-1:0]      m_axi_arid,
    output reg  [C_M_AXI_ADDR_WIDTH-1:0]    m_axi_araddr,
    output reg  [7:0]                       m_axi_arlen,     // Burst length: 0 to 15
    output reg  [2:0]                       m_axi_arsize,    // 3'b010 for 4 bytes (32-bit)
    output reg  [1:0]                       m_axi_arburst,   // 2'b01 for INCR
    output reg  [1:0]                       m_axi_arlock,
    output reg  [3:0]                       m_axi_arcache,
    output reg  [2:0]                       m_axi_arprot,
    output reg                              m_axi_arvalid,
    input  wire                             m_axi_arready,

    // Read Data Channel (R)
    input  wire [C_M_AXI_ID_WIDTH-1:0]      m_axi_rid,
    input  wire [C_M_AXI_DATA_WIDTH-1:0]    m_axi_rdata,
    input  wire [1:0]                       m_axi_rresp,
    input  wire                             m_axi_rlast,
    input  wire                             m_axi_rvalid,
    output reg                              m_axi_rready
);

    // Constant parameters
    localparam RESP_OKAY   = 2'b00;
    localparam RESP_EXOKAY = 2'b01;
    localparam RESP_SLVERR = 2'b10;
    localparam RESP_DECERR = 2'b11;

    // FSM States for Write Path
    localparam W_IDLE     = 2'd0,
               W_ADDR_DAT = 2'd1,
               W_RESP     = 2'd2,
               W_DONE     = 2'd3;

    // FSM States for Read Path
    localparam R_IDLE     = 2'd0,
               R_ADDR     = 2'd1,
               R_DATA     = 2'd2,
               R_DONE     = 2'd3;

    reg [1:0] w_state, w_next_state;
    reg [1:0] r_state, r_next_state;

    // Counters for tracking burst beats
    reg [7:0] w_beat_cnt;
    reg [7:0] w_burst_len_reg;
    reg [7:0] r_burst_len_reg;
    reg       aw_done;

    // Assign user outputs
    assign user_rdata       = m_axi_rdata;
    assign user_rdata_valid = m_axi_rvalid && m_axi_rready;
    assign user_wdata_req   = (w_state == W_ADDR_DAT) && m_axi_wvalid && m_axi_wready && (w_beat_cnt < w_burst_len_reg);
    assign user_write_done  = (w_state == W_DONE);
    assign user_read_done   = (r_state == R_DONE);

    // =========================================================================
    // WRITE CHANNEL FSM & CONTROL
    // =========================================================================
    always @(*) begin
        w_next_state = w_state;
        case (w_state)
            W_IDLE: begin
                if (user_start_write)
                    w_next_state = W_ADDR_DAT;
            end
            W_ADDR_DAT: begin
                // All beats transferred and address acknowledged
                if ((aw_done || (m_axi_awvalid && m_axi_awready)) &&
                    (m_axi_wvalid && m_axi_wready && m_axi_wlast)) begin
                    w_next_state = W_RESP;
                end
            end
            W_RESP: begin
                if (m_axi_bvalid && m_axi_bready)
                    w_next_state = W_DONE;
            end
            W_DONE: begin
                w_next_state = W_IDLE;
            end
            default: w_next_state = W_IDLE;
        endcase
    end

    // Sequential logic for Write Channel
    always @(posedge m_axi_aclk or negedge m_axi_aresetn) begin
        if (!m_axi_aresetn) begin
            w_state          <= W_IDLE;
            m_axi_awid       <= {C_M_AXI_ID_WIDTH{1'b0}};
            m_axi_awaddr     <= {C_M_AXI_ADDR_WIDTH{1'b0}};
            m_axi_awlen      <= 8'd0;
            m_axi_awsize     <= 3'b010; // 4 bytes (32-bit)
            m_axi_awburst    <= 2'b01;  // INCR
            m_axi_awlock     <= 2'b00;
            m_axi_awcache    <= 4'b0010;
            m_axi_awprot     <= 3'b000;
            m_axi_awvalid    <= 1'b0;
            m_axi_wdata      <= {C_M_AXI_DATA_WIDTH{1'b0}};
            m_axi_wstrb      <= {(C_M_AXI_DATA_WIDTH/8){1'b1}};
            m_axi_wlast      <= 1'b0;
            m_axi_wvalid     <= 1'b0;
            m_axi_bready     <= 1'b0;
            aw_done          <= 1'b0;
            w_beat_cnt       <= 8'd0;
            w_burst_len_reg  <= 8'd0;
        end else begin
            w_state <= w_next_state;

            case (w_state)
                W_IDLE: begin
                    aw_done      <= 1'b0;
                    w_beat_cnt   <= 8'd0;
                    m_axi_bready <= 1'b0;
                    if (user_start_write) begin
                        m_axi_awid      <= 4'd1;
                        m_axi_awaddr    <= user_addr;
                        m_axi_awlen     <= user_burst_len;
                        m_axi_awsize    <= (user_burst_size <= 3'b010) ? user_burst_size : 3'b010;
                        m_axi_awburst   <= 2'b01; // INCR
                        m_axi_awvalid   <= 1'b1;

                        w_burst_len_reg <= user_burst_len;
                        m_axi_wdata     <= user_wdata;
                        m_axi_wstrb     <= (user_burst_size == 3'b000) ? 4'b0001 :
                                           (user_burst_size == 3'b001) ? 4'b0011 : 4'b1111;
                        m_axi_wvalid    <= 1'b1;
                        m_axi_wlast     <= (user_burst_len == 8'd0);
                    end else begin
                        m_axi_awvalid   <= 1'b0;
                        m_axi_wvalid    <= 1'b0;
                        m_axi_wlast     <= 1'b0;
                    end
                end

                W_ADDR_DAT: begin
                    // Handle AW handshake
                    if (m_axi_awvalid && m_axi_awready) begin
                        m_axi_awvalid <= 1'b0;
                        aw_done       <= 1'b1;
                    end

                    // Handle W data streaming
                    if (m_axi_wvalid && m_axi_wready) begin
                        if (w_beat_cnt == w_burst_len_reg) begin
                            m_axi_wvalid <= 1'b0;
                            m_axi_wlast  <= 1'b0;
                        end else begin
                            w_beat_cnt   <= w_beat_cnt + 1'b1;
                            m_axi_wdata  <= user_wdata;
                            m_axi_wvalid <= 1'b1;
                            if ((w_beat_cnt + 1'b1) == w_burst_len_reg)
                                m_axi_wlast <= 1'b1;
                            else
                                m_axi_wlast <= 1'b0;
                        end
                    end
                end

                W_RESP: begin
                    m_axi_awvalid <= 1'b0;
                    m_axi_wvalid  <= 1'b0;
                    m_axi_wlast   <= 1'b0;
                    m_axi_bready  <= 1'b1;
                    if (m_axi_bvalid && m_axi_bready) begin
                        m_axi_bready <= 1'b0;
                    end
                end

                W_DONE: begin
                    m_axi_bready <= 1'b0;
                end
            endcase
        end
    end

    // =========================================================================
    // READ CHANNEL FSM & CONTROL
    // =========================================================================
    always @(*) begin
        r_next_state = r_state;
        case (r_state)
            R_IDLE: begin
                if (user_start_read)
                    r_next_state = R_ADDR;
            end
            R_ADDR: begin
                if (m_axi_arvalid && m_axi_arready)
                    r_next_state = R_DATA;
            end
            R_DATA: begin
                if (m_axi_rvalid && m_axi_rready && m_axi_rlast)
                    r_next_state = R_DONE;
            end
            R_DONE: begin
                r_next_state = R_IDLE;
            end
            default: r_next_state = R_IDLE;
        endcase
    end

    // Sequential logic for Read Channel
    always @(posedge m_axi_aclk or negedge m_axi_aresetn) begin
        if (!m_axi_aresetn) begin
            r_state          <= R_IDLE;
            m_axi_arid       <= {C_M_AXI_ID_WIDTH{1'b0}};
            m_axi_araddr     <= {C_M_AXI_ADDR_WIDTH{1'b0}};
            m_axi_arlen      <= 8'd0;
            m_axi_arsize     <= 3'b010; // 4 bytes (32-bit)
            m_axi_arburst    <= 2'b01;  // INCR
            m_axi_arlock     <= 2'b00;
            m_axi_arcache    <= 4'b0010;
            m_axi_arprot     <= 3'b000;
            m_axi_arvalid    <= 1'b0;
            m_axi_rready     <= 1'b0;
            r_burst_len_reg  <= 8'd0;
        end else begin
            r_state <= r_next_state;

            case (r_state)
                R_IDLE: begin
                    m_axi_rready <= 1'b0;
                    if (user_start_read) begin
                        m_axi_arid      <= 4'd1;
                        m_axi_araddr    <= user_addr;
                        m_axi_arlen     <= user_burst_len;
                        m_axi_arsize    <= (user_burst_size <= 3'b010) ? user_burst_size : 3'b010;
                        m_axi_arburst   <= 2'b01;
                        m_axi_arvalid   <= 1'b1;
                        r_burst_len_reg <= user_burst_len;
                    end else begin
                        m_axi_arvalid   <= 1'b0;
                    end
                end

                R_ADDR: begin
                    if (m_axi_arvalid && m_axi_arready) begin
                        m_axi_arvalid <= 1'b0;
                        m_axi_rready  <= 1'b1;
                    end
                end

                R_DATA: begin
                    m_axi_rready <= 1'b1;
                    if (m_axi_rvalid && m_axi_rready && m_axi_rlast) begin
                        m_axi_rready <= 1'b0;
                    end
                end

                R_DONE: begin
                    m_axi_rready <= 1'b0;
                end
            endcase
        end
    end

    // Error detection
    always @(posedge m_axi_aclk or negedge m_axi_aresetn) begin
        if (!m_axi_aresetn) begin
            user_error <= 1'b0;
        end else begin
            if (m_axi_bvalid && m_axi_bready && (m_axi_bresp == RESP_SLVERR || m_axi_bresp == RESP_DECERR))
                user_error <= 1'b1;
            else if (m_axi_rvalid && m_axi_rready && (m_axi_rresp == RESP_SLVERR || m_axi_rresp == RESP_DECERR))
                user_error <= 1'b1;
            else if (user_start_write || user_start_read)
                user_error <= 1'b0;
        end
    end

endmodule
