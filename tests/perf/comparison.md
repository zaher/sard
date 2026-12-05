# Benchmark comparison: Sard vs Lua vs Python

- Date: 2026-12-04
- CPU: 12th Gen Intel(R) Core(TM) i5-12400
- Engines: Sard (dev build (src\sard.exe)), Sard D64 (Delphi Win64 dcc64), Lua (Lua 5.5.0  Copyright (C) 1994-2025 Lua.org, PUC-Rio), Python (Python 3.11.5)
- Best of 5 runs, total process wall time in ms (includes interpreter startup).

## Interpreter startup (empty program)

| Engine | ms |
|---|---:|
| Sard | 6.5 |
| Sard D64 (Delphi) | 7.3 |
| Lua | 5.1 |
| Python | 44.5 |

## Total wall time (ms, lower is better)

| Benchmark | Sard | Sard D64 | Lua | Python | D64/FPC | vs Lua | vs Python |
|---|---:|---:|---:|---:|---:|---:|---:|
| 01_while_counter | 1141.6 | 698.5 | 11.4 | 129.4 | 0.61 | 100.47 | 8.83 |
| 02_loop_index | 911.3 | 538.4 | 8.6 | 93.8 | 0.59 | 105.49 | 9.72 |
| 03_nested_loops | 1017.3 | 564.3 | 8.6 | 84.2 | 0.55 | 118.66 | 12.08 |
| 04_function_call | 358.3 | 246.5 | 8.3 | 53.7 | 0.69 | 43.06 | 6.67 |
| 05_object_method | 518.7 | 416.0 | 10.6 | 56.5 | 0.80 | 49.07 | 9.18 |
| 06_array_append | 275.8 | 273.0 | 32.4 | 42.9 | 0.99 | 8.50 | 6.43 |
| 07_string_loop | 201.7 | 144.7 | 13.1 | 52.3 | 0.72 | 15.40 | 3.86 |
| 08_control_flow | 2373.8 | 1755.2 | 17.0 | 111.7 | 0.74 | 139.87 | 21.25 |

Ratio columns are first-column-time / other-time: 1.00 = same speed, below 1.00 = faster. D64/FPC compares the two Sard builds.

## Work only (startup subtracted, ms)

| Benchmark | Sard | Sard D64 | Lua | Python | D64/FPC | vs Lua | vs Python |
|---|---:|---:|---:|---:|---:|---:|---:|
| 01_while_counter | 1135.1 | 691.2 | 6.3 | 84.8 | 0.61 | 181.42 | 13.38 |
| 02_loop_index | 904.8 | 531.1 | 3.5 | 49.3 | 0.59 | 256.05 | 18.36 |
| 03_nested_loops | 1010.8 | 556.9 | 3.5 | 39.7 | 0.55 | 291.50 | 25.46 |
| 04_function_call | 351.8 | 239.2 | 3.2 | 9.2 | 0.68 | 109.41 | 38.24 |
| 05_object_method | 512.2 | 408.6 | 5.5 | 12.0 | 0.80 | 93.71 | 42.62 |
| 06_array_append | 269.3 | 265.7 | 27.3 | 0.1 | 0.99 | 9.86 | 2692.72 |
| 07_string_loop | 195.2 | 137.3 | 8.0 | 7.8 | 0.70 | 24.43 | 25.09 |
| 08_control_flow | 2367.3 | 1747.9 | 11.9 | 67.2 | 0.74 | 199.51 | 35.23 |

## Notes

- Engines here: Lua 5.5 reference interpreter (no LuaJIT) and CPython (no PyPy).
  JIT engines would widen the gap for the loop-heavy cases.
- Sard is the FPC win64 build (src\sard.exe); Sard D64 is the same source built
  with Delphi dcc64 win64 (src\compile_d64.cmd, Release-style switches).
  Both pass tests/run_tests.ps1 with identical results.
- Scripts are line-for-line equivalents of the .sard benchmarks (same iteration
  counts, verified identical output); Python arithmetic is arbitrary-precision,
  Lua integers are 64-bit like Sard; all workloads stay within 64-bit range.
- Sard values are refcounted heap objects; Lua uses VM-internal values with a
  built-in GC and CPython uses refcounting plus a generation GC. Startup for
  Python is included in the total column and subtracted in the work table.
- A self-optimizing (Truffle-style) Sard would mainly improve the steady-state
  loop numbers; see roadmap/truffle-self-optimizing-ast.md.

