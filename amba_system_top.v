//=============================================================================
// Module: amba_system_top
// Description: Complete System Top integrating DMA Controller, AXI Interconnect,
//              and System Memory Slave for Memory-to-Memory transfers.
//=============================================================================
`timescale 1ns / 1ps

module amba_system_top #(
    parameter C_AXI_ID_WIDTH     = 4,
    parameter C_AXI_ADDR_WIDTH   = 32,
    parameter C_AXI_DATA_WIDTH   = 32,
    parameter C_APB_ADDR_WIDTH   = 32,
    parameter C_APB_DATA_WIDTH   = 32,
    parameter MEM_SIZE_WORDS     = 1024
)(
    input  wire                             clk,
    input  wire                             rst_n,

    // APB Slave Configuration Interface
    input  wire                             psel,
    input  wire                             penable,
    input  wire                             pwrite,
    input  wire [C_APB_ADDR_WIDTH-1:0]      paddr,
    input  wire [C_APB_DATA_WIDTH-1:0]      pwdata,
    output wire [C_APB_DATA_WIDTH-1:0]      prdata,
    output wire                             pready,
    output wire                             pslverr,

    // Status / Interrupt Signals
    output wire                             interrupt,
    output wire                             status_busy,
    output wire                             status_done,
    output wire                             status_error
);

    // Interconnect wires (DMA Master -> Interconnect)
    wire [C_AXI_ID_WIDTH-1:0]       dma_awid;
    wire [C_AXI_ADDR_WIDTH-1:0]     dma_awaddr;
    wire [7:0]                      dma_awlen;
    wire [2:0]                      dma_awsize;
    wire [1:0]                      dma_awburst;
    wire [1:0]                      dma_awlock;
    wire [3:0]                      dma_awcache;
    wire [2:0]                      dma_awprot;
    wire                            dma_awvalid;
    wire                            dma_awready;

    wire [C_AXI_DATA_WIDTH-1:0]     dma_wdata;
    wire [(C_AXI_DATA_WIDTH/8)-1:0] dma_wstrb;
    wire                            dma_wlast;
    wire                            dma_wvalid;
    wire                            dma_wready;

    wire [C_AXI_ID_WIDTH-1:0]       dma_bid;
    wire [1:0]                      dma_bresp;
    wire                            dma_bvalid;
    wire                            dma_bready;

    wire [C_AXI_ID_WIDTH-1:0]       dma_arid;
    wire [C_AXI_ADDR_WIDTH-1:0]     dma_araddr;
    wire [7:0]                      dma_arlen;
    wire [2:0]                      dma_arsize;
    wire [1:0]                      dma_arburst;
    wire [1:0]                      dma_arlock;
    wire [3:0]                      dma_arcache;
    wire [2:0]                      dma_arprot;
    wire                            dma_arvalid;
    wire                            dma_arready;

    wire [C_AXI_ID_WIDTH-1:0]       dma_rid;
    wire [C_AXI_DATA_WIDTH-1:0]     dma_rdata;
    wire [1:0]                      dma_rresp;
    wire                            dma_rlast;
    wire                            dma_rvalid;
    wire                            dma_rready;

    // Interconnect wires (Interconnect -> Slave)
    wire [C_AXI_ID_WIDTH-1:0]       mem_awid;
    wire [C_AXI_ADDR_WIDTH-1:0]     mem_awaddr;
    wire [7:0]                      mem_awlen;
    wire [2:0]                      mem_awsize;
    wire [1:0]                      mem_awburst;
    wire [1:0]                      mem_awlock;
    wire [3:0]                      mem_awcache;
    wire [2:0]                      mem_awprot;
    wire                            mem_awvalid;
    wire                            mem_awready;

    wire [C_AXI_DATA_WIDTH-1:0]     mem_wdata;
    wire [(C_AXI_DATA_WIDTH/8)-1:0] mem_wstrb;
    wire                            mem_wlast;
    wire                            mem_wvalid;
    wire                            mem_wready;

    wire [C_AXI_ID_WIDTH-1:0]       mem_bid;
    wire [1:0]                      mem_bresp;
    wire                            mem_bvalid;
    wire                            mem_bready;

    wire [C_AXI_ID_WIDTH-1:0]       mem_arid;
    wire [C_AXI_ADDR_WIDTH-1:0]     mem_araddr;
    wire [7:0]                      mem_arlen;
    wire [2:0]                      mem_arsize;
    wire [1:0]                      mem_arburst;
    wire [1:0]                      mem_arlock;
    wire [3:0]                      mem_arcache;
    wire [2:0]                      mem_arprot;
    wire                            mem_arvalid;
    wire                            mem_arready;

    wire [C_AXI_ID_WIDTH-1:0]       mem_rid;
    wire [C_AXI_DATA_WIDTH-1:0]     mem_rdata;
    wire [1:0]                      mem_rresp;
    wire                            mem_rlast;
    wire                            mem_rvalid;
    wire                            mem_rready;

    // 1. DMA Controller Instance
    dma_controller #(
        .C_M_AXI_ID_WIDTH(C_AXI_ID_WIDTH),
        .C_M_AXI_ADDR_WIDTH(C_AXI_ADDR_WIDTH),
        .C_M_AXI_DATA_WIDTH(C_AXI_DATA_WIDTH),
        .C_APB_ADDR_WIDTH(C_APB_ADDR_WIDTH),
        .C_APB_DATA_WIDTH(C_APB_DATA_WIDTH)
    ) dma_inst (
        .clk(clk),
        .rst_n(rst_n),

        .psel(psel),
        .penable(penable),
        .pwrite(pwrite),
        .paddr(paddr),
        .pwdata(pwdata),
        .prdata(prdata),
        .pready(pready),
        .pslverr(pslverr),

        .m_axi_awid(dma_awid),
        .m_axi_awaddr(dma_awaddr),
        .m_axi_awlen(dma_awlen),
        .m_axi_awsize(dma_awsize),
        .m_axi_awburst(dma_awburst),
        .m_axi_awlock(dma_awlock),
        .m_axi_awcache(dma_awcache),
        .m_axi_awprot(dma_awprot),
        .m_axi_awvalid(dma_awvalid),
        .m_axi_awready(dma_awready),

        .m_axi_wdata(dma_wdata),
        .m_axi_wstrb(dma_wstrb),
        .m_axi_wlast(dma_wlast),
        .m_axi_wvalid(dma_wvalid),
        .m_axi_wready(dma_wready),

        .m_axi_bid(dma_bid),
        .m_axi_bresp(dma_bresp),
        .m_axi_bvalid(dma_bvalid),
        .m_axi_bready(dma_bready),

        .m_axi_arid(dma_arid),
        .m_axi_araddr(dma_araddr),
        .m_axi_arlen(dma_arlen),
        .m_axi_arsize(dma_arsize),
        .m_axi_arburst(dma_arburst),
        .m_axi_arlock(dma_arlock),
        .m_axi_arcache(dma_arcache),
        .m_axi_arprot(dma_arprot),
        .m_axi_arvalid(dma_arvalid),
        .m_axi_arready(dma_arready),

        .m_axi_rid(dma_rid),
        .m_axi_rdata(dma_rdata),
        .m_axi_rresp(dma_rresp),
        .m_axi_rlast(dma_rlast),
        .m_axi_rvalid(dma_rvalid),
        .m_axi_rready(dma_rready),

        .interrupt(interrupt),
        .status_busy_out(status_busy),
        .status_done_out(status_done),
        .status_error_out(status_error)
    );

    // 2. AXI Interconnect Instance
    axi_interconnect #(
        .C_AXI_ID_WIDTH(C_AXI_ID_WIDTH),
        .C_AXI_ADDR_WIDTH(C_AXI_ADDR_WIDTH),
        .C_AXI_DATA_WIDTH(C_AXI_DATA_WIDTH)
    ) interconnect_inst (
        .aclk(clk),
        .aresetn(rst_n),

        .s_axi_awid(dma_awid),
        .s_axi_awaddr(dma_awaddr),
        .s_axi_awlen(dma_awlen),
        .s_axi_awsize(dma_awsize),
        .s_axi_awburst(dma_awburst),
        .s_axi_awlock(dma_awlock),
        .s_axi_awcache(dma_awcache),
        .s_axi_awprot(dma_awprot),
        .s_axi_awvalid(dma_awvalid),
        .s_axi_awready(dma_awready),

        .s_axi_wdata(dma_wdata),
        .s_axi_wstrb(dma_wstrb),
        .s_axi_wlast(dma_wlast),
        .s_axi_wvalid(dma_wvalid),
        .s_axi_wready(dma_wready),

        .s_axi_bid(dma_bid),
        .s_axi_bresp(dma_bresp),
        .s_axi_bvalid(dma_bvalid),
        .s_axi_bready(dma_bready),

        .s_axi_arid(dma_arid),
        .s_axi_araddr(dma_araddr),
        .s_axi_arlen(dma_arlen),
        .s_axi_arsize(dma_arsize),
        .s_axi_arburst(dma_arburst),
        .s_axi_arlock(dma_arlock),
        .s_axi_arcache(dma_arcache),
        .s_axi_arprot(dma_arprot),
        .s_axi_arvalid(dma_arvalid),
        .s_axi_arready(dma_arready),

        .s_axi_rid(dma_rid),
        .s_axi_rdata(dma_rdata),
        .s_axi_rresp(dma_rresp),
        .s_axi_rlast(dma_rlast),
        .s_axi_rvalid(dma_rvalid),
        .s_axi_rready(dma_rready),

        .m_axi_awid(mem_awid),
        .m_axi_awaddr(mem_awaddr),
        .m_axi_awlen(mem_awlen),
        .m_axi_awsize(mem_awsize),
        .m_axi_awburst(mem_awburst),
        .m_axi_awlock(mem_awlock),
        .m_axi_awcache(mem_awcache),
        .m_axi_awprot(mem_awprot),
        .m_axi_awvalid(mem_awvalid),
        .m_axi_awready(mem_awready),

        .m_axi_wdata(mem_wdata),
        .m_axi_wstrb(mem_wstrb),
        .m_axi_wlast(mem_wlast),
        .m_axi_wvalid(mem_wvalid),
        .m_axi_wready(mem_wready),

        .m_axi_bid(mem_bid),
        .m_axi_bresp(mem_bresp),
        .m_axi_bvalid(mem_bvalid),
        .m_axi_bready(mem_bready),

        .m_axi_arid(mem_arid),
        .m_axi_araddr(mem_araddr),
        .m_axi_arlen(mem_arlen),
        .m_axi_arsize(mem_arsize),
        .m_axi_arburst(mem_arburst),
        .m_axi_arlock(mem_arlock),
        .m_axi_arcache(mem_arcache),
        .m_axi_arprot(mem_arprot),
        .m_axi_arvalid(mem_arvalid),
        .m_axi_arready(mem_arready),

        .m_axi_rid(mem_rid),
        .m_axi_rdata(mem_rdata),
        .m_axi_rresp(mem_rresp),
        .m_axi_rlast(mem_rlast),
        .m_axi_rvalid(mem_rvalid),
        .m_axi_rready(mem_rready)
    );

    // 3. System Memory Slave Instance
    axi_full_slave #(
        .C_S_AXI_ID_WIDTH(C_AXI_ID_WIDTH),
        .C_S_AXI_ADDR_WIDTH(C_AXI_ADDR_WIDTH),
        .C_S_AXI_DATA_WIDTH(C_AXI_DATA_WIDTH),
        .MEM_SIZE_WORDS(MEM_SIZE_WORDS)
    ) memory_slave_inst (
        .s_axi_aclk(clk),
        .s_axi_aresetn(rst_n),

        .s_axi_awid(mem_awid),
        .s_axi_awaddr(mem_awaddr),
        .s_axi_awlen(mem_awlen),
        .s_axi_awsize(mem_awsize),
        .s_axi_awburst(mem_awburst),
        .s_axi_awlock(mem_awlock),
        .s_axi_awcache(mem_awcache),
        .s_axi_awprot(mem_awprot),
        .s_axi_awvalid(mem_awvalid),
        .s_axi_awready(mem_awready),

        .s_axi_wdata(mem_wdata),
        .s_axi_wstrb(mem_wstrb),
        .s_axi_wlast(mem_wlast),
        .s_axi_wvalid(mem_wvalid),
        .s_axi_wready(mem_wready),

        .s_axi_bid(mem_bid),
        .s_axi_bresp(mem_bresp),
        .s_axi_bvalid(mem_bvalid),
        .s_axi_bready(mem_bready),

        .s_axi_arid(mem_arid),
        .s_axi_araddr(mem_araddr),
        .s_axi_arlen(mem_arlen),
        .s_axi_arsize(mem_arsize),
        .s_axi_arburst(mem_arburst),
        .s_axi_arlock(mem_arlock),
        .s_axi_arcache(mem_arcache),
        .s_axi_arprot(mem_arprot),
        .s_axi_arvalid(mem_arvalid),
        .s_axi_arready(mem_arready),

        .s_axi_rid(mem_rid),
        .s_axi_rdata(mem_rdata),
        .s_axi_rresp(mem_rresp),
        .s_axi_rlast(mem_rlast),
        .s_axi_rvalid(mem_rvalid),
        .s_axi_rready(mem_rready)
    );

endmodule
