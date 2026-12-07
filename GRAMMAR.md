# Sard Script Language — Complete Grammar & Reference

> Version: 1.0  
> Normative grammar: [`grammar.ebnf`](grammar.ebnf). This document is the annotated reference (prose, examples, rationale); the implementation of record is the Pascal code under `src/`.

---

## 1. Introduction

Sard is a prototype-based, expression-oriented scripting language where **everything is an object** — including variables, control structures, and even the language constructs themselves. **Symbol-based operators** (`+`, `-`, `*`, `/`, etc.) are syntactic primitives with fixed precedence, while **named operators** (`mod`, `and`, `or`, `not`) are built-in words recognised by the lexer and implemented by the runtime. Constructs like `if` resolve to built-in objects at runtime.

Key characteristics:
- **Case-insensitive** identifiers
- **Unicode-aware** lexing
- **No functions** — only callable objects
- **No global scope** — lexical parent-chain scoping
- **Blocks are expressions** — every block evaluates to a value
- **Assignment (`=`) is a statement-level construct**; in expression contexts, `=` is equality comparison
- Reserved words are limited to `true`, `false`, `none`, and built-in type names (`integer`, `number`, `string`, `boolean`, `color`, `currency`, `date`, `array`, `object`). Built-in constructs (`if`, `while`, etc.) are ordinary objects in the root scope and can be overridden or extended via addons
- **Built-in named operators** — `mod`, `and`, `or`, `not` are recognized as special tokens by the lexer and implemented by the runtime. They are **not** extensible: they cannot be shadowed by local declarations, reassigned, or overridden (see §9.9).

### Implementation Notes

For those looking to implement Sard in their own projects:

* **Can be embedded in other applications** — The Sard interpreter is designed to be embeddable. You can integrate it into host applications (written in Python, C, Rust, etc.) to provide scripting capabilities, configuration handling, or user-extensible logic.

* **Supports multi-threaded execution** — The interpreter can be compiled for use in threads, where multiple independent AST trees can be interpreted in parallel. This enables concurrent script execution without interference between contexts (each thread maintains its own scope and object tree).

---

## 2. Lexical Structure

### 2.1 Source Encoding

Source files are interpreted as **UTF-8**. Unicode characters are valid in identifiers and string literals.

### 2.2 Whitespace

Whitespace consists of spaces, tabs (`\t`), carriage returns (`\r`), and newlines (`\n`). Whitespace is insignificant **except** where it separates tokens or acts as a statement terminator.

**Statement Termination:** Newlines (`\n`) and carriage return-newline pairs (`\r\n`) act as statement terminators. This allows semicolon-free style when each statement is on its own line.

**Important:** Newlines terminate statements by default. To continue an expression across multiple lines, the line must end with an operator or opening bracket:

```sard
// INVALID - newline terminates statement before operator
x = 1
    * 2      // Parsed as: x = 1; *2; (second statement is a parse error)

// VALID - line ends with operator, expression continues
x = 1 +
    2        // Parsed as: x = 1 + 2

// VALID - expressions in parentheses can span lines
x = (1
    + 2)     // Parsed as: x = (1 + 2)
```

### 2.3 Comments

Two comment styles are supported:

```
single-line-comment  := "//" <any characters except newline>* newline
multi-line-comment   := "/*" <any characters>* "*/"
curly-comment        := "{*" <any characters>* "*}"
```

`/* ... */` and `{* ... *}` do **not** nest. The lexer must recognize `{*` (and `{?`, see §10) before a plain `{` block token.

```sard
// This is a single-line comment

/*
 * This is a multi-line comment
 * // nested comments do NOT work here
 */

{*
 * This is a curly comment
 *}
```

### 2.4 Tokens

**Digit Separators:** Numeric literals (integer, number, hexadecimal, color, and currency) may contain underscore (`_`) characters between digits. These underscores are ignored by the lexer and serve only as visual separators, as in modern languages such as Python, Java, Rust, and C#.

```sard
one_million = 1_000_000
pi = 3.14_15_92
mask = 0xFF_FF_00_00
red = #FF_00_00
price = $1_000.00
```

#### 2.4.1 Integer Literals

```
integer-literal      := digit ("_"? digit)*

digit                := [0-9]
```

Underscores (`_`) may be used as digit separators between digits to improve readability. They are ignored by the lexer and do not affect the value.

```sard
0
42
999999
1_000_000
1_000_000_000
```

#### 2.4.2 Number Literals

```
number-literal      := digit ("_"? digit)* "." digit ("_"? digit)*
```

Underscores may appear between digits in both the whole and fractional parts.

```sard
3.14
0.001
123.456
1_000.000_001
3.14_15_92
```

#### 2.4.3 Hexadecimal Literals

```
hex-literal          := "0x" hex-digit ("_"? hex-digit)*

hex-digit            := [0-9a-fA-F]
```

Underscores may appear between hex digits.

```sard
0x0
0xff
0xDEADBEEF
0x1a2b3c
0xDE_AD_BE_EF
0xFF_FF_00_00
```

#### 2.4.4 String Literals

```
string-literal       := '"' <any characters except '"'>* '"'
                        | "'" <any characters except "'">* "'"
```

Strings may span multiple lines.

**Interpolation:** a brace-enclosed expression inside a string — `"total: {price * 2}"` — is evaluated every time the string is used and replaced by its text form. Doubled braces yield one literal brace; a lone closing brace stays literal. The expression must be a valid single expression with balanced braces (empty braces are a parse error). See section 9.13.

```sard
"Hello, World!"
'multiline
string here'
```

#### 2.4.5 Escape Sequences

Escape characters are placed **outside** string literals and concatenated implicitly. An escape sequence begins with a backslash `\` and is immediately followed by one of the valid escape characters.

```sard
// These are all equivalent:
"foo" \n\r "bar"      // Escape sequences between strings
"foo\n\rbar"          // Traditional inline escapes (NOT supported - shown for comparison only)

// In C: "line1\nline2"
// In Sard: "line1" \n "line2"
x = "line1" \n "line2"  // x = "line1" + newline + "line2"
```

**Lexical Rule:** An escape sequence is tokenized as a standalone token only when:
- It appears outside of a string literal
- It starts with `\` followed immediately by a valid escape character
- It is adjacent to (or separated by whitespace from) string literals or other escape sequences

```
escape-sequence      := <backslash> ("n" | "r" | "t" | <backslash> | "0")
```

Escape sequences are standalone tokens that appear outside string literals and are concatenated with adjacent strings at the tokenization stage.

Supported escape sequences (standalone tokens):

| Escape | Value |
|--------|-------|
| `\n` | newline (`0x0A`) |
| `\r` | carriage return (`0x0D`) |
| `\t` | tab (`0x09`) |
| `\\` | backslash |
| `\0` | null byte (`0x00`) |

**String Concatenation:** The lexer combines adjacent string literals and escape tokens into a single string value at the tokenization stage. Whitespace between tokens is ignored during this concatenation.

```sard
// All of these produce the same single string token:
"Hello" \n "World"
"Hello"\n"World"
"Hello" \n\n "World"
```



#### 2.4.6 Color Literals

```
color-literal        := "#" hex-digit ("_"? hex-digit){5}
                       | "#" hex-digit ("_"? hex-digit){2}

hex-digit            := [0-9a-fA-F]
```

Stored as a DWORD (4 bytes, e.g., `0x00FF5733`).

The 3-digit shorthand format (like CSS) expands by doubling each digit: `#abc` → `#aabbcc`.

Underscores may appear between hex digits.

```sard
#ff5733      // 6-digit format
#000000      // 6-digit format
#FFFFFF      // 6-digit format
#fff         // 3-digit shorthand → #ffffff
#f0f         // 3-digit shorthand → #ff00ff
#abc         // 3-digit shorthand → #aabbcc
#ff_57_33    // 6-digit format with separators
#f_f_f       // 3-digit shorthand with separators → #ffffff
```

#### 2.4.7 Currency Literals

```
currency-literal     := "$" digit ("_"? digit)* ("." fractional-digits)?

fractional-digits    := digit ("_"? digit){0,5}

digit                := [0-9]
```

Currency literals represent fixed-point decimal values with 6 fractional digits, stored internally as a signed 64-bit integer (similar to Pascal's `Currency` type or `DECIMAL(16, 6)`). The `$` prefix denotes the currency type. Values are stored as integer number of units × 10^6 (1,000,000 = 1.0).

Underscores may appear between digits in both the whole and fractional parts.

```sard
x = $100                // 100.000000
price = $99.99          // 99.990000
tax = $12.3456          // 12.345600
fraction = $0.000001    // 0.000001 (smallest unit)
salary = $1_000_000     // 1000000.000000
micro = $0.000_001      // 0.000001
```

**Precision:** Currency values support up to 6 decimal places. The lexer rejects literals with more than 6 fractional digits. Operations on currency values maintain precision by using 64-bit integer arithmetic internally.

#### 2.4.8 Date Literals

```
date-literal         := "0t" date-digit ("_"? date-digit){7,13}

date-digit           := [0-9]
```

Date literals represent a calendar date and optional time, stored internally as a `date` value (TDateTime). The literal begins with the prefix `0t` followed by digits in `YYYYMMDDHHNNSS` order. The shortest form is eight digits (`YYYYMMDD`) representing midnight on that date. Longer forms append the hour (`YYYYMMDDHH`), minute (`YYYYMMDDHHNN`), or second (`YYYYMMDDHHNNSS`). Underscores may be used as separators between digits and are entirely optional; after stripping underscores the literal must contain 8, 10, 12, or 14 digits.

```sard
d = 0t1971_10_19            // Valid date only
print(d)                    // 1971-10-19 00:00:00

d = 0t1971_10_19_03         // Valid date and hour
print(d)                    // 1971-10-19 03:00:00

d = 0t1971_10_19_03_35      // Valid date, hour and minutes
print(d)                    // 1971-10-19 03:35:00

d = 0t1971_10_19_03_35_52   // Valid date and time with seconds
print(d)                    // 1971-10-19 03:35:52

d : date = 0t19711019       // 1971-10-19 00:00:00
d = 0t19711019033552        // 1971-10-19 03:35:52
print(d == date)            // true
```

The lexer validates the date and time and raises an error for invalid dates such as `0t20211301` or `0t20210229` on non-leap years, and for invalid times such as `0t1971_10_19_25` or `0t1971_10_19_03_75`.

#### 2.4.9 None Literal

```
none-literal         := "none" | "None" | "NONE"
```

The `none` literal represents the absence of a value, equivalent to Python's `None`. It is a reserved word and is case-insensitive. Internally it is stored as the null value (`vkNull`).

```sard
x = none
print(x)                    // none
print(x == none)            // true

// none is falsy, like Python None
if (none) {
    print("yes")
} else {
    print("no")             // prints "no"
}

// Default values and omitted arguments are none
foo : (a) {
    print(a == none)        // true when called as foo()
}
foo()
```

### 2.5 Identifiers

```
letter               := [a-zA-Z]

digit                := [0-9]

identifier           := identifier-start identifier-continue*

identifier-start     := letter | "_" | unicode-letter
                        | unicode-number-letter | unicode-other-letter

identifier-continue  := identifier-start | digit
                        | unicode-mark-nonspacing | unicode-mark-spacing-combining
                        | unicode-number-decimal | unicode-punctuation-connector
```

**Unicode Categories Used:**
- **Start characters**: Lu (uppercase), Ll (lowercase), Lt (titlecase), Lm (modifier), Lo (other), Nl (number letter) - same as UAX #31 (Unicode Standard Annex #31)
- **Continue characters**: Start characters + Mn (nonspacing mark), Mc (spacing combining mark), Nd (decimal number), Pc (connector punctuation)

**Rules:**
- Identifiers are case-insensitive internally (stored in lowercase; non-ASCII names use Unicode case folding)
- Reserved words: `true`, `false`, `none`, and built-in type names (`integer`, `number`, `string`, `boolean`, `color`, `currency`, `date`, `array`, `object`)
- Words like `if`, `while` are **built-in root-scope objects**, not keywords. They can be shadowed by local declarations or replaced via addons, though this is not recommended for readability.
- Named operators (`mod`, `and`, `or`, `not`) are **built-in keyword tokens** recognised by the lexer and implemented by the runtime. Unlike the built-in objects above, they are **not** shadowable, reassignable, or extensible (see §9.9).

**Examples:**
```sard
foo
my_var
CamelCase
camelcase   // same as above
_underscore
_private   // convention: leading underscore for private

// Unicode examples (all valid)
mañana      // ñ - Ll (lowercase letter)
你好世界     // CJK Unified Ideographs - Lo (other letter)
Φυσική     // Greek - Lu/Ll (Greek letters)

// Valid: combining marks after start
mañana      // n + combining tilde (U+0303)

// Invalid: cannot start with digit or combining mark
123abc      // ERROR: starts with digit
̃name        // ERROR: starts with combining mark
```

**Implementation Note:** Follow [UAX #31 - Unicode Identifier and Pattern Syntax](https://unicode.org/reports/tr31/) for identifier parsing. This ensures compatibility with international text and proper handling of Unicode normalization.

### 2.6 Qualified Identifiers

```
qualified-identifier := identifier ("." identifier)*
```

```sard
point.x
my.object.deep.value
```

### 2.7 Operators and Punctuation

| Token | Symbol(s) |
|-------|-----------|
| Assignment (statement) / Equality (expression) / Block return | `=` |
| Colon | `:` |
| Semicolon | `;` |
| Comma | `,` |
| Dot | `.` |
| Type-Check | `==` |
| Less-Greater | `<>` |
| Bang-Equals | `!=` |
| Less | `<` |
| Greater | `>` |
| Less-Equals | `<=` |
| Greater-Equals | `>=` |
| Plus | `+` |
| Minus | `-` |
| Star | `*` |
| Slash | `/` |
| Caret | `^` |
| Percent (postfix) | `%` |
| Modulo | `mod` |
| Ampersand | `&` |
| Bar | `\|` |
| And | `and` |
| Or | `or` |
| Not | `not` |
| Bang | `!` |
| Tilde | `~` |
| Tilde-Tilde | `~~` |
| Increment | `++` |
| Decrement | `--` |
| Plus-Equals | `+=` |
| Minus-Equals | `-=` |
| LParen | `(` |
| RParen | `)` |
| LBrace | `{` |
| RBrace | `}` |
| LBracket | `[` |
| RBracket | `]` |

> **Note:** Symbol-based operators (`+`, `-`, `*`, `/`, `%`, `&`, `|`, etc.) are syntactic primitives with fixed precedence tables and cannot be changed at runtime. Named operators (`mod`, `and`, `or`, `not`) are also parsed as fixed-precedence keyword tokens and implemented by the runtime; they cannot be redefined, overridden, or extended (see §9.9). The `mod` operator has multiplicative precedence (same as `*` and `/`) for mathematical consistency.

---

## 3. Type System

Sard supports **gradual typing**: leave a value untyped and it stays dynamic, or declare a type and the runtime enforces it. Enforcement applies to **typed variables** (§3.1) and, since the types became load-bearing, to **declared callable parameter and return types** (§3.1, "Callable Objects"):

- **Untyped variables** (`x = 10`): Dynamically typed — can hold any type and change types freely
- **Typed variables** (`x : integer = 10`): Strictly typed — the variable maintains its declared type throughout its lifetime
- **Untyped callables** (`f : (x) { ... }`): Parameters and return value stay dynamic
- **Typed callables** (`f : integer (n: integer) { ... }`): Parameter and return types are coerced/checked at call time

### 3.1 Type Annotations and Enforcement

When a variable is declared with a type annotation (`identifier : type`), the runtime enforces type safety:

1. **Type Constraint**: The variable can only hold values compatible with its declared type
2. **Auto-casting**: The interpreter attempts to auto-cast assigned values to the declared type
3. **Type Change Prohibited**: Assigning a value of incompatible type that cannot be auto-cast results in a runtime error

**Examples:**
```sard
// Untyped - can change types freely
x = 10          // x is integer
x = "test"      // valid - x becomes string
x = 3.14        // valid - x becomes number

// Typed - strict type enforcement
y : integer = 10    // y is strictly integer
y = 20              // valid - same type
y = "test"          // ERROR: cannot convert "test" to integer
y = "30"            // valid - auto-cast: "30" -> 30, y = 30
y = "abc"           // ERROR: cannot convert "abc" to integer (no valid conversion)

// Auto-cast examples
price : number = 100      // valid: integer -> number (100.0)
count : integer = 9.9      // valid: number -> integer (9, truncated)
flag : boolean = 1         // valid: integer -> boolean (true, non-zero = true)
```

**Callable Objects:** Callable parameters may include optional type annotations (`name : type`), and callable declarations may include an optional return type before the parameter list (`name : type (params) { ... }`). **These annotations are enforced at runtime**, using the same coercion rules as typed variables (§3.1):

- **Parameters**: when a declared parameter type is present, each argument is coerced to that type before the body runs. A compatible value is converted (e.g. `n: integer` receiving `3.14` truncates to `3`; `"41"` converts to `41`); a value that cannot be converted raises the catchable error `Cannot convert <kind> to <type>` (or `Cannot convert string '<s>' to <type>`). Composite types (`array`, `object`, `dictionary`) require a kind match.
- **Return type**: when a declared return type is present, the body's result is coerced to that type before it is handed to the caller; a non-convertible result raises the catchable error `Return type mismatch: expected <type>, got <kind>`.
- **Untyped**: if no type annotation is provided (empty parameter type, or no return type), the parameter or return value remains dynamically typed — exactly as before. Untyped callables are unaffected by this enforcement.

```sard
count : integer (n: integer) { = n }
count(3.14)        // 3  (float coerced to integer)
count("41")        // 41 (numeric string coerced)
count("World")     // ERROR: Cannot convert string 'World' to integer

getNumber : number () { = 42 }
getNumber()        // 42 (integer coerced to number)

getInt : integer () { = [1, 2, 3] }
getInt()           // ERROR: Cannot convert array to integer

dyn : (x) { = x }  // untyped: stays dynamic
dyn("anything")    // fine
```

Type annotations also participate in **overload dispatch**: when several callables share a name, the candidate whose declared parameter types best match the argument kinds is preferred (§8.x overloads). Enforcement and dispatch are independent — dispatch *picks* the overload, enforcement then *checks/coerces* the chosen one's types.

### 3.2 Type Expressions

```
type                 := identifier ("." identifier)*
```

```sard
x : integer;
y : my_module.point;
```

### 3.3 Core Types (Built-in)

| Type | Description | Example Literals |
|------|-------------|------------------|
| `integer` | Signed integer | `42`, `0` |
| `number` | Floating-point | `3.14`, `0.5` |
| `string` | Unicode string | `"hello"` |
| `boolean` | Boolean value | `true`, `false` (built-in objects, not literals) |
| `color` | RGB color value (DWORD 4 bytes) | `#ff0000` |
| `currency` | Fixed-point decimal (64-bit, 6 fractional digits) | `$100`, `$99.99` |
| `date` | Date/time value | `0t19711019`, `0t1971_10_19`, `0t1971_10_19_03_35_52`, `now()` |
| `array` | Ordered collection | `[1, 2, 3]` |
| `dictionary` | String-keyed hash collection | `["a": 1, "b": 2]`, `dict()` |
| `object` | User-defined object | `~my_proto` |

### 3.4 Type Casting

Sard supports **Pascal-style type casting** using built-in type names as cast operators:

```
type-cast            := type-name "(" expression ")"

type-name            := "integer" | "number" | "string" | "boolean"
                        | "color" | "currency" | "date" | "array"
                        | "dictionary" | "object"
```

A type-cast expression converts the value of the inner expression to the named type. Type casts are parsed as **primary expressions** and can appear anywhere a primary expression is allowed, including nested casts and arbitrary expressions.

**Supported conversions** follow the same rules as typed-variable auto-casting (see §3.1):

| From | To | Result |
|------|-----|--------|
| `number` | `integer` | Truncated toward zero (`integer(3.14)` → `3`) |
| `string` | `integer` | Parsed as integer (`integer("42")` → `42`) |
| `boolean` | `integer` | `true` → `1`, `false` → `0` |
| `integer` / `string` | `number` | Converted to floating-point |
| any | `string` | Human-readable string form |
| any | `boolean` | Truthiness test (`0`, `none`, `""` → `false`; others → `true`) |
| `integer` / `number` | `currency` | Fixed-point currency value |
| `integer` | `color` | RGB value (`color(255)` → `#0000FF`) |
| `array` | `array` | Copy of the array |
| `dictionary` | `dictionary` | Copy of the dictionary |
| `object` | `object` | Copy of the object |

```sard
i = integer(3.14)              // 3
n = number("42")               // 42.0
s = string(42)                 // "42"
b = boolean(1)                 // true
c = color(255)                 // #0000FF
m = currency(3.14)             // 3.140000

// In expressions and nested
result = integer(string(42)) + 1   // 43
```

Invalid conversions raise a runtime error:

```sard
x = integer("hello")           // ERROR: cannot convert "hello" to integer
```

> **Note:** Type names are reserved words in Sard. A type-name followed immediately by `(` is always parsed as a type cast, not as a callable invocation. This is consistent with Pascal's cast syntax (`Integer(X)`), not a function call.

---

## 4. Expressions

### 4.1 Literal Expressions

```
literal              := integer-literal
                         | number-literal
                         | hex-literal
                         | string-literal
                         | color-literal
                         | currency-literal
                         | date-literal
                         | none-literal
```

### 4.2 Identifier Expressions

```
identifier-expression := identifier
                        | qualified-identifier
```

### 4.3 Parenthesized Expressions

```
parenthesized-expression := "(" expression ")"
```

```sard
result = (a + b) * c;
```

### 4.4 Binary Expressions

```
binary-expression    := expression operator expression

operator             := "+" | "-" | "*" | "/" | "^" | "mod"
                       | "=" | "<>" | "!="
                       | "<" | ">" | "<=" | ">="
                       | "&" | "and" | "|" | "or"
                       | "=="                    (* type comparison, not value *)
```

Most binary operators are **left-associative** (see the precedence table below for exceptions like `^`). Comparison operators support **chaining** like Python — `a < b < c` forms a flat chain (see grammar note below), **not** a left-associative binary tree. Assignment is **right-associative** in the sense that `a = b = c` assigns the result of the comparison `(b = c)` to `a`.

Precedence (high to low):

1. `^`                                           (* power - right-associative *)
2. `*`, `/`, `mod`
3. `+`, `-`
4. `==`                                          (* type comparison, does NOT chain *)
5. `=`, `<>`, `!=`, `<`, `>`, `<=`, `>=`         (* chaining supported for value comparisons *)
6. `&`, `and`
7. `|`, `or`

```sard
a + b * c       // parsed as a + (b * c)
a - b - c       // parsed as (a - b) - c
a = b + c       // parsed as a = (b + c)   // value comparison in expression context
```

**Comparison Chaining (Python-style):** When multiple comparison operators are used in sequence within an **expression context**, they are evaluated as a chained comparison. Chained comparisons are transformed during semantic analysis into the logical AND of all individual comparisons with the middle operand shared:

```sard
// Chained comparisons (like Python) - ONLY in expression contexts
if (a < b < c) {        // semantically equivalent to (a < b) and (b < c)
    print("in range")
}
if (0 <= x < 100) {      // true if x is between 0 (inclusive) and 100 (exclusive)
    print("valid index")
}

// Result variable captures chained comparison result
all_equal = (a = b = c)   // semantically equivalent to (a = b) and (b = c)
```

**Important:** Chaining only works in **expression contexts** (inside parentheses, conditions, or as right-hand sides). At the statement level, the first `=` is parsed as **assignment**, not comparison:

```sard
// At statement level: first = is assignment, second = is comparison
a = b = c       // Parsed as: a = (b = c) - assigns boolean result of (b == c) to a
                // NOT chaining! b = c is comparison (b == c), not assignment to b

// Use explicit parentheses for chaining at statement level:
result = (a = b = c)      // Valid: chains in expression context, assigns to result
// Or use explicit and:
result = (a = b) and (b = c)
```

**Note on Right-Associativity in Assignment:** The assignment statement `a = b = c` is parsed with **right-associative semantics** as `a = (b = c)`. This is because the first `=` at statement level is assignment (left-associative would imply `(a = b) = c`, which makes no sense since `a = b` returns no value for assignment).

**Grammar Note:** The EBNF captures comparison chains as a flat sequence — `a < b < c` is parsed as a list of `[a, <, b, <, c]`, NOT as a left-associative binary tree `((a < b) < c)`. The semantic analyzer expands the flat chain into `(a < b) and (b < c)`. This follows Python's approach: the comparisons are never reduced as binary operations; instead each adjacent pair becomes a condition, and the full chain is the logical AND of all conditions.

**Note:** `=` is **value comparison** when it appears inside an expression (e.g., inside parentheses, as an operand, or in a condition). It is **assignment** only at the statement level (see Assignment Statement).

**Type Comparison (`==`):** The `==` operator checks if a value is of a **specific type** (like Pascal's `is` operator), not if two values are equal. It sits at precedence level 4 (between additive and value comparison operators), allowing natural expressions like `x == integer` without parentheses. **Type comparison does NOT chain** - attempting to chain (e.g., `x == integer == boolean`) is invalid; use `or` for multiple type checks.

> **Note:** Unlike C-style languages where `==` means equality, Sard uses `==` for **type checking** (Pascal-style). This is intentional and may differ from expectations if you're coming from C, Java, or JavaScript. Use `=` for value equality comparisons.

```sard
// Value comparison (=)
result = (x = 5)           // true if x equals 5

// Type comparison (==)
is_int = (x == integer)    // true if x is an integer type
is_string = (x == string)  // true if x is a string type
is_bool = (x == boolean)   // true if x is a boolean type

// Multiple type checks (type comparison does NOT chain)
is_number = (x == integer) or (x == number)   // true if x is integer OR x is number
```

### 4.5 Unary Expressions

```
unary                := "-" unary
                        | "+" unary
                        | "!" unary
                        | "not" unary
                        | "++" lvalue
                        | "--" lvalue
                        | postfix
```

The unary operators `-`, `+`, `!`, and `not` are right-associative and have the same precedence level. Pre-increment `++` and pre-decrement `--` also share this precedence level but require an `lvalue` operand (identifier with optional member/index access), not any unary expression.

**Operator Resolution:**
- `++` and `--` require an **lvalue** operand (identifier, member access, or array index)
- `-`, `+`, `!`, `not` operate on any unary expression (allowing nesting like `+ -x` or `- -5`)

```sard
-negative
+positive
!flag
++x      // pre-increment: increment then return new value
--y      // pre-decrement: decrement then return new value
not valid  // named operator NOT
!valid     // symbol operator NOT (same precedence)
- -5       // double negation: -(-5) = 5

// NOT valid:
// --5      // ERROR: 5 is not an lvalue
// ++(x)    // ERROR: (x) is an expression, not an lvalue
```

### 4.6 Object Construction

```
object-construction := "~" identifier
                      | "~~" identifier
                      | "@" expression
```

- `~Proto` — creates a new instance with `Proto` as its prototype; every member of the whole prototype chain is copied onto the instance (nearest definition wins), and `ctor` (8.6) runs. Members are looked up in the prototype chain.
- `~~Proto` — creates a new instance the same way: the whole chain's members are copied onto it (it does not share state with `Proto`), and `ctor` runs.
- `@expr` — creates a **reference** to an existing object or variable (both point to the same value/object).

```sard
point : {
    x : integer = 0;
    y : integer = 0;
}

p1 = ~point;       // new instance, prototype = point
p2 = ~~point;      // new instance, whole chain copied onto it
p3 = @p1;          // reference - p3 and p1 are the same object

// Reading from p1 - inherits from prototype
print(p1.x);        // 0 (from point)

// Writing to p1 - creates shadowing property on p1
p1.x = 10;
print(p1.x);        // 10 (shadowed on p1)
print(point.x);     // 0 (unchanged - prototype not modified!)
print(p2.x);        // 0 (copied, unaffected)
print(p3.x);        // 10 (same object as p1)

// Modifying p3 affects p1 (they are the same object)
p3.x = 99;
print(p1.x);        // 99
```

### 4.7 Postfix and Call Expressions

```
postfix              := primary (postfix-link)*

postfix-link         := postfix-access
                        | postfix-call
                        | block
                        | postfix-final

postfix-access       := "." identifier
                        | "[" expression "]"

postfix-call         := argument-list block?
                        | named-block

postfix-final        := "%"
                        | "++" | "--"

argument-list        := "(" (argument ("," argument)*)? ")"
argument             := named-argument
                        | expression?
named-argument       := identifier ":" expression

named-block          := identifier argument-list? block
```

Functions are callable objects. They can accept:
- An argument list: `func()` or `func(a, b)`
- An argument list with omitted arguments: `func(, b)` uses the declared default value (or `none` if none)
- Named arguments: `func(b: 2, a: 1)` (see below)
- Named blocks (`identifier block`): `if (cond) { } else { }`

**Named Arguments:**

An argument may be written `name: expression` to fill the parameter with
that name. Rules:

- Positional arguments must all come before the first named argument;
  `func(a: 1, 2)` is an error.
- A name must match a declared parameter (`Unknown parameter` error),
  and a parameter may be filled only once (`Duplicate argument` error).
- Parameters left unfilled use their declared default value, otherwise `none`.
- An open (`name...`) parameter cannot be passed by name.
- Built-in objects do not accept named arguments (their parameters are
  positional by contract).

```sard
greet : (name, greeting = "Hello") {
    = greeting + ", " + name
}
print(greet(name: "Zed"))                  // Hello, Zed
print(greet("Zed", greeting: "Hi"))        // Hi, Zed
print(greet(greeting: "Hey", name: "Ann")) // Hey, Ann
```

**Postfix Chain Rules:**
- `postfix-access` (member/index) and `postfix-call` (argument list with optional block, or named block) are non-terminal links — further postfix operations may follow.
- `postfix-final` (`%`, `++`, `--`) are **terminal operations** — no further postfix links may follow them.
- `block` as a postfix link is non-terminal if followed by a named block continuation (`else`, `catch`, `finally`). Newlines between the closing `}` and a continuation keyword are ignored; any other identifier after a `}` starts a new statement.
- At most one `argument-list` is allowed per postfix chain (no call chaining like `func()()`).
- Named blocks can only follow an `argument-list`, an anonymous `block`, or another named block (enforced semantically, not by EBNF). The named block keyword and its opening `{` may be separated by newlines.

**Calling with No Arguments:** Callable objects with no arguments can be called with or without parentheses, like in Pascal. When a parameterless callable is used as a value, it is automatically invoked. Parentheses are therefore optional for parameterless callables, both in statements and in expressions.

```
implicit-call        := identifier    (* resolved to parameterless callable → implicit invocation *)
```

```sard
// Both are valid for parameterless callables:
greet;        // Call without parentheses (natural syntax, implicit invocation)
greet();      // Call with empty parentheses (also valid)

// In expressions, the callable is also invoked automatically:
message = greet           // message = "Hello"
print(greet)              // prints the result of calling greet

// Member access uses the object itself, so the callable is not invoked:
print(greet.length)       // access a member of the greet object, if any
```

A callable is only auto-invoked when it is used as a value. When it appears as the base of a member access (`obj.member`) or index access (`arr[i]`), it is treated as the underlying object so that members and elements can be reached.

**Block Rules:**
- Anonymous blocks are permitted directly after a callable expression: `func { body }` passes the block as an argument to the callable
- Named blocks can have an optional argument list: `myname { }` or `myname(n) { }`
- Named blocks are only valid when they follow:
  - An argument list: `if (cond) { ... } else { ... }`
  - An anonymous block (which follows an argument list): `if (cond) { ... } else { ... }`
  - Another named block (chaining)
  - A bare callee expression as the first postfix link — `namespace utils { ... }`, `extend utils { ... }` (the namespace builtins, section 6.1); the block must open on the same line as the name
- Newlines are ignored around the continuation keywords `else`, `catch`, and `finally`: they may appear before the keyword (after the previous block's `}`) and between the keyword and its opening `{`. Other named blocks must start on the same line as the construct they follow.

**`else if` Chains:**

`if` supports chained alternatives using `else if`. Each `else if` provides its own condition and body. Conditions are evaluated in order, and the first body whose condition is true is executed. A final `else` block may follow the chain and runs only when none of the preceding conditions were true.

```sard
if (score >= 90) {
    print("Grade: A")
} else if (score >= 80) {
    print("Grade: B")
} else if (score >= 70) {
    print("Grade: C")
} else {
    print("Grade: D or F")
}
```

Syntactically, `else if` is a special named-block form: the keyword `else` is immediately followed by the identifier `if`, an argument-list with the condition, and a body block. The parser treats the whole `else if (cond) { ... }` sequence as a single continuation of the preceding `if` call. Newlines may appear before each `else`/`else if` keyword and between the keyword and its opening `{`.

**No Call Chaining:** Call expressions cannot be chained. The following are invalid:
```sard
func()()       // ERROR: cannot call result of call
func()()()     // ERROR: triple call chaining
obj.method()() // ERROR: cannot chain calls
```

**Invalid Usage (Semantic Error):**
```sard
obj.method else { print("error") };  // ERROR: named block after member access (not a call)
```

The parser syntactically recognizes `else { ... }` but rejects it semantically because it follows member access (`.method`) rather than a call chain.

```sard
// Arguments only
print("hello");

// Block form
while (count < 10) {
    print("loop");
    count++;
}

// Arguments and blocks
if (x > 0) {
    print("positive");
} else {
    print("non-positive");
};

// `else` (and its opening brace) may start on a new line
if (score >= 90)
{
    print("yes");
}
else
{
    print("no");
}
```

### 4.8 Array Literals

```
array-literal        := "[" (expression ("," expression)*)? "]"
```

```sard
empty = [];
nums = [1, 2, 3, 4];
mixed = [1, "hello", true];
```

#### Array Multiplication (Declaration with Repeated Elements)

```
array-multiplication   := "[" expression "]" "*" integer-literal
```

Arrays can be declared with multiple elements of the same value using the multiplication operator `*`. The expression inside the brackets is the initial value, and the integer literal specifies how many times to repeat it.

```sard
arr = [0] * 3      // declare with 3 elements of zeros: [0, 0, 0]
zeros = [0] * 10   // array of 10 zeros
ones = [1] * 5     // array of 5 ones: [1, 1, 1, 1, 1]
fives = [5] * 4    // array of 4 fives: [5, 5, 5, 5]
strs = [""] * 3    // array of 3 empty strings: ["", "", ""]
```

#### Array Addition (Appending Elements)

```
array-addition         := expression "+" "[" (expression ("," expression)*)? "]"
array-compound-add   := lvalue "+=" array-literal
```

Arrays can be appended to using the `+` operator or `+=` compound assignment. When an array is added to another array, the elements from the right-hand array are appended to the left-hand array, creating a new array with the combined elements.

```sard
arr = []
arr = arr + [10]     // arr is now [10]
arr += [20]          // arr is now [10, 20] using compound assignment
arr = arr + [30, 40] // arr is now [10, 20, 30, 40]

// Can also combine array multiplication with addition
base = [0] * 3       // [0, 0, 0]
extended = base + [1, 2]  // [0, 0, 0, 1, 2]
```

**Important Notes:**
- Array addition creates a **new array** with the combined elements (Sard arrays are immutable in this operation)
- The original array is not modified; a new array is returned
- `+=` works as syntactic sugar for `arr = arr + [...]`
- Both operands can be variables or array literals

#### Dictionary Literals

```
dictionary-literal   := "[" dictionary-entry ("," dictionary-entry)* "]"
                        | "[:" "]"
dictionary-entry     := expression ":" expression
```

A literal is distinguished from an array literal by the `:` after the first
element. Every key must evaluate to a string (a catchable error otherwise), and
keys are folded to lowercase both when stored and when looked up, so dictionary
names are **case-insensitive** like all other identifiers. Repeated keys replace
earlier values. `dict()` creates an empty dictionary; `[:]` is the literal
spelling of the same empty dictionary.

```sard
scores = ["Alice": 10, "Bob": 20]
print(scores["alice"])       // 10 — case-insensitive key
scores["CAROL"] = 30
empty = dict()
```

### 4.9 Array Indexing

```
array-index          := postfix "[" expression "]"
```

```sard
nums = [10, 20, 30];
first = nums[0];       // 10
nums[1] = 99;          // update element
```

The same syntax indexes dictionaries, except the index expression must be a
string key. Reading a missing key yields `none`; assigning to a key creates or
replaces the entry. Arrays use integer indices and raise an error when the index
is out of bounds.

> **Note:** `postfix` is the non-terminal from the EBNF summary that includes `primary` followed by any chain of member access, index, call, or block links (see Section 4.7).

### 4.10 Block Expressions

```
block                := "{" block-body "}"

block-body           := statement*
```

Blocks can appear anywhere an expression is expected. They create a new child scope and evaluate to the value of the last statement:
- If the last statement is an expression statement (e.g., `x + 1` or `foo()`), the block evaluates to that expression's value
- If the last statement is a return statement (`= expr;`), the block evaluates to the returned value
- Empty blocks or blocks ending with declaration/assignment statements evaluate to `none`

```sard
result = {
    temp = x + y;
    temp * 2;      // Block evaluates to expression value
};

value = {
    temp = x + y;
    = temp * 2;    // Block evaluates to return value
};

empty = {}         // Evaluates to null
```

### 4.11 Postfix Operators

#### Increment and Decrement

```
postfix-inc-dec      := "++" | "--"
```

`++` and `--` are available as **postfix** operators (terminal operations in the postfix chain):

```sard
x = 5;
old = x++;    // old = 5, x = 6
y = 10;
old2 = y--;   // old2 = 10, y = 9
```

**Note:** Prefix and postfix forms have different return semantics:
- `++x` / `--x` — prefix: mutate first, then return the **new** value
- `x++` / `x--` — postfix: return the **old** value first, then mutate

Both forms operate on an lvalue operand (identifier with optional member access and/or array indexing). If the variable does not exist, it is created with an initial value of 0 before the increment/decrement operation.

#### Percent

```
postfix-percent      := "%"
```

The `%` postfix operator behaves like an **accountant calculator**: it divides the operand by 100, making percentage calculations read naturally for financial computations. It is a **terminal operation** — once applied, no further postfix links may follow (see Terminal Operation Rule below).

**Standard Behavior (Standard Precedence):**

```sard
rate = 50%;            // 0.5
rate = 15%;            // 0.15
tax = 100 * 20%;       // 20 (20% of 100 = 100 * 0.2)
price = 50 * 110%;     // 55 (50 * 1.1)
discount = 200 * 75%;  // 150 (200 * 0.75)
```

**Accountant Calculator Mode (Special + and - Handling):**

When `%` appears as the **immediate right operand** of `+` or `-` at the **top level of an expression statement**, the percentage is calculated **relative to the left operand**:

```sard
// Markup: Add X% of base value
value = 100 + 50%;     // 150 (100 + 50% of 100 = 100 + 100*0.5)
value = 200 + 10%;     // 220 (200 + 10% of 200 = 200 + 200*0.1)

// Discount: Subtract X% of base value
value = 100 - 20%;     // 80 (100 - 20% of 100 = 100 - 100*0.2)
value = 200 - 15%;     // 170 (200 - 15% of 200 = 200 - 200*0.15)

// Complex example: standard precedence applies, then special handling at top level
total = 200 * 10 + 5%; // 2100 (200 * 10 = 2000, then add 5% of 2000 = 100)
```

**Rules for Accountant Calculator Mode:**

1. **Only at top level:** The special handling applies only to the outermost `+` or `-` operator in an expression statement, not nested expressions.
2. **Only immediate right operand:** The `%` must directly follow `+` or `-` without parentheses.

```sard
// Standard mode (inside parentheses - no special handling)
result = (100 + 50%);  // 100.5 (100 + 0.5), NOT 150

// Accountant mode (top level)
result = 100 + 50%;    // 150 (special handling active)
```

**Precedence Rule:** `%` has higher precedence than all binary operators (`*`, `/`, `+`, `-`, etc.). It binds tightly to its immediately preceding primary expression.

**Semantic Transformation Note:** The accountant calculator mode (`left + X%` computing `left + left*X/100`) is implemented as a **post-parse semantic transformation**: the parser builds the standard AST (`100 + (50%)` = `100.5`), then a simple rewrite pass transforms the pattern `(additive (+|-) multiplicative)%` at the top level of expression statements into `additive * (1 +/- X/100)`. The EBNF strictly defines `100 + 50%` as `100 + (50%)` = `100.5`, but the semantic transformer converts it to `100 + 100*0.5` = `150`.

**Important:** Unlike `++` and `--`, `%` does **not** require an lvalue operand and does not mutate its operand. It can be applied to any expression.

#### Terminal Operation Rule for `%`, `++`, `--`

The `%`, `++`, and `--` postfix operators are **terminal operations** — once applied, no further postfix links (member access, index, call, block, or another terminal operator) may follow. The EBNF encodes this loosely and relies on the parser for enforcement.

**Invalid patterns (semantic errors):**

```sard
x%[0]            // ERROR: percent then index — terminal op followed by access
x[0]%[1]         // ERROR: percent then index
x++[0]           // ERROR: increment then index
x--.foo          // ERROR: decrement then member access
x%++             // ERROR: percent then increment — terminal ops cannot chain
func()%()        // ERROR: percent then call
50%{ }           // ERROR: percent then block
```

**Valid patterns:**
```sard
rate = 50%;            // OK: percent at end
x = arr[i]++;          // OK: index access then increment (arr[i] is lvalue)
y = obj.val--;         // OK: member access then decrement
price = 100 * 20%;     // OK: percent at end of expression, no further postfix links
```

**Rationale:** These operators return scalar/primitive values (number, boolean) — not objects with members, indices, or callability. Allowing further operations would be semantically meaningless.

---

## 5. Statements

### 5.1 Declaration Statement

```
declaration          := identifier ":" declaration-body statement-term?

declaration-body     := type ("=" expression)?
                       | type? (newline* parameter-list)? newline* block?
```

Introduces a new variable or callable object. The semicolon is optional at end of line.

**Newlines in Declarations:** Newlines normally terminate statements, but in a declaration they are ignored when they appear immediately before a parameter list or a block. This allows callable declarations to span lines naturally:

```sard
object1:
{
    print("Hi1")
}

add:
(a, b)
{
    = a + b
}
```

A newline before `=` does **not** continue a variable declaration; it terminates the declaration. Use `name : type = value` on one line (or only split after the `=`).

**Forms:**
- `name : type` — declares a variable with type annotation (strictly typed)
- `name : type = value` — declares and initializes a strictly typed variable
- `name : { ... }` — declares a callable object with no parameters
- `name : (params) { ... }` — declares a callable object with parameters
- `name : type { ... }` — declares a callable with return type and no parameters
- `name : type (params) { ... }` — declares a callable with return type and parameters
- `name : proto { ... }` — declares an **object inheriting from `proto`** (section 8.8)
- `name : (params)` — declares a callable signature (parameters only, no body); serves as a forward declaration or abstract interface
- The above forms also work when a newline appears before `{` or before `(`

**Type word vs prototype:** When a block follows the word after `:` (no `=`), a built-in type name (`integer`, `number`, `string`, `boolean`, `color`, `currency`, `array`, `object`) makes it a callable return type, while any other identifier names the prototype object to inherit from — `dog : animal { ... }`. See section 8.8.

**Parameters:**

```
parameter            := identifier (":" type)? ("=" expression)?
open-parameter       := identifier "..."
parameter-list       := "(" (parameter ("," parameter)*)? ("," open-parameter)? ")"
```

Each parameter in a parameter list may optionally include a type annotation, and may optionally specify a default value. Default values are used when the corresponding argument is omitted at the call site. Untyped, typed, and defaulted parameters may be mixed freely in the same list.

**Open Parameters:**

An *open parameter* (variadic parameter) is declared by writing an identifier followed by three dots (`...`). It must be the last parameter in the list. When the callable is invoked, all remaining positional arguments are collected into an `array` value bound to the open parameter name. The elements are accessed with normal array indexing (`o[i]`).

```sard
// Open parameter only
sum : (o...) {
    = o[0] + o[1] + o[2]
}
print(sum(10, 20, 30))      // 60

// Mixed fixed and open parameters
foo : (prefix, values...) {
    = prefix + values[0]
}
print(foo("item: ", 1, 2))  // item: 1
```

An open parameter cannot have a type annotation or a default value, and no further parameters may appear after it. Passing arguments after an open parameter is not allowed.

```sard
// Untyped parameters
add : (a, b) { = a + b }

// Typed parameters
greet : (name: string) { = "Hello, " + name }

// Mixed typed and untyped
scale : (value, factor: number) { = value * factor }

// Multiple typed parameters
plot : (x: integer, y: integer) { ... }

// Typed parameters with return type
divide : number (a: number, b: number) { = a / b }

// Default parameter values
foo : (x, y = 10) { = x + y }
foo(5)              // x = 5, y defaults to 10 -> 15
foo(5, 2)           // x = 5, y = 2 -> 7

bar : (x = 5, y) { = x * y }
bar(, 10)           // x defaults to 5, y = 10 -> 50
bar(2, 10)          // x = 2, y = 10 -> 20

// Typed parameters with defaults
fmt : (value: integer, pad: string = "0") { ... }
```

Default expressions are evaluated at call time in the caller's scope, and only when the corresponding argument is omitted. An argument may be omitted by writing an empty slot before a comma, or by providing fewer arguments than parameters.

**Type Enforcement:**
When a variable is declared with a type annotation (`name : type`), the runtime enforces strict type safety:
- Assignments must be compatible with the declared type
- Auto-casting is attempted for compatible conversions
- Incompatible assignments cause runtime errors

**Untyped Variables:**
Variables declared without a type annotation (via simple assignment `name = value`) are untyped and dynamically typed. They can hold values of any type and change types freely. Note: grammatically, `name = value` is an assignment statement; the variable is created at runtime if it doesn't exist.

**Ambiguity Example:** The syntax `foo : { ... }` is syntactically ambiguous and requires disambiguation:

```sard
// Ambiguous: could be either interpretation
foo : {
    x = 1
    y = 2
}

// Interpretation A: Variable declaration with type `foo` and block initialization
//   foo : foo_type = { x = 1; y = 2 }
//   -> foo is a variable containing the block's return value

// Interpretation B: Callable declaration with no parameters
//   foo : () { x = 1; y = 2 }
//   -> foo is a callable object that can be invoked with foo()
```

**Resolution:** The grammar resolves this as **callable declaration** when a block immediately follows `:`. An `identifier : type` without a following block or parameter list is always a **variable declaration**. To declare a variable initialized with a block value, use explicit assignment syntax:

```sard
// Callable declaration (no = sign)
greet : {
    = "Hello"    // returns "Hello" when called
}
result = greet()   // result = "Hello"

// Variable declaration with block (use = sign)
value = {
    = 42         // immediately executes, value = 42
}

// With explicit type annotation for variable
data : object = {
    x = 1
    y = 2
    = this       // returns the object
}
```

```sard
// Variable declarations
x : integer
y : integer = 10
name : string = "Sard";

// Callable declarations (must use colon)
counter : {
    value : integer = 0
    inc : () {
        value = value + 1
        = value
    }
}

add : (a, b) {
    = a + b
}

// Immediate execution using assignment
myobject = {
    print("executing now")
    = 42
}
```

**Note:**
- `identifier : { ... }` — declares an object without executing; call later with `identifier()`
- `identifier : (params) { ... }` — declares with parameters; call later with `identifier(args)`
- `identifier : (params)` — declares a callable signature with no body (forward declaration); definition must be provided elsewhere
- `identifier = { ... }` — assigns block result to identifier (immediate execution)

**Declaration Ambiguity Resolution:** When a block follows a colon (`:`), it is **always** interpreted as a callable declaration, not a variable declaration with block initialization. To create a variable initialized with a block result, you **must** use the `=` assignment syntax, which immediately executes the block and stores its return value.

### 5.2 Empty Statement

```
empty-statement      := (";" | newline)+
```

Empty statements (consecutive semicolons or newlines) are valid but have no effect. They can be used for visual separation in code.

```sard
x = 1;;   // two semicolons - one empty statement

y = 2;   // newline acts as terminator
```

---

### 5.3 Assignment Statement

```
assignment           := lvalue "=" expression statement-term
                        | lvalue "+=" expression statement-term
                        | lvalue "-=" expression statement-term

lvalue               := lvalue-primary (lvalue-suffix)*
lvalue-primary       := identifier

lvalue-suffix        := "." identifier
                       | "[" expression "]"
```

**Note:** `lvalue` is an identifier (with optional member access and/or array indexing) that can be assigned to. Parenthesized expressions are NOT lvalues — `(x) = 5` is parsed as a comparison.

```sard
x = 42
point.x = 100
arr[0] = "first";

// Compound assignment
count = 10
count += 5       // count = 15
count -= 3       // count = 12

x = 0
x += 1           // x = 1
x -= 1           // x = 0

arr[0] += 1      // increment element
```

Assignment updates the variable in the **nearest enclosing scope** where it is defined. If not found anywhere, it creates a new variable in the current scope. The semicolon is optional at end of line.

**Assignment Target Restriction:** Assignment targets must be `lvalue` (identifier with optional member/index access). Parenthesizing the target changes it to an expression, causing `=` to be parsed as **comparison** instead of assignment:

```sard
x = 5           // Assignment: x is assigned 5
(x) = 5         // Comparison: checks if x equals 5, result is discarded
                // (x) is an expression, not an lvalue target

// For complex targets, use direct member/index access without extra parentheses:
arr[0] = 10     // Valid: array element assignment
point.x = 100   // Valid: member assignment
```

**Note:** This is intentional behavior. Parentheses create an expression context where `=` is always comparison. To use the value of a parenthesized expression in assignment, store it in a variable first:

```sard
result = (x)    // First evaluate (x), then assign to result
result = 5      // Now assign to result
```

For array values, assignment performs a **deep copy** (see Array Semantics).

**Context-Dependent Meaning of `=` (Three Meanings by Design):**

The same token `=` has **three different meanings** based on syntactic context — this is by design:

| Context | Meaning | Example |
|---------|---------|---------|
| Statement with `lvalue` LHS | **Assignment** | `x = 5;` assigns `5` to `x` |
| Expression | **Equality comparison** | `if (x = 5)` compares `x` and `5` for equality |
| Bare statement (no LHS) | **Block return** | `= result;` sets the block's return value |

The parser distinguishes based on position:
- At **statement level**, when `=` has an `lvalue` on the left side, it is **assignment**
- At **statement level**, when `=` appears alone with an expression (no left-hand side), it is a **block return statement**
- In **expressions**, `=` is always **value equality** comparison (along with `<>`, `!=`). `==` is **type comparison**.

**Prefix Inc/Dec with Comparison:** When a prefix `++` or `--` appears before an identifier, the identifier is no longer an `lvalue` at the statement level. Thus `=` becomes comparison:

```sard
// At statement level:
a = --b = c     // Parsed as: a = ((--b) = c)  // prefix dec, then comparison, then assign to a
                // NOT: a = --(b = c) -- b=c is comparison (b == c), returns boolean
                // a receives result of comparison between (b-1) and c

// Explicit grouping to clarify intent:
a = (--b) = c   // Same as above - prefix dec, comparison, assign to a
```

**Compound Assignment:** `+=` and `-=` are shorthand for addition/subtraction followed by assignment. `x += y` is semantically equivalent to `x = x + y`, and `x -= y` is equivalent to `x = x - y`. If the variable does not exist, it is created with an initial value of 0 before the operation.

### 5.4 Return Statement

```
return-statement     := "=" expression statement-term
```

Sets the block's return value. **Does NOT terminate execution** — subsequent statements continue to run. The last executed return statement determines the block's value. Use `exit(value)` to terminate the current callable or top-level block immediately (see §9.4). The semicolon is optional at end of line; return/newline acts as statement terminator.

At the statement level, a bare `= expression` (without a left-hand side) is parsed as a block return. This is unambiguous because assignment requires an `lvalue` on the left.

**Context Restriction:** A bare `=` is only valid as a direct statement within a block or at the top level of a program. It is **not valid** inside expression contexts such as:
- Within parentheses: `(= 5)` is invalid
- As a function argument: `print(= 5)` is invalid
- In conditions: `if (= 5) { ... }` is invalid

```sard
{
    x = 10
    = x * 2       // block value = 20 - valid as direct statement
    print("still running")  // this executes!
}

// Multiple returns - last one executed wins:
result = {
    = 10;        // first return, block value temporarily 10
    = 20;        // second return, block value becomes 20 (overrides)
    30;          // expression statement, value discarded
}               // result = 20 (the last executed return statement)

// Invalid usage (these will not parse):
// result = (= 5)           // ERROR: bare = inside expression
// if (= x) { ... }         // ERROR: bare = in condition
// print((= 5))             // ERROR: bare = in parentheses
```

### 5.5 Expression Statement

```
expression-statement := expression statement-term
```

Any expression can be used as a statement (e.g., function calls with side effects). The semicolon is optional at end of line.

```sard
print("hello")
do_something()
```

### 5.6 Block Statement

```
block-statement      := block
```

A block used as a statement creates a new scope but does not automatically capture its return value unless assigned.

**Block Termination Rule:** A `}` normally terminates the statement in which it appears. Statements ending with a block do not require an explicit semicolon. However, when `}` is followed by a continuation token (like `else`) — possibly after intervening newlines — parsing continues to form multi-block constructs (e.g., `if ... else`). In this case, the block boundary is recognized but the outer statement does not terminate until the last block closes.

```sard
{
    temp = 1;
    temp = temp + 1;
}
```

**Grammar Ambiguity:** `block` also appears as a `primary` expression (via `expression-statement`). A bare `{ ... }` as a statement is simultaneously valid as both a `block-statement` and an `expression-statement`. The parser resolves this by trying `block` before `expression-statement` — both produce the same AST, so the order does not affect behavior.

```sard
// Parsed as block-statement (not expression-statement):
{
    x = 1
    x + 2
}               // block value is discarded

// Same parse tree, different path:
//   statement → block-statement → block
//   OR
//   statement → expression-statement → expression → primary → block
// Both produce identical AST. Parser priority: try block-statement first.
```

The `block` alternative in `statement` exists for clarity in the grammar. Implementations can safely parse a bare block through the `expression-statement` path and get the same result.

### 5.7 Overloaded Parameter Lists

Declaring a callable with parameters (`name : (params) { ... }`) when the
same scope already holds a user callable with that **name** and at least one
parameter does not replace it: the earlier definition is kept as an overload
candidate and the new one becomes the representative of the chain. Objects
(no parameter list) and built-in objects are not chainable — a declaration
of those simply shadows/replaces as before.

At each call the candidates (newest declaration first) are scored:

| Situation | Score |
|-----------|-------|
| exact arity (positional + named = parameter count) | 10 |
| arity satisfied via omitted parameters with defaults | 6 |
| open parameter, positional count reaches it | 4 |
| per positional argument whose declared parameter type matches the value's kind | +1 |

A candidate is skipped when it cannot accept the call (too many arguments
for a closed signature, a named argument it does not declare). The highest
score wins; ties take the most recent declaration — so redeclaring the same
signature still behaves like replacement. When no candidate fits, the
representative (newest) is invoked unchanged, preserving the old lenient
binding (missing arguments take defaults or `none`).

```sard
add : (a, b) { = a + b }
add : (a, b, c) { = a + b + c }
print(add(1, 2))       // 3   -> first overload
print(add(1, 2, 3))    // 6   -> second overload

show : (x: integer) { print("number", x) }
show : (x: string) { print("text", x) }
show(42)               // number 42  (type match wins the tie)
show("hi")             // text sard
```

---

## 6. Program Structure
```
program              := statement*
```

A Sard script is a flat sequence of statements. There is no explicit `main` function.

```sard
// Top-level declarations
x : integer = 10;

// Top-level expression
print(x);

// Top-level return value (program result)
= x * 2;
```

### 6.1 Namespaces and Extend

A namespace is an ordinary object that groups related members under a
qualified name. Two built-in callables create and grow them, written with
the named-block syntax (`keyword Name block`):

```sard
namespace math {
    pi : number = 3.14
    double : (x) { = x * 2 }
    area : (r) { = pi * double(r) }   // members call each other by short name
}
print(math.double(21))    // 42
print(math.area(2))       // 12.56

extend math {
    triple : (x) { = x * 3 }
}
print(math.triple(3))     // 9
```

- `namespace Name { ... }` — if `Name` does not exist locally (or holds a
  non-object), creates a new object bound to `Name` in the current scope;
  if it already holds an object, the block **merges** into it.
- `extend Name { ... }` — the namespace must already exist (looked up up
  the scope chain, then the root); extending a non-object raises an error.
  Extending merges members into the existing object; redeclaring a callable
  with parameters through `extend` adds an overload (section 5.7) rather
  than replacing it.
- Members are reached with qualified access (`math.double(...)`), and
  callables invoked through the namespace resolve their siblings by short
  name.
- The name may also be given as a string argument: `extend("math") { ... }`
  (a dynamic name), though the named-block form is idiomatic.
- `namespace` and `extend` are ordinary built-in objects, not reserved
  words; they can be shadowed like any other name.

---

## 7. Scoping Rules

### 7.1 Scope Creation

Scopes are created by:
- Blocks (`{ ... }`)
- Callable object invocation

### 7.2 Variable Resolution

When resolving an identifier:
1. Look in the current scope's members.
2. If not found, look in the parent scope.
3. Continue up the parent chain.
4. If not found anywhere, **raise a runtime error** `Unknown identifier: <name>`
   (catchable by `try`/`catch`). Undefined names are never auto-created.

```sard
outer = 10;
{
    inner = 20;
    print(outer);   // 10 — found in parent
    print(inner);   // 20 — found in current
}
// print(inner);    // ERROR — inner not visible here
// print(ghost);    // ERROR: Unknown identifier: ghost
```

A name that is **defined but whose value is `none`** reads fine — the error is
only for names that were never bound anywhere in the scope chain.

#### The `?` safe operator

Prefix `?` makes a read (or call) **safe**: if the name is undefined — or, for a
call, the callee is `none` / non-callable — it yields `none` instead of raising.
A real value passes through unchanged, and a callable body runs with safety off,
so `?` guards only the read/call site, not the function's internals.

```sard
print(?ghost);        // none — no error, even though ghost is undefined
f = none;
print(?f());          // none — safe call: f() is not invoked, yields none
x = 42;
print(?x);            // 42 — a real value passes through
print(?real_fn());    // calls real_fn normally if it is callable
```

Without `?`, `ghost` (undefined) raises and `f()` (where `f` is `none`) raises
`Object is not callable`. Use `?` when "missing is fine"; omit it when a missing
name is a bug you want to catch. Pinned by PASS45 / ERR30 / ERR31.

### 7.3 Assignment Scoping

When assigning to an existing variable, the interpreter walks up the parent chain and updates the **nearest** definition. If no definition exists, a new variable is created in the current scope.

```sard
x = 1;
{
    x = 2;          // updates outer x
    y = 3;          // creates new y in inner scope
}
print(x);           // 2
// print(y);        // ERROR
```

### 7.4 Function Call Frame Parenting

A plain function call (`f()`) creates a new frame whose parent is the callable's **defining scope** (lexical scoping). A method call (`obj.method()`) creates a frame whose parent is the **receiver** (`obj`), so `this` and member access resolve against the object.

```sard
x = 1;
f : () { = x };
{
    x : integer = 2;   // block-local x, shadows root x
    print(f());        // 1 — f sees root's x, not the block's x
}
```

**Implicit `self` (Pascal-style).** Inside a method, the receiver is bound to
`this`, and a bare-name call that names one of the receiver's members frames
onto that receiver — so sibling methods and fields resolve against the instance
without writing `this.`. An explicit `this.method()` works identically. A bare
name that is *not* a member of the receiver (a local, a parameter, or an outer
function) resolves normally and frames onto its own defining scope.

```sard
bank_account : {
    balance : integer = 0
    withdraw : (amount) {
        if (amount <= balance) { balance = balance - amount; = true }
        else { = false }
    }
    transfer_to : (other, amount) {
        if (withdraw(amount)) {   // bare sibling call -> frames onto `this`
            other.deposit(amount)
            = true
        } else { = false }
    }
}
```

Note that object **arguments are passed by value** (a deep copy, the same `=`
copy semantics as arrays — see §8.5): `other.deposit(amount)` above mutates a
copy of `other`, not the original. Use the `@` reference operator (§8.3) when
you need to mutate the caller's object.

---

## 8. Object Model

### 8.1 Everything Is an Object

All values in Sard are `SardObject`s with:
- `value` — primitive value (int, float, str, bool, list, etc.)
- `members` — dictionary of child objects
- `parent` — parent object for scope resolution and prototype lookup
- `params` — parameter names (if callable)
- `body` — AST block (if callable)
- `callable` — boolean flag

### 8.2 Prototype Chain

When constructing with `~Proto`, the new instance's `parent` is set to `Proto`, and every member of `Proto` (and of its own prototypes, see 8.8) is copied onto the instance. The `ctor` (8.6) runs on the new instance. Member lookup falls through the parent chain; since the copy already gives the instance its own data members, writes land on the instance and leave the prototype unchanged.

When constructing with `~~Proto`, the same chain copy is made and the `ctor` (8.6) runs too; the new instance does **not** share state with the prototype.

### 8.3 Reference Operator

The `@` operator creates a **reference** to an existing object or variable. The new identifier points to the same underlying value or object instance — modifications through either identifier affect the same data.

```sard
obj : { x : integer = 0; }
ref = @obj;        // ref and obj are the same object

ref.x = 10;
print(obj.x);     // 10 (same object)
print(ref.x);     // 10

// Works with any value, not just objects
x = 10
p = @x;           // p references x
x = 20;
print(p);         // 20 (p reflects the updated value of x)
```

Use `@` when you need multiple names for the same data. Use `~` when you need a new instance that inherits from a prototype.

### 8.4 Callable Objects

Objects with `callable = true` can be invoked. Invocation:
1. Creates a new scope whose parent is the object's parent (or the object itself).
2. Binds arguments to parameter names. Omitted arguments use the parameter's default value if one was declared, otherwise `none`.
3. Executes the object's body block.
4. Returns the block's return value.

```sard
greet : (name) {
    msg = "Hello, " + name;
    print(msg);
    = msg;
}

result = greet("World");
```

### 8.5 Array Semantics

Arrays are ordered, mutable collections stored as the `value` of a `SardObject`. Array literals (`[...]`) create new array objects.

**Copy on Assignment:** When an array is assigned with `=`, a **deep copy** is performed. The target variable receives a new array with a full recursive copy of all elements, including nested arrays and objects. Mutations to the copy never affect the original at any depth.

```sard
a = [1, 2, 3];
b = a;         // b is a deep copy
b[0] = 99;
print(a[0]);   // 1 — a is unaffected
print(b[0]);   // 99

// Deep copy also applies to nested elements
nested = [[1, 2], [3, 4]];
copy = nested;
copy[0][0] = 99;
print(nested[0][0]);  // 1 — nested is unaffected (deep copy)
print(copy[0][0]);    // 99
```

**Element Assignment:** Array element assignment updates the array at the given index.

```sard
nums = [10, 20];
nums[0] = 100;    // nums is now [100, 20]
```

**Dictionaries** are mutable, string-keyed collections stored in the same
`SardObject` value kind. Keys are folded to lowercase on write and on read, so
`d["Name"]` and `d["name"]` address the same entry. Like arrays, assigning a
dictionary with `=` performs a deep copy; use `@` to share one dictionary
between names. `len(d)` counts entries, `type(d)` returns `"dictionary"`, and
`for(d, v)` iterates the values in alphabetical key order.

### 8.6 Constructors, Destructors, and `this`

By convention (not keywords), two member names give an object lifecycle hooks:

- **`ctor`** — a callable member. It runs with the new instance as receiver
  whenever an instance is created with `~Proto` or `~~Proto`. Its return
  value is ignored; errors propagate to the caller of `~`.
- **`dtor`** — a callable member. It runs, with the object as receiver, when
  the instance's reference count drops to zero — i.e. when the last name
  bound to it is reassigned (`p = none`). Destructors never fail a script:
  errors raised inside a `dtor` are suppressed, and stray `break`/`continue`
  inside one cannot escape into an enclosing loop. Objects still alive at
  program end do **not** run their destructor.

Inside any method, constructor, or destructor invoked as a member of an
object (`obj.method()`), the name **`this`** is bound to the receiver object.
It is not available at top level or in plain function calls.

```sard
count = 0
item : {
    label = "?"
    ctor : () {
        count = count + 1
    }
    name : () {
        = this.label
    }
    dtor : () {
        count = count - 1
    }
}
a = ~item           // ctor runs: count = 1
print(a.name())     // ?  (this = a)
a = none            // instance dies: dtor runs, count = 0
```

Callables themselves (`ctor`, `dtor`, and any function value) are never
"instances": releasing a function value never runs a destructor.

### 8.7 Copy on Assignment

Objects follow the same value-copy rule as arrays: `b = a` on an object
makes a copy (the copy keeps the prototype for lookup). Use `@` to share
(see 8.3). A freshly constructed value that nobody else references — the
result of `~Proto`, a literal, or a call — is stored directly instead of
being copied, so temporary instances do not produce spurious ctor/dtor
side effects.

### 8.8 Inheritance (`name : proto { ... }`)

An object declaration may name another object to inherit from by putting
that name where a type annotation would go:

```sard
animal : {
    sound = "?"
    speak : () { = this.sound }
}
dog : animal {          // dog inherits from animal
    sound = "woof"      //   overrides the data member
    bark : () { = "ruff" }
}
puppy : dog { }         // empty body: pure inheritance

rex = ~dog
print(rex.speak())      // woof  (inherited method finds the local sound)
print(rex.bark())       // ruff
```

- The word between `:` and the block must be a **non-type identifier**;
  a built-in type name keeps its old meaning (parameterless callable
  return type, section 5.1). An unknown prototype name raises
  `Unknown prototype`, and inheriting from a non-object raises
  `Cannot inherit from non-object`.
- The chain is open-ended: instances of `dog` see members of `animal`,
  `puppy` sees `dog` then `animal`. Member lookup walks the chain
  nearest-first.
- `~Proto` and `~~Proto` copy **every member of the whole chain** onto
  the new instance (nearest definition wins; array and object members
  are copied the same way `~` copies them — the member itself becomes
  the instance's own value). Each instance therefore has its own
  storage for inherited data, and the prototype is never modified
  through an instance. Because copies carry the members themselves,
  inherited methods and `ctor`/`dtor` run with the instance as receiver.
- Inside inherited methods `this` is the instance (section 8.6), so
  overrides of data members are picked up by inherited code.

---

## 9. Built-in Objects

The runtime provides these built-in objects in the root scope:

### 9.1 Built-in Callable Objects

The following are callable objects provided by the runtime:

| Object | Behavior |
|--------|----------|
| `print` | Prints arguments to output |
| `input` | Prints an optional prompt and returns one line of console input as a string (section 9.3) |
| `if` | Conditional execution |
| `while` | Conditional loop construct |
| `loop` | Counted or endless loop construct |
| `for` | Iterate over array or string elements |
| `else` | Used with `if` for alternative branch |
| `negate` | Numeric negation (callable version) |
| `break` | Terminates the nearest enclosing `while`, `loop`, or `for` (not reserved) |
| `continue` | Skips the rest of the current loop iteration and starts the next one (not reserved) |
| `exit` | Exits the current callable with an optional return value (not reserved) |
| `try` | Runs a block; a runtime error is handled by the optional named `catch` block, with `finally` cleanup (section 9.4) |
| `import` | Load and run a script file once; its definitions stay in the root scope (section 9.11) |
| `run` | Execute a script file in a fresh scope, every call (section 9.11) |
| `upper` / `lower` | Uppercase / lowercase copy of a string (section 9.12) |
| `trim` | String with leading and trailing whitespace removed (section 9.12) |
| `split` | Split a string on a separator into an array (section 9.12) |
| `join` | Join an array's elements with a separator into a string (section 9.12) |
| `replace` | Replace every occurrence of a substring (section 9.12) |
| `find` | 0-based index of the first substring match, or -1 (section 9.12) |
| `contains` | Whether a substring occurs in a string (section 9.12) |
| `concat` | Text form of all arguments joined together (section 9.13) |
| `dict` | Returns a new empty dictionary (section 4.8) |
| `len` | Returns the number of elements of an array, characters of a string, or entries of a dictionary |
| `type` | Returns the type name of a value as a string (`none`, `integer`, `number`, `string`, `boolean`, `color`, `currency`, `date`, `array`, `dictionary`, `object`) |
| `now` | Returns the current date/time as a `date` value |
| `timestamp` | Returns the current Unix timestamp as an `integer` |
| `sleep` | Pauses execution for the specified number of milliseconds |
| `clock` | Returns the system tick count as an `integer` |
| `namespace` | Creates/merges a namespace object from a named block (section 6.1) |
| `extend` | Merges a named block's members into an existing namespace object (section 6.1) |

**Note on `else`**: `else` serves a dual role. Syntactically, `else { ... }` is parsed as a **named block** that is passed by name to the preceding callable (e.g., `if`, `while`). At the same time, `else` exists as a built-in callable object in the root scope, which is the default handler that `if` and `while` delegate to when evaluating the alternate branch. Overriding the `else` object changes the behavior of `else` blocks across all constructs.

**Note:** `break` and `continue` are built-in callable objects, not reserved words. The parser accepts them as bare statements as well as `break()` and `continue()`. They can be shadowed by local declarations, but doing so prevents the corresponding loop-control behavior at that scope.

**Note:** `exit` is also not a reserved word. It is provided as a built-in callable object by the runtime and can be shadowed by local declarations like any other identifier.

These callable objects can be invoked with arguments, blocks, or both. They can be assigned to variables or passed as arguments.

```sard
my_print = print;
my_print("Hello");

my_if = if;
my_if (x > 0) { print("positive") } else { print("non-positive") };
```

### 9.2 Operators

Sard has two categories of operators:

1. **Symbol-based operators** (`+`, `-`, `*`, `/`, etc.) — syntactic primitives with fixed precedence and behavior
2. **Named operators** (`mod`, `and`, `or`, `not`) — built-in keyword tokens with fixed precedence, implemented by the runtime

---

**Symbol-Based Operators (syntactic primitives, fixed):**

These operators are built into the parser with fixed precedence tables. They cannot be changed at runtime.

**Arithmetic Operators:**
| Operator | Type | Behavior |
|----------|------|----------|
| `+` | Binary infix | Addition |
| `-` | Binary infix | Subtraction |
| `*` | Binary infix | Multiplication |
| `/` | Binary infix | Division |
| `^` | Binary infix | Power (exponentiation) |
| `%` | Postfix | Percent (divide by 100) |
| `++` | Prefix/postfix | Increment |
| `--` | Prefix/postfix | Decrement |
| `..` | Binary infix | Integer range — evaluates to an inclusive integer `array` (lowest precedence, section 9.4) |

**Value Comparison Operators:**
| Operator | Behavior |
|----------|----------|
| `=` | Value equality |
| `<>` / `!=` | Inequality |
| `<` | Less than |
| `>` | Greater than |
| `<=` | Less or equal |
| `>=` | Greater or equal |

**Type Comparison Operator:**
| Operator | Behavior |
|----------|----------|
| `==` | Type check (like Pascal `is`) |

**Logical Operators:**
| Operator | Behavior |
|----------|----------|
| `&` | Logical AND (symbol-based) |
| `\|` | Logical OR (symbol-based) |
| `!` | Logical NOT (symbol-based) |

**Unary Operators:**
| Operator | Behavior |
|----------|----------|
| `-` | Numeric negation |
| `+` | Numeric identity |

---

**Named Operators (built-in keyword tokens):**

Named operators are parsed as keyword tokens with fixed precedence and implemented by the runtime. They are not object handlers and cannot be redefined or extended.

| Operator | Type | Behavior | Symbol Equivalent |
|----------|------|----------|-------------------|
| `mod` | Binary infix | Modulo (remainder) | (none) |
| `and` | Binary infix | Logical AND | `&` |
| `or` | Binary infix | Logical OR | `\|` |
| `not` | Unary prefix | Logical NOT | `!` |

**Notes on extensibility:**
- Built-in named operators **cannot** be overridden; redefining `mod`, `and`, `or`, or `not` in a scope is a parse error, not a shadow.
- New named operators (such as `xor` or `shl`) **cannot** be added from script or addons; there is no operator-registration API. To get operator-like behaviour, define a callable and call it (for example `shl(a, n)`), or have the host register a builtin. See §9.9.

```sard
sum = 10 + 20;
diff = 50 - 15;
prod = 6 * 7;
quot = 100 / 4;
pow = 2 ^ 8;          // 256 (2 to the power of 8)
rem = 17 mod 5;       // mod is a named operator
is_equal = a = b;     // first = is assignment, second = is comparison
is_diff = a <> b;
tax = price * 20%;

// Using both symbol and named operators (equivalent)
a_and_b = a & b;      // symbol-based
also_a_and_b = a and b;  // named operator (same behaviour)
```

```sard
neg = negate(5);      // -5
inv = not true;       // false (unary operator)
result = a mod b;     // modulo operation (named binary operator)
```

### 9.3 I/O

| Object | Behavior |
|--------|----------|
| `print` | Prints arguments separated by spaces, followed by newline |
| `input` | Prints an optional prompt (no newline), reads one line, returns it as a string |

```sard
print("hello", 42, true);

name = input("Your name: ");
print("Hello, " + name + "!");
```

`input` takes at most one argument, the prompt written before the cursor. It
returns the entered line as a `string` without its line ending. The actual read
is delegated to the Pascal global function pointer `SardBuiltins.SardInputFunc`.
When the process has a console (`IsConsole` is true) that pointer is set at
startup to a default reader that writes the prompt and reads one raw UTF-8 line
(`SardSupport.ReadInputLine`). Embedded hosts can replace it (or install one
when there is no console) to emulate input, for example inside a game. If no
reader is installed, calling `input` raises a catchable runtime error.

### 9.4 Control Flow

#### `if`

`if` is a built-in callable object that evaluates a condition and executes one of its received blocks.

**Note:** Control flow constructs (`if`, `else`, `while`, etc.) are built-in callable objects.

```sard
// Named else block
if (x < 10) {
    print("less than 10")
} else {
    print("10 or more")
};
```

**`else if`:**

`if` supports chained `else if` alternatives. Each `else if` has its own condition and body. Conditions are tested in order after the main `if` condition is false, and the first matching body runs. An optional final `else` block runs if none of the conditions matched.

```sard
score : integer = 85

if (score >= 90) {
    print("Grade: A")
} else if (score >= 80) {
    print("Grade: B")
} else if (score >= 70) {
    print("Grade: C")
} else {
    print("Grade: D or F")
}
```

**How it works:**
- `if` and `else` are both built-in objects in the root scope
- `if` accepts a condition, an anonymous block, and optionally named `else` and `else-if` blocks
- The `else { ... }` syntax is parsed as a **named block** passed to the preceding call
- The `else if (cond) { ... }` syntax is parsed as a special named block (name `else-if`) passed to the preceding `if` call
- Named blocks are part of the postfix syntax: `identifier { ... }` following a call
- Built-in objects inspect received blocks (by name or position) and decide which to execute

#### `while`

**Standard form** (condition in parentheses, body as block):
```sard
x = 0
while (x < 10) {
    print(x)
    x += 1          // or x++
}
```

**With else block** (else runs if condition is initially false):
```sard
n = 20
while (n < 10) {
    print(n)
    n++
} else {
    print("n is already over 10")
}
// Output: "n is already over 10" (else block runs once because n=20, condition initially false)
```

**Note:** `++`, `--`, `+=`, and `-=` are all available. The example above uses `x += 1` for clarity.

**Syntax Rules:**
- `while` requires an argument-list for the condition: `while (condition) { body }`
- With else: `while (condition) { body } else { alt }` - else runs if condition initially false
- **Endless loop:** `while { body }` - block-only form creates an endless loop (condition always true)
- **Valid:** `while (cond) { } else { }` — `else` is the named block; runs if condition is initially false
- `break` terminates the loop; `continue` skips the rest of the current body and re-evaluates the condition.

**Style Note:** Control flow statements ending with a `}` block conventionally omit the trailing semicolon — the closing brace visually terminates the statement. The grammar accepts semicolons after all statements, but they are typically omitted for readability when a block concludes the statement.

**Block Continuation Rule:** When a `}` is followed by a continuation token (`else`, `catch`, `finally`), parsing continues. Otherwise, the statement implicitly terminates:

```sard
// Block visually terminates - no semicolon needed (but allowed)
while (x < 10) {
    print(x)
}

// Block followed by continuation token (else) - continues parsing
if (x) {
    = 1
} else {          // 'else' continues the if statement
    = 2
}

// while with else - else block runs if condition initially false
while (x < 10) {
    print(x)
    x++
} else {
    print("skipped")
}
```

#### `loop`

`loop` is a built-in callable object that repeats a body block. It can run a fixed number of times, or it can run forever until a `break` is encountered.

```sard
// Repeat 5 times
loop(5) {
    print("hello")
}
```

**Syntax:**

```sard
loop(count) {
    body
}

loop(count, indexVar) {
    body
}

loop {
    body
}

loop() {
    body
}
```

- `count` — an expression that evaluates to an integer; specifies how many times to execute the body. When omitted (by writing `loop { ... }` or `loop() { ... }`), the loop runs forever.
- `indexVar` — an identifier that names an optional loop variable. In each iteration it is bound to the current zero-based index (`0`, `1`, … `count-1`).
- `body` — an anonymous block executed once per iteration.

**Behavior:**
- The `count` expression is evaluated once, before the first iteration.
- With a count, the body block is executed exactly that many times. A negative or zero count causes the body to be skipped.
- Without a count (`loop { ... }` or `loop() { ... }`), the loop runs endlessly until `break` is called.
- `break` exits the loop. `continue` skips the rest of the current body and begins the next iteration.

```sard
// Count up with loop
loop(3) {
    print("hello")
}
// Output: hello, hello, hello

// Loop with an index variable
loop(3, i) {
    print(i)
}
// Output: 0, 1, 2

// Loop with a variable count
n = 4
loop(n) {
    print("tick")
}

// Endless loop with explicit break
i = 0
loop {
    print(i)
    i += 1
    if (i = 3) {
        break
    }
}
// Output: 0, 1, 2

// Empty parentheses are equivalent to no argument
loop() {
    print("once")
    break
}
// Output: once
```

**Note:** `loop` is an ordinary built-in callable object, not a reserved word. It can be shadowed by local declarations or passed around like any other callable.

#### `for`

`for` is a built-in callable object that iterates over the elements of an array or the characters of a string. It accepts two arguments and an anonymous body block.

```sard
for(collection, value) {
    body
}
```

- `collection` — an expression that evaluates to an `array` or a `string`
- `value` — an identifier that names the loop variable; in each iteration it is bound to the current array element or a single-character string
- `body` — an anonymous block executed once per element/character

**Behavior:**
- The collection expression is evaluated once, before the first iteration.
- For arrays, the body is executed once for each element, with the loop variable bound to a copy of that element.
- For strings, the body is executed once for each character, with the loop variable bound to a one-character string.
- A zero-length array or empty string causes the body to be skipped.
- `break` exits the loop. `continue` skips the rest of the current element's body and advances to the next element.
- Passing any other type raises a runtime error.

```sard
// Iterate over an array
nums = [10, 20, 30]
for(nums, v) {
    print(v)
}
// Output: 10, 20, 30

// Iterate over a string
for("hello", c) {
    print(c)
}
// Output: h, e, l, l, o

// Sum elements
sum = 0
for([1, 2, 3, 4, 5], v) {
    sum += v
}
print(sum)               // 15

// Break early
for([1, 2, 3, 4, 5], v) {
    if (v = 3) {
        break
    }
    print(v)
}
// Output: 1, 2
```

**Note:** `for` is an ordinary built-in callable object, not a reserved word. It can be shadowed by local declarations or passed around like any other callable.

#### Ranges: `start..end`

The `..` operator builds an inclusive **integer range**. Standalone it evaluates to an `array` of integers; inside a `for` collection the loop iterates the range directly without building the array.

```sard
for (1..5, i) {
    print(i)             // 1 2 3 4 5
}

nums = 1..4
print(nums)              // [1, 2, 3, 4]

sum = 0
for (1..10, k) { sum += k }
print(sum)               // 55
```

- Both bounds are expressions that must evaluate to `integer`; anything else raises `range bounds must be integers` (catchable)
- Ascending only: an empty result when `start > end`
- Lowest-precedence operator — `1..n + 1` groups as `1..(n + 1)`
- In `for (a..b, v)` the bounds are evaluated once before the loop

#### `break`

`break` is a built-in callable object (not a reserved word) that terminates the nearest enclosing `while`, `loop`, or `for`. It takes no arguments and can be written as `break` or `break()`. Using it outside an active loop raises `break outside loop`.

```sard
for([1, 2, 3, 4, 5], v) {
    if (v = 3) {
        break       // stop the loop; execution continues after it
    }
    print(v)
}
// Output: 1, 2
```

In nested loops, `break` affects only the innermost loop. Use `exit(value)` to terminate a callable or block early.

#### `continue`

`continue` is a built-in callable object (not a reserved word) that skips the rest of the current loop body and starts the loop's next iteration. It takes no arguments and can be written as `continue` or `continue()`. Using it outside an active loop raises `continue outside loop`.

```sard
out = []
for([1, 2, 3, 4], v) {
    if (v = 3) {
        continue    // omit only 3
    }
    out = out + [v]
}
print(out)          // [1, 2, 4]
```

For `while`, control passes back to the condition check. For counted `loop`, it advances to the next count. For `for`, it advances to the next array element or character. In nested loops, `continue` affects only the innermost loop.

#### `exit`

`exit` is a built-in callable object (not a reserved word) that immediately terminates the current callable and returns a value to its caller. It behaves like Pascal's `Exit` procedure or C's `return` statement.

```sard
add_one : (n) {
    exit(n + 1)        // return early with n + 1
    print("unreachable")
}
print(add_one(5))      // 6

// Exit from nested control flow
find_first : (arr) {
    for(arr, v) {
        if (v > 5) {
            exit(v)    // return the first matching element
        }
    }
    = none             // only reached if no element matched
}
print(find_first([1, 2, 8, 9]))  // 8
print(find_first([1, 2, 3]))     // none

// Exit without a value returns none
void_callable : () {
    exit
    = "unreachable"
}
print(void_callable()) // none
```

**Behavior:**
- `exit(value)` stops execution of the current callable body immediately and returns `value` to the caller
- `exit` (or `exit()`) with no argument returns `none`
- `exit` propagates out of nested blocks, `if` branches, and loops inside the callable
- `exit` does **not** propagate past the current callable — calling another callable that uses `exit` does not cause the caller to exit
- `exit` at the top level of a program stops program execution
- Since `exit` is a callable object, it can be shadowed by a local declaration or assigned to a variable

**Note:** `exit` is distinct from the bare `= value` block return statement (§5.4). The block return sets the block's eventual value but does not terminate execution, whereas `exit` immediately returns from the enclosing callable.

#### `try` / `catch` / `finally`

`try` is a built-in callable object that runs a block and handles runtime errors raised inside it.

```sard
try {
    o = ~missing_proto       // raises an error
    print("not reached")
} catch (e) {
    print("caught:", e)      // e is the error message, a string
}
```

**Behavior:**
- `try` takes one anonymous block (the body) and an optional named `catch` block
- `catch(e)` may bind its error to one parameter; the name is scoped to the catch block only and holds the error message as a `string`. A bare `catch { ... }` handles the error without a name
- When the body completes without an error the catch block is skipped
- When an error is raised and there is no catch block, it propagates out of the `try` (to an enclosing `try`, or to the host at the top level)
- An error raised inside a catch block likewise propagates out of the whole `try`
- Every runtime error can be caught: undefined prototypes, non-callable calls, `len` on a number, and so on. Parse-time errors happen before execution and are not caught
- `break` and `continue` are loop control, not errors — they pass through `try` untouched and reach the enclosing loop
- `try` is an expression like any block: it evaluates to the body's value when no error occurred, or to the catch block's value when one did
- an optional named `finally` block runs **last in every case**: after a clean body, after the catch handled an error, and right before an error propagates (from the body or from the catch). Its own value is discarded, and it runs even when `break`, `continue`, or a block return passes through the `try`

```sard
try {
    print("work")
} finally {
    print("cleanup")     // runs even if work raised
}

try {
    o = ~missing_proto   // raises
} catch (e) {
    print("caught:", e)
} finally {
    print("done")        // after the catch
}
```

```sard
v = try { = 7 } catch (e) { = 0 }        // 7  (no error)
w = try { o = ~missing } catch (e) { = 0 } // 0 (error, catch value)
```

**Note:** `try`/`catch` uses the ordinary named-block mechanism — `catch(e) { ... }` is a named block attached to the `try` call, which is why the newline before `catch` is ignored like the newline before `else`.

### 9.5 Length Function

The built-in callable `len` returns the number of elements in an array or the number of characters in a string.

```sard
arr = [10, 20, 30]
print(len(arr))          // 3

s = "hello"
print(len(s))            // 5

empty = []
print(len(empty))        // 0

multiline = "line1" \n "line2"
print(len(multiline))    // 11
```

**Behavior:**
- `len(array)` returns the array element count as an `integer`
- `len(string)` returns the string length (in characters) as an `integer`
- Passing any other type raises a runtime error

### 9.6 Sleep Function

The built-in callable `sleep` pauses execution for a specified number of milliseconds. It accepts one integer argument and returns `none`.

```sard
sleep(1000)   // pause for one second
```

**Behavior:**
- `sleep(milliseconds)` suspends the current thread for at least the requested duration
- The argument must be an `integer` (negative values are treated as zero)
- Returns `none`

```sard
print("start")
sleep(500)    // pause for half a second
print("end")
```

### 9.7 Clock Function

The built-in callable `clock` returns the current system tick count as an `integer`. The value is the number of milliseconds elapsed since the system started, expressed as a signed 64-bit value (the runtime stores it as an `integer` and truncates only on platforms where the native tick count is wider than the Sard integer type).

```sard
print(clock())              // system tick count in milliseconds
print(clock() == integer)   // true
```

**Behavior:**
- `clock()` returns the system tick count in milliseconds as an `integer`
- The value is monotonic while the system is running; it is not related to wall-clock time and does not change with time-zone or daylight-saving adjustments
- Returns `integer`

### 9.8 Date and Time Functions

The runtime provides two built-in callable objects for working with date and time, plus date literals for fixed calendar dates and times:

```sard
print(now())                    // current date/time as a date value
print(timestamp())              // current Unix timestamp as an integer
print(0t19711019)               // 1971-10-19 00:00:00 as a date value
print(0t1971_10_19_03_35_52)    // 1971-10-19 03:35:52 as a date value
```

**Behavior:**
- `now()` returns the current date and time as a `date` value
- `timestamp()` returns the current Unix timestamp (seconds since epoch) as an `integer`
- Date literals support the forms `0tYYYYMMDD`, `0tYYYYMMDDHH`, `0tYYYYMMDDHHNN`, and `0tYYYYMMDDHHNNSS`, with optional underscores between digit groups. They produce a `date` value in local time.

**Date Arithmetic (`+`, `-`):**

Dates work with `+` and `-` in day units:

```sard
start = 0t2026_10_10
end = start + 7             // 2026-10-17 00:00:00 (date + days -> date)
print(7 + start)            // commutative: same as start + 7
print(end - start)          // 7 (date - date -> number of days)
print(start - 1)            // 2026-10-09 00:00:00
noon = start + 0.5          // fractional days work: 2026-10-10 12:00:00
print(noon - start)         // 0.5
```

- `date + days` / `days + date` / `date - days` produce a `date`.
- `date - date` produces the difference in days: an `integer` when the result is a whole number, otherwise a `number`. `number - date` is not defined.
- Other operators (`*`, `/`, `^`, `mod`, `+` of two dates) raise an error.
- Dates compare **chronologically** with `=`, `<>`, `!=`, `<`, `>`, `<=`, `>=` (and chain like any comparisons).

Type checks work as expected:

```sard
print(now() == date)                  // true
print(timestamp() == integer)         // true
print(0t1971_10_19 == date)           // true
print(0t1971_10_19_03_35_52 == date)  // true

d : date = 0t1971_10_19_03_35_52
print(d)                              // 1971-10-19 03:35:52
```

### 9.9 Extending the Language

Sard supports extensibility through callable objects and addons:

1. **Custom Callable Objects** — Define new functions/objects using the `: (params) { ... }` syntax
2. **Prototype Extension** — Create new object types with `~` and `~~` construction
3. **Addons / Host Builtins** — A host can register new built-in callables (see `TSardLibrary` / `RegisterBuiltin`), which is how extra functions become available to scripts.

**Named operators are built in, not extensible.** The named operators `mod`, `and`, `or`, and `not` are recognised by the lexer and implemented by the runtime; they are ordinary words in the grammar, and **replacing or redefining them in the root scope does not change how they parse or behave**. There is no registration API for adding new named operators (such as `xor` or `shl`) or for overriding the built-in ones. To get operator-like behaviour from script code, define a callable and call it (for example `shl(a, n)`), or have the host register a builtin.

```sard
// Custom callable object
pow : (base, exp) {
    result = 1;
    i = 0;
    while (i < exp) {
        result = result * base;
        i += 1;
    };
    = result;
};

val = pow(2, 8);   // 256
```

### 9.10 Program Parameters: `args` / `argv`

The root scope binds `args` — an `array` of `string` values holding the
parameters the host was given (for `sard.exe`, everything after the script
file name). `argv` is an alias bound to the same array. With no parameters
`args` is an empty array (never `none`), so scripts can check `len(args)`
first. Embedded hosts supply their own values through
`TInterpreter.SetProgramArgs`.

```sard
// sard greet.sard world
if (len(args) > 0) {
    print("Hello, " + args[0]);    // Hello, world
} else {
    print("Hello, world");
}
```

### 9.11 Modules: `import` / `run`

Both builtins take a file name string, load that file, parse it, and
execute it. Relative names resolve against the host's script directory
(for `sard.exe`, the folder of the script being run), then the current
directory. A missing file raises a catchable error.

**`import("file.sard")`** runs the file **once**: the resolved path is
recorded before the file runs, so a repeated import (including an import
cycle between two files) does nothing and returns `none`. The body runs in
the root scope, so its declarations stay visible to the importer — the
ordinary module pattern.

**`run("file.sard")`** executes the file **every call**, each time in a
fresh scope that falls back to the root. Definitions the file makes are
discarded when it finishes; use it for side effects or one-shot scripts.
Because `run` re-executes on every call it has no once-per-file mark, so a
`run` cycle (a file that runs itself, directly or through other files) is
stopped by an active-file guard: re-entering a file that is already running
raises the catchable error `run cycle detected: <file>` instead of overflowing
the stack. The top-level script counts as running for this purpose.

Both return the file's last-statement value (a trailing `= value` at the
file's top level sets it; it does not return from the importer).

```sard
// greet_lib.sard:
//   greeting = "Hello"
//   greet : (who) { = greeting + ", " + who }

import("greet_lib.sard")
import("greet_lib.sard")       // no-op, already loaded
print(greet("world"))          // Hello, world

n = run("one_shot.sard")       // executes now, keeps no definitions
```

### 9.12 String Toolbox

String builtins — all take and return Sard values directly; matching is
case-sensitive.

| Call | Result |
|------|--------|
| `upper(s)` / `lower(s)` | `s` converted to upper / lowercase; non-ASCII text folds through Unicode case mapping (UAX #31), so international names fold like identifiers do |
| `trim(s)` | `s` with leading and trailing whitespace removed |
| `split(s, sep)` | `array` of the pieces of `s` between occurrences of `sep` (empty pieces kept; `sep` must not be empty) |
| `join(arr, sep)` | `array` elements rendered as text and glued with `sep` (default: nothing between) |
| `replace(s, from, to)` | `s` with every `from` replaced by `to` (empty `from` matches nothing) |
| `find(s, sub)` | `integer` index of the first `sub` in `s`, `0`-based, or `-1` |
| `contains(s, sub)` | `boolean` — whether `sub` occurs in `s` |

```sard
parts = split("one,two,three", ",")   // ["one", "two", "three"]
print(len(parts))                     // 3
print(join(parts, " | "))             // one | two | three
print(upper("sard"))                  // SARD
print(trim("  hi  "))                 // hi
print(replace("a-b-c", "-", "+"))     // a+b+c
print(find("hello", "ll"))            // 2
print(contains("hello", "ell"))       // true
```

### 9.13 String Interpolation

Any string literal supports interpolation: a brace-enclosed expression
inside the string is evaluated each time the string is evaluated and
replaced by the value's text form.

```sard
name = "world"
n = 5
print("Hello, {name}")          // Hello, world
print("sum {n + 3}")            // sum 8
print("list {join([1, 2], ',')}")  // list 1,2
```

**Rules:**
- `{{` and `}}` produce literal braces; a lone `}` stays literal too
- the expression is any valid single Sard expression — identifiers, calls,
  operators, member access
- braces inside the expression must balance (the closing brace is matched
  by depth counting)
- an empty or unparsable interpolation is a **parse error** (`Empty
  interpolation in string` / `Invalid interpolation: ...`)
- values are rendered exactly as `print` would show them (numbers, dates,
  arrays included)
- interpolated strings compile to a call of the `concat` builtin, which
  is available directly: `concat("a", 1, "b")` → `"a1b"`

```sard
s = "{{? literal braces ?}}"   // {? literal braces ?}
```

---

## 10. Preprocessor

Preprocessor regions are tokenized but left unprocessed by the interpreter. The region content is meant for the host/embedding application (similar to `<? ... ?>` blocks in PHP) — external tools can read or replace them before or alongside script execution.

```
preprocessor         := "{?" <any characters>* "?}"
```

**Lexer Note:** The lexer must check for `{?` before `{` as a standalone token. Since `{?` is a multi-character token, it takes priority over the single-character `{` when followed immediately by `?`. Without this prioritization, `{` would be tokenized as the start of a block, preventing preprocessor region recognition.

```sard
{?
    #include "config.sard"
?}
```

---

## 11. Complete Examples

### Example 1: Hello World

```sard
print("Hello, World!");
```

### Example 2: Variables and Arithmetic

```sard
width : integer = 10;
height : integer = 20;
area = width * height;
print(area);
```

### Example 3: Blocks and Return Values

```sard
result = {
    a = 5;
    b = 10;
    = a + b;
};
print(result);   // 15
```

### Example 4: Callable Objects (Functions)

```sard
factorial : (n) {
    = if (n <= 1) {
        1
    } else {
        sub = factorial(n - 1)
        n * sub
    }
}

print(factorial(5));   // 120
```

### Example 5: Objects and Prototypes

```sard
point : {
    x : integer = 0;
    y : integer = 0;
    to_string : () {
        = "(" + x + ", " + y + ")";
    };
}

p = ~point;
p.x = 100;
p.y = 200;
print(p.to_string());   // (100, 200)
```

### Example 6: Arrays

```sard
nums = [10, 20, 30, 40];
print(nums[0]);         // 10
print(nums[2]);         // 30
nums[1] = 99;
print(nums[1]);         // 99
```

### Example 7: String Concatenation with Escapes

```sard
greeting = "Hello" \n "World" \t "!";
print(greeting);
```

### Example 8: Bank Account

```sard
bank_account : {
    balance : integer = 0;

    deposit : (amount) {
        balance = balance + amount;
        = balance;
    };

    withdraw : (amount) {
        if (amount <= balance) {
            balance = balance - amount
            = true
        } else {
            = false
        }
    };

    get_balance : () {
        = balance;
    };
}

acc = ~bank_account;
acc.deposit(100);
acc.withdraw(30);
print(acc.get_balance());   // 70
```

### Example 9: Deep Qualified Access

```sard
app : {
    config : {
        debug : boolean = true;
        version : string = "1.0.0";
    };
}

print(app.config.version);
app.config.debug = false;
```

### Example 10: Control Flow with if/else/else if

```sard
score : integer = 85;

if (score >= 90) {
    print("Grade: A");
} else if (score >= 80) {
    print("Grade: B");
} else if (score >= 70) {
    print("Grade: C");
} else {
    print("Grade: D or F");
};
```

### Example 11: Percent Operator

```sard
price = 200;
tax_rate = 15%;
tax = price * tax_rate;       // 30
final = price * 115%;          // 230 (add 15%)
sale = price * 75%;             // 150 (25% discount)
print(tax);
print(final);
print(sale);
```

### Example 12: Length Function

```sard
arr = [10, 20, 30, 40]
print(len(arr))          // 4

s = "hello"
print(len(s))            // 5

empty = []
print(len(empty))        // 0
```

### Example 13: Counted Loop

```sard
sum = 0
loop(5) {
    sum += 1
}
print(sum)               // 5
```

### Example 14: Iterate Over Array or String

```sard
for([10, 20, 30], v) {
    print(v)
}
// Output: 10, 20, 30

for("hello", c) {
    print(c)
}
// Output: h, e, l, l, o
```

### Example 15: None Literal

```sard
x = none
print(x)                    // none
print(x == none)            // true

// none is falsy
if (none) {
    print("truthy")
} else {
    print("falsy")          // prints "falsy"
}

maybe : (value) {
    = if (value == none) {
        "missing"
    } else {
        "got: " + string(value)
    }
}

print(maybe(none))          // missing
print(maybe(42))            // got: 42
```

---

## 12. Error Handling

All errors are reported through the single exception class `ESardError` (`src/SardTypes.pas`), with line/column information where available. The three categories are:

### 12.1 Lexer Errors

- Unterminated string literal
- Unterminated comment
- Unexpected character
- Invalid literal (hex, color, currency, date, escape sequence)

### 12.2 Parser Errors

- Unexpected token
- Missing semicolon
- Invalid assignment target
- Unmatched braces / parentheses / brackets

### 12.3 Runtime Errors

- Undefined identifier
- Non-callable object invoked
- Division by zero
- Invalid array index
- Type mismatch in operations
- Recursion limit exceeded (see below)
- Integer/currency overflow (see below)

**Recursion depth guard.** User-defined callables are tracked by a nesting-depth
counter. When the depth exceeds the configured `RecursionLimit` (default **5000**,
host-configurable via `TInterpreter.RecursionLimit`; a non-positive value disables
the guard), the runtime raises the catchable error `Recursion limit exceeded (depth N)`
instead of letting the native stack overflow. The error is an ordinary `ESardError`, so
a `try`/`catch` around the recursive call intercepts it and the program continues.
The limit is set low enough that the guard fires before the native stack gives out on
a default Windows stack; hosts that embed the interpreter and run on a larger stack may
raise it. See `tests/demos/pass/PASS49.sard` (legitimate recursion), `PASS50.sard`
(catchable), and `tests/demos/err/ERR32.sard` (uncaught).

**Integer/currency overflow policy.** `integer` and `currency` are both stored as
64-bit signed integers (currency in micro-units, value × 1,000,000), so `+`, `-`,
`*` and unary `-` can exceed the 64-bit range. What happens then is decided by a
host-configurable **overflow policy** (`TInterpreter.OverflowPolicy`, type
`TOverflowPolicy`); the language itself has no overflow syntax. The three policies:

- **`opError` (default)** — raises the catchable error
  `Integer overflow in <op> (exceeds 64-bit range)`. Safest for correctness: a
  financial total can never silently flip sign. A `try`/`catch` intercepts it.
- **`opWrap`** — keeps the historical Int64 behavior: the result wraps around to
  the other end of the range silently (e.g. `maxi + 1` becomes the most-negative
  value). No error is raised.
- **`opPromote`** — converts the overflowing result to a `number` (double), so the
  computation continues without a silent wrap. Past 2^53 (~9 quadrillion) the value
  is no longer exact, but its approximate magnitude is preserved.

The policy applies to integer and currency arithmetic in `ApplyOperator` /
`ApplyUnary` (binary `+ - * /`, unary `-`) and to the `+=` / `-=` compound
assignment fast path. It does **not** change `/` or `mod` (which already produce a
`number` or are exact) or arithmetic that stays in range. The console host selects
the policy with `--overflow=error|wrap|promote`; an embedding host assigns
`Interp.OverflowPolicy` directly before running. See `tests/demos/pass/PASS52.sard`
(default error, catchable), `PASS53.sard` (wrap), `PASS54.sard` (promote), and
`tests/demos/err/ERR35.sard` / `ERR36.sard` (uncaught integer and currency
overflow).

---

## 13. Normative Grammar

The complete EBNF grammar lives in [`grammar.ebnf`](grammar.ebnf) at the repository root and is the **normative** definition of Sard syntax. This document is the annotated reference for it -- prose, examples, and rationale. The executable conformance cases are `tests/demos/pass/PASS*.sard` and `tests/demos/err/ERR*.sard`; the implementation of record is the Pascal code under `src/`.

When the language changes: update `grammar.ebnf` and add a PASS/ERR conformance case first, then this document, then the Pascal implementation.

---

## 14. Summary of Symbols

| Symbol | Usage |
|--------|-------|
| `:` | Type annotation / declaration |
| `=` | Assignment (statement) / Equality comparison (expression) / Block return |
| `.` | Member access |
| `+` | Addition |
| `-` | Subtraction |
| `*` | Multiplication |
| `/` | Division |
| `^` | Power (exponentiation) |
| `mod` | Modulo |
| `<>` | Not equal |
| `!=` | Not equal (alternative) |
| `<` | Less than |
| `>` | Greater than |
| `<=` | Less or equal |
| `>=` | Greater or equal |
| `!` | Logical NOT (symbol operator) |
| `not` | Logical NOT (built-in named operator) |
| `&` | Logical AND (symbol operator) |
| `and` | Logical AND (built-in named operator) |
| `|` | Logical OR (symbol operator) |
| `or` | Logical OR (built-in named operator) |
| `~` | New object instance (prototype chain copied onto it) |
| `~~` | New object instance (whole chain copied onto it) |
| `@` | Reference (alias) to existing object |
| `++` | Increment (prefix or postfix) |
| `--` | Decrement (prefix or postfix) |
| `+=` | Compound addition assignment |
| `-=` | Compound subtraction assignment |
| `..` | Integer range (value / `for` collection) |
| `#` | Color literal prefix |
| `{ }` | Block / object body / named block body |
| `identifier { }` | Named block (e.g. `named_block { ... }`) |
| `else if (cond) { }` | Chained alternative branch for `if` |
| `type-name ( expr )` | Type cast (Pascal-style, e.g. `integer(x)`) |
| `( )` | Argument list / grouping |
| `[ ]` | Array literal / index |
| `;` | Statement terminator (optional at end of line) |
| `,` | Separator |
| `//` | Single-line comment |
| `/* */` | Multi-line comment |
| `{* *}` | Block comment |
| `{? ?}` | Preprocessor region |
