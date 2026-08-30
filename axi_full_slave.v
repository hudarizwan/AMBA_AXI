//=============================================================================
// Module: axi_full_slave
// Description: Full AXI4 Slave with internal RAM memory (1024 words / 4KB),
//              supporting INCR bursts (up to 16 beats), byte strobes (WSTRB),
//              RLAST assertion on last read beat, and in-order responses.
//=============================================================================
`timescale 1ns / 1ps

module axi_full_slave #(
    parameter C_S_AXI_ID_WIDTH     = 4,
    parameter C_S_AXI_ADDR_WIDTH   = 32,
    parameter C_S_AXI_DATA_WIDTH   = 32,
    parameter MEM_SIZE_WORDS       = 1024
)(
    // Global Clock and Reset
    input  wire                             s_axi_aclk,
    input  wire                             s_axi_aresetn,

    // Write Address Channel (AW)
    input  wire [C_S_AXI_ID_WIDTH-1:0]      s_axi_awid,
    input  wire [C_S_AXI_ADDR_WIDTH-1:0]    s_axi_awaddr,
    input  wire [7:0]                       s_axi_awlen,     // Burst length: 0 to 15 (beats-1)
    input  wire [2:0]                       s_axi_awsize,
    input  wire [1:0]                       s_axi_awburst,
    input  wire [1:0]                       s_axi_awlock,
    input  wire [3:0]                       s_axi_awcache,
    input  wire [2:0]                       s_axi_awprot,
    input  wire                             s_axi_awvalid,
    output reg                              s_axi_awready,

    // Write Data Channel (W)
    input  wire [C_S_AXI_DATA_WIDTH-1:0]    s_axi_wdata,
    input  wire [(C_S_AXI_DATA_WIDTH/8)-1:0]s_axi_wstrb,
    input  wire                             s_axi_wlast,
    input  wire                             s_axi_wvalid,
    output reg                              s_axi_wready,

    // Write Response Channel (B)
    output reg  [C_S_AXI_ID_WIDTH-1:0]      s_axi_bid,
    output reg  [1:0]                       s_axi_bresp,
    output reg                              s_axi_bvalid,
    input  wire                             s_axi_bready,

    // Read Address Channel (AR)
    input  wire [C_S_AXI_ID_WIDTH-1:0]      s_axi_arid,
    input  wire [C_S_AXI_ADDR_WIDTH-1:0]    s_axi_araddr,
    input  wire [7:0]                       s_axi_arlen,     // Burst length: 0 to 15 (beats-1)
    input  wire [2:0]                       s_axi_arsize,
    input  wire [1:0]                       s_axi_arburst,
    input  wire [1:0]                       s_axi_arlock,
    input  wire [3:0]                       s_axi_arcache,
    input  wire [2:0]                       s_axi_arprot,
    input  wire                             s_axi_arvalid,
    output reg                              s_axi_arready,

    // Read Data Channel (R)
    output reg  [C_S_AXI_ID_WIDTH-1:0]      s_axi_rid,
    output reg  [C_S_AXI_DATA_WIDTH-1:0]    s_axi_rdata,
    output reg  [1:0]                       s_axi_rresp,
    output reg                              s_axi_rlast,
    output reg                              s_axi_rvalid,
    input  wire                             s_axi_rready
);

    localparam RESP_OKAY   = 2'b00;
    localparam RESP_EXOKAY = 2'b01;
    localparam RESP_SLVERR = 2'b10;
    localparam RESP_DECERR = 2'b11;

    // Memory array (4KB addressable by word)
    reg [C_S_AXI_DATA_WIDTH-1:0] mem [0:MEM_SIZE_WORDS-1];

    // Write Path Tracking Registers
    reg [C_S_AXI_ADDR_WIDTH-1:0] awaddr_reg;
    reg [7:0]                    awlen_reg;
    reg [7:0]                    w_count;
    reg [C_S_AXI_ID_WIDTH-1:0]   awid_reg;
    reg                          aw_active;
    reg                          w_active;

    // Read Path Tracking Registers
    reg [C_S_AXI_ADDR_WIDTH-1:0] araddr_reg;
    reg [7:0]                    arlen_reg;
    reg [7:0]                    r_count;
    reg [C_S_AXI_ID_WIDTH-1:0]   arid_reg;
    reg                          r_active;

    integer i;
    initial begin
        for (i = 0; i < MEM_SIZE_WORDS; i = i + 1) begin
            mem[i] = 32'h00000000;
        end
    end

    // Memory index decoding (word aligned)
    wire [9:0] write_mem_index = awaddr_reg[11:2];
    wire [9:0] read_mem_index  = araddr_reg[11:2];

    // =========================================================================
    // WRITE ADDRESS (AW) & WRITE DATA (W) LOGIC
    // =========================================================================
    always @(posedge s_axi_aclk or negedge s_axi_aresetn) begin
        if (!s_axi_aresetn) begin
            s_axi_awready <= 1'b0;
            s_axi_wready  <= 1'b0;
            s_axi_bvalid  <= 1'b0;
            s_axi_bid     <= {C_S_AXI_ID_WIDTH{1'b0}};
            s_axi_bresp   <= RESP_OKAY;
            awaddr_reg    <= {C_S_AXI_ADDR_WIDTH{1'b0}};
            awlen_reg     <= 8'd0;
            awid_reg      <= {C_S_AXI_ID_WIDTH{1'b0}};
            w_count       <= 8'd0;
            aw_active     <= 1'b0;
            w_active      <= 1'b0;
        end else begin
            // Manage AWREADY
            if (!aw_active && s_axi_awvalid && !s_axi_bvalid) begin
                s_axi_awready <= 1'b1;
                awaddr_reg    <= s_axi_awaddr;
                awlen_reg     <= s_axi_awlen;
                awid_reg      <= s_axi_awid;
                aw_active     <= 1'b1;
                w_active      <= 1'b1;
                w_count       <= 8'd0;
            end else if (s_axi_awvalid && s_axi_awready) begin
                s_axi_awready <= 1'b0;
            end

            // Manage WREADY
            if (w_active && !s_axi_wready) begin
                s_axi_wready <= 1'b1;
            end

            // Process Write Data Beats
            if (s_axi_wvalid && s_axi_wready && w_active) begin
                // Write with byte strobes
                if (s_axi_wstrb[0]) mem[write_mem_index][7:0]   <= s_axi_wdata[7:0];
                if (s_axi_wstrb[1]) mem[write_mem_index][15:8]  <= s_axi_wdata[15:8];
                if (s_axi_wstrb[2]) mem[write_mem_index][23:16] <= s_axi_wdata[23:16];
                if (s_axi_wstrb[3]) mem[write_mem_index][31:24] <= s_axi_wdata[31:24];

                // Increment Address for INCR Burst
                awaddr_reg <= awaddr_reg + 4;

                if (w_count == awlen_reg || s_axi_wlast) begin
                    // Burst complete
                    w_active      <= 1'b0;
                    aw_active     <= 1'b0;
                    s_axi_wready  <= 1'b0;
                    s_axi_bvalid  <= 1'b1;
                    s_axi_bid     <= awid_reg;
                    s_axi_bresp   <= RESP_OKAY;
                end else begin
                    w_count <= w_count + 1'b1;
                end
            end

            // Clear Write Response upon BREADY handshake
            if (s_axi_bvalid && s_axi_bready) begin
                s_axi_bvalid <= 1'b0;
            end
        end
    end

    // =========================================================================
    // READ ADDRESS (AR) & READ DATA (R) LOGIC
    // =========================================================================
    always @(posedge s_axi_aclk or negedge s_axi_aresetn) begin
        if (!s_axi_aresetn) begin
            s_axi_arready <= 1'b0;
            s_axi_rvalid  <= 1'b0;
            s_axi_rlast   <= 1'b0;
            s_axi_rdata   <= {C_S_AXI_DATA_WIDTH{1'b0}};
            s_axi_rresp   <= RESP_OKAY;
            s_axi_rid     <= {C_S_AXI_ID_WIDTH{1'b0}};
            araddr_reg    <= {C_S_AXI_ADDR_WIDTH{1'b0}};
            arlen_reg     <= 8'd0;
            arid_reg      <= {C_S_AXI_ID_WIDTH{1'b0}};
            r_count       <= 8'd0;
            r_active      <= 1'b0;
        end else begin
            // Manage ARREADY
            if (!r_active && s_axi_arvalid && !s_axi_rvalid) begin
                s_axi_arready <= 1'b1;
                araddr_reg    <= s_axi_araddr;
                arlen_reg     <= s_axi_arlen;
                arid_reg      <= s_axi_arid;
                r_active      <= 1'b1;
                r_count       <= 8'd0;
            end else if (s_axi_arvalid && s_axi_arready) begin
                s_axi_arready <= 1'b0;
                // Prepare first read beat immediately
                s_axi_rvalid  <= 1'b1;
                s_axi_rdata   <= mem[s_axi_araddr[11:2]];
                s_axi_rid     <= s_axi_arid;
                s_axi_rresp   <= RESP_OKAY;
                s_axi_rlast   <= (s_axi_arlen == 8'd0);
            end

            // Stream Read Beats
            if (s_axi_rvalid && s_axi_rready) begin
                if (r_count == arlen_reg) begin
                    // Read Burst Finished
                    s_axi_rvalid <= 1'b0;
                    s_axi_rlast  <= 1'b0;
                    r_active     <= 1'b0;
                end else begin
                    // Next beat in INCR burst
                    r_count      <= r_count + 1'b1;
                    araddr_reg   <= araddr_reg + 4;
                    s_axi_rdata  <= mem[((araddr_reg + 4) >> 2) & 10'h3FF];
                    s_axi_rvalid <= 1'b1;
                    if ((r_count + 1'b1) == arlen_reg)
                        s_axi_rlast <= 1'b1;
                    else
                        s_axi_rlast <= 1'b0;
                end
            end
        end
    end

endmodule
