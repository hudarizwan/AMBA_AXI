`timescale 1ns / 1ps

module axi_full_tb;

    reg clk;
    reg rst_n;

    reg         user_start_write;
    reg         user_start_read;
    reg  [31:0] user_addr;
    reg  [7:0]  user_burst_len;
    reg  [31:0] user_wdata;
    wire [31:0] user_rdata;
    wire        user_wdata_req;
    wire        user_rdata_valid;
    wire        user_write_done;
    wire        user_read_done;
    wire        user_error;

    wire [3:0]  awid, bid, arid, rid;
    wire [31:0] awaddr, araddr, wdata, rdata;
    wire [7:0]  awlen, arlen;
    wire [2:0]  awsize, arsize, awprot, arprot;
    wire [1:0]  awburst, arburst, awlock, arlock, bresp, rresp;
    wire [3:0]  awcache, arcache, wstrb;
    wire        awvalid, awready, wvalid, wready, wlast;
    wire        bvalid, bready, arvalid, arready, rvalid, rready, rlast;

    always #5 clk = ~clk;

    axi_full_master #(
        .C_M_AXI_ID_WIDTH(4),
        .C_M_AXI_ADDR_WIDTH(32),
        .C_M_AXI_DATA_WIDTH(32)
    ) master_inst (
        .m_axi_aclk(clk),
        .m_axi_aresetn(rst_n),
        .user_start_write(user_start_write),
        .user_start_read(user_start_read),
        .user_addr(user_addr),
        .user_burst_len(user_burst_len),
        .user_burst_size(3'b010),
        .user_wdata(user_wdata),
        .user_rdata(user_rdata),
        .user_wdata_req(user_wdata_req),
        .user_rdata_valid(user_rdata_valid),
        .user_write_done(user_write_done),
        .user_read_done(user_read_done),
        .user_error(user_error),

        .m_axi_awid(awid),
        .m_axi_awaddr(awaddr),
        .m_axi_awlen(awlen),
        .m_axi_awsize(awsize),
        .m_axi_awburst(awburst),
        .m_axi_awlock(awlock),
        .m_axi_awcache(awcache),
        .m_axi_awprot(awprot),
        .m_axi_awvalid(awvalid),
        .m_axi_awready(awready),

        .m_axi_wdata(wdata),
        .m_axi_wstrb(wstrb),
        .m_axi_wlast(wlast),
        .m_axi_wvalid(wvalid),
        .m_axi_wready(wready),

        .m_axi_bid(bid),
        .m_axi_bresp(bresp),
        .m_axi_bvalid(bvalid),
        .m_axi_bready(bready),

        .m_axi_arid(arid),
        .m_axi_araddr(araddr),
        .m_axi_arlen(arlen),
        .m_axi_arsize(arsize),
        .m_axi_arburst(arburst),
        .m_axi_arlock(arlock),
        .m_axi_arcache(arcache),
        .m_axi_arprot(arprot),
        .m_axi_arvalid(arvalid),
        .m_axi_arready(arready),

        .m_axi_rid(rid),
        .m_axi_rdata(rdata),
        .m_axi_rresp(rresp),
        .m_axi_rlast(rlast),
        .m_axi_rvalid(rvalid),
        .m_axi_rready(rready)
    );

    axi_full_slave #(
        .C_S_AXI_ID_WIDTH(4),
        .C_S_AXI_ADDR_WIDTH(32),
        .C_S_AXI_DATA_WIDTH(32),
        .MEM_SIZE_WORDS(1024)
    ) slave_inst (
        .s_axi_aclk(clk),
        .s_axi_aresetn(rst_n),

        .s_axi_awid(awid),
        .s_axi_awaddr(awaddr),
        .s_axi_awlen(awlen),
        .s_axi_awsize(awsize),
        .s_axi_awburst(awburst),
        .s_axi_awlock(awlock),
        .s_axi_awcache(awcache),
        .s_axi_awprot(awprot),
        .s_axi_awvalid(awvalid),
        .s_axi_awready(awready),

        .s_axi_wdata(wdata),
        .s_axi_wstrb(wstrb),
        .s_axi_wlast(wlast),
        .s_axi_wvalid(wvalid),
        .s_axi_wready(wready),

        .s_axi_bid(bid),
        .s_axi_bresp(bresp),
        .s_axi_bvalid(bvalid),
        .s_axi_bready(bready),

        .s_axi_arid(arid),
        .s_axi_araddr(araddr),
        .s_axi_arlen(arlen),
        .s_axi_arsize(arsize),
        .s_axi_arburst(arburst),
        .s_axi_arlock(arlock),
        .s_axi_arcache(arcache),
        .s_axi_arprot(arprot),
        .s_axi_arvalid(arvalid),
        .s_axi_arready(arready),

        .s_axi_rid(rid),
        .s_axi_rdata(rdata),
        .s_axi_rresp(rresp),
        .s_axi_rlast(rlast),
        .s_axi_rvalid(rvalid),
        .s_axi_rready(rready)
    );

    reg [31:0] test_data_wr [0:15];
    reg [31:0] test_data_rd [0:15];
    integer beat_wr_idx;
    integer beat_rd_idx;
    integer pass_count = 0;
    integer fail_count = 0;

    always @(posedge clk) begin
        if (user_wdata_req) begin
            beat_wr_idx <= beat_wr_idx + 1;
            user_wdata  <= test_data_wr[beat_wr_idx + 1];
        end
    end

    always @(posedge clk) begin
        if (user_rdata_valid) begin
            test_data_rd[beat_rd_idx] <= user_rdata;
            beat_rd_idx <= beat_rd_idx + 1;
        end
    end

    task do_burst_write;
        input [31:0] start_addr;
        input [7:0]  num_beats;
        begin
            @(posedge clk);
            beat_wr_idx      = 0;
            user_addr        = start_addr;
            user_burst_len   = num_beats - 1;
            user_wdata       = test_data_wr[0];
            user_start_write = 1'b1;

            @(posedge clk);
            user_start_write = 1'b0;

            while (!user_write_done) @(posedge clk);
            @(posedge clk);
        end
    endtask

    task do_burst_read;
        input [31:0] start_addr;
        input [7:0]  num_beats;
        begin
            @(posedge clk);
            beat_rd_idx     = 0;
            user_addr       = start_addr;
            user_burst_len  = num_beats - 1;
            user_start_read = 1'b1;

            @(posedge clk);
            user_start_read = 1'b0;

            while (!user_read_done) @(posedge clk);
            @(posedge clk);
        end
    endtask

    task verify_burst;
        input [7:0] num_beats;
        integer j;
        reg match;
        begin
            match = 1'b1;
            for (j = 0; j < num_beats; j = j + 1) begin
                if (test_data_rd[j] !== test_data_wr[j]) begin
                    $display("    [ERROR] Beat %0d mismatch: Expected 0x%08h, Got 0x%08h", j, test_data_wr[j], test_data_rd[j]);
                    match = 1'b0;
                end
            end
            if (match) begin
                $display("    [PASS] Burst length %0d beats data matched perfectly!", num_beats);
                pass_count = pass_count + 1;
            end else begin
                $display("    [FAIL] Burst length %0d beats verification failed.", num_beats);
                fail_count = fail_count + 1;
            end
        end
    endtask

    integer i;
    initial begin
        clk              = 1'b0;
        rst_n            = 1'b0;
        user_start_write = 1'b0;
        user_start_read  = 1'b0;
        user_addr        = 32'd0;
        user_burst_len   = 8'd0;
        user_wdata       = 32'd0;
        beat_wr_idx      = 0;
        beat_rd_idx      = 0;

        #20;
        rst_n = 1'b1;
        #20;

        $display("=== AXI4 PROTOCOL VERIFICATION ===");

        test_data_wr[0] = 32'hA1B2C3D4;
        do_burst_write(32'h00000010, 1);
        do_burst_read(32'h00000010, 1);
        verify_burst(1);

        test_data_wr[0] = 32'h11112222;
        test_data_wr[1] = 32'h33334444;
        test_data_wr[2] = 32'h55556666;
        test_data_wr[3] = 32'h77778888;
        do_burst_write(32'h00000040, 4);
        do_burst_read(32'h00000040, 4);
        verify_burst(4);

        for (i = 0; i < 8; i = i + 1) test_data_wr[i] = 32'hA0000000 + i;
        do_burst_write(32'h00000080, 8);
        do_burst_read(32'h00000080, 8);
        verify_burst(8);

        for (i = 0; i < 16; i = i + 1) test_data_wr[i] = 32'hDEAD0000 + i;
        do_burst_write(32'h00000100, 16);
        do_burst_read(32'h00000100, 16);
        verify_burst(16);

        for (i = 0; i < 4; i = i + 1) test_data_wr[i] = 32'hCAFE0000 + i;
        do_burst_write(32'h00000200, 4);
        do_burst_read(32'h00000200, 4);
        verify_burst(4);

        $display("=== RESULTS: %0d PASSED, %0d FAILED ===", pass_count, fail_count);

        #50;
        $finish;
    end

endmodule
