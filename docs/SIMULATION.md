# Clock simulation results

These numbers describe absolute model error relative to a simulated host, in milliseconds. They are **not acoustic measurements**. They do not validate a phone's DAC, microphone, BLE stack, decoder, operating system scheduling, or external speakers.

The deterministic MSVC run used nine simulated clients per condition over one simulated hour. Each client had an independent fixed clock skew from −136 through +136 ppm and a known output delay between 15 and 255 ms. Independent one-way delays had uniform additional jitter up to 20%, occasional 50 ms queue spikes, injected bad samples, random losses and a 40-second outage. A model needs at least 20 accepted observations to contribute. No error is recorded during the outage or the subsequent warmup. This biases the summary toward connected intervals. The distribution pools all valid client estimates and uses the sorted middle and 95% indices. It is not a worst-pair spread.

| Base one-way ms | Loss % | Clients | Observations | Median ms | P95 ms | Maximum ms |
| ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 1 | 0 | 9 | 31887 | 0.009 | 0.030 | 2.676 |
| 1 | 5 | 9 | 30281 | 0.010 | 0.032 | 2.821 |
| 1 | 10 | 9 | 28695 | 0.010 | 0.031 | 3.084 |
| 5 | 0 | 9 | 31887 | 0.049 | 0.152 | 2.867 |
| 5 | 5 | 9 | 30294 | 0.048 | 0.155 | 2.754 |
| 5 | 10 | 9 | 28562 | 0.046 | 0.152 | 3.489 |
| 20 | 0 | 9 | 31887 | 0.189 | 0.629 | 2.938 |
| 20 | 5 | 9 | 30326 | 0.190 | 0.598 | 2.843 |
| 20 | 10 | 9 | 28776 | 0.187 | 0.611 | 3.228 |
| 50 | 0 | 9 | 31887 | 0.472 | 1.508 | 3.590 |
| 50 | 5 | 9 | 30265 | 0.488 | 1.551 | 5.235 |
| 50 | 10 | 9 | 28609 | 0.488 | 1.488 | 5.264 |
| 100 | 0 | 9 | 31887 | 0.930 | 2.875 | 9.574 |
| 100 | 5 | 9 | 30339 | 0.950 | 2.924 | 10.782 |
| 100 | 10 | 9 | 28714 | 0.962 | 3.124 | 8.696 |
| 200 | 0 | 9 | 31887 | 1.840 | 6.048 | 15.058 |
| 200 | 5 | 9 | 30222 | 1.840 | 6.017 | 16.191 |
| 200 | 10 | 9 | 28528 | 1.904 | 5.679 | 23.171 |

Run the CMake simulator target in Debug as described in the [README](../README.md). The source is [simulator.cpp](../native/transport/simulator.cpp). Standard-library random distribution implementations can differ. Compare changes on the same toolchain and seed. Fill out the [separate physical report](PERFORMANCE.md) when measurements exist.
