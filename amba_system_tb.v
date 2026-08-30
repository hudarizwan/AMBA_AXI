//=============================================================================
// Module: amba_system_tb
// Description: System-level Verification Testbench for AMBA DMA Engine.
//              Configures DMA via APB registers to perform Memory-to-Memory
//              bulk transfers (e.g. 64 beats chunked into 16-beat AXI bursts),
//              monitors status/interrupts, and checks destination memory.
//=============================================================================
`timescale 1ns / 1ps

module amba_system_tb;

    reg clk;
    reg rst_n;

    // APB Host Master Signals
    reg         psel;
    reg         penable;
    reg         pwrite;
    reg  [31:0] paddr;
    reg  [31:0] pwdata;
    wire [31:0] prdata;
    wire        pready;
    wire        pslverr;

    // System Status
    wire        interrupt;
    wire        status_busy;
    wire        status_done;
    wire        status_error;

    integer i;
    integer pass_count = 0;
    integer fail_count = 0;

    // 100MHz Clock (10ns period)
    always #5 clk = ~clk;

    // Instantiate System Top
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

    // APB Write Task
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

    // APB Read Task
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
        $dumpfile("amba_system_tb.vcd");
        $dumpvars(0, amba_system_tb);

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

        $display("=================================================================");
        $display("STARTING AMBA SYSTEM TOP & DMA INTEGRATION TESTBENCH");
        $display("=================================================================");

        // Preload Source Memory Buffer directly in slave RAM
        // Source region: 0x00000100 (Word index 64)
        // Destination region: 0x00000400 (Word index 256)
        $display("\n--- Step 1: Pre-loading Source Memory with test patterns ---");
        for (i = 0; i < 64; i = i + 1) begin
            dut.memory_slave_inst.mem[(32'h00000100 >> 2) + i] = 32'h5A000000 + i;
            dut.memory_slave_inst.mem[(32'h00000400 >> 2) + i] = 32'h00000000; // clear destination
        end

        // TEST 1: Register Read/Write verification
        $display("\n--- Step 2: Testing APB Configuration Registers ---");
        apb_write(32'h00000000, 32'h00000100); // SRC_ADDR
        apb_write(32'h00000004, 32'h00000400); // DST_ADDR
        apb_write(32'h00000008, 32'd64);        // LEN = 64 beats
        apb_write(32'h0000000C, 32'd16);       // BURST_SIZE = 16 beats

        apb_read(32'h00000000, read_val);
        if (read_val == 32'h00000100) $display("    [PASS] SRC_ADDR Register readback correct: 0x%08h", read_val);
        else begin $display("    [FAIL] SRC_ADDR Register readback error: 0x%08h", read_val); fail_count = fail_count + 1; end

        apb_read(32'h00000008, read_val);
        if (read_val == 32'd64) $display("    [PASS] LEN Register readback correct: %0d", read_val);
        else begin $display("    [FAIL] LEN Register readback error: %0d", read_val); fail_count = fail_count + 1; end

        // TEST 2: Start 64-Beat Memory-to-Memory DMA Transfer
        $display("\n--- Step 3: Triggering 64-Beat DMA Memory Transfer (4 x 16-beat bursts) ---");
        apb_write(32'h00000010, 32'h00000001); // CTRL: Start = 1

        // Wait for interrupt / transfer completion
        @(posedge clk);
        while (!interrupt && !status_done) @(posedge clk);

        $display("    [INFO] Transfer Complete Interrupt Asserted!");

        // Read Status Register
        apb_read(32'h00000014, read_val);
        $display("    [INFO] Status Register Readback: 0x%08h (Busy=%b, Done=%b, Error=%b)", 
                 read_val, read_val[0], read_val[1], read_val[2]);

        // TEST 3: Verify Destination Memory Data Integrity
        $display("\n--- Step 4: Verifying Data Integrity in Destination RAM ---");
        begin : verify_block
            reg match;
            match = 1'b1;
            for (i = 0; i < 64; i = i + 1) begin
                if (dut.memory_slave_inst.mem[(32'h00000400 >> 2) + i] !== (32'h5A000000 + i)) begin
                    $display("    [ERROR] Mismatch at Dest index %0d: Expected 0x%08h, Got 0x%08h",
                             i, 32'h5A000000 + i, dut.memory_slave_inst.mem[(32'h00000400 >> 2) + i]);
                    match = 1'b0;
                end
            end
            if (match) begin
                $display("    [PASS] All 64 beats transferred and verified successfully!");
                pass_count = pass_count + 1;
            end else begin
                $display("    [FAIL] Destination memory verification failed.");
                fail_count = fail_count + 1;
            end
        end

        // TEST 4: Transfer with non-power-of-two length (e.g., 23 beats with 8-beat bursts -> 8 + 8 + 7)
        $display("\n--- Step 5: Transfer with 23 beats & 8-beat max burst size (Chunking Test) ---");
        for (i = 0; i < 23; i = i + 1) begin
            dut.memory_slave_inst.mem[(32'h00000200 >> 2) + i] = 32'hBB000000 + i;
            dut.memory_slave_inst.mem[(32'h00000600 >> 2) + i] = 32'h00000000;
        end

        apb_write(32'h00000000, 32'h00000200); // SRC
        apb_write(32'h00000004, 32'h00000600); // DST
        apb_write(32'h00000008, 32'd23);       // 23 beats
        apb_write(32'h0000000C, 32'd8);        // Burst size = 8
        apb_write(32'h00000010, 32'h00000001); // Start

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
                $display("    [PASS] 23-beat chunked transfer verified successfully!");
                pass_count = pass_count + 1;
            end else begin
                $display("    [FAIL] 23-beat chunked transfer failed.");
                fail_count = fail_count + 1;
            end
        end

        $display("\n=================================================================");
        $display("FINAL SYSTEM SIMULATION SUMMARY: %0d TESTS PASSED, %0d FAILED", pass_count, fail_count);
        $display("=================================================================\n");

        #50;
        $finish;
    end

endmodule
