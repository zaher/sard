# Manual Tests

These are the older ad-hoc scripts and benchmark experiments that used to live
under `pas/tests/`. They are retained for reference and debugging, but they are
not run by `tests/run_tests.ps1`.

When a script becomes part of the supported behaviour, move it into
`tests/regression/` with an `.expected` file, or into `tests/demos/pass/` /
`tests/demos/err/` as a conformance case.
