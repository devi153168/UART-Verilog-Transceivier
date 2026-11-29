//==============================================================================
// baud_generator.v
// Programmable 16x oversampling tick generator.
//   tick_16x asserts for one clk cycle every `baud_div` clock cycles.
//   baud_div = round(CLK_FREQ / (BAUD_RATE * 16))
//   e.g. 50 MHz, 115200 baud -> 50_000_000 / (115200*16) = 27
//==============================================================================
module baud_generator (
    input  wire        clk,
    input  wire        rst_n,
    input  wire [15:0] baud_div,     // clocks per 16x tick (0/1 -> tick every clk)
    output reg         tick_16x
);
    reg  [15:0] cnt;
    wire [15:0] terminal = (baud_div <= 16'd1) ? 16'd0 : (baud_div - 16'd1);

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            cnt      <= 16'd0;
            tick_16x <= 1'b0;
        end else if (cnt >= terminal) begin
            cnt      <= 16'd0;
            tick_16x <= 1'b1;
        end else begin
            cnt      <= cnt + 16'd1;
            tick_16x <= 1'b0;
        end
    end
endmodule
