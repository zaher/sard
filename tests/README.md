# Sard Regression Tests

These are behavior-preservation tests for the interpreter. Each `.sard` script
has a matching `.expected` file containing its exact stdout.

## Build

From the `pas/` directory:

```powershell
New-Item -ItemType Directory -Force -Path lib\x86_64-win64 | Out-Null
fpc -MObjFPC -Scghi -B -CX -O3 -Xs -XX -l -vewnhibq -vm5024 `
    -Filib\x86_64-win64 -Fud:\lab\pascal\sard\pas\ `
    -FUlib\x86_64-win64 -FE. -osard.exe sard.lpr
```

`pas\compile.cmd` does the same thing on Windows.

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

Keep these scripts deterministic: do not print `now`, `timestamp`, `clock`, or
anything else that changes between runs.
