# Self-Optimizing AST + Partial Evaluation (Truffle-style)

Status: future work. Record of the design discussion about bringing
GraalVM/Truffle-style self-optimizing interpreters to Sard.

Prerequisite step (agreed): build the cross-language benchmark first —
run Sard against Lua and Python on the existing `tests/perf/` suite (plus
equivalent scripts per language) to see where Sard actually stands before
investing in the machinery below. Note that a self-optimizing interpreter
is slower *cold* and faster *warm*, so the harness must report first-
iteration and steady-state timings separately (see Benchmark plan).

This document complements `roadmap/README.md`; it does not replace it. Its
constraints still apply: no global object pooling, no bytecode VM, built-ins
and operators stay ordinary extensible values.

## What Truffle does

A Truffle interpreter walks an AST whose **nodes are live objects that
rewrite themselves**:

- **Specialization**: an `AddNode` that observes `integer + integer`
  repeatedly replaces itself with a specialized node that adds Int64
  without boxing or kind dispatch.
- **Guards / assumptions**: the specialized node carries an assumption
  ("operands are always integers") and falls back (de-specializes) if it
  breaks — semantics never change, only speed.
- **Inline caches**: name/member/method lookups store the resolved result
  directly in the executing node.
- **Splitting**: a hot function body is cloned per call-site (or per
  argument shape) so each site specializes on its own types.
- **Partial evaluation**: a JIT (Graal) consumes the *specialized* AST
  and compiles it to machine code. Specialization is the "what", PE is
  the "how fast".

## Why Sard is a good fit

- `SardEval.EvalNode` is already a clean tree-walking AST interpreter —
  the un-optimized Truffle state.
- `TASTNode.Children` is a mutable array (node replacement possible) and
  `TASTNode.DeepClone` exists (frame splitting raw material).
- Strict typed declarations (`count : integer = 10`) are source-level
  assumptions — free guards.
- Current hot paths pay exactly the costs Truffle removes: `case Kind`
  dispatch per operation, boxed `TSardValue` for every scalar result,
  parent-chain walks per name/member access, score-based overload
  dispatch on every call.

## Specialization targets

1. **Binary operators** (`EvalBinary` / `SardOperators`): rewrite to
   `int+int`, `string+string`, comparison-on-integers etc. after repeated
   observations; unboxed Int64 arithmetic inline. Date/currency/color are
   integer-with-unit-tag specializations.
2. **Name and member access**: the biggest win. Object **shapes** (hidden
   classes): a shape pointer per `TSardValue`, slot indices per member,
   and the node caches `(shape, slot)` — hit is one pointer compare plus
   an array read. Also cache the lowercase-normalized name in the node.
3. **Overload dispatch**: cache the winning overload candidate in the
   call node, guarded by "callee Overloads list unchanged".
4. **Loops**: `for (a..b, v)` range path can rewrite to an unboxed
   counter loop with no per-iteration `TSardValue`.
5. **Built-in identity**: `mod/and/or/not` and control-flow built-ins are
   overridable — the guard is "root entry still points at this builtin
   object" (pointer compare).

## Guards needed for Sard's dynamism

- Unknown identifiers auto-create in the **root** → a root generation
  counter must invalidate cached name lookups.
- Any member write changes an object's shape → per-object shape/version
  invalidation (roadmap/README.md Phase 6 notes measured that coarse
  version counters *lose*; Truffle-style caches need per-slot shape
  transitions, i.e. Phase 4 slots first).
- Object value semantics (assignment copies, `@` shares identity): cache
  on object *identity* (pointer), never on value.
- No GC: compiled/closure code must still balance `AddRef/Release`. Keep
  unboxed fast paths to kinds that never allocate; anything returning a
  fresh `TSardValue` calls back into the runtime.

## Partial evaluation without Graal

FPC has no JIT to piggyback on. Realistic tiers:

1. **Closure compilation** (staging in pure Pascal): after a node
   specializes, compile it once into a method pointer stored on the node
   (`Execute: TNodeExec`); the hot loop becomes `Node.Execute(Scope)`.
   Removes dispatch and repeated decisions without machine-code emission.
   Likely 2-4x on its own.
2. **Specialized-AST export to C**: walk the rewritten AST, emit
   straight-line C (frame locals, refcount helpers), build with an
   external compiler offline. Host tool, not a script capability —
   keeps the sandbox story.
3. **Micro x86-64 JIT** for the unboxed integer/bool subset only;
   everything else stays interpreted. Truffle+Graal-lite, a project by
   itself.

Tier 1 is the natural first step: Truffle itself began as "specialization
+ inline caches"; PE to machine code adds little once allocation and
lookup already vanish.

## Suggested order (mapped to roadmap/README.md phases)

1. Cross-language benchmark first (new work, see below).
2. Phase 3 + 4 (resolve pass, local slots) — these are the Truffle
   "assumptions made at parse time" and are prerequisites; the README's
   own measurements show inline caches only pay *after* slots exist.
3. Phase 5 (unboxed scalars) — the specialization fast paths want raw
   Int64/Double, this makes them allocation-free.
4. Self-rewriting nodes with guards (`nkBinary`, comparisons) —
   demonstrable on the bench, semantics untouched.
5. Phase 7 (call plans) + overload identity caches in `SardCalls`.
6. Closure-compiled execution (`Node.Execute`) — partial evaluation
   without a JIT.
7. Frame splitting per call-site via `TASTNode.DeepClone`.

Each step: regression suite (`tests/` and the PASS/ERR conformance cases) stays green —
guards must be invisible, including in the REPL and try/catch — and
`tests/perf/` is the scoreboard.

## Benchmark plan (Sard vs Lua vs Python)

- Common workload: the eight `tests/perf/*.sard` scripts have direct
  Lua/Python equivalents (while-counter, loop-index, nested loops,
  function call, string loop, array append, object method, control
  flow). Keep iteration counts identical and deterministic.
- Report per case: **cold** (single run) and **warm** (best/median of
  N repeats in one process). Truffle-style engines look bad cold and
  strong warm; a single total time misleads the comparison.
- Engines: Lua 5.4 interpreter and LuaJIT (JIT off/on), CPython 3.x
  (and PyPy if available). `python -X int_max_str_digits` is irrelevant
  here, but note Lua integers are 64-bit like Sard's `integer`, and
  Python ints are arbitrary precision — arithmetic benchmarks should
  stay below 2^63 to be fair.
- Record results in `tests/perf/comparison.md` with the commit/build
  info of each engine; that baseline decides how much to invest in the
  tiers above.
