//==============================================================================
// rx_tb.sv - self-checking testbench for uart_rx
// Directed: valid frames (8N1/8E1/8O1), parity error, framing error,
//           glitch rejection, back-to-back frames.  Random: 40 frames.
//==============================================================================
`timescale 1ns/1ps
module rx_tb;
    parameter BAUD_DIV = 4;
    localparam BIT = 16 * BAUD_DIV;

    reg clk = 0, rst_n = 0;
    always #5 clk = ~clk;

    reg  [15:0] baud_div = BAUD_DIV;
    reg         rx = 1, parity_en = 0, parity_odd = 0;
    wire        tick_16x, rx_valid, parity_err, frame_err, rx_busy;
    wire [7:0]  rx_data;

    baud_generator bg  (.clk(clk), .rst_n(rst_n), .baud_div(baud_div), .tick_16x(tick_16x));
    uart_rx        dut (.clk(clk), .rst_n(rst_n), .tick_16x(tick_16x), .rx(rx),
                        .parity_en(parity_en), .parity_odd(parity_odd),
                        .rx_data(rx_data), .rx_valid(rx_valid),
                        .parity_err(parity_err), .frame_err(frame_err), .rx_busy(rx_busy));

    // ---- monitor: log every received byte ----
    integer     got_cnt = 0;
    reg [7:0]   mon_data [0:511];
    reg         mon_pe   [0:511];
    reg         mon_fe   [0:511];
    always @(posedge clk) if (rx_valid) begin
        mon_data[got_cnt] <= rx_data;
        mon_pe  [got_cnt] <= parity_err;
        mon_fe  [got_cnt] <= frame_err;
        got_cnt           <= got_cnt + 1;
    end

    integer errors = 0, tests = 0;

    task drive_frame(input [7:0] d, input bad_par, input bad_stop, input idle_gap);
        integer i;
        begin
            rx <= 1'b0; repeat (BIT) @(posedge clk);
            for (i = 0; i < 8; i = i + 1) begin
                rx <= d[i]; repeat (BIT) @(posedge clk);
            end
            if (parity_en) begin
                rx <= (^d) ^ parity_odd ^ bad_par; repeat (BIT) @(posedge clk);
            end
            rx <= bad_stop ? 1'b0 : 1'b1; repeat (BIT) @(posedge clk);
            rx <= 1'b1;
            if (idle_gap) repeat (2*BIT) @(posedge clk);
        end
    endtask

    // check the byte at index `idx` of the monitor log
    task expect_byte(input integer idx, input [7:0] d, input pe, input fe);
        begin
            tests = tests + 1;
            if (idx >= got_cnt) begin
                errors = errors + 1; $display("[%0t] ERR no byte received (expected %h)", $time, d);
            end else begin
                if (mon_data[idx] !== d)  begin errors = errors + 1;
                    $display("[%0t] ERR data exp=%h got=%h", $time, d, mon_data[idx]); end
                if (mon_pe[idx] !== pe)   begin errors = errors + 1;
                    $display("[%0t] ERR parity_err exp=%b got=%b (data %h)", $time, pe, mon_pe[idx], d); end
                if (mon_fe[idx] !== fe)   begin errors = errors + 1;
                    $display("[%0t] ERR frame_err exp=%b got=%b (data %h)", $time, fe, mon_fe[idx], d); end
            end
        end
    endtask

    integer base, i, cfg;
    reg [7:0] r;
    reg       bp;

    initial begin
        $dumpfile("simulation/waveforms/rx_tb.vcd");
        $dumpvars(0, rx_tb);
        repeat (5) @(posedge clk); rst_n = 1; repeat (10) @(posedge clk);

        // ---- directed: good frames in each config ----
        for (cfg = 0; cfg < 3; cfg = cfg + 1) begin
            parity_en = (cfg != 0); parity_odd = (cfg == 2);
            base = got_cnt;
            drive_frame(8'h00, 0, 0, 1); drive_frame(8'hFF, 0, 0, 1);
            drive_frame(8'h55, 0, 0, 1); drive_frame(8'hAA, 0, 0, 1);
            repeat (4) @(posedge clk);
            expect_byte(base+0, 8'h00, 0, 0); expect_byte(base+1, 8'hFF, 0, 0);
            expect_byte(base+2, 8'h55, 0, 0); expect_byte(base+3, 8'hAA, 0, 0);
        end

        // ---- directed: parity error flagged (8E1) ----
        parity_en = 1; parity_odd = 0;
        base = got_cnt;
        drive_frame(8'h3C, 1, 0, 1);
        repeat (4) @(posedge clk);
        expect_byte(base, 8'h3C, 1, 0);

        // ---- parity error ignored when parity disabled ----
        parity_en = 0;
        base = got_cnt;
        drive_frame(8'h3C, 1, 0, 1);       // bad_par has no effect (no parity bit sent)
        repeat (4) @(posedge clk);
        expect_byte(base, 8'h3C, 0, 0);

        // ---- framing error (stop bit = 0) then recovery ----
        base = got_cnt;
        drive_frame(8'hA5, 0, 1, 1);
        drive_frame(8'h5A, 0, 0, 1);       // next good frame must still be received
        repeat (4) @(posedge clk);
        expect_byte(base,   8'hA5, 0, 1);
        expect_byte(base+1, 8'h5A, 0, 0);

        // ---- glitch rejection: low pulse shorter than half a bit ----
        base = got_cnt;
        rx <= 1'b0; repeat (BIT/4) @(posedge clk); rx <= 1'b1;
        repeat (3*BIT) @(posedge clk);
        tests = tests + 1;
        if (got_cnt !== base) begin errors = errors + 1; $display("[%0t] ERR glitch accepted as frame", $time); end

        // ---- back-to-back frames (no idle gap) ----
        base = got_cnt;
        drive_frame(8'h11, 0, 0, 0); drive_frame(8'h22, 0, 0, 0);
        drive_frame(8'h33, 0, 0, 0); drive_frame(8'h44, 0, 0, 1);
        repeat (4) @(posedge clk);
        expect_byte(base+0, 8'h11, 0, 0); expect_byte(base+1, 8'h22, 0, 0);
        expect_byte(base+2, 8'h33, 0, 0); expect_byte(base+3, 8'h44, 0, 0);

        // ---- randomized: random data, random parity config, random injected errors ----
        for (i = 0; i < 40; i = i + 1) begin
            parity_en  = $urandom_range(0, 1);
            parity_odd = $urandom_range(0, 1);
            r  = $urandom;
            bp = parity_en ? ($urandom_range(0, 3) == 0) : 1'b0;   // ~25% parity errors
            base = got_cnt;
            drive_frame(r, bp, 0, 1);
            repeat (4) @(posedge clk);
            expect_byte(base, r, bp, 0);
        end

        if (errors == 0) $display("TEST PASSED: rx_tb (%0d checks)", tests);
        else             $display("TEST FAILED: rx_tb (%0d errors / %0d checks)", errors, tests);
        $finish;
    end

    initial begin #200_000_000; $display("TEST FAILED: rx_tb timeout"); $finish; end
endmodule
