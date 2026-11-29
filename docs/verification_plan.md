# Verification Plan

Simulator: Icarus Verilog (`iverilog -g2012`), waveforms in GTKWave. Run `scripts/simulate.sh`.
Every testbench is self-checking and prints `TEST PASSED` / `TEST FAILED`.

## Features and tests
| Feature | Test | Type |
|---|---|---|
| 8N1 / 8E1 / 8O1 frame generation | tx_tb: start, 8 data, parity, stop checked at bit centre | Directed + random |
| Parity generation (even/odd) | tx_tb parity bit compared to reference `^data ^ odd` | Directed + random |
| Parity checking | rx_tb injects bad parity; flag must be 1, and 0 when parity disabled | Directed + random |
| Framing error | rx_tb drives stop=0; next frame must still be received (RECOVER state) | Directed |
| Glitch rejection | rx_tb sends a short low pulse; no byte must appear | Directed |
| Back-to-back frames | rx_tb sends 4 frames with no idle gap | Directed |
| Data patterns | 00, FF, 55, AA, 01, 80, 7F, FE | Directed |
| Random data/config/errors | rx_tb: 40 frames with random parity config and ~25 % injected parity errors | Random |
| End-to-end | uart_tb: two cores connected TX->RX, scoreboard compares every byte | Directed + random |
| Full duplex | uart_tb T2 | Directed |
| Parity flag through FIFO | uart_tb T3: A even, B odd -> every byte flagged, data intact, sticky flag, `clr_err` | Directed |
| FIFO overrun | uart_tb T4: 20 bytes into a 16-deep FIFO, overrun flag, oldest 16 preserved | Directed |
| Configurable baud | uart_tb T5: random `baud_div` 2-9, random parity config, random gaps | Random |

## Pass criteria
All testbenches print `TEST PASSED`; `simulate.sh` exits with 0; logs in `simulation/test_results/`.

## Coverage ideas for extension
- Add SystemVerilog covergroups (parity config x error type x FIFO level).
- Add baud mismatch tests (+/-2 %, +/-4 %) between two cores.
- Add assertions (`$onehot`, `tx` stays 1 when idle).
