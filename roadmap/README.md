# Sard Runtime Performance Roadmap

This roadmap focuses on the runtime and execution speed. It does not propose
language-syntax changes.

For the longer-horizon Truffle-style self-optimizing AST and partial
evaluation design, see `truffle-self-optimizing-ast.md` in this folder.
Its first step is the cross-language benchmark (Sard vs Lua vs Python).

The implementation should avoid two approaches:

1. Do not rely on global object pooling. Recycling mutable objects makes the
   lifetime model harder to read and does not remove the underlying cost of
   creating value objects.
2. Do not replace the AST interpreter with a bytecode VM yet. Sard's built-ins,
   operators, objects, and control-flow forms should remain ordinary values that
   scripts and libraries can extend.

Operators should continue to use their current string-based names where needed
so that custom operators and additional operators can be added from libraries.

## Main bottlenecks

The runtime is expected to spend most time in these areas:

- Creating heap objects for scalar values such as integers, booleans, and null.
- Looking up variables and members by string through scope or prototype chains.
- Calling loops and built-ins through the generic callable path.
- Building temporary AST structures during execution.
- Deep-copying mutable values when assigning arguments or array elements.

Object pooling only hides the first issue. The preferred direction is to remove
the work itself.

## Phase 1: Measure first

Add deterministic benchmark scripts under `tests/perf/`.

The benchmarks should cover the common operations that current code uses:

- integer loops and counters
- local assignment and increment
- function calls
- loop-body construction
- string loops
- array append or concatenation
- member reads and method-style calls
- prototype object access

The runner should report elapsed time and compare against a recorded baseline.
These scripts should be separate from exact-output regression tests because their
purpose is measurement, not output validation.

## Phase 2: Reduce temporary execution structures

Keep the syntax and language model unchanged, but avoid creating AST nodes while
executing ordinary operations.

Concrete targets:

- Implicit parameterless calls should not allocate a synthetic `nkCall` node on
  every execution.
- Builtin control-flow constructs should avoid unnecessary temporary wrapper
  objects when they are still the original built-ins.
- Call sites should avoid rebuilding static argument and block lists during each
  call.
- Raw-argument handling for `while`, `loop`, and `for` should keep its dynamic
  meaning, but should not create more objects than the operation requires.

This phase should make the runtime more direct while preserving extensibility.

## Phase 3: Resolve names before execution

Add a non-destructive resolve pass after parsing.

The resolve pass may annotate the AST with information that avoids repeated
runtime work, while leaving the original syntax tree behavior available for
dynamic fallback.

Useful annotations:

- identifiers normalized once by the lexer
- identifier kind: local, parameter, global, builtin, member, or unknown
- scope depth for lexical variables
- whether known built-ins have been shadowed
- constant-expression results where safe
- loop-body information for specialized control-flow execution

This phase should not prevent scripts from defining or shadowing built-ins. If a
built-in is shadowed, the runtime must fall back to the normal callable object
behavior.

## Phase 4: Use local variable slots

Scopes can remain prototype-based objects for dynamic behavior, but ordinary
lexical variables should not require string-keyed dictionary lookup.

Add a frame or scope storage model where local variables can be stored in stable
slots resolved by the earlier pass.

Example behavior:

```sard
counter = 0
loop(100000) {
    counter++
}
```

After resolution, `counter++` should be able to mutate a local slot directly
instead of searching for the name `counter` through scope parents and member
dictionaries.

Keep dynamic member lookup for:

- root/global names
- object members
- prototype chains
- metatable-like or future extension behavior
- shadowed built-ins or user-defined names in dynamic contexts

This phase is likely the largest practical speed improvement without changing
the language.

## Phase 5: Make scalar values cheaper

The long-term data-model change is to stop representing every scalar as a heap
object.

A compact value representation should store small values directly:

- null
- boolean
- integer
- number
- currency
- date
- color

Strings and dynamic values still need reference-managed storage:

- string
- array
- object
- callable
- scope

This removes a large amount of allocation and pointer-chasing from ordinary
arithmetic and loop code.

This is different from object pooling. The goal is not to recycle objects; the
goal is to avoid creating objects for ordinary values in the first place.

## Phase 6: Speed up dynamic member access

Member access should stay dynamic and extensible. Instead of changing the model,
add lookup caches where safe.

Useful cache entries:

- owner object identity
- member name or identifier symbol
- resolved member value
- object version or mutation counter

A cache entry can be used only when the owner object version still matches.
Invalidation should be automatic and conservative.

This helps repeated code such as:

```sard
obj.value
obj.method()
```

without requiring objects to become fixed records or compile-time classes.

## Phase 7: Optimize call plans and argument binding

The call machinery should remain capable of invoking arbitrary callable objects,
including user-defined objects with custom handlers.

For call sites that are not shadowed, the AST can store a reusable plan:

- evaluated callee location or cached builtin identity
- argument node list
- block node list
- raw-argument positions
- open-parameter behavior
- default expression references

The plan should be prepared once and executed many times. It should not change
the fact that `Callee`, `Args`, and `Blocks` remain dynamic Sard objects at the
language boundary.

## Phase 8: Review copy behavior

Current value semantics may deep-copy mutable values in several places:

- function arguments
- array elements
- assignment to array members
- block return and stored object copies

This is simple and safe, but can dominate array-heavy scripts.

After earlier phases are stable, measure whether copy-on-write behavior is worth
adding. The design should preserve the current observable value semantics.

## Recommended order

Work in this order:

1. Add `tests/perf/` benchmarks and a small runner.
2. Remove temporary AST allocation from ordinary runtime paths.
3. Add name resolution and local-slot support.
4. Add scalar value representation.
5. Optimize call plans and argument binding.
6. Consider copy-on-write only after the other improvements are measured.

Each phase should keep the existing regression suite green and should leave
Sard's dynamic object/callable model intact.

## Current status

- Phase 1 is complete. The deterministic benchmarks and runner live in
  `tests/perf/`.
- Phase 2 has started:
  - bare and parameterless calls no longer build synthetic `nkCall` AST nodes;
  - zero-argument `EvalCall` sites skip argument and block wrapper arrays;
  - the global `TSardValue` object pool has been removed;
  - uniquely owned integer members can be incremented and accumulated in place;
  - name resolution is one shared walk, `TSardValue.LookupMember`, used by
    identifier reads, member access, and lvalue resolution. The separate
    `FindVariable` runtime call was removed with the duplicated walks.
- The imported-script guard (`FImports`) is a `TDictionary` set instead of a
  `TStringList.IndexOf` scan. Imports are the one string-keyed list that can
  grow without bound, so a hash lookup is a clear win there.
- Identifiers are canonicalized to lowercase once in the lexer (`SardSupport.Lower`);
  host-registered builtin names are folded the same way at registration. This
  restores the documented case-insensitive language without folding strings on
  every member lookup.
- Scripts can now use the built-in `dictionary` value (`["key": value]`,
  `dict()`) for keyed lookups instead of scanning arrays of objects. Its keys
  are folded to lowercase once by the same canonicalization used for
  identifiers, so the language stays case-insensitive without folding strings
  on every lookup. This is a language-level option for script authors; the
  interpreter itself still keeps small ordered lists (parameters, overloads,
  raw-argument indexes) as arrays because hashing them is slower.
- A parameter name -> position dictionary was tried for named-argument binding
  and overload matching. It was dropped: real parameter lists are tiny, so a
  short linear scan is faster, and storing the index on every `TSardValue`
  made allocation-heavy scripts 2-4% slower. Large parameter lists could use a
  side table later without changing the value layout.
- The benchmark baseline was recorded after removing the pool. Pool removal made
  the current scalar-object model slightly slower (roughly 5-15% on the loop and
  branch benchmarks), which is the expected tradeoff for keeping lifetime
  behavior simple. In-place integer updates recovered and improved the counter,
  string, and branch benchmarks without adding a value pool. Later phases should
  continue to reduce allocations directly rather than reintroducing pooling.
- Inline name-lookup caches were built and measured twice, and both attempts
  were dropped:
  - caching the resolved *value* on the AST node, invalidated by a per-object
    version counter, cost about 1-3% more than the plain walk;
  - caching only the *defining object*, invalidated when a member name appears
    or disappears, cost about 2-6% more.
  The reason is that a loop body writes to the same scope object on every
  iteration, and any member write invalidates every cached resolution that
  walks through that object. A cached lookup only pays when it can survive
  unrelated writes, which needs per-name slot invalidation or names resolved
  before execution. That is the job of Phase 3 and Phase 4, so runtime caches
  are no longer a planned step.
