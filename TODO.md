## Done

* Ignore _ in numbers
* Default param value `foo:(x, y=10){...}`
* Type casting string(x) , integer(s)
* Open parameters `foo:(o...) {...}`
* length `len(a)` or `len(s)`
* loop `loop(10) {...}`
* for,in `for(x, a){...}`
* loop without () or with empty (), endless loop, should break using `break`
* Date type `0t20261019`
* Add null value/type like in python
* exit(value)
* Sleep(ms)
* Clock
* Add Now()
* Strict typed vars keep their type for life: `x : integer` now rejects `"test"` even after a coerced `x = "10"` (ERR13 fixed; see test_strict_typed). ERR04 uses `* 2` (`+ 2` is a valid unary-plus statement); ERR11 out-of-bounds line enabled. ERR10 stays valid by design (shadowing non-reserved built-ins).
* Math functons (Round, Abs, Min, Max, Sin, Cos, Tan)
* Preprocessor regions `{? ?}` and curly comments `{* *}` (lexer skips them; see test_preprocessor / PASS24)
* Date operators: `date +/- days -> date`, `date - date -> days` (integer when whole), chronological comparisons; also fixed date literals losing their value (printed epoch; parser `Val` was commented out). See test_date_ops / PASS25 / ERR14.
* Constructors/destructors/`this`: `ctor` runs on `~`/`~~` (receiver = instance), `dtor` runs when an instance's refcount hits zero (errors suppressed, not at shutdown; callables never trigger it); `this` bound to the receiver in member calls. Fixed `@` assignment to actually share (docs already promised it), assignment moves uniquely-owned temporaries instead of deep-copying, and `~~`/copies keep the prototype as parent for name resolution. See test_ctor_dtor / PASS26 / ERR15.
* Named params: `f(b: 2, a: 1)` fills parameters by name (positional first, no duplicates/unknown names, open param not nameable, builtins reject). See test_named_params / PASS27 / ERR16.
* Overloaded params: redeclaring `f : (params) {...}` in the same scope chains the previous user callable as an overload candidate; call dispatch scores exact arity / defaults-tolerant arity / open-parameter fits, +1 per positional parameter-type match, newest wins ties (same-signature redefinition still replaces). Objects and builtins are not chainable. See test_overloads / PASS28 / ERR17.
* Namespace + extend namespace: `namespace Name { ... }` creates/merges a namespace object; `extend Name { ... }` merges into an existing one (unknown name or non-object errors; `extend("Name") { }` also works). Members qualify (`Name.member`), siblings resolve by short name, and extending a callable adds an overload. Parser: a named block may now be the first postfix link (`ident { ... }` after a bare callee). See test_namespace / PASS29 / ERR18.
* Inherited object/extend: `name : proto { ... }` declares an object inheriting from another object (non-type word before the block; built-in type words keep the return-type reading). Unknown/non-object prototype errors; chains are open-ended; `~`/`~~` flatten the whole chain's members onto each instance (per-instance inherited data, ctor/dtor run with receiver). See test_inherit / PASS30 / ERR19.
* Graph rebuilt after `.graphifyignore` exclusions
* Interpreter split complete: see `doc/interpreter-modules.md`.
* `type(x)` introspection: returns the value's kind as a string (`none/integer/number/string/boolean/color/currency/date/array/object`); `type(?undefined)` is `none` (an undefined *read* raises; prefix `?` is the safe read — see below). See test_type / PASS31 / ERR20.
* args / argv: program parameters (after the script file) as a string array in the root scope; `argv` aliases `args`; empty array by default, hosts set them via `TInterpreter.SetProgramArgs`. See test_args / PASS32.
* try / catch: `try { ... } catch(e) { ... }` — plain named-block syntax; the catch parameter receives the error message as a string and is scoped to the catch block; without a catch the error propagates; break/continue pass through; `try` evaluates to the executed block's value. Parser: newlines before the continuation words `else`/`catch`/`finally` are swallowed. See test_try_catch / PASS33 / ERR21.
* import / run: `import("f.sard")` loads + runs a file once in the root scope (path marked before the run, so cycles terminate; repeated import returns none); `run("f.sard")` executes the file every call in a fresh root-fallback scope (a `run` cycle that re-enters a file already running raises the catchable error `run cycle detected: <file>` instead of overflowing the stack); both return the file's last-statement value and raise a catchable error for missing files. Relative names resolve against `TInterpreter.ScriptDir` (the console sets it to the script's folder), then the current directory. See test_import / PASS34 / PASS44 / ERR22 / ERR29.
* String toolbox: `upper`, `lower`, `trim`, `split` (keeps empty pieces), `join` (separator optional), `replace` (all occurrences; empty from = no-op), `find` (0-based, -1), `contains` (case-sensitive). Bad types raise catchable errors. See test_strings / PASS35 / ERR23.
* String interpolation: `{expr}` in any string literal is evaluated per use and rendered like print; `{{`/`}}` give literal braces; empty/unparsable interpolation is a parse error; compiles to `concat(...)` (exposed builtin). PASS24/test_preprocessor updated to doubled braces. See test_interp / PASS36 / ERR24.
* Ranges: `start..end` is a lowest-precedence operator building an inclusive integer `array`; in `for (a..b, v)` the loop steps the range directly without allocating. Integer bounds only (catchable error). See test_ranges / PASS37 / ERR25.
* REPL / stdin: `sard -` or piped input runs stdin as one script; no arguments on a terminal starts a REPL (multi-line blocks via bracket tracking, `= value` echoes, `exit`/`quit` leaves); `sard -i` forces the REPL. Console host only, no language change.
* try/finally: an optional `finally` block runs after the body (clean or handled) and right before any error propagates (from the body or catch); its value is discarded; it also runs when break/continue/return pass through. See test_try_finally / PASS38 / ERR26.
* Dictionaries: `["key": value, ...]`, `[:]` and `dict()` build a hash-backed `dictionary` value; string keys are folded to lowercase so they are case-insensitive; `d[key]` read/write, `len`, `type`, `dictionary(x)` cast, and `for(d, v)` (alphabetical key order) are supported. Replaces linear scans over arrays of records/objects for keyed lookups. See test_dictionary / PASS39 / ERR27.
* `input(prompt)`: writes an optional prompt and returns the console line as a string. Reads through the host-replaceable Pascal hook `SardBuiltins.SardInputFunc`, defaulted to a raw UTF-8 line reader (`SardSupport.ReadInputLine`) when `IsConsole` is true; embedded hosts (games) can install an emulated reader. Without a reader the call raises a catchable error.
* Lexical scoping (R-01): reads walk outward through the parent chain; writes walk outward to the *nearest existing* binding, and only a completely new name becomes a block-local. Plain calls frame onto the callable's *defining* scope; method calls (`obj.m()`) frame onto the *receiver* so `this` and member access work. See `GRAMMAR.md §7.4`, `doc/global.md`, PASS43 / ERR28.
* Strict undefined reads + `?` safe operator (R-02): reading an undefined identifier raises a catchable `Unknown identifier: <name>` — undefined names are never auto-created (no more root pollution). Prefix `?` makes a read or call safe: `?x` yields `none` for an undefined name, and `?f()` yields `none` *without calling* when the callee is `none`/non-callable; a real value passes through and a callable body runs with safety off, so `?` guards only the read/call site. A name that is defined-but-`none` reads fine. See `GRAMMAR.md §7.2`, PASS45 / ERR30 / ERR31.
* Pascal-style implicit `self` (R-36): inside a method, a bare-name call that names one of the receiver's members frames onto the receiver, so sibling methods and fields resolve against the instance without `this.` (`this.method()` works identically; a non-member bare name resolves normally). Object arguments stay by value (the `=` deep-copy semantics; `@` shares). See `GRAMMAR.md §7.4`, PASS46.

## TODO

* (scripting round complete — next: engine/demos work or new feature list)

## Later - external addon (kept out of core for sandboxing)

* File I/O for scripts (read/write/lines, JSON) - host addon, not built in