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

    reg [31:0] test_data_wr [0:63];
    reg [31:0] test_data_rd [0:63];

    integer beat_wr_idx;
    integer beat_rd_idx;
    integer pass_count;
    integer fail_count;
    integer i;
    integer timeout;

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

    always @(posedge clk) begin
        if (user_wdata_req) begin
            beat_wr_idx = beat_wr_idx + 1;

            if (beat_wr_idx < 64)
                user_wdata = test_data_wr[beat_wr_idx];
        end
    end

    always @(posedge clk) begin
        if (user_rdata_valid) begin
            if (beat_rd_idx < 64) begin
                test_data_rd[beat_rd_idx] = user_rdata;
                beat_rd_idx = beat_rd_idx + 1;
            end
        end
    end

    task burst_write;
        input [31:0] addr;
        input [7:0] beats;

        begin
            beat_wr_idx = 0;
            user_addr = addr;
            user_burst_len = beats - 1;
            user_wdata = test_data_wr[0];

            @(posedge clk);
            user_start_write = 1'b1;

            @(posedge clk);
            user_start_write = 1'b0;

            timeout = 0;

            while (!user_write_done && timeout < 1000) begin
                @(posedge clk);
                timeout = timeout + 1;
            end

            if (timeout >= 1000) begin
                $display("[FAIL] WRITE TIMEOUT addr=%08h beats=%0d",
                         addr, beats);
                fail_count = fail_count + 1;
                $finish;
            end
        end
    endtask

    task burst_read;
        input [31:0] addr;
        input [7:0] beats;

        begin
            beat_rd_idx = 0;
            user_addr = addr;
            user_burst_len = beats - 1;

            @(posedge clk);
            user_start_read = 1'b1;

            @(posedge clk);
            user_start_read = 1'b0;

            timeout = 0;

            while (!user_read_done && timeout < 1000) begin
                @(posedge clk);
                timeout = timeout + 1;
            end

            if (timeout >= 1000) begin
                $display("[FAIL] READ TIMEOUT addr=%08h beats=%0d",
                         addr, beats);
                fail_count = fail_count + 1;
                $finish;
            end
        end
    endtask

    task check_data;
        input [7:0] beats;
        integer j;
        reg pass;

        begin
            pass = 1'b1;

            for (j = 0; j < beats; j = j + 1) begin
                if (test_data_rd[j] !== test_data_wr[j]) begin
                    $display("[FAIL] Beat %0d Expected=%08h Got=%08h",
                             j,
                             test_data_wr[j],
                             test_data_rd[j]);
                    pass = 1'b0;
                end
            end

            if (pass) begin
                $display("[PASS] %0d beat burst", beats);
                pass_count = pass_count + 1;
            end
            else begin
                fail_count = fail_count + 1;
            end
        end
    endtask

    initial begin
        $dumpfile("axi_full_tb.vcd");
        $dumpvars(0, axi_full_tb);

        clk = 1'b0;
        rst_n = 1'b0;

        user_start_write = 1'b0;
        user_start_read = 1'b0;
        user_addr = 32'd0;
        user_burst_len = 8'd0;
        user_wdata = 32'd0;

        beat_wr_idx = 0;
        beat_rd_idx = 0;
        pass_count = 0;
        fail_count = 0;

        for (i = 0; i < 64; i = i + 1) begin
            test_data_wr[i] = 32'd0;
            test_data_rd[i] = 32'd0;
        end

        #20;
        rst_n = 1'b1;
        #20;

        $display("");
        $display("========================================");
        $display("       AXI4 FULL TESTBENCH");
        $display("========================================");

        $display("");
        $display("[TEST 1] Single Beat");

        test_data_wr[0] = 32'hA1B2C3D4;

        burst_write(32'h00000010, 1);
        burst_read (32'h00000010, 1);
        check_data(1);

        $display("");
        $display("[TEST 2] 2 Beat Burst");

        test_data_wr[0] = 32'h11112222;
        test_data_wr[1] = 32'h33334444;

        burst_write(32'h00000020, 2);
        burst_read (32'h00000020, 2);
        check_data(2);

        $display("");
        $display("[TEST 3] 4 Beat Burst");

        test_data_wr[0] = 32'h11110000;
        test_data_wr[1] = 32'h22220000;
        test_data_wr[2] = 32'h33330000;
        test_data_wr[3] = 32'h44440000;

        burst_write(32'h00000040, 4);
        burst_read (32'h00000040, 4);
        check_data(4);

        $display("");
        $display("[TEST 4] 8 Beat Burst");

        for (i = 0; i < 8; i = i + 1)
            test_data_wr[i] = 32'hA0000000 + i;

        burst_write(32'h00000080, 8);
        burst_read (32'h00000080, 8);
        check_data(8);

        $display("");
        $display("[TEST 5] 16 Beat Burst");

        for (i = 0; i < 16; i = i + 1)
            test_data_wr[i] = 32'hDEAD0000 + i;

        burst_write(32'h00000100, 16);
        burst_read (32'h00000100, 16);
        check_data(16);

        $display("");
        $display("[TEST 6] Alternating Pattern");

        test_data_wr[0] = 32'hAAAAAAAA;
        test_data_wr[1] = 32'h55555555;
        test_data_wr[2] = 32'hAAAAAAAA;
        test_data_wr[3] = 32'h55555555;
        test_data_wr[4] = 32'hAAAAAAAA;
        test_data_wr[5] = 32'h55555555;
        test_data_wr[6] = 32'hAAAAAAAA;
        test_data_wr[7] = 32'h55555555;

        burst_write(32'h00000200, 8);
        burst_read (32'h00000200, 8);
        check_data(8);

        $display("");
        $display("[TEST 7] Boundary Data");

        test_data_wr[0] = 32'h00000000;
        test_data_wr[1] = 32'hFFFFFFFF;
        test_data_wr[2] = 32'h80000000;
        test_data_wr[3] = 32'h7FFFFFFF;
        test_data_wr[4] = 32'h0000FFFF;
        test_data_wr[5] = 32'hFFFF0000;
        test_data_wr[6] = 32'h00000001;
        test_data_wr[7] = 32'h80000001;

        burst_write(32'h00000240, 8);
        burst_read (32'h00000240, 8);
        check_data(8);

        $display("");
        $display("[TEST 8] 32 Beat Burst");

        for (i = 0; i < 32; i = i + 1)
            test_data_wr[i] = 32'h32000000 + i;

        burst_write(32'h00000300, 32);
        burst_read (32'h00000300, 32);
        check_data(32);

        $display("");
        $display("[TEST 9] 64 Beat Burst");

        for (i = 0; i < 64; i = i + 1)
            test_data_wr[i] = 32'h64000000 + i;

        burst_write(32'h00000500, 64);
        burst_read (32'h00000500, 64);
        check_data(64);

        $display("");
        $display("========================================");
        $display("PASSED = %0d", pass_count);
        $display("FAILED = %0d", fail_count);
        $display("========================================");

        #50;

        $finish;
    end

endmodule
