# Sard Tests

All Sard test and conformance files live under `tests/`.

```
tests/
  regression/            exact-output behaviour tests
  demos/
    pass/                conformance scripts that must exit 0
    err/                 conformance scripts that must exit non-zero
  perf/                  runtime benchmarks
  manual/                retained scratch tests, not run automatically
  run_tests.ps1          unified runner
  run_tests.cmd          Windows wrapper for run_tests.ps1
```

## Build

From the `src/` directory:

```powershell
.\compile.cmd
```

The build currently expects the `minilib` checkout at `..\..\minilib`
(a sibling of this repository).

The equivalent FPC invocation is:

```cmd
fpc -MObjFPC -Scghi -B -CX -O3 -Xs -XX -l -vewnhibq -vm5024 ^
    -Filib\x86_64-win64 -Fu. ^
    -Fu..\..\minilib\lib ^
    -FUlib\x86_64-win64 -FE..\bin -osard.exe sard.lpr
```

The compiler places the executable in `bin\sard.exe` at the repository root;
object files stay under `src\lib\`. The command must be run through `cmd`, or
otherwise quoted carefully.

## Run

From the repository root:

```powershell
.\tests\run_tests.cmd
```

The `.cmd` wrapper bypasses the local PowerShell execution policy. On a system
that allows scripts, run the PowerShell file directly:

```powershell
.\tests\run_tests.ps1
```

Run one suite:

```powershell
.\tests\run_tests.ps1 -Suite regression
.\tests\run_tests.ps1 -Suite conformance
```

Use a specific interpreter:

```powershell
.\tests\run_tests.ps1 -SardPath .\bin\sard.exe
```

Update regression output after an intentional behaviour change:

```powershell
.\tests\run_tests.ps1 -Suite regression -UpdateExpected
```

Review the updated `.expected` files before committing them.

## Regression tests

Each `tests/regression/*.sard` script has a matching `.expected` file with its
exact stdout. Runs must exit 0. Files ending in `_error.sard` intentionally
produce a runtime error, so they must exit non-zero while still matching their
expected output.

## Conformance tests

`tests/demos/pass/` contains the `PASS*.sard` executable conformance
cases. Every file must exit 0. Files ending in `_lib.sard` are helpers imported
by another case and are not run directly.

`tests/demos/err/` contains the `ERR*.sard` cases. Every file must exit
non-zero and print a diagnostic message, except `ERR10.sard`, which is valid by
design: it demonstrates that the words it exercises are ordinary objects rather
than reserved words.

Either suite may pin exact combined stdout/stderr by adding a sibling
`.expected` file with the same base name. When present, the output must match
exactly; this is optional so cases can be tightened one at a time.

## Coverage

- `regression/01_expressions.sard` — arithmetic, precedence, comparisons, logic,
  percent, casts, type checks
- `regression/02_scopes.sard` — block scope, parent-chain assignment, block
  values, callable scope
- `regression/03_calls.sard` — callable objects, recursion, nested callables
- `regression/04_objects.sard` — prototypes, shallow copy, references
- `regression/05_control_flow.sard` — `if`/`else`, `while`, `loop`, `for`,
  `break`
- `regression/06_arrays_assignment.sard` — indexing, array copy/append,
  compound assignment, increment
- `regression/07_builtins.sard` — `len`, `else if`, `while ... else`, and `exit`
- `regression/08_lvalues.sard` — member/index lvalues, prefix/postfix updates
- `regression/09_calls_objects.sard` — default/open parameters, object copy,
  references
- `regression/10_continue.sard` — `continue` in `while`, counted/endless `loop`,
  and array/string `for`, including nested loops
- `regression/11_continue_error.sard` — `continue` outside a loop
- `regression/12_break_error.sard` — `break` outside a loop
- `regression/13_integer_alias.sard` — uniquely owned and shared integer
  increment/update
- `regression/14_case_insensitive.sard` — identifiers, members, parameters, and
  namespaces resolve case-insensitively
- `regression/15_dictionary.sard` — dictionary literals, case-insensitive keys,
  `dict()`, `len`, `type`, copy/share semantics, `for` iteration, and bad-key
  errors

Keep these scripts deterministic: do not print `now`, `timestamp`, `clock`, or
anything else that changes between runs.

## Performance benchmarks

Performance benchmarks live in [`perf/README.md`](perf/README.md). They are not
exact-output regression tests and are intentionally skipped by the root runner.

## Manual tests

`manual/` holds the older ad-hoc and benchmark scripts retained for reference.
They are not run by `run_tests.ps1`; promote any script that should be enforced
into `regression/` or `demos/` with an expected result.
