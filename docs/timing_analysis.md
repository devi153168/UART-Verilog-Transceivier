# Timing Analysis

## Bit timing
Bit period = 16 x `baud_div` clock cycles. Frame time (8N1) = 10 bits; (8E1/8O1) = 11 bits.

## Baud-rate error (CLK = 50 MHz)
| Target baud | baud_div | Actual baud | Error |
|---|---|---|---|
| 9600   | 326 | 9585.9  | -0.15 % |
| 19200  | 163 | 19171.8 | -0.15 % |
| 38400  | 81  | 38580.2 | +0.47 % |
| 57600  | 54  | 57870.4 | +0.47 % |
| 115200 | 27  | 115740.7 | +0.47 % |

## Receiver tolerance
The start bit is validated at tick 8 and the stop bit is sampled 9.5 bit times
(152 ticks) after the start edge. A relative clock/baud mismatch e moves the
sample point by about 152 x e ticks; it must stay under 8 ticks, so the theoretical
limit is about +/-5 %. A practical design target is +/-2 to 3 %.

## Latency
- TX: after a byte reaches the FIFO head, <= 1 tick period of alignment (SYNC state) before the start bit.
- RX: `rx_valid` pulses at the centre of the stop bit, i.e. 9.5 bit times after the start edge (+2 clocks synchroniser).

## Clock-domain notes
`rx` is asynchronous and passes through a 2-FF synchroniser. All other logic is in the single `clk` domain.

## Synthesis timing
Run `scripts/synthesize.sh`, then record fmax / critical path from your target tool
in `synthesis/reports/`. The design contains only counters, small FSMs and a FIFO, so no long combinational paths are expected apart from the FIFO full/empty comparison and the 16-bit counter compare in `baud_generator`.
