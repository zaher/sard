# Sard Review 01

Date: 2026-12-07
Scope: full repo study (README, grammar.ebnf, GRAMMAR.md, roadmap/, doc/, tests/, CI),
source-level analysis of `src/` (~8,300 lines of Pascal), and live runtime probes
against `bin\sard.exe` (see Appendix A).

## How to use this file

Every roadmap item has an ID (`R-xx`) and a **Decision** line. Mark each one:

```
Decision: ACCEPT / REJECT / DEFER   (or just tell me: "reject R-05, R-14")
```

Items I believe are **intentional design decisions** are NOT in the roadmap fix list —
they live in the **By-Design Register** (Section 4) with optional, vetoable mitigations
only. If a "by design" item below annoys you, say so and I will remove it entirely.

Classification of findings:

| Tag | Meaning |
|-----|---------|
| `[BUG]` | Implementation contradicts the normative grammar / docs / the project's own stated design |
| `[GAP]` | Missing feature that a professional scripting language is expected to have |
| `[ROBUST]` | Reliability / robustness hazard (leaks, crashes, silent wrong answers) |
| `[QUALITY]` | Internal code quality (duplication, dead code, stale comments) |
| `[DECIDE]` | Needs the language owner's decision — may be intentional |

---

## 1. What is already solid (keep as-is)

- **Grammar-first process**: normative `grammar.ebnf` + annotated `GRAMMAR.md` +
  executable PASS/ERR conformance cases. Rarer discipline than it should be.
- **Honest engineering docs**: published benchmark gap vs Lua/Python (`tests/perf/comparison.md`),
  recorded *failed* optimizations (dropped pools, dropped lookup caches), `doc/parallel.md`
  admitting refcounting is not thread-safe.
- **Test runner design**: regression = exact stdout match; conformance ERR cases must exit
  non-zero **and print a non-empty diagnostic** ("a silent non-zero exit is a crash");
  `-UpdateExpected` workflow; deliberate `*_error.sard` / `ERR10` exceptions.
- **Clean architecture after the module split**: `TSardRuntime` service contract avoids
  circular unit refs; `SardInterp.pas` is a composition root.
- **Embedding story**: `RegisterBuiltin`, `TSardLibrary` base class with arg/result helpers,
  `SardMath` as documented template, replaceable `SardInputFunc`, dtor hook,
  `SetProgramArgs`, `ScriptDir`, raw-arg passing, Lazarus package unit.
- **UTF-8 done properly**: BOM stripping, raw-byte loading, Unicode case folding (UAX #31).
- **Runtime fast paths**: singleton `none/true/false`, small-int cache, in-place uniquely-owned
  integer updates, `x = x ± literal` accumulator path.
- **Feature taste for the stated audience** (kids' games + accountants): `currency`, `%`,
  `0t` dates, `#fff` colors, interpolation, chained comparisons, overloads, namespaces,
  `try/catch/finally`, ranges.

---

## 2. Findings

### 2.1 `[BUG]` Scoping: implementation is DYNAMIC, every doc says LEXICAL

The single most significant correctness gap.

- `doc/global.md:128` claims "Callables automatically capture their parent scope".
- `GRAMMAR.md §7` / README claim lexical parent-chain scoping ("determined by where code
  is written, not runtime call stack").
- Reality (`SardCalls.pas:438-444`): `CallUserCallable` parents the call frame to the
  **caller's** scope (or the receiver for method calls). The defining scope IS recorded
  (`Callable.Parent := Scope`, `SardEval.pas:521`) but **never used**.
- Verified empirically: a root-defined function sees the *caller's* locals (dynamic);
  a callable escaping its defining block cannot see the block's locals (no capture).
- Blocks are not first-class values — they stay as AST nodes for `if/while/loop/for/try`
  only. Binding blocks as objects is dead, incomplete code
  (`SardCalls.pas:499-519`: "Skip for now").
- Stale comments repeat the false claim (`SardBuiltins.pas:384-385`).

Consequences: name resolution depends on call site, not definition; the "isolation"
selling point of `doc/global.md` does not hold; libraries will misbehave depending on
who calls them; no lambdas / higher-order functions with inline blocks.

### 2.2 `[BUG]` Undefined identifier reads auto-create root globals

`GRAMMAR.md §7.2`: "If not found anywhere, raise a runtime error."
Reality (`SardEval.pas:195-202`): reading an undefined name returns `none` **and creates
it in the root scope** ("matches demo expectations"). Typos silently become root globals;
compounds the `import` pollution problem.

### 2.3 `[BUG]` Runtime errors have no location; `catch(e)` gets a bare string

- Uncaught: `Error: Division by zero` — no line, no column, no file, no call stack
  (`ESardError` carries message only, `SardTypes.pas:22`).
- Lexer/parser errors DO have line+col (`SardLexer.pas:627`, `SardParser.pas:119-122`)
  but **no file name** — a problem once `import` exists.
- `catch(e)` receives the message as a plain string — no error kind/code/origin
  (`SardBuiltins.pas:934-1065`).
- `GRAMMAR.md §12` claims "line/column information where available" — runtime errors
  never have any.

### 2.4 `[BUG]` Typed parameters and return types are not enforced — **fixed 2026-12-07 (R-06, Option A)**

README/§5.1 advertise `divide : number (a: number, b: number)`. Reality: `ParamTypes`
is used solely for overload-dispatch scoring (`SardCalls.pas:83-104`); `ReturnType` is
parsed and stored (`SardEval.pas:519`) but never checked at call time. Gradual typing
is only implemented for typed *variables*.

**Resolution (R-06):** declared parameter types are now coerced at argument binding and
the declared return type is coerced on callable exit, via the shared `CoerceValue` rules
used for typed variables. Empty type = untyped = dynamic. See R-06 for details and
conformance (PASS51 / ERR33 / ERR34).

### 2.5 `[BUG]` §9.9 custom/named operators are not implemented

`GRAMMAR.md §9.9` claims custom named operators can be "registered with the lexer and
the runtime" and that `mod/and/or/not` can be overridden by replacing root handler
objects. Reality: operators are hard-coded string dispatch (`SardOperators.pas:31-214`);
`&`/`|`/`and`/`or` are folded to literals in the parser (`SardParser.pas:875-911`);
there is no operator registration API for hosts or scripts. The roadmap's goal
"libraries can add custom operators" is aspirational, not implemented.

### 2.6 `[BUG]` `run` has no cycle guard — **fixed 2026-12-07 (R-08)**

`import` marks the path before running so cycles terminate (`SardInterp.pas:406-412`);
`run` had no such guard — mutual `run` recursion ended in a native stack overflow
(`SardBuiltins.pas:1087-1103`). Now `RunScriptFile` keeps an active-file chain and
raises a catchable `run cycle detected: <file>` on re-entry; the entry script is
marked via `TInterpreter.EnterScript`. Pinned by PASS44 / ERR29.

### 2.7 `[BUG]` Doc inconsistencies

- README says ctor runs on `~`/`~~`; `GRAMMAR.md §8.2` implies `~~` runs ctor "as well"
  (i.e. `~` might not). The two construction operators' difference is blurry in docs.
- `doc/interpreter-modules.md` module-size table is stale (lists `SardInterp.pas` 286;
  actual 465).
- `SardBuiltins.pas:384-385` loop-closure comment claims capture that does not exist.

### 2.8 `[ROBUST]` Reference counting with no cycle collection — verified leak

- 200k pairs of mutually-referencing objects → **5.1 GB peak working set**, never
  reclaimed (probe, Appendix A). No cycle detection or GC exists anywhere.
- Plain assignment deep-copies, but assignment **moves uniquely-owned values**
  (`SardLValues.pas:522-554`), so cyclic patterns form shared references and leak even
  **without `@`**. `obj.a = @obj` is a permanent self-reference leak.
- **`dtor` never runs on leaked cycles** (`Release` never hits 0, `SardTypes.pas:487-512`)
  — the destructor/resource-cleanup contract silently breaks for cyclic structures.
- Objects still alive at shutdown do not run dtor (acknowledged, `SardTypes.pas:178-182`).
- Admitted leak in `@` member references: `SardCalls.pas:720` "Risk of leak. For now accept."

### 2.9 `[ROBUST]` Silent integer overflow

`9223372036854775807 + 1` → `-9223372036854775808`, no check (`SardOperators.pas:160-183`).
Dangerous for the accountant audience.

### 2.10 `[ROBUST]` No recursion depth guard

No depth counter exists. `deep(100000)` surfaces FPC's native check as
`Error: Stack overflow or stack misalignment`, exit 1 — caught only incidentally by the
generic `on E: Exception` handler. No friendly "recursion limit exceeded", no way for a
host or script to bound depth.

### 2.11 `[ROBUST]` No resource limits / sandboxing in core

No limits on memory, loop iterations (`loop { }` runs forever), string size, or time.
`SECURITY.md` delegates all of it to hosts. Fine as policy, but an embeddable language
for games should ship the limits (steps/memory/depth budgets, host-configurable), not
just the disclaimer.

### 2.12 `[GAP]` Standard library gaps

Verified absent: **`assert`** ("Object is not callable"), `sort`, integer division
(`div`/`//`), `e` constant, JSON, file I/O, array membership (`in`), string *methods*
(strings are objects per the philosophy but have no member calls — only free functions).
Present via `SardMath` library: `sin cos tan sqrt power exp ln log abs floor ceil round
min max pi random/random(n)` — note math is an *optional* library, auto-registered by
the console, not core.

### 2.13 `[GAP]` Module system is weak

`import` runs the file in the **root scope** — verified pollution (`lib_var`, `helper`
become global). No export list, no module object, no visibility control; two files
defining the same name silently overwrite. The de-facto return value is the file's
last-statement value.

### 2.14 `[GAP]` No releases, versioning, or distribution

`git tag` → 0 tags; CHANGELOG says "has not cut a formal release"; no binaries, no
install story, no CI badge in README.

### 2.15 `[GAP]` No editor/tooling ecosystem

No TextMate/VS Code grammar, no syntax highlighting files, no LSP, no formatter, no
linter, zero static analysis (everything is runtime). No docs site; `GRAMMAR.md` is a
105 KB reference, not a tutorial; `examples/` has only `hello.sard` — and **zero game
examples** despite the "kids making games" audience.

### 2.16 `[GAP]` REPL is basic

Multi-line continuation is thoughtful (`BufferIncomplete` tracks brackets/strings/comments/
trailing `else|catch|finally`), but there is **no history, no line editing** (char-by-char
raw `Read`), no completion, no highlighting (`SardConsole.pas:202-274`).

### 2.17 `[GAP]` CI is Windows-only

FPC cross-compiles; the "Delphi-compatible, builds anywhere" claim deserves Linux/macOS
CI proof.

### 2.18 `[GAP]` Performance: 100-300x slower than Lua on loops

`01_while_counter`: Sard 1135 ms vs Lua 6.3 ms (180x). Root cause: tree-walking +
heap-boxed scalars + parent-chain string lookups. The roadmap (Phases 3-5: resolve pass,
local slots, unboxed scalars) plus Tier-1 closure compilation (`Node.Execute` method
pointers, estimated 2-4x) is pure Pascal and realistic. For a scripting language,
speed is a feature; "within ~20x of Lua" is a reasonable hard goal.

### 2.19 `[QUALITY]` Duplication and dead code

- `SardParser.ParsePostfixChain`: named-blocks loop copy-pasted ~3x
  (`SardParser.pas:1206-1260, 1281-1334, 1353-1391`), including `else if` handling.
- `BuiltInWhile`/`BuiltInLoop`/`BuiltInFor` repeat the same Break/Continue bookkeeping
  and nested procs (`SardBuiltins.pas:150-686`).
- `EvalPrefixIncDec` vs `EvalPostfixIncDec`: ~90 near-identical lines each
  (`SardEval.pas:295-471`).
- Dead block-binding code (`SardCalls.pas:499-519`).
- Odd constructs: `Member := Default(TSardValue)` (`SardLValues.pas:51,102,222`);
  duplicated FPC branches in `Lower`/`Upper` (`SardTypes.pas:774-838`).

### 2.20 `[DECIDE]` Accountant mode is context-dependent

Verified: `result = 100 + 50%` → **150**, but `print(100 + 50%)` and `(100 + 50%)` →
**100.5**. The same expression text means different things depending on position
(top-level assignment RHS only; AST rewrite in `SardLValues.pas:413-490`). This is
presumably intentional (see By-Design Register D-03) — but it is silent. Mitigations
that preserve the design are proposed in R-13; reject them if unwanted.

### 2.21 `[DECIDE]` Escapes live outside strings

Verified: `"tab\there"` prints literally `tab\there`. Newlines require `"a" \n "b"`
(lexer concatenation). Only 5 escapes exist (`\n \r \t \\ \0`, `SardLexer.pas:382-397`);
no `\"`, no `\x`, no `\u`. Pinned by ERR02 as intended (see D-04) — flagged because it
contradicts every mainstream convention. Mitigation proposed in R-14.

---

## 3. Roadmap

> Mark decisions inline. Phases are ordered by risk/value, not dependency-strict.

### Phase 0 — Truth alignment (docs vs implementation; low risk, high trust value)

#### R-01 `[BUG]` `[DECIDE]` Fix the scoping model — **DONE 2026-12-07**
Decided: **lexical** scoping (design #2 confirmed by owner). Implementation fixed.
Subtasks:
- [x] Decision recorded: `doc/global.md` + `GRAMMAR.md §7.4` updated to match lexical scoping
- [x] `CallUserCallable` now parents plain calls to `Callable.Parent` (defining scope); method calls still parent to receiver for `this`
- [x] Migration: full regression + conformance suite green (86/86); no existing scripts relied on dynamic scoping
- [x] New conformance cases: `PASS43.sard` (lexical shadowing), `ERR28.sard` (caller-local not visible)
- [x] Fixed stale comments: `SardBuiltins.pas:384-385`, `doc/global.md:128`
Decision: ACCEPT (implemented)

#### R-02 `[BUG]` Undefined identifier behavior — **DONE 2026-12-07**
Decided: **strict** — reading an undefined identifier raises a catchable
`Unknown identifier: <name>`; undefined names are never auto-created (no more
root pollution). Added a prefix `?` **safe operator**: `?x` yields `none` for an
undefined name, and `?f()` yields `none` (without calling) when the callee is
`none`/non-callable; a real value passes through and a callable body runs with
safety off, so `?` guards only the read/call site.
Subtasks:
- [x] Decision recorded: strict reads + `?` safe operator (owner chose this over forgiving-none)
- [x] Implemented in `SardEval.pas` (`EvalIdentifier` raises / safe-none; `EvalUnary` handles `?`), `SardCalls.pas` (safe-call + body runs with SafeMode off), `SardInterp.pas`/`SardRuntimeAPI.pas` (`SafeMode` runtime state), `SardLexer.pas`/`SardTypes.pas`/`SardParser.pas` (`?` token)
- [x] Auto-create-in-root removed (Q3)
- [x] Conformance cases: `PASS45` (safe read/call), `ERR30` (undefined read raises), `ERR31` (calling none raises); `GRAMMAR.md §7.2` + `doc/global.md` updated
- [x] Migrated scripts that relied on auto-none: `PASS13` (defined its demo vars), `PASS16` (rewritten to explicit/`this` calls + `.expected`), `PASS34_lib` / `test_import_lib` / `test_import_cyc` / `test_import` (top-level `x = ?x` init idiom)
- [x] Full suite green (91/91); manual `test_import.sard` passes
Decision: ACCEPT (implemented)

#### R-03 `[BUG]` Runtime error diagnostics
Subtasks:
- [ ] Carry line/col through evaluation (AST nodes have `0,0` placeholders); include file name for imported scripts
- [ ] Print a call stack of active callables on uncaught errors
- [ ] Structured catch object: `e.message`, `e.type` (e.g. `math`, `index`, `type`, `io`), `e.line` — keep string-coercion of `e` working for compatibility
- [ ] Error-kind taxonomy documented in `GRAMMAR.md §12`
Decision: ______

#### R-04 `[QUALITY]` Parser/builtin dedup refactors (see 2.19)
Subtasks:
- [ ] Extract shared named-blocks loop from `ParsePostfixChain` (3 copies)
- [ ] Shared loop bookkeeping helper for `while/loop/for` builtins
- [ ] Merge prefix/postfix inc-dec implementations
- [ ] Remove dead block-binding code or finish it (links to R-16)
Decision: ______

#### R-05 `[BUG]` Doc consistency sweep
Subtasks:
- [x] Pin down `~` vs `~~` semantics (ctor behavior) in README + GRAMMAR §8.2; add conformance case.
      Verified against code: **both `~` and `~~` copy the whole prototype chain
      onto the instance and both run `ctor`** (`EvalObjectNew`/`EvalObjectCopy`
      in `SardCalls.pas` are identical). Fixed the docs that implied `~~` is a
      "shallow copy" or that only `~~` runs `ctor`: `GRAMMAR.md §4.6`, the
      operator table, `§8.2`, and `README.md`. Added `PASS47` (+ `.expected`)
      pinning ctor-on-both + chain copy + no shared state.
- [x] Refresh `doc/interpreter-modules.md` size table. Updated to current counts
      (`SardBuiltins.pas` 1229, `SardCalls.pas` 752, `SardEval.pas` 709,
      `SardLValues.pas` 536, `SardInterp.pas` 462, `SardOperators.pas` 425,
      `SardRuntimeAPI.pas` 68) and listed the supporting units the table omitted.
      Also corrected the Phase 6 note's stale "292-line" figure.
- [x] Grep audit: every doc claim about closures/operators/types checked against code.
      Results:
      - **Closures**: `doc/global.md:136,184` and `GRAMMAR.md §7.4` now match the
        code (R-01 made plain calls frame onto `Callable.Parent`, the defining
        scope). The `SardBuiltins.pas:384-386` loop comment is accurate (records the
        shared scope; true capture needs first-class blocks, R-15). No stale
        capture claims remain.
      - **Operators**: `GRAMMAR.md §9.9` items 3-4 (custom named operators,
        overriding `mod/and/or/not`) are **not implemented** — confirmed empirically:
        `mod`/`and`/`or`/`not` are hard-coded lexer keywords (`SardLexer.pas:619-622`)
        and cannot be reassigned; `EvalBinary`/`EvalUnary`/`ApplyOperator`/`ApplyUnary`
        are hard-coded string dispatch with no root-object lookup. This is R-07's
        decision (implement vs de-document); recorded here, not changed.
      - **Types**: `ParamTypes` is used only for overload-dispatch scoring
        (`SardCalls.pas:185-186`); `ReturnType` is stored/copied but never checked at
        call time (no reference in `SardCalls.pas`). Confirms §2.4 / R-06 (types are
        advisory, not enforced). Recorded, not changed (R-06 decision pending).
        **UPDATE 2026-12-07**: R-06 resolved as Option A — param/return types are now
        enforced in `CallUserCallable` (binding + exit) via `CoerceValue`; see R-06.
Decision: ______ (all three subtasks done; findings recorded. R-07 done Option B; R-06 done Option A.)

#### R-06 `[BUG]` Enforce (or stop advertising) param/return types — **DONE 2026-12-07 (Option A: enforce)**
Subtasks:
- [x] Decide: runtime-enforce declared param types + return type on callable exit, or mark them advisory in docs
- [x] If enforce: check in `CallUserCallable` binding + return path; ERR cases for violations
- [x] Decide interaction with overloads (types already participate in scoring)
Decision: ACCEPT — Option A (enforce). Owner: "if we want untyped variable it is
available for user, but if defined the type should enforce and check it." Declared
parameter types are coerced at argument binding and the declared return type is
coerced on callable exit, both via the shared `CoerceValue` rules used for typed
variables (GRAMMAR.md §3.1), so `n: integer` receiving `3.14` truncates to `3` and
a non-convertible value raises a catchable `ESardError` (`Cannot convert <kind> to
<type>` for params, `Return type mismatch: expected <type>, got <kind>` for
returns). Composite types (array/object/dictionary) require a kind match (verified,
not re-cloned — the binding already deep-copies mutables). Empty type = untyped =
dynamic (unchanged). Overload dispatch is independent: it still *scores* candidates
by type to pick one, then enforcement checks the chosen callable. Helper
`SameKindAsType` skips coercion when the kind already matches. Documented in
`GRAMMAR.md` §3 intro + §3.1 "Callable Objects" and `README.md` Callable Objects.
Conformance: PASS51 (coercion + untyped + overload), ERR33 (param violation),
ERR34 (return violation). Suite green 100/100; no regressions in PASS19 /
test_typed_params (typed callables with compatible args).

#### R-07 `[BUG]` `[DECIDE]` Custom operators: implement or de-document §9.9 — **DONE 2026-12-07 (Option B, docs-only)**
Subtasks:
- [ ] Option A: operator registration API for hosts (`RegisterOperator(name, handler, precedence)`) + root-object override for `mod/and/or/not`
- [x] Option B: de-document the unimplemented operator extensibility. Owner chose
      docs-only ("if the fix bugs not change the design of language (just docs) yes
      fix it"). Verified empirically: `mod/and/or/not` are hard-coded lexer keywords
      (`SardLexer.pas:619-622`) — `and = x` / `mod = x` are **parse errors**, so they
      cannot be shadowed, reassigned, or overridden; operator dispatch is hard-coded
      (`EvalBinary`/`EvalUnary`/`ApplyOperator`/`ApplyUnary`) with no root-object
      lookup; there is no operator-registration API. Rewrote every doc claim that
      advertised "operator handler objects", "extensible named operators", or
      "override/extend via addons" to state the truth: named operators are built-in
      keyword tokens, not extensible; use a callable (e.g. `shl(a, n)`) or a host
      builtin instead. Touched: `GRAMMAR.md` §1 (intro + key characteristics), §2.5
      note, §9.2, §9.9, operator quick-reference table; `grammar.ebnf` header note.
- [ ] If A: enables R-20 (bitwise named ops)
Decision: ACCEPT — Option B (docs-only). Option A (build the API) deferred; revisit if
a real need for script-level custom operators arises (would then also unblock R-19/R-20).

#### R-08 `[BUG]` `run` cycle guard — **DONE 2026-12-07**
`run` re-entered a file already on the call chain and overflowed the native
stack. Fixed with an active-file guard in `RunScriptFile` (a `run` that
re-enters a file still executing raises a clean, catchable
`run cycle detected: <file>` instead of crashing). The entry script is marked
via the new `TInterpreter.EnterScript` so a cycle that loops back to it is
caught too. Import keeps its existing mark-before-run guard.
Subtasks:
- [x] Active-file guard added in `RunScriptFile` (`SardInterp.pas`); entry script marked via `EnterScript` (`SardConsole.pas`)
- [x] Conformance cases: `PASS44` (repeated `run` of one file is not a false cycle), `ERR29` (mutual `run` raises a clean error, non-zero exit)
- [x] Full suite green (88/88); manual `test_import.sard` import-cycle guard unchanged
Decision: ACCEPT (implemented)

### Phase 1 — Trust & robustness

#### R-09 `[ROBUST]` Cycle handling
Subtasks:
- [ ] Decision: cycle collector (mark-sweep over object graph, host-triggerable or idle) vs documented host API (`Interp.CollectCycles`) vs accept-and-document
- [ ] Regression test measuring heap growth on cyclic patterns (the 5.1 GB probe becomes a test)
- [ ] Ensure `dtor` runs for collected cycles (resource-cleanup contract)
- [x] Fix the admitted `@` member-reference leak (`SardCalls.pas:763`) — **DONE 2026-12-07**
      Removed the redundant `Base.AddRef` (with no matching release) in the
      `nkMemberAccess` branch of `EvalReference`. `Base` is already owned by
      the caller's object variable; the extra ref permanently bumped the base
      object's refcount on every `@o.member` read. The `finally Base.Release`
      correctly drops the temporary ref from `EvalExpression`. Behavior-neutral
      for all existing tests (94/94 green); added PASS48 conformance pinning
      `@` member/index reads and a 2000-iteration loop that would crash if the
      leak were severe. The remaining R-09 subtasks (cycle collector, heap-growth
      regression test, dtor-for-cycles) are deferred — they require a design
      decision and are not simple bug fixes.
Decision: PARTIAL — `@` leak fixed (simple bug fix, no design change); cycle
collector decision deferred to a future session (needs owner input on approach).

#### R-10 `[ROBUST]` Recursion depth guard — **DONE 2026-12-07**
Subtasks:
- [x] Depth counter in `CallUserCallable`; configurable limit (host property, sensible default)
- [x] Friendly catchable error: "Recursion limit exceeded (depth N)" instead of native stack-check text
Decision: ACCEPT — implemented as a robustness fix (no language design change).
Added `RecursionDepth`/`RecursionLimit` to `TSardRuntime` (abstract API) and
`TInterpreter` (default limit 5000; non-positive disables). `CallUserCallable`
increments the depth on entry and raises `ESardError`
`Recursion limit exceeded (depth N)` when it exceeds the limit, decrementing
in a `finally` so the counter stays balanced across errors and caught
exceptions. The default 5000 fires before the native stack overflows (~7000-8000
frames on a default Windows stack). The error is catchable by `try`/`catch`.
Documented in `GRAMMAR.md` §12.3. Conformance: PASS49 (legitimate recursion),
PASS50 (catchable), ERR32 (uncaught friendly error). Suite green 97/97.

#### R-11 `[ROBUST]` Integer overflow policy — **DONE 2026-12-07 (configurable policy, default error)**
Subtasks:
- [x] Decide: catchable error vs promote to `number` vs wrap (document whichever)
- [x] Implement in `ApplyOperator` (`SardOperators.pas:160-183`)
- [x] PASS/ERR cases; document in `GRAMMAR.md`

**Current behavior (verified 2026-12-07):** integer arithmetic silently wraps
around at Int64 boundaries — no check, no promotion, no error:
- `9223372036854775807 + 1` → `-9223372036854775808`
- `(0 - 9223372036854775807) - 1` → `-9223372036854775808`
- `9223372036854775807 * 2` → `-2`
- `4611686018427387904 * 2` → `-9223372036854775808`
- Wrapped values remain usable in comparisons (`(maxi+1) < maxi` → `true`).
- Mixing with a `number` (float) promotes to float: `maxi + 0.5` → `9.22337203685478E18`.

**Why this needs a decision, not a unilateral fix:** the three candidate policies
produce *different language semantics*:
1. **Catchable error** — safest for the accountant audience (REVIEW01 §2.9), but
   changes `maxi + 1` from a silent value to a raised error; existing code that
   relies on wraparound would break.
2. **Promote to `number`** — overflow silently becomes a float (loses exactness
   past 2^53); keeps code running but changes the result *type*.
3. **Keep wrap (document it)** — no behavior change, just document the current
   Int64 wraparound as intended. Zero risk, but leaves the "dangerous for the
   accountant audience" concern (REVIEW01 §2.9) unaddressed.

Decision: ACCEPT — **configurable policy via a host property, default `opError`.**
Owner answers: default = **error**; set via **host property** (no script-level
syntax); scope = **integer + currency** (both Int64). Implemented as
`TOverflowPolicy = (opWrap, opError, opPromote)` in `SardTypes.pas`, exposed as
`TInterpreter.OverflowPolicy` (default `opError`) and an abstract property on
`TSardRuntime`. `ApplyOperator` / `ApplyUnary` now take a `Policy` parameter and
detect Int64 overflow for `+ - *` (and unary `-`), branching: `opError` raises
catchable `ESardError` `Integer overflow in <op> (exceeds 64-bit range)`;
`opWrap` keeps the wrapped Int64 result; `opPromote` returns a `number` (double)
computed from the original operands (never the wrapped sum). Currency (`+ - * /`)
is covered too, with the promote path computing from `Double(CV)` so the wrapped
intermediate is never used. The `+=` / `-=` compound-assignment fast path in
`SardLValues.pas` (which bypasses `ApplyOperator`) also applies the policy; under
`opPromote` it falls through to the general path so the result is stored as a
number. Overflow helpers (`Int64AddOverflows` / `Int64SubOverflows` /
`Int64MulOverflows` / `RaiseOverflow`) are exported from `SardOperators` for
reuse. The console host selects the policy with `--overflow=error|wrap|promote`
(a host flag, not language surface); embedders assign `Interp.OverflowPolicy`.
**Scope note:** `++` / `--` inc/dec are left at their historical wrap behavior
(out of the `ApplyOperator` scope the subtask names; near-Int64-max counters are
not a realistic overflow site). Documented in `GRAMMAR.md` §12.3 and `README.md`
Running Sard. Conformance: PASS52 (default error, catchable), PASS53 (wrap),
PASS54 (promote), ERR35 (uncaught integer), ERR36 (uncaught currency). Suite
green 105/100; no regressions. Test harness (`tests/run_tests.ps1`) learned to
honor a `// overflow: <policy>` first-line directive so wrap/promote cases run
under the right policy.

#### R-12 `[ROBUST]` Accountant-mode safety nets (design preserved — see D-03)
Subtasks (only if ACCEPT; design itself is untouched):
- [ ] Warning (stderr, non-fatal) when the `%` rewrite fires, telling the user the value differs from parenthesized form
- [ ] Optional explicit builtin `pct(base, percent)` for unambiguous code
- [ ] Document the context-dependence table in `GRAMMAR.md` (where it applies / where it doesn't)
Decision: ______

#### R-13 `[ROBUST]` In-string escapes as an addition (design preserved — see D-04)
Subtasks (only if ACCEPT; legacy outside-token escapes keep working, ERR02 stays green):
- [ ] Support `\n \r \t \\ \" \' \xNN \uNNNN` inside string literals
- [ ] Lexer precedence rules + PASS cases; keep old behavior for backslash sequences that aren't recognized? (decide: error vs literal)
Decision: ______

#### R-14 `[GAP]` Resource limits / sandboxing in core
Subtasks:
- [ ] Host-configurable budgets: max steps (or wall time), max memory (value count), max recursion depth
- [ ] Enforce cheaply in the eval loop; exceed → catchable `ESardError` of kind `limit`
- [ ] Document embedding pattern for untrusted scripts (update SECURITY.md posture)
Decision: ______

### Phase 2 — Language completeness

#### R-15 `[GAP]` First-class blocks (lambdas)
Subtasks:
- [ ] Give callable objects an AST-body field (the dead code at `SardCalls.pas:499-519` is the starting point)
- [ ] `{ ... }` as an expression yields a callable value bound to its defining scope (depends on R-01 decision)
- [ ] Enables `map/filter/reduce`-style library functions written in Sard
- [ ] Interaction with parameterless auto-invoke on bare identifiers (`SardEval.pas:206-212`) — pin down with PASS/ERR
Decision: ______

#### R-16 `[GAP]` Module namespaces for `import`
Subtasks:
- [ ] `m = import("f.sard")` returns a namespace object with the file's top-level declarations (opt-in; legacy root-pollution mode kept behind a flag or second builtin for compatibility)
- [ ] Optional export list (`export name` or a trailing exports array) — decide
- [ ] Conformance cases for two files defining the same name
Decision: ______

#### R-17 `[GAP]` Stdlib completion (core)
Subtasks:
- [ ] `assert(cond [, msg])` — also unlocks R-22
- [ ] `sort(arr [, cmp])` (stable; deterministic)
- [ ] Integer division: `div` named operator or `//` token — decide
- [ ] `e` constant; `array contains` / `in` membership operator — decide form
- [ ] Each with PASS/ERR cases per the grammar-first process
Decision: ______

#### R-18 `[GAP]` Reference addons in-repo (file I/O + JSON)
Subtasks:
- [ ] Move the "Later - external addon" plan into a shipped `addons/` directory: `io.sardlib`-style Pascal unit(s) registered via `TSardLibrary`
- [ ] JSON encode/decode (values ↔ text) as the reference addon
- [ ] Keeps core sandboxed (D-07 respected) while making the features real
Decision: ______

#### R-19 `[GAP]` Bitwise named operators
Depends on R-07 (operator API) or can ship as plain builtins first (`bitand(a,b)`, `shl(a,n)`...).
Subtasks:
- [ ] Chosen form implemented + PASS/ERR cases
- [ ] Grammar/§9.9 updated to match
Decision: ______

#### R-20 `[GAP]` In-language test framework pattern
Subtasks:
- [ ] `assert` (from R-17) + a documented ~30-line `test.sard` runner pattern (run all `*_test.sard`, report pass/fail)
- [ ] Example tests in `examples/`
Decision: ______

### Phase 3 — Ecosystem & polish

#### R-21 `[GAP]` Cut v0.1
Subtasks:
- [ ] Semver tag + GitHub release with `sard.exe` (and maybe Linux build) binaries
- [ ] CHANGELOG `[Unreleased]` → `[0.1.0]`
- [ ] README install/usage section + CI badge
- [ ] Release checklist doc (what "professional" means here: tagged, downloadable, documented)
Decision: ______

#### R-22 `[GAP]` Cross-platform CI
Subtasks:
- [ ] Linux + macOS jobs installing FPC, building, running `tests/run_tests.ps1` (pwsh is cross-platform) — or a bash test-runner equivalent
- [ ] Fix any platform-specific failures (console UTF-8 setup is Windows-specific — guard it)
Decision: ______

#### R-23 `[GAP]` Editor support
Subtasks:
- [ ] TextMate grammar / VS Code extension for `.sard` (keywords, literals incl. `0t`/`$`/`#`, strings, interpolation, comments)
- [ ] `.editorconfig`
- [ ] Later: LSP (diagnostics from parser errors is a cheap first win)
Decision: ______

#### R-24 `[GAP]` Tutorial + examples + docs site
Subtasks:
- [ ] Friendly tutorial (the audience is kids/accountants — `GRAMMAR.md` is a reference, not a teaching doc)
- [ ] At least one **game** example (arcade-style, embeddable-host or console) and one accounting example
- [ ] GitHub Pages docs site generated from GRAMMAR.md + tutorial (optional)
Decision: ______

#### R-25 `[GAP]` REPL quality-of-life
Subtasks:
- [ ] Input history (up/down) + line editing — minimal ANSI or FPC console utils, no external deps (D-06 respected)
- [ ] Optional: tab completion of root-scope names
Decision: ______

#### R-26 `[GAP]` `--trace` statement tracing
Subtasks:
- [ ] Console flag printing each statement with file:line before execution (cheap: eval-loop hook)
- [ ] Useful for learning and debugging; pairs with R-03 stack traces
Decision: ______

### Phase 4 — Performance (respects D-01/D-02 constraints: no pooling, no bytecode VM)

#### R-27 Roadmap Phase 3+4: resolve pass + local variable slots
(per `roadmap/README.md`; the two failed-cache experiments prove slots must come first)
Subtasks:
- [ ] Non-destructive resolve pass annotating AST (identifier kind, scope depth, shadowed builtins)
- [ ] Frame/slot storage for lexical locals; dynamic fallback preserved
- [ ] Scoreboard: `tests/perf/` before/after per phase
Decision: ______

#### R-28 Roadmap Phase 5: unboxed scalar values
Subtasks:
- [ ] Compact value representation for none/bool/int/number/currency/date/color (no heap object per scalar)
- [ ] Refcount discipline for remaining reference kinds unchanged
Decision: ______

#### R-29 Tier-1 closure compilation (`Node.Execute` method pointers)
(per `roadmap/truffle-self-optimizing-ast.md`, tiers 1 only — no JIT, no C export)
Subtasks:
- [ ] After R-27/R-28: compile specialized nodes to Pascal method pointers stored on the node
- [ ] Guard/fallback semantics invisible to scripts (REPL, try/catch included)
- [ ] Project goal: ≤ ~20x Lua on `tests/perf/01-08` (currently 100-300x); record in `comparison.md`
Decision: ______

### Phase 5 — Later / optional (no commitment)

#### R-30 Debugger story (breakpoints/step via `--trace` + host API)
#### R-31 LSP full (go-to-definition, hover from GRAMMAR.md anchors)
#### R-32 Formatter (`sard fmt`)
#### R-33 Static checks/linter (shadowed builtins, suspicious `=` in boolean contexts, unused vars)
#### R-34 FFI formalization (document `RegisterBuiltin` as the FFI path; or DLL-binding addon)
#### R-35 Copy-on-write for assignment (roadmap Phase 8 — measure first)

#### R-36 `[BUG]` Object methods: bare-name sibling calls & by-value object args — **DONE 2026-12-07 (found & exposed by R-02)**
Two pre-existing object-model issues that R-02's strict reads surfaced (they were
previously masked by auto-`none`):
- **Bare-name sibling method calls don't see the receiver's members.** Inside a
  method, calling a sibling by bare name (`withdraw(amount)` instead of
  `this.withdraw(amount)`) framed the call onto the method's *defining* scope
  (a temporary `ExecScope` from object construction — the latent dangling-`Parent`
  issue noted under R-01), not the instance. The sibling then couldn't resolve the
  instance's members. `this.method()` worked because it framed onto the receiver.
- **Object arguments are deep-copied (passed by value).** `other.deposit(amount)`
  inside a method updates a *copy* of `other`, not the real object, so a
  cross-object `transfer_to` never mutates the target. References (`@obj`) exist
  but the value-pass default surprises.
Subtasks:
- [x] **Issue A fixed — Pascal-style implicit `self`.** `EvalCall` now resolves a
      bare-name callee against the current receiver (`this`): when the receiver
      holds the name, the call frames onto the receiver (`ImplicitSelf` in
      `SardCalls.pas`), so sibling methods/fields resolve against the instance.
      `this.method()` works identically; a bare name that is not a member of the
      receiver (local/param/outer fn) resolves normally. The receiver is returned
      AddRef'd so the caller's `CallBase.Release` balances.
- [x] **Issue B decided — keep by-value, documented.** Object arguments stay deep
      copies (the `=` copy semantics, GRAMMAR.md §8.5); `@` (§8.3) is the sharing
      operator. Documented in GRAMMAR.md §7.4.
- [x] Conformance: `PASS46` pins implicit-`self` sibling calls + explicit `this.`;
      `GRAMMAR.md §7.4` documents implicit `self` and the by-value note.
- Note: a global ref-counted `Parent` was tried and reverted — the codebase manages
      refs manually and AddRef-on-Parent over-released instances. The implicit-`self`
      fix sidesteps the dangling-`Parent` path entirely (bare-name method calls and
      extracted methods both frame onto a real receiver).
Decision: ACCEPT (Issue A implemented; Issue B kept by-value + documented)

---

## 4. By-Design Register (intentional — NOT proposed for change)

These items appear in some language reviews as "mistakes"; based on AGENTS.md, README,
roadmap, and conformance tests I treat them as **deliberate design**. No fix is proposed —
only optional mitigations elsewhere in this document, each vetoable.

| ID | Design decision | Source of intent | Optional mitigation (vetoable) |
|----|-----------------|------------------|--------------------------------|
| D-01 | `=` = assignment (statement) / value equality (expression); `==` = type check (Pascal `is`) | AGENTS.md: "by design"; README | R-33 linter warning for `=` in boolean contexts |
| D-02 | Case-insensitive identifiers & reserved words | README; regression 14 | warn on case-colliding names in one scope (not proposed yet) |
| D-03 | Accountant calculator mode (`%` relative to left operand at statement level) | README "Key Characteristics" | R-12 (warning + explicit `pct()`), design untouched |
| D-04 | Escapes as standalone tokens outside strings (ERR02 pins this) | grammar.ebnf; ERR02 | R-13 (add in-string escapes as a *super*set), legacy keeps working |
| D-05 | No bytecode VM; keep AST interpreter + extensible operators | roadmap/README.md constraint 2 | R-27..R-29 optimize within the constraint |
| D-06 | No global object pooling | roadmap/README.md constraint 1 | — |
| D-07 | Pascal-only runtime; no Java/ANTLR; no external deps | AGENTS.md; CONTRIBUTING | — |
| D-08 | File I/O out of core (sandboxing) | TODO.md "Later - external addon" | R-18 ships the addon in-repo instead of in core |
| D-09 | Deep copy on assignment (value semantics); `@` = explicit share | GRAMMAR §8.5/§8.7 | R-35 CoW later, measured |
| D-10 | Control words (`if/while/loop/for/break/continue/exit`) are ordinary objects, not reserved | grammar.ebnf; ERR10 | — |
| D-11 | `~`/`~~`/`@` construction & reference operators | README | R-05 doc-consistency only |
| D-12 | No formal releases yet (young project) | CHANGELOG | R-21 proposes the first one — veto if premature |

If any D-item is actually NOT by design (or the mitigation is unwanted), tell me and
I will move it into the roadmap or delete it.

---

## Appendix A — Probe evidence (live runs against `bin\sard.exe`)

| Probe | Result |
|---|---|
| `result = 100 + 50%` / `print(100 + 50%)` / `(100 + 50%)` | `150` / `100.5` / `100.5` — context-dependent `%` (2.20) |
| `5 / 2` | `2.5` — `/` always float; no integer division (2.12) |
| `5 & 3` | `true` — `&` is logical AND; no bitwise ops (2.5, 2.12) |
| `"tab\there"` | prints `tab\there` literally — no in-string escapes (2.21) |
| `"a" \n "b"` | prints `a`+newline+`b` — outside-string escape concatenation (2.21) |
| `9223372036854775807 + 1` | `-9223372036854775808` — silent Int64 wrap (2.9) |
| `print(undefined_thing)` | `none`, exit 0 — no error, auto-creates root global (2.2) |
| `deep(100000)` recursion | `Error: Stack overflow or stack misalignment`, exit 1 — native check, no guard (2.10) |
| `try { 1/0 } catch(e)` | `e` = `"Division by zero"` string; uncaught error has no line/col (2.3) |
| `assert(true)` | `Object is not callable` — no assert builtin (2.12) |
| `a, b = 1, 2` | `Parse error at line 2 col 2` — no multiple assignment/destructuring |
| 200k cyclic object pairs | **5.1 GB peak working set** — cycle leak (2.8) |
| `import("lib.sard")` then read `lib_var`/`helper` | visible in importer — root-scope pollution (2.13) |

## Appendix B — Key source references

| Topic | Location |
|---|---|
| Call frame parenting (dynamic scoping) | `SardCalls.pas:438-444`; defining scope stored unused at `SardEval.pas:521` |
| Dead block-as-value code | `SardCalls.pas:499-519` |
| Undefined-name auto-create | `SardEval.pas:195-202` |
| Accountant `%` AST rewrite | `SardLValues.pas:413-490` |
| Move-on-assign for unique values | `SardLValues.pas:522-554` |
| Refcount/dtor, no GC | `SardTypes.pas:482-551`, `SardCalls.pas:553-575` |
| `@` reference leak admission | `SardCalls.pas:720` |
| Overflow-free (unchecked) arithmetic | `SardOperators.pas:160-183` |
| Operator dispatch (hard-coded) | `SardOperators.pas:31-214`; parser folding `SardParser.pas:875-911` |
| Param/return types not enforced | `SardCalls.pas:83-104`; `SardEval.pas:519` |
| import/run | `SardBuiltins.pas:1072-1103`; `SardInterp.pas:364-447` |
| Escapes (5 only) | `SardLexer.pas:382-397` |
| REPL | `SardConsole.pas:202-274` |
| Embedding API | `SardRuntimeAPI.pas:16-66`, `SardInterp.pas:260-279`, `SardLibrary.pas:15-172` |
| Parser duplication | `SardParser.pas:1206-1260, 1281-1334, 1353-1391` |
| Loop builtin duplication | `SardBuiltins.pas:150-686` |