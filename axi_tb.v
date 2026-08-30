`timescale 1ns/1ps

module axi_tb;

reg        aclck;
reg        aresetn;
reg        start_read;
reg        start_write;
reg [31:0] address;
reg [31:0] W_data;

wire [31:0] R;

axi_top dut (
    .aclck(aclck),
    .aresetn(aresetn),
    .start_read(start_read),
    .start_write(start_write),
    .address(address),
    .W_data(W_data),
    .R(R)
);

always #5 aclck = ~aclck;

initial begin
    $dumpfile("axi_tb.vcd");
    $dumpvars(0, axi_tb);
end

task write_data;
    input [31:0] addr;
    input [31:0] data;

    begin
        @(posedge aclck);
        address     = addr;
        W_data      = data;
        start_write = 1'b1;

        @(posedge aclck);
        start_write = 1'b0;

        repeat (5) @(posedge aclck);
    end
endtask

task read_data;
    input [31:0] addr;

    begin
        @(posedge aclck);
        address    = addr;
        start_read = 1'b1;

        @(posedge aclck);
        start_read = 1'b0;

        repeat (5) @(posedge aclck);
    end
endtask

initial begin

    aclck       = 1'b0;
    aresetn     = 1'b0;
    start_read  = 1'b0;
    start_write = 1'b0;
    address     = 32'b0;
    W_data      = 32'b0;

    #12;
    aresetn = 1'b1;

    write_data(32'h00000004, 32'h12345678);
    read_data(32'h00000004);

    if (R == 32'h12345678)
        $display("TEST 1 PASSED: R = %h", R);
    else
        $display("TEST 1 FAILED: R = %h", R);

    write_data(32'h00000008, 32'hDEADBEEF);
    read_data(32'h00000008);

    if (R == 32'hDEADBEEF)
        $display("TEST 2 PASSED: R = %h", R);
    else
        $display("TEST 2 FAILED: R = %h", R);

    write_data(32'h00000004, 32'hA5A5A5A5);
    read_data(32'h00000004);

    if (R == 32'hA5A5A5A5)
        $display("TEST 3 PASSED: R = %h", R);
    else
        $display("TEST 3 FAILED: R = %h", R);

    write_data(32'h0000000C, 32'hCAFEBABE);
    write_data(32'h00000010, 32'hFACE1234);

    read_data(32'h0000000C);

    if (R == 32'hCAFEBABE)
        $display("TEST 4A PASSED: R = %h", R);
    else
        $display("TEST 4A FAILED: R = %h", R);

    read_data(32'h00000010);

    if (R == 32'hFACE1234)
        $display("TEST 4B PASSED: R = %h", R);
    else
        $display("TEST 4B FAILED: R = %h", R);

    read_data(32'h00000020);

    $display("TEST 5: Address 0x20, R = %h", R);

    write_data(32'h00000014, 32'h00000000);
    read_data(32'h00000014);

    if (R == 32'h00000000)
        $display("TEST 6 PASSED: R = %h", R);
    else
        $display("TEST 6 FAILED: R = %h", R);

    $finish;

end

endmodule