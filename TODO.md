--* Ignore _ in numbers
--* Default param value `foo:(x, y=10){...}`
--* Type casting string(x) , integer(s)
--* Open parameters `foo:(o...) {...}`
--* length `len(a)` or `len(s)`
--* loop `loop(10) {...}`
--* for,in `for(x, a){...}`
--* loop without () or with empty (), endless loop, should break using `break`
--* Date type `0t20261019`
--* Add null value/type like in python
--* exit(value)
--* Sleep(ms)
--* Clock
--* Add Now()
--* Math functons (Round, Abs, Min, Max, Sin, Cos, Tan)
--* Preprocessor regions `{? ?}` and curly comments `{* *}` (lexer skips them; see test_preprocessor / PASS24)

* Date operators Print(0t2026_10_10 - 0t2026_10_11)
* Functions in core (Timestamp: Integer, Time, Format)
* Compare = is compare type and value like === in js
* # as color and leave it as consts, maybe or extend class

* constructors, destructors
* Named params
* Overloaded params
* Namespace, extend namespace
* Inherited object/extend

* Continue implemented for `while`, `loop`, and `for`.
* ERR demos that run clean (exit 0): ERR04 (`+ 2` on its own line is a valid unary-plus statement), ERR11 (the erroring lines are commented out), ERR13 (strict `x : integer` does not reject `"test"` — fix runtime type enforcement or the demo). ERR10 is valid by design (shadowing non-reserved built-ins).

* Graph rebuilt after `.graphifyignore` exclusions; generated ANTLR and backup hubs are gone.
* Interpreter split complete: see `doc/interpreter-modules.md`.
