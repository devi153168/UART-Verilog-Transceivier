//==============================================================================
// uart_tx.v  -  UART transmitter FSM
// Frame: START(0) | D0..D7 (LSB first) | [PARITY] | STOP(1)
// parity_en=0 -> 8N1 ; parity_en=1 -> 8E1 (parity_odd=0) or 8O1 (parity_odd=1)
// Each bit lasts exactly 16 tick_16x periods.
//==============================================================================
module uart_tx (
    input  wire       clk,
    input  wire       rst_n,
    input  wire       tick_16x,
    input  wire       tx_start,      // pulse (honoured only when tx_busy = 0)
    input  wire [7:0] tx_data,
    input  wire       parity_en,
    input  wire       parity_odd,    // 0 = even, 1 = odd
    output reg        tx,
    output reg        tx_busy,
    output reg        tx_done        // 1-cycle pulse at end of stop bit
);
    localparam [2:0] IDLE   = 3'd0,
                     SYNC   = 3'd1,   // wait for tick so start bit is exact
                     START  = 3'd2,
                     DATA   = 3'd3,
                     PARITY = 3'd4,
                     STOP   = 3'd5;

    reg [2:0] state;
    reg [3:0] os_cnt;                 // 0..15 ticks within a bit
    reg [2:0] bit_idx;
    reg [7:0] shreg;
    reg       par_bit;                // pre-computed parity bit
    reg       par_en_q;

    wire bit_end = tick_16x && (os_cnt == 4'd15);

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state    <= IDLE;
            tx       <= 1'b1;
            tx_busy  <= 1'b0;
            tx_done  <= 1'b0;
            os_cnt   <= 4'd0;
            bit_idx  <= 3'd0;
            shreg    <= 8'd0;
            par_bit  <= 1'b0;
            par_en_q <= 1'b0;
        end else begin
            tx_done <= 1'b0;
            case (state)
                IDLE: begin
                    tx <= 1'b1;
                    if (tx_start) begin
                        shreg    <= tx_data;
                        // even parity bit = XOR of data; odd = inverted
                        par_bit  <= (^tx_data) ^ parity_odd;
                        par_en_q <= parity_en;
                        bit_idx  <= 3'd0;
                        tx_busy  <= 1'b1;
                        state    <= SYNC;
                    end
                end

                SYNC: if (tick_16x) begin
                    tx     <= 1'b0;                 // start bit begins on a tick
                    os_cnt <= 4'd0;
                    state  <= START;
                end

                START: if (tick_16x) begin
                    if (os_cnt == 4'd15) begin
                        os_cnt <= 4'd0;
                        tx     <= shreg[0];
                        shreg  <= {1'b0, shreg[7:1]};
                        state  <= DATA;
                    end else os_cnt <= os_cnt + 4'd1;
                end

                DATA: if (tick_16x) begin
                    if (os_cnt == 4'd15) begin
                        os_cnt <= 4'd0;
                        if (bit_idx == 3'd7) begin
                            if (par_en_q) begin
                                tx    <= par_bit;
                                state <= PARITY;
                            end else begin
                                tx    <= 1'b1;
                                state <= STOP;
                            end
                        end else begin
                            bit_idx <= bit_idx + 3'd1;
                            tx      <= shreg[0];
                            shreg   <= {1'b0, shreg[7:1]};
                        end
                    end else os_cnt <= os_cnt + 4'd1;
                end

                PARITY: if (tick_16x) begin
                    if (os_cnt == 4'd15) begin
                        os_cnt <= 4'd0;
                        tx     <= 1'b1;
                        state  <= STOP;
                    end else os_cnt <= os_cnt + 4'd1;
                end

                STOP: if (tick_16x) begin
                    if (os_cnt == 4'd15) begin
                        os_cnt  <= 4'd0;
                        tx_busy <= 1'b0;
                        tx_done <= 1'b1;
                        state   <= IDLE;
                    end else os_cnt <= os_cnt + 4'd1;
                end

                default: state <= IDLE;
            endcase
        end
    end
endmodule
