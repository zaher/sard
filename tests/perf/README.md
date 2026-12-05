# Performance Benchmarks

These scripts measure interpreter runtime work. They are **not** exact-output
regression tests. The normal runner in `tests/run_tests.ps1` scans only
`tests/regression/` and `tests/demos/`, so these files are intentionally
ignored by it.

## Run all benchmarks

From the repository root:

```powershell
.\tests\perf\run_bench.cmd
```

Run one benchmark:

```powershell
.\tests\perf\run_bench.cmd -Only loop_index
```

Use another interpreter:

```powershell
.\tests\perf\run_bench.cmd -SardPath .\bin\sard.exe
```

## Baselines

Each benchmark runs several times and the best elapsed time is used. The
baseline is stored in `baseline.json`.

Create or refresh the baseline:

```powershell
.\tests\perf\run_bench.cmd -UpdateBaseline
```

Run without baseline comparison:

```powershell
.\tests\perf\run_bench.cmd -NoBaseline
```

The runner reports a failure when a benchmark is more than 10% slower than the
baseline. Because timings vary by machine and system load, the baseline is most
useful for comparing changes on the same machine.

## Current workloads

Files whose names start with `_` are helpers rather than benchmarks and are
skipped by both runners. `_empty.sard` measures interpreter startup.

| File | Measures |
|---|---|
| `01_while_counter.sard` | `while`, integer increment, local assignment |
| `02_loop_index.sard` | counted `loop`, raw index binding, integer addition |
| `03_nested_loops.sard` | nested loop setup and index scopes |
| `04_function_call.sard` | user callable allocation and argument binding |
| `05_object_method.sard` | member access, prototype chain, method calls |
| `06_array_append.sard` | value-semantics array append and deep copy |
| `07_string_loop.sard` | string iteration and per-character scopes |
| `08_control_flow.sard` | `if`, `continue`, comparisons, `mod`, branches |
