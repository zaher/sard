# Sard Interpreter Module Split Plan

## Why

`src/SardInterp.pas` is 2,562 lines and carries too many responsibilities:

- interpreter state and execution entry points
- scope creation and variable lookup
- AST dispatch and literal/identifier evaluation
- lvalue, member, index, and assignment handling
- calls, closures, objects, copying, and references
- operators, coercion, comparison, and truthiness
- built-in functions and control-flow constructs

The goal is smaller, focused units with a clear dependency direction, without
changing Sard's observable behavior.

## Constraints

- FPC is the build compiler; the code must stay Delphi-compatible.
- Pascal has no partial classes. A class cannot be split across units, so
  modules must expose standalone functions or services that receive the
  interpreter state explicitly.
- Avoid circular unit references. Dependencies must point downward:
  values/types -> services -> evaluator -> orchestration.
- Preserve `TSardValue` reference-counting and ownership rules exactly.
- Every phase must compile with FPC and pass the existing scripts before the
  next phase starts.

## Target units

| Unit | Responsibility | Depends on |
|---|---|---|
| `SardTypes.pas` | Values, AST nodes, token kinds, errors, handler signature | RTL only |
| `SardRuntimeAPI.pas` | Narrow abstract runtime class of interpreter services used by modules | `SardTypes` |
| `SardOperators.pas` | Binary/unary operators, coercion, comparison, truthiness, immutable-kind helper | `SardTypes` |
| `SardBuiltins.pas` | `print`, `if`, `while`, `loop`, `for`, `break`, `continue`, `exit`, `len`, `now`, `timestamp`, `sleep`, `clock` | `SardTypes`, `SardOperators`, `SardRuntimeAPI` |
| `SardLValues.pas` | Lvalue resolution, member/index access, array element and assignment helpers | `SardTypes`, `SardOperators`, `SardRuntimeAPI` |
| `SardCalls.pas` | Callable invocation, closures, object construction/copy, references | `SardTypes`, `SardOperators`, `SardRuntimeAPI`, `SardLValues` |
| `SardEval.pas` | Node dispatch, literals, identifiers, arrays, expression glue | `SardTypes`, `SardOperators`, `SardRuntimeAPI`, `SardLValues`, `SardCalls` |
| `SardInterp.pas` | `TInterpreter` state, public API, registration, orchestration | all units above |

`SardInterp.pas` should become the composition root, not the implementation of
every feature. A reasonable target is 500-700 lines.

## Key design decision: runtime services

The current built-ins already receive `Interp: TObject` to avoid a circular
unit reference. Extend that pattern into a small explicit contract:

```pascal
type
  TSardRuntime = class(TObject)
  protected
    function GetRoot: TSardValue; virtual; abstract;
    function GetNoAutoCall: Boolean; virtual; abstract;
    procedure SetNoAutoCall(Value: Boolean); virtual; abstract;
    function GetBreakDepth: Integer; virtual; abstract;
    procedure SetBreakDepth(Value: Integer); virtual; abstract;
    function GetContinueDepth: Integer; virtual; abstract;
    procedure SetContinueDepth(Value: Integer); virtual; abstract;
    function GetReturnValue: TSardValue; virtual; abstract;
    procedure SetReturnValue(Value: TSardValue); virtual; abstract;
    function GetHasReturn: Boolean; virtual; abstract;
    procedure SetHasReturn(Value: Boolean); virtual; abstract;
    function GetExitValue: TSardValue; virtual; abstract;
    procedure SetExitValue(Value: TSardValue); virtual; abstract;
    function GetHasExit: Boolean; virtual; abstract;
    procedure SetHasExit(Value: Boolean); virtual; abstract;
  public
    function NewValue: TSardValue; virtual; abstract;
    function NewScope(Parent: TSardValue): TSardValue; virtual; abstract;
    function EvalExpression(Node: TASTNode; Scope: TSardValue): TSardValue; virtual; abstract;
    function EvalStatements(Node: TASTNode; Scope: TSardValue): TSardValue; virtual; abstract;
    function EvalCall(Node: TASTNode; Scope: TSardValue): TSardValue; virtual; abstract;
    function EvalAssign(Node: TASTNode; Scope: TSardValue): TSardValue; virtual; abstract;
    function ExecuteBlock(Body: TASTNode; Scope: TSardValue): TSardValue; virtual; abstract;
    function CoerceValue(Value: TSardValue; const TargetType: string): TSardValue; virtual; abstract;
    function IsTruthy(Value: TSardValue): Boolean; virtual; abstract;

    property Root: TSardValue read GetRoot;
    property NoAutoCall: Boolean read GetNoAutoCall write SetNoAutoCall;
    property BreakDepth: Integer read GetBreakDepth write SetBreakDepth;
    property ContinueDepth: Integer read GetContinueDepth write SetContinueDepth;
    property ReturnValue: TSardValue read GetReturnValue write SetReturnValue;
    property HasReturn: Boolean read GetHasReturn write SetHasReturn;
    property ExitValue: TSardValue read GetExitValue write SetExitValue;
    property HasExit: Boolean read GetHasExit write SetHasExit;
  end;
```

`TInterpreter` descends from `TSardRuntime` and overrides these services.
Modules depend on the abstract class, so they never `uses SardInterp`. An
abstract class was chosen over an interface because `TObject` descendants would
otherwise need to implement `IInterface` reference counting, which does not fit
the interpreter's manual ownership model.

Name resolution is not a runtime service: `TSardValue.LookupMember` walks the
parent chain and is the single implementation used by identifier reads, member
access, and lvalue resolution.

Do not expose `FRoot` or other private fields directly. Add only the operations
the modules actually need.

## Phases

### Phase 0 - Baseline

1. Add focused regression scripts under `tests/` for:
   - core expressions and operators
   - scopes and closures
   - calls and named blocks
   - objects, copying, and references
   - built-in control flow
   - arrays and assignment
2. Record current outputs so behavior changes are visible.
3. Compile with FPC and run every script before touching code.

### Phase 1 - Pure helpers

Extract stateless helpers first:

- `IsImmutableKind`
- `ApplyOperator`
- `ApplyUnary`
- `CoerceValue`
- `IsTruthy`
- `ObjectsEqual`
- `CompareValues`

Put them in `SardOperators.pas`. Leave thin `TInterpreter` wrappers in place so
existing callers keep working. This phase is low risk because it moves logic
without changing dispatch.

### Phase 2 - Built-ins and control flow

Move `BuiltInPrint`, `BuiltInIf`, `BuiltInWhile`, `BuiltInLoop`, `BuiltInFor`,
`BuiltInBreak`, `BuiltInExit`, `BuiltInLen`, `BuiltInNow`, `BuiltInTimestamp`,
`BuiltInSleep`, and `BuiltInClock` into `SardBuiltins.pas`.

Register them from `SardInterp.pas` through `TSardRuntime`. Keep the
`TBuiltinHandler` signature stable for now so `SardLibrary.pas` and
`SardMath.pas` do not need changes.

### Phase 3 - Lvalues, members, and assignment

Move these responsibilities into `SardLValues.pas`:

- `EvalLValue`
- `EvalMemberAccess`
- `EvalIndexAccess`
- `EvalActualValue`
- `GetArrayElement`
- `SetArrayElement`

`EvalAssign`, `EvalReference`, and the increment/decrement evaluators stay in
`SardInterp.pas` for now; they consume the extracted lvalue helpers through thin
`TInterpreter` wrappers.

### Phase 4 - Calls and objects

Move these responsibilities into `SardCalls.pas`:

- `CallUserCallable`
- `EvalCall`
- `EvalObjectNew`
- `EvalObjectCopy`
- `EvalReference`
- closure capture and argument binding helpers

This is the highest-risk phase because it touches scopes, reference counting,
and callable objects. Keep ownership changes out of this phase.

`TInterpreter` keeps thin wrappers for `EvalCall`, `EvalObjectNew`,
`EvalObjectCopy`, and `EvalReference`. `CallUserCallable` is private to
`SardCalls.pas`; it has no other callers.

### Phase 5 - Evaluator

Move AST dispatch into `SardEval.pas`:

- `EvalNode`
- `EvalLiteral`
- `EvalIdentifier`
- `EvalBinary`
- `EvalUnary`
- `EvalPrefixIncDec`
- `EvalPostfixIncDec`
- `EvalArray`
- `EvalTypeCast`
- `EvalReturn`
- `EvalDeclare`
- `EvalStatements`

`SardInterp.pas` keeps `Execute`, `ExecuteBlock`, `EvalExpression`, public
services, and built-in registration. `EvalAssign` is exposed through
`TSardRuntime.EvalAssign`; Phase 6 later moved its implementation to
`SardLValues.pas`.

### Phase 6 - Cleanup

1. Shrink `SardInterp.pas` to orchestration and state.
2. Remove temporary thin wrappers that no longer earn their keep.
3. Move `EvalAssign` to `SardLValues.pas` so the composition root has no AST
   evaluator bodies.
4. Re-run the full FPC build and regression scripts.
5. Rebuild the graph and confirm the module structure is visible.

`TInterpreter` now retains only runtime state, built-in registration, and the
small `TSardRuntime` overrides required by the extracted units. Name lookup
moved to `TSardValue.LookupMember`, so the composition root no longer walks
scope chains itself.

## Progress

- Phase 0 - complete: regression scripts under `tests/`, exact-output
  comparison, all green against the baseline.
- Phase 1 - complete: pure helpers moved to `SardOperators.pas`; thin
  `TInterpreter` wrappers retained; FPC build and regression tests green.
- Phase 2 - complete: built-ins and control flow moved to `SardBuiltins.pas`
  behind `TSardRuntime`; added `07_builtins.sard` coverage; FPC build and all
  regression tests green.
- Phase 3 - complete: lvalues, member/index access, and array element helpers
  moved to `SardLValues.pas`; `TSardRuntime` now exposes variable lookup, root,
  auto-call state, and calls; added `08_lvalues.sard` coverage; FPC build and
  all regression tests green.
- Phase 4 - complete: calls, argument binding, object construction/copy, and
  references moved to `SardCalls.pas`; added `09_calls_objects.sard` coverage;
  FPC build and all regression tests green.
- Phase 5 - complete: AST dispatch, literals, identifiers, operators,
  increment/decrement, arrays, declarations, return, casts, and statement lists
  moved to `SardEval.pas`; `TSardRuntime` exposes `EvalAssign`; FPC build and all
  regression tests green.
- Phase 6 - complete: moved assignment evaluation to `SardLValues.pas`, removed
  the remaining temporary `TInterpreter` wrappers and its standalone
  `IsImmutableKind` export, and rebuilt the graph. `SardInterp.pas` became the
  composition root (now 462 lines as the interpreter grew; see "Current module
  sizes"); FPC build and all regression tests green.

## Current module sizes

Interpreter core units (as of the R-05 doc sweep, 2026-12-07):

| Unit | Lines |
|---|---:|
| `SardBuiltins.pas` | 1229 |
| `SardCalls.pas` | 752 |
| `SardEval.pas` | 709 |
| `SardLValues.pas` | 536 |
| `SardInterp.pas` | 462 |
| `SardOperators.pas` | 425 |
| `SardRuntimeAPI.pas` | 68 |

Supporting units (front end, host API, math, console) are not part of the
split above: `SardParser.pas` 1460, `SardTypes.pas` 865, `SardLexer.pas` 577,
`SardConsole.pas` 323, `SardMath.pas` 231, `SardLibrary.pas` 148,
`SardSupport.pas` 87.

## Risks and guards

- **Circular units:** solved by `SardRuntimeAPI.pas`; never `uses SardInterp`
  from a service unit.
- **Private-state access:** expose the smallest possible interface, not fields.
- **Reference counting:** do not change `TSardValue` ownership while moving
  code; separate refactors from behavior changes.
- **FPC/Delphi differences:** compile with FPC after every phase and keep the
  Delphi-compatible constructs already used by the project.
- **Large diffs:** one phase per task/commit, with tests green between phases.
