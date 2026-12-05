# Changelog

All notable changes to this project are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

Sard has not cut a formal release yet; the sections below describe the state of
the `main` branch. The full language feature history is tracked in [`TODO.md`](TODO.md)
and the git log.

## [Unreleased]

### Added

- `SardSupport` unit: small, self-contained helpers (`LoadSourceFile`,
  `ReadInputLine`) shared by the interpreter units.
- GitHub Actions CI (`.github/workflows/ci.yml`) that installs Free Pascal,
  builds `bin/sard.exe`, and runs the full test suite on push and pull request.
- `CONTRIBUTING.md`, `SECURITY.md`, and GitHub issue templates (bug report,
  feature request).
- `examples/` directory: runnable `.sard` scripts plus a Pascal program
  (`embed_demo.lpr`) demonstrating how to embed the interpreter in a host.
- `benchmarks/README.md` describing the published benchmark reports.
- `PASS40` conformance case: source files may begin with a UTF-8 byte-order
  mark.
- `PASS41` conformance case: Unicode case folding for identifiers, dictionary
  keys, and the `lower()` builtin.
- `PASS42` conformance case: Unicode case folding for identifiers and the
  `upper()` builtin.

### Changed

- The build is now self-contained: a fresh clone needs only Free Pascal and the
  units under `src/`.
- Renamed the `banchmarks/` folder to `benchmarks/`.
- `.gitignore` now ignores the `temp/` scratch directory and the generated
  `graphify-out/` knowledge-graph cache.

### Fixed

- **UTF-8 BOM**: a leading byte-order mark (the default for "UTF-8" files saved
  by Windows editors) is stripped by the lexer instead of raising a lex error.
- **Source loading**: script files are read as raw bytes, so non-ASCII text is
  no longer corrupted by codepage conversion when a file is loaded (this also
  affects `import` / `run`).
- **Standard input**: the `-` / piped-input path, the REPL, and the `input()`
  builtin read raw UTF-8 bytes. Previously `ReadLn` ran the bytes through
  FPC's codepage conversion and turned non-ASCII characters into `?` on Windows.
- **Output**: program output is no longer corrupted by FPC's text-layer codepage
  conversion, and the console output code page is switched to UTF-8 so non-ASCII
  text displays correctly in the terminal as well as in redirected output.
- **`lower()` / `upper()` builtins**: now fold non-ASCII text through Unicode
  case mapping (UAX #31), matching identifiers and dictionary keys, instead of
  ASCII-only folding. Non-ASCII results print correctly instead of being
  corrupted to `?`.