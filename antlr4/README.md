# ANTLR4 Grammar Reference

`Sard.g4` is a **reference grammar** for the Sard language: documentation, review aid, and tooling input only.

It is **not** part of the Sard runtime or build:

- Sard does not depend on Java or the ANTLR runtime.
- Generated Java under `.antlr/` is not compiled, linked, or shipped.
- The implementation of record is the Pascal code under `pas/`.
- `Sard.g4` should stay in sync with `GRAMMAR.md` and `pas/`.

When the language changes, update the grammar reference and `GRAMMAR.md` first, then the Pascal implementation.
