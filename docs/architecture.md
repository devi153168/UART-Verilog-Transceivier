# UART IP Core - Architecture

## Block diagram
See `block_diagram.png`.

```
              +--------------------------- uart_top ---------------------------+
 wr_en/data ->| TX FIFO --> uart_tx (FSM) ---------------------------------> tx |
              |                 ^                                               |
              |   baud_generator --tick_16x--+                                  |
              |                 v                                               |
 rd_en/data <-| RX FIFO <-- uart_rx (FSM, 16x oversampling) <---------------- rx |
 flags      <-| {frame_err, parity_err, data[7:0]} stored per byte              |
              +-----------------------------------------------------------------+
```

## Modules
| File | Role |
|---|---|
| `baud_generator.v` | Divides `clk` by `baud_div` -> one-cycle `tick_16x` pulse (16x the baud rate) |
| `uart_tx.v` | TX FSM: IDLE -> SYNC -> START -> DATA -> [PARITY] -> STOP |
| `uart_rx.v` | RX FSM: IDLE -> START -> DATA -> [PARITY] -> STOP (-> RECOVER) |
| `uart_fifo.v` | Parametric sync FIFO, first-word-fall-through, overflow pulse |
| `uart_top.v` | Integrates everything, sticky status flags |

## Frame format
`START(0) | D0 ... D7 (LSB first) | [PARITY] | STOP(1)`

| parity_en | parity_odd | Format |
|---|---|---|
| 0 | x | 8N1 |
| 1 | 0 | 8E1 (even parity: parity bit = XOR of data bits) |
| 1 | 1 | 8O1 (odd parity: parity bit = ~XOR of data bits) |

## Baud rate / clock division
`baud_div = CLK_FREQ / (BAUD * 16)` (clock cycles between `tick_16x` pulses).
Both TX and RX count 16 ticks per bit, so changing `baud_div` at run time
reconfigures the baud rate with no other change.

## Oversampling receiver
1. `rx` goes through a 2-FF synchroniser.
2. A falling edge starts a tick counter; at tick 8 the line is re-checked. Still 0 -> real start bit, otherwise it was a glitch and the FSM returns to IDLE.
3. From the middle of the start bit, every 16th tick is the centre of the next bit, which is where data, parity and stop are sampled.

## Parity and error flags
| Signal | Meaning |
|---|---|
| `rd_parity_err` | Parity bit of the byte on `rd_data` did not match (only when `parity_en=1`). Stored in the RX FIFO beside the byte. |
| `rd_frame_err` | Stop bit of the byte on `rd_data` was 0. Stored in the RX FIFO beside the byte. |
| `parity_err_flag` | Sticky: any received byte had a parity error |
| `frame_err_flag` | Sticky: any received byte had a framing error |
| `rx_overrun_flag` | Sticky: a byte arrived while the RX FIFO was full (byte dropped) |
| `tx_overflow_flag` | Sticky: `wr_en` while TX FIFO full (byte dropped) |

Sticky flags clear with a one-cycle `clr_err` pulse. A byte with an error is still
delivered; software decides whether to discard it.

## Port summary (`uart_top`)
`clk, rst_n` | `baud_div[15:0], parity_en, parity_odd` |
`wr_en, wr_data[7:0], tx_full, tx_empty` |
`rd_en, rd_data[7:0], rd_parity_err, rd_frame_err, rx_empty, rx_full` |
`clr_err, parity_err_flag, frame_err_flag, rx_overrun_flag, tx_overflow_flag` |
`tx, rx`

Reading: `rd_data` shows the head of the FIFO whenever `rx_empty=0`; pulse `rd_en` for one cycle to pop it.
