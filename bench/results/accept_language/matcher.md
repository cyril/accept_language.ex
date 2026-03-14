# AcceptLanguage.Matcher Benchmark

> Generated on 2026-03-14

## System

| Property | Value |
|---|---|
| Elixir | 1.19.4 |
| Erlang/OTP | 28.2 |
| OS | macOS |
| CPU | Apple M3 Max |
| Cores | 16 |
| RAM | 128 GB |
| JIT | yes |

## Results

| Scenario | ips | average | median | 99th % | memory |
|---|---|---|---|---|---|
| simple (1 range x 4 tags) | 4.21 M | 237.5 ns | 208.0 ns | 334.0 ns | 816.0 B |
| browser (4 ranges x 7 tags) | 1.98 M | 505.71 ns | 458.0 ns | 666.0 ns | 1.93 KB |
| no match (5 ranges x 10 tags) | 908.92 K | 1.1 μs | 1.08 μs | 1.33 μs | 2.4 KB |
| complex (7 ranges x 10 tags) | 847.52 K | 1.18 μs | 1.13 μs | 1.5 μs | 3.49 KB |
| many (15 ranges x 20 tags) | 780.16 K | 1.28 μs | 1.21 μs | 1.75 μs | 5.69 KB |
