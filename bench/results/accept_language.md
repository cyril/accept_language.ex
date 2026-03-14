# AcceptLanguage.negotiate/2 Benchmark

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
| simple | 1.57 M | 636.87 ns | 542.0 ns | 875.0 ns | 1.04 KB |
| browser | 444.44 K | 2.25 μs | 1.92 μs | 4.88 μs | 3.04 KB |
| no match | 313.03 K | 3.19 μs | 2.83 μs | 6.75 μs | 3.8 KB |
| complex | 236.89 K | 4.22 μs | 3.75 μs | 9.79 μs | 5.45 KB |
| many (15 langs) | 132.37 K | 7.55 μs | 6.92 μs | 22.21 μs | 10.52 KB |
