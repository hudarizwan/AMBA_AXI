`timescale 1ns / 1ps

module amba_system_tb;

    reg clk;
    reg rst_n;

    reg         psel;
    reg         penable;
    reg         pwrite;
    reg  [31:0] paddr;
    reg  [31:0] pwdata;
    wire [31:0] prdata;
    wire        pready;
    wire        pslverr;

    wire        interrupt;
    wire        status_busy;
    wire        status_done;
    wire        status_error;

    integer i;
    integer pass_count = 0;
    integer fail_count = 0;

    always #5 clk = ~clk;

    amba_system_top #(
        .C_AXI_ID_WIDTH(4),
        .C_AXI_ADDR_WIDTH(32),
        .C_AXI_DATA_WIDTH(32),
        .C_APB_ADDR_WIDTH(32),
        .C_APB_DATA_WIDTH(32),
        .MEM_SIZE_WORDS(1024)
    ) dut (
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

        .interrupt(interrupt),
        .status_busy(status_busy),
        .status_done(status_done),
        .status_error(status_error)
    );

    task apb_write;
        input [31:0] addr;
        input [31:0] data;
        begin
            @(posedge clk);
            psel    = 1'b1;
            penable = 1'b0;
            pwrite  = 1'b1;
            paddr   = addr;
            pwdata  = data;

            @(posedge clk);
            penable = 1'b1;

            @(posedge clk);
            while (!pready) @(posedge clk);
            psel    = 1'b0;
            penable = 1'b0;
            pwrite  = 1'b0;
            @(posedge clk);
        end
    endtask

    task apb_read;
        input  [31:0] addr;
        output [31:0] data;
        begin
            @(posedge clk);
            psel    = 1'b1;
            penable = 1'b0;
            pwrite  = 1'b0;
            paddr   = addr;

            @(posedge clk);
            penable = 1'b1;

            @(posedge clk);
            while (!pready) @(posedge clk);
            data    = prdata;
            psel    = 1'b0;
            penable = 1'b0;
            @(posedge clk);
        end
    endtask

    reg [31:0] read_val;

    initial begin
        clk     = 1'b0;
        rst_n   = 1'b0;
        psel    = 1'b0;
        penable = 1'b0;
        pwrite  = 1'b0;
        paddr   = 32'd0;
        pwdata  = 32'd0;

        #20;
        rst_n = 1'b1;
        #20;

        $display("=== AMBA SYSTEM VERIFICATION ===");

        for (i = 0; i < 64; i = i + 1) begin
            dut.memory_slave_inst.mem[(32'h00000100 >> 2) + i] = 32'h5A000000 + i;
            dut.memory_slave_inst.mem[(32'h00000400 >> 2) + i] = 32'h00000000;
        end

        apb_write(32'h00000000, 32'h00000100);
        apb_write(32'h00000004, 32'h00000400);
        apb_write(32'h00000008, 32'd64);
        apb_write(32'h0000000C, 32'd16);

        apb_read(32'h00000000, read_val);
        if (read_val == 32'h00000100) $display("    [PASS] SRC_ADDR Readback: 0x%08h", read_val);
        else begin $display("    [FAIL] SRC_ADDR Readback: 0x%08h", read_val); fail_count = fail_count + 1; end

        apb_read(32'h00000008, read_val);
        if (read_val == 32'd64) $display("    [PASS] LEN Readback: %0d", read_val);
        else begin $display("    [FAIL] LEN Readback: %0d", read_val); fail_count = fail_count + 1; end

        apb_write(32'h00000010, 32'h00000001);

        @(posedge clk);
        while (!interrupt && !status_done) @(posedge clk);

        apb_read(32'h00000014, read_val);
        $display("    [INFO] STATUS: 0x%08h", read_val);

        begin : verify_block
            reg match;
            match = 1'b1;
            for (i = 0; i < 64; i = i + 1) begin
                if (dut.memory_slave_inst.mem[(32'h00000400 >> 2) + i] !== (32'h5A000000 + i)) begin
                    $display("    [ERROR] Mismatch at %0d: Expected 0x%08h, Got 0x%08h",
                             i, 32'h5A000000 + i, dut.memory_slave_inst.mem[(32'h00000400 >> 2) + i]);
                    match = 1'b0;
                end
            end
            if (match) begin
                $display("    [PASS] 64-beat transfer verified!");
                pass_count = pass_count + 1;
            end else begin
                $display("    [FAIL] 64-beat transfer failed.");
                fail_count = fail_count + 1;
            end
        end

        for (i = 0; i < 23; i = i + 1) begin
            dut.memory_slave_inst.mem[(32'h00000200 >> 2) + i] = 32'hBB000000 + i;
            dut.memory_slave_inst.mem[(32'h00000600 >> 2) + i] = 32'h00000000;
        end

        apb_write(32'h00000000, 32'h00000200);
        apb_write(32'h00000004, 32'h00000600);
        apb_write(32'h00000008, 32'd23);
        apb_write(32'h0000000C, 32'd8);
        apb_write(32'h00000010, 32'h00000001);

        @(posedge clk);
        while (!interrupt && !status_done) @(posedge clk);

        begin : verify_chunk_block
            reg match2;
            match2 = 1'b1;
            for (i = 0; i < 23; i = i + 1) begin
                if (dut.memory_slave_inst.mem[(32'h00000600 >> 2) + i] !== (32'hBB000000 + i)) begin
                    $display("    [ERROR] Chunk Mismatch at %0d: Expected 0x%08h, Got 0x%08h",
                             i, 32'hBB000000 + i, dut.memory_slave_inst.mem[(32'h00000600 >> 2) + i]);
                    match2 = 1'b0;
                end
            end
            if (match2) begin
                $display("    [PASS] 23-beat chunked transfer verified!");
                pass_count = pass_count + 1;
            end else begin
                $display("    [FAIL] 23-beat chunked transfer failed.");
                fail_count = fail_count + 1;
            end
        end

        $display("=== RESULTS: %0d PASSED, %0d FAILED ===", pass_count, fail_count);

        #50;
        $finish;
    end

endmodule
