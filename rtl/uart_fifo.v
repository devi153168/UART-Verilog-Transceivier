//==============================================================================
// uart_fifo.v  -  synchronous FIFO, first-word-fall-through read
//   depth = 2**ADDR_W. Writing while full drops the data and pulses `overflow`.
//==============================================================================
module uart_fifo #(
    parameter WIDTH  = 8,
    parameter ADDR_W = 4
)(
    input  wire             clk,
    input  wire             rst_n,
    input  wire             wr_en,
    input  wire [WIDTH-1:0] din,
    input  wire             rd_en,
    output wire [WIDTH-1:0] dout,
    output wire             full,
    output wire             empty,
    output wire [ADDR_W:0]  count,
    output reg              overflow
);
    reg [WIDTH-1:0] mem [0:(1<<ADDR_W)-1];
    reg [ADDR_W:0]  wptr, rptr;

    assign empty = (wptr == rptr);
    assign full  = (wptr[ADDR_W-1:0] == rptr[ADDR_W-1:0]) &&
                   (wptr[ADDR_W]     != rptr[ADDR_W]);
    assign count = wptr - rptr;
    assign dout  = empty ? {WIDTH{1'b0}} : mem[rptr[ADDR_W-1:0]];

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            wptr     <= 0;
            rptr     <= 0;
            overflow <= 1'b0;
        end else begin
            overflow <= wr_en && full;
            if (wr_en && !full) begin
                mem[wptr[ADDR_W-1:0]] <= din;
                wptr <= wptr + 1'b1;
            end
            if (rd_en && !empty)
                rptr <= rptr + 1'b1;
        end
    end
endmodule
