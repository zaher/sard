# Sard Regression Tests

These are behavior-preservation tests for the interpreter. Each `.sard` script
has a matching `.expected` file containing its exact stdout.

## Build

From the `pas/` directory:

```powershell
.\compile.cmd
```

The equivalent FPC invocation is:

```cmd
fpc -MObjFPC -Scghi -B -CX -O3 -Xs -XX -l -vewnhibq -vm5024 ^
    -Filib\x86_64-win64 -Fud:\lab\pascal\sard\pas\ ^
    -Fud:\lab\pascal\minilib\lib ^
    -FUlib\x86_64-win64 -FE. -osard.exe sard.lpr
```

The command must be run through `cmd`, or otherwise quoted carefully. PowerShell can
split the final `.` in `-osard.exe` from the option, producing an extensionless
`pas\sard` while leaving a stale `pas\sard.exe` in place.

## Run

```powershell
.\tests\run_tests.cmd
```

The `.cmd` wrapper bypasses the local PowerShell execution policy. To run the
script directly on a system that allows it:

```powershell
.\tests\run_tests.ps1
```

Use a specific interpreter:

```powershell
.\tests\run_tests.cmd -SardPath .\pas\sard.exe
```

Update expected output after an intentional behavior change:

```powershell
.\tests\run_tests.cmd -UpdateExpected
```

Review the updated `.expected` files before committing them.

## Coverage

- `01_expressions.sard` — arithmetic, precedence, comparisons, logic, percent,
  casts, type checks
- `02_scopes.sard` — block scope, parent-chain assignment, block values,
  callable scope
- `03_calls.sard` — callable objects, recursion, nested callables
- `04_objects.sard` — prototypes, shallow copy, references
- `05_control_flow.sard` — `if`/`else`, `while`, `loop`, `for`, `break`
- `06_arrays_assignment.sard` — indexing, array copy/append, compound
  assignment, increment
- `07_builtins.sard` — `len`, `else if`, `while ... else`, and `exit`
- `08_lvalues.sard` — member/index lvalues, prefix/postfix updates
- `09_calls_objects.sard` — default/open parameters, object copy, references
- `10_continue.sard` — `continue` in `while`, counted/endless `loop`, and
  array/string `for`, including nested loops
- `11_continue_error.sard` — `continue` outside a loop
- `12_break_error.sard` — `break` outside a loop
- `13_integer_alias.sard` — uniquely owned and shared integer increment/update
- `14_case_insensitive.sard` — identifiers, members, parameters, and namespaces
  resolve case-insensitively
- `15_dictionary.sard` — dictionary literals, case-insensitive keys, `dict()`,
  `len`, `type`, copy/share semantics, `for` iteration, and bad-key errors

Keep these scripts deterministic: do not print `now`, `timestamp`, `clock`, or
anything else that changes between runs.

Performance benchmarks are in [`perf/README.md`](perf/README.md). They are not
exact-output regression tests and are intentionally skipped by the root test
runner.
