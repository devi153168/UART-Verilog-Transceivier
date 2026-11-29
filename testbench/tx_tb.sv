//==============================================================================
// tx_tb.sv - self-checking testbench for uart_tx (directed + random)
// Samples the serial line at the centre of every bit and checks
// start / data / parity / stop for 8N1, 8E1 and 8O1.
//==============================================================================
`timescale 1ns/1ps
module tx_tb;
    parameter BAUD_DIV = 4;
    localparam BIT = 16 * BAUD_DIV;           // clocks per bit

    reg clk = 0, rst_n = 0;
    always #5 clk = ~clk;

    reg  [15:0] baud_div = BAUD_DIV;
    reg         tx_start = 0, parity_en = 0, parity_odd = 0;
    reg  [7:0]  tx_data  = 0;
    wire        tick_16x, tx, busy, done;

    baud_generator bg  (.clk(clk), .rst_n(rst_n), .baud_div(baud_div), .tick_16x(tick_16x));
    uart_tx        dut (.clk(clk), .rst_n(rst_n), .tick_16x(tick_16x),
                        .tx_start(tx_start), .tx_data(tx_data),
                        .parity_en(parity_en), .parity_odd(parity_odd),
                        .tx(tx), .tx_busy(busy), .tx_done(done));

    integer errors = 0, tests = 0;
    integer cfg, k;
    reg [7:0] d;

    function [7:0] pick(input integer n);
        case (n)
            0: pick = 8'h00;  1: pick = 8'hFF;  2: pick = 8'h55;  3: pick = 8'hAA;
            4: pick = 8'h01;  5: pick = 8'h80;  6: pick = 8'h7F;  7: pick = 8'hFE;
            default: pick = $urandom;
        endcase
    endfunction

    task send_byte(input [7:0] b);
        begin
            @(posedge clk); tx_data <= b; tx_start <= 1'b1;
            @(posedge clk); tx_start <= 1'b0;
        end
    endtask

    task check_frame(input [7:0] exp);
        integer i;
        reg [7:0] got;
        reg       gpar, epar;
        begin
            @(negedge tx);                          // start bit edge
            repeat (BIT/2) @(posedge clk);          // centre of start bit
            tests = tests + 1;
            if (tx !== 1'b0) begin errors = errors + 1; $display("[%0t] ERR start bit != 0", $time); end
            for (i = 0; i < 8; i = i + 1) begin
                repeat (BIT) @(posedge clk);
                got[i] = tx;
            end
            if (parity_en) begin
                repeat (BIT) @(posedge clk);
                gpar = tx;
                epar = (^exp) ^ parity_odd;
                tests = tests + 1;
                if (gpar !== epar) begin errors = errors + 1;
                    $display("[%0t] ERR parity bit exp=%b got=%b (data %h)", $time, epar, gpar, exp); end
            end
            repeat (BIT) @(posedge clk);
            tests = tests + 2;
            if (tx !== 1'b1) begin errors = errors + 1; $display("[%0t] ERR stop bit != 1", $time); end
            if (got !== exp) begin errors = errors + 1;
                $display("[%0t] ERR data exp=%h got=%h", $time, exp, got); end
        end
    endtask

    initial begin
        $dumpfile("simulation/waveforms/tx_tb.vcd");
        $dumpvars(0, tx_tb);
        repeat (5) @(posedge clk); rst_n = 1; repeat (5) @(posedge clk);

        for (cfg = 0; cfg < 3; cfg = cfg + 1) begin      // 0:8N1 1:8E1 2:8O1
            parity_en  = (cfg != 0);
            parity_odd = (cfg == 2);
            for (k = 0; k < 28; k = k + 1) begin          // 8 directed + 20 random
                d = pick(k);
                fork
                    check_frame(d);
                    send_byte(d);
                join
                while (busy) @(posedge clk);
                repeat ($urandom_range(0, 20)) @(posedge clk);
            end
        end

        if (errors == 0) $display("TEST PASSED: tx_tb (%0d checks)", tests);
        else             $display("TEST FAILED: tx_tb (%0d errors / %0d checks)", errors, tests);
        $finish;
    end

    initial begin #200_000_000; $display("TEST FAILED: tx_tb timeout"); $finish; end
endmodule
