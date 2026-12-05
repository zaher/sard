# Contributing to Sard

Thanks for your interest in improving Sard! This document explains how to get
set up, the conventions the code follows, and how changes are proposed.

## Ground rules

- **Pascal-only, no external runtime.** The implementation lives in `src/` and
  must build with a fresh clone using nothing but the units under `src/`. The
  project previously depended on a sibling `minilib` checkout; that dependency
  was removed (see the `SardSupport` unit) — please keep it that way.
- **FPC is the primary compiler.** Build and test with Free Pascal. The code
  also stays **Delphi-compatible** (FPC-only branches are guarded with
  `{$ifdef FPC}`), but Delphi is not used in CI.
- **The grammar is the source of truth.** `grammar.ebnf` is normative and
  `GRAMMAR.md` annotates it. Language changes flow grammar → tests → docs →
  implementation (see [Changing the language](#changing-the-language)).

## Building

You need [Free Pascal](https://www.freepascal.org/) on your `PATH`. From the
repository root:

```cmd
src\compile.cmd
```

This produces `bin\sard.exe`. A Delphi build is available via
`src\compile_d64.cmd` (`dcc64`) if you have Delphi.

## Running the tests

```powershell
powershell -ExecutionPolicy Bypass -File tests\run_tests.ps1
```

Every test must pass before you propose a change. See [`tests/README.md`](tests/README.md)
for the test layout and how to add cases. Quick summary:

- `tests/regression/` — exact-output behaviour tests (`*.sard` + `*.expected`).
- `tests/demos/pass/` — `PASS*.sard` conformance cases that must succeed.
- `tests/demos/err/` — `ERR*.sard` conformance cases that must raise an error.
- Language test scripts live under `tests/`. Ad-hoc scratch files belong in
  `temp/` (ignored by git), never inside `src/`.

## Project layout

| Path | Contents |
|------|----------|
| `src/` | Pascal implementation (FPC, Delphi-compatible) |
| `grammar.ebnf` | Normative grammar |
| `GRAMMAR.md` | Annotated language reference |
| `tests/` | Regression + conformance tests and their runner |
| `doc/` | Scope, threading, and interpreter architecture notes |
| `roadmap/` | Performance and optimization plans |
| `benchmarks/` | Published benchmark reports (HTML) |

## Changing the language

The grammar is normative. When you change the language, in this order:

1. Update `grammar.ebnf` and add or adjust a `PASS*.sard` / `ERR*.sard` case
   under `tests/demos/` that pins the new behaviour.
2. Update `GRAMMAR.md` (the annotated reference) to match.
3. Implement the change in `src/`.
4. Keep Sard **Pascal-only** — do not introduce a Java/ANTLR runtime dependency.

## Code style

- Match the surrounding code: `{$mode delphi}` / `{$mode objfpc}` guards at the
  top of each unit, Pascal naming (`TSardValue`, `BuiltInPrint`, …).
- Guard platform- or compiler-specific code with `{$ifdef FPC}`,
  `{$ifdef WINDOWS}`, etc., so both compilers see valid code.
- Prefer small, self-contained units; new shared helpers go in `SardSupport`.
- Comments explain *why*, not just *what*.

## Proposing a change

1. Fork the repo and create a branch from `main`.
2. Make your change, add/adjust tests, and keep the full suite green.
3. Open a pull request describing **what** changed and **why**, and link any
   related issue.

Small, focused pull requests are easiest to review. If you are unsure about a
design direction, open an issue first to discuss it.

## Reporting bugs

Use the bug report template. A minimal `.sard` script that reproduces the
problem is the most useful thing you can include.