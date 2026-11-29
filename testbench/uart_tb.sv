//==============================================================================
// uart_tb.sv - system-level self-checking testbench for uart_top
// Two UART cores (A and B) connected back-to-back.
//   T1: 8N1,   A->B, 8 directed + 60 random bytes, random inter-byte gaps
//   T2: 8E1,   full duplex A<->B, no errors expected
//   T3: A=even / B=odd parity mismatch -> every byte must carry parity flag
//   T4: RX FIFO overrun -> overrun flag set, FIFO holds first 16 bytes
//   T5: 8O1 / random baud divisor / random data (randomized regression)
//==============================================================================
`timescale 1ns/1ps
module uart_tb;
    reg clk = 0, rst_n = 0;
    always #5 clk = ~clk;

    reg [15:0] baud_div = 16'd4;

    // ---------------- core A ----------------
    reg        a_pen = 0, a_podd = 0, a_wr = 0, a_rd = 0, a_clr = 0;
    reg  [7:0] a_wdata = 0;
    wire       a_txfull, a_txempty, a_rxempty, a_rxfull, a_rpe, a_rfe;
    wire       a_pef, a_fef, a_ovf, a_txovf, a_tx;
    wire [7:0] a_rdata;
    // ---------------- core B ----------------
    reg        b_pen = 0, b_podd = 0, b_wr = 0, b_rd = 0, b_clr = 0;
    reg  [7:0] b_wdata = 0;
    wire       b_txfull, b_txempty, b_rxempty, b_rxfull, b_rpe, b_rfe;
    wire       b_pef, b_fef, b_ovf, b_txovf, b_tx;
    wire [7:0] b_rdata;

    uart_top #(.ADDR_W(4)) A (
        .clk(clk), .rst_n(rst_n), .baud_div(baud_div),
        .parity_en(a_pen), .parity_odd(a_podd),
        .wr_en(a_wr), .wr_data(a_wdata), .tx_full(a_txfull), .tx_empty(a_txempty),
        .rd_en(a_rd), .rd_data(a_rdata), .rd_parity_err(a_rpe), .rd_frame_err(a_rfe),
        .rx_empty(a_rxempty), .rx_full(a_rxfull),
        .clr_err(a_clr), .parity_err_flag(a_pef), .frame_err_flag(a_fef),
        .rx_overrun_flag(a_ovf), .tx_overflow_flag(a_txovf),
        .tx(a_tx), .rx(b_tx));

    uart_top #(.ADDR_W(4)) B (
        .clk(clk), .rst_n(rst_n), .baud_div(baud_div),
        .parity_en(b_pen), .parity_odd(b_podd),
        .wr_en(b_wr), .wr_data(b_wdata), .tx_full(b_txfull), .tx_empty(b_txempty),
        .rd_en(b_rd), .rd_data(b_rdata), .rd_parity_err(b_rpe), .rd_frame_err(b_rfe),
        .rx_empty(b_rxempty), .rx_full(b_rxfull),
        .clr_err(b_clr), .parity_err_flag(b_pef), .frame_err_flag(b_fef),
        .rx_overrun_flag(b_ovf), .tx_overflow_flag(b_txovf),
        .tx(b_tx), .rx(a_tx));

    integer errors = 0, tests = 0;
    reg [7:0] exp_ab [0:255];
    reg [7:0] exp_ba [0:255];

    task check(input cond, input [8*40-1:0] msg);
        begin
            tests = tests + 1;
            if (!cond) begin errors = errors + 1; $display("[%0t] ERR %0s", $time, msg); end
        end
    endtask

    function [7:0] pick(input integer n);
        case (n)
            0: pick = 8'h00;  1: pick = 8'hFF;  2: pick = 8'h55;  3: pick = 8'hAA;
            4: pick = 8'h01;  5: pick = 8'h80;  6: pick = 8'h7F;  7: pick = 8'hFE;
            default: pick = $urandom;
        endcase
    endfunction

    // ---- bus-level helpers ----
    task a_push(input [7:0] d);
        begin
            @(posedge clk); while (a_txfull) @(posedge clk);
            a_wdata <= d; a_wr <= 1'b1; @(posedge clk); a_wr <= 1'b0;
        end
    endtask
    task b_push(input [7:0] d);
        begin
            @(posedge clk); while (b_txfull) @(posedge clk);
            b_wdata <= d; b_wr <= 1'b1; @(posedge clk); b_wr <= 1'b0;
        end
    endtask

    integer si, ri;
    // sender: A -> B
    task send_ab(input integer n, input integer gaps);
        begin
            for (si = 0; si < n; si = si + 1) begin
                exp_ab[si] = pick(si);
                a_push(exp_ab[si]);
                if (gaps && ($urandom_range(0, 3) == 0)) repeat ($urandom_range(1, 300)) @(posedge clk);
            end
        end
    endtask
    // receiver on B: reads n bytes, checks data + flags
    task recv_b(input integer n, input exp_pe);
        begin
            ri = 0;
            while (ri < n) begin
                @(posedge clk);
                if (b_rd) b_rd <= 1'b0;
                else if (!b_rxempty) begin
                    check(b_rdata === exp_ab[ri], "B data mismatch");
                    check(b_rpe   === exp_pe,     "B parity flag mismatch");
                    check(b_rfe   === 1'b0,       "B frame flag set");
                    b_rd <= 1'b1; ri = ri + 1;
                end
            end
            @(posedge clk); b_rd <= 1'b0; @(posedge clk);
        end
    endtask
    // B -> A direction (used in duplex test)
    integer sj, rj;
    task send_ba(input integer n);
        begin
            for (sj = 0; sj < n; sj = sj + 1) begin
                exp_ba[sj] = pick(sj + 3);
                b_push(exp_ba[sj]);
            end
        end
    endtask
    task recv_a(input integer n, input exp_pe);
        begin
            rj = 0;
            while (rj < n) begin
                @(posedge clk);
                if (a_rd) a_rd <= 1'b0;
                else if (!a_rxempty) begin
                    check(a_rdata === exp_ba[rj], "A data mismatch");
                    check(a_rpe   === exp_pe,     "A parity flag mismatch");
                    check(a_rfe   === 1'b0,       "A frame flag set");
                    a_rd <= 1'b1; rj = rj + 1;
                end
            end
            @(posedge clk); a_rd <= 1'b0; @(posedge clk);
        end
    endtask

    task clear_flags;
        begin
            @(posedge clk); a_clr <= 1'b1; b_clr <= 1'b1;
            @(posedge clk); a_clr <= 1'b0; b_clr <= 1'b0;
            @(posedge clk);
        end
    endtask
    task settle; begin repeat (3000) @(posedge clk); end endtask

    integer t;
    initial begin
        $dumpfile("simulation/waveforms/uart_tb.vcd");
        $dumpvars(0, uart_tb);
        repeat (5) @(posedge clk); rst_n = 1; repeat (10) @(posedge clk);

        // ---------------- T1: 8N1 A->B ----------------
        $display("T1: 8N1 directed+random A->B");
        a_pen = 0; b_pen = 0;
        fork send_ab(68, 1); recv_b(68, 1'b0); join
        settle;
        check(b_pef === 1'b0 && b_fef === 1'b0 && b_ovf === 1'b0, "T1 flags must be clear");

        // ---------------- T2: 8E1 full duplex ----------------
        $display("T2: 8E1 full duplex");
        a_pen = 1; a_podd = 0; b_pen = 1; b_podd = 0;
        fork send_ab(40, 0); recv_b(40, 1'b0); send_ba(40); recv_a(40, 1'b0); join
        settle;
        check(a_pef === 1'b0 && b_pef === 1'b0, "T2 parity flag must be clear");

        // ---------------- T3: parity mismatch ----------------
        $display("T3: parity mismatch (A even / B odd)");
        a_pen = 1; a_podd = 0; b_pen = 1; b_podd = 1;
        fork send_ab(20, 0); recv_b(20, 1'b1); join       // data intact, flag raised
        settle;
        check(b_pef === 1'b1, "T3 sticky parity flag not set");
        check(b_fef === 1'b0, "T3 frame flag must be clear");
        clear_flags;
        check(b_pef === 1'b0, "T3 clr_err did not clear parity flag");

        // ---------------- T4: RX FIFO overrun ----------------
        $display("T4: RX FIFO overrun");
        a_pen = 0; b_pen = 0;
        send_ab(20, 0);                                    // B never reads
        repeat (25*700) @(posedge clk);
        check(b_rxfull === 1'b1, "T4 rx_full not asserted");
        check(b_ovf    === 1'b1, "T4 overrun flag not set");
        recv_b(16, 1'b0);                                  // oldest 16 bytes preserved
        check(b_rxempty === 1'b1, "T4 FIFO should be empty");
        clear_flags;
        check(b_ovf === 1'b0, "T4 clr_err did not clear overrun");

        // ---------------- T5: randomized regression ----------------
        for (t = 0; t < 6; t = t + 1) begin
            baud_div = $urandom_range(2, 9);
            a_pen = $urandom_range(0, 1); a_podd = $urandom_range(0, 1);
            b_pen = a_pen; b_podd = a_podd;                // matched config
            $display("T5.%0d: baud_div=%0d parity_en=%0d odd=%0d", t, baud_div, a_pen, a_podd);
            settle;
            fork send_ab(30, 1); recv_b(30, 1'b0); join
            settle;
            check(b_pef === 1'b0 && b_fef === 1'b0, "T5 unexpected error flag");
        end

        if (errors == 0) $display("TEST PASSED: uart_tb (%0d checks)", tests);
        else             $display("TEST FAILED: uart_tb (%0d errors / %0d checks)", errors, tests);
        $finish;
    end

    initial begin #500_000_000; $display("TEST FAILED: uart_tb timeout"); $finish; end
endmodule
