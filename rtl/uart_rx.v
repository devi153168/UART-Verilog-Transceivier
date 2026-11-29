//==============================================================================
// uart_rx.v  -  UART receiver FSM with 16x oversampling
//  * 2-FF synchroniser on rx
//  * start bit validated at its centre (tick 8) -> rejects glitches
//  * every later bit sampled 16 ticks apart, i.e. at the bit centre
//  * parity_err : received parity bit != expected parity (only if parity_en)
//  * frame_err  : stop bit sampled as 0
// rx_data / parity_err / frame_err are valid while rx_valid pulses (1 cycle).
//==============================================================================
module uart_rx (
    input  wire       clk,
    input  wire       rst_n,
    input  wire       tick_16x,
    input  wire       rx,
    input  wire       parity_en,
    input  wire       parity_odd,
    output reg  [7:0] rx_data,
    output reg        rx_valid,
    output reg        parity_err,
    output reg        frame_err,
    output reg        rx_busy
);
    localparam [2:0] IDLE    = 3'd0,
                     START   = 3'd1,
                     DATA    = 3'd2,
                     PARITY  = 3'd3,
                     STOP    = 3'd4,
                     RECOVER = 3'd5;   // after framing error: wait for line high

    reg rx_m, rx_s;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin rx_m <= 1'b1; rx_s <= 1'b1; end
        else        begin rx_m <= rx;   rx_s <= rx_m; end
    end

    reg [2:0] state;
    reg [3:0] os_cnt;
    reg [2:0] bit_idx;
    reg [7:0] shreg;
    reg       p_err;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state      <= IDLE;
            os_cnt     <= 4'd0;
            bit_idx    <= 3'd0;
            shreg      <= 8'd0;
            p_err      <= 1'b0;
            rx_data    <= 8'd0;
            rx_valid   <= 1'b0;
            parity_err <= 1'b0;
            frame_err  <= 1'b0;
            rx_busy    <= 1'b0;
        end else begin
            rx_valid <= 1'b0;
            case (state)
                IDLE: begin
                    rx_busy <= 1'b0;
                    if (!rx_s) begin               // falling edge / start bit
                        state   <= START;
                        os_cnt  <= 4'd0;
                        p_err   <= 1'b0;
                        rx_busy <= 1'b1;
                    end
                end

                START: if (tick_16x) begin
                    if (os_cnt == 4'd7) begin      // centre of start bit
                        if (!rx_s) begin
                            os_cnt  <= 4'd0;
                            bit_idx <= 3'd0;
                            state   <= DATA;
                        end else state <= IDLE;    // glitch, not a real start
                    end else os_cnt <= os_cnt + 4'd1;
                end

                DATA: if (tick_16x) begin
                    if (os_cnt == 4'd15) begin     // centre of data bit
                        os_cnt <= 4'd0;
                        shreg  <= {rx_s, shreg[7:1]};   // LSB first
                        if (bit_idx == 3'd7) state <= parity_en ? PARITY : STOP;
                        else                 bit_idx <= bit_idx + 3'd1;
                    end else os_cnt <= os_cnt + 4'd1;
                end

                PARITY: if (tick_16x) begin
                    if (os_cnt == 4'd15) begin
                        os_cnt <= 4'd0;
                        p_err  <= (rx_s != ((^shreg) ^ parity_odd));
                        state  <= STOP;
                    end else os_cnt <= os_cnt + 4'd1;
                end

                STOP: if (tick_16x) begin
                    if (os_cnt == 4'd15) begin
                        os_cnt     <= 4'd0;
                        rx_data    <= shreg;
                        frame_err  <= ~rx_s;
                        parity_err <= parity_en & p_err;
                        rx_valid   <= 1'b1;
                        state      <= rx_s ? IDLE : RECOVER;
                    end else os_cnt <= os_cnt + 4'd1;
                end

                RECOVER: if (rx_s) state <= IDLE;

                default: state <= IDLE;
            endcase
        end
    end
endmodule
