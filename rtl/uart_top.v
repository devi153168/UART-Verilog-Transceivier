//==============================================================================
// uart_top.v  -  UART IP core (Level 2)
//   baud_generator + TX FIFO -> uart_tx ; uart_rx -> RX FIFO
//
//   Configuration
//     baud_div     : clocks per 16x tick = CLK_FREQ / (BAUD * 16)
//     parity_en    : 0 = 8N1, 1 = parity bit added
//     parity_odd   : 0 = even parity, 1 = odd parity
//
//   Parity / error flags
//     rd_parity_err, rd_frame_err : travel through the RX FIFO with each byte,
//                                   so they always describe the byte on rd_data
//     parity_err_flag, frame_err_flag, rx_overrun_flag, tx_overflow_flag :
//                                   sticky, cleared by a clr_err pulse
//==============================================================================
module uart_top #(
    parameter ADDR_W = 4                  // FIFO depth = 2**ADDR_W
)(
    input  wire        clk,
    input  wire        rst_n,

    // configuration
    input  wire [15:0] baud_div,
    input  wire        parity_en,
    input  wire        parity_odd,

    // transmit side (write bytes into TX FIFO)
    input  wire        wr_en,
    input  wire [7:0]  wr_data,
    output wire        tx_full,
    output wire        tx_empty,

    // receive side (read bytes from RX FIFO, fall-through)
    input  wire        rd_en,
    output wire [7:0]  rd_data,
    output wire        rd_parity_err,
    output wire        rd_frame_err,
    output wire        rx_empty,
    output wire        rx_full,

    // sticky status
    input  wire        clr_err,
    output reg         parity_err_flag,
    output reg         frame_err_flag,
    output reg         rx_overrun_flag,
    output reg         tx_overflow_flag,

    // serial pins
    output wire        tx,
    input  wire        rx
);
    wire tick_16x;

    baud_generator u_baud (
        .clk(clk), .rst_n(rst_n), .baud_div(baud_div), .tick_16x(tick_16x)
    );

    // ---------------- TX path ----------------
    wire [7:0] txf_dout;
    wire       txf_overflow;
    wire       tx_busy, tx_done;
    wire       tx_start = ~tx_empty & ~tx_busy;   // pop one byte per frame

    uart_fifo #(.WIDTH(8), .ADDR_W(ADDR_W)) u_tx_fifo (
        .clk(clk), .rst_n(rst_n),
        .wr_en(wr_en), .din(wr_data),
        .rd_en(tx_start), .dout(txf_dout),
        .full(tx_full), .empty(tx_empty), .count(), .overflow(txf_overflow)
    );

    uart_tx u_tx (
        .clk(clk), .rst_n(rst_n), .tick_16x(tick_16x),
        .tx_start(tx_start), .tx_data(txf_dout),
        .parity_en(parity_en), .parity_odd(parity_odd),
        .tx(tx), .tx_busy(tx_busy), .tx_done(tx_done)
    );

    // ---------------- RX path ----------------
    wire [7:0] rx_data;
    wire       rx_valid, rx_parity_err, rx_frame_err, rx_busy;
    wire [9:0] rxf_dout;
    wire       rxf_overflow;

    uart_rx u_rx (
        .clk(clk), .rst_n(rst_n), .tick_16x(tick_16x), .rx(rx),
        .parity_en(parity_en), .parity_odd(parity_odd),
        .rx_data(rx_data), .rx_valid(rx_valid),
        .parity_err(rx_parity_err), .frame_err(rx_frame_err), .rx_busy(rx_busy)
    );

    uart_fifo #(.WIDTH(10), .ADDR_W(ADDR_W)) u_rx_fifo (
        .clk(clk), .rst_n(rst_n),
        .wr_en(rx_valid), .din({rx_frame_err, rx_parity_err, rx_data}),
        .rd_en(rd_en), .dout(rxf_dout),
        .full(rx_full), .empty(rx_empty), .count(), .overflow(rxf_overflow)
    );

    assign rd_data       = rxf_dout[7:0];
    assign rd_parity_err = rxf_dout[8];
    assign rd_frame_err  = rxf_dout[9];

    // ---------------- sticky error flags ----------------
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            parity_err_flag  <= 1'b0;
            frame_err_flag   <= 1'b0;
            rx_overrun_flag  <= 1'b0;
            tx_overflow_flag <= 1'b0;
        end else if (clr_err) begin
            parity_err_flag  <= 1'b0;
            frame_err_flag   <= 1'b0;
            rx_overrun_flag  <= 1'b0;
            tx_overflow_flag <= 1'b0;
        end else begin
            if (rx_valid & rx_parity_err) parity_err_flag  <= 1'b1;
            if (rx_valid & rx_frame_err)  frame_err_flag   <= 1'b1;
            if (rxf_overflow)             rx_overrun_flag  <= 1'b1;
            if (txf_overflow)             tx_overflow_flag <= 1'b1;
        end
    end
endmodule
