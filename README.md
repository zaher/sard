# Sard Script Language

> A prototype-based, expression-oriented scripting language with gradual typing, financial calculations, and modern conveniences.

## Overview

Sard is a small but expressive scripting language designed for clarity, flexibility, and precision.

Sard is not trying to be a generic "everyone" language — it is a BASIC/Pascal-flavored, expression-oriented scripting language for two specific audiences: kids making games and accountants doing calculations. That is a much more coherent identity.

### Key Characteristics

- **Unicode-Aware**: Full Unicode support in identifiers and strings
- **Financial Precision**: Built-in `currency` type with 6 decimal places `balance = $1000`, and accountant calculator mode using % percent operator
- **Case-insensitive** Reserved words and Identifiers
- **Gradual Typing**: Untyped variables for flexibility (`x = 10`) or typed variables for safety (`x : integer = 10`)
- **Everything is an Object**: No functions, only callable objects/(named blocks)
- **Expression-Oriented**: Every block evaluates to a value; blocks are expressions, not just statements
- **No Global Scope**: Lexical parent-chain scoping
- **Pascal-Style Casts**: Convert values with `integer(x)`, `number(x)`, `string(x)`, etc.
- **Date format**: Inline formatted date value `d = 0t2026_10_20` or `d = 0t20261020`
- **Color format**: Inline formatted color value `c = #FFF0F0`

## Running Sard

Build with `src\compile.cmd`, then run the resulting `bin\sard.exe`:

```
sard file.sard [args...]   run a script (extra parameters land in `args`)
sard - [args...]           read one full script from standard input
sard                       piped input runs as a script; otherwise REPL
sard -i                    force the interactive REPL
sard --overflow=<p> ...    set the integer/currency overflow policy (error|wrap|promote)
```

The `--overflow=` flag is a host option, not script syntax. It chooses what
happens when `integer` or `currency` arithmetic exceeds the 64-bit range:
`error` (default) raises a catchable error, `wrap` keeps the historical silent
Int64 wraparound, and `promote` converts the result to a `number`. An embedding
host sets `Interp.OverflowPolicy` directly instead. See GRAMMAR.md §12.3.

In the REPL, a buffer with unclosed brackets or strings (or ending in
`else` / `catch` / `finally`) keeps reading continuation lines. A top-level
`= value` prints the value; errors report and continue; `exit` or `quit`
leaves. `import`/`run` resolve relative names against the current
directory.

## Repository Layout

| Path | Contents |
|------|----------|
| `src/` | Pascal implementation (FPC, Delphi-compatible) |
| `bin/` | Compiled binaries (build output, ignored by git) |
| `tests/regression/` | Exact-output behaviour tests |
| `tests/demos/pass/` | `PASS*.sard` executable conformance cases |
| `tests/demos/err/` | `ERR*.sard` executable conformance cases |
| `tests/perf/` | Runtime benchmarks |
| `tests/manual/` | Retained ad-hoc tests, not run automatically |
| `doc/` | Scope, threading, and interpreter architecture notes |
| `roadmap/` | Runtime performance and optimization plans |
| `benchmarks/` | Published benchmark reports (HTML) |
| `grammar.ebnf` | Normative grammar |
| `GRAMMAR.md` | Annotated language reference |

## Quick Start

```sard
// Hello World
print("Hello, World!");

// Variables - untyped (dynamic)
name = "Sard"
version = 1.0
name = 42           // Valid - can change types

// Variables - typed (strict)
count : integer = 10;
count = 20;         // Valid - same type
count = "30";       // Auto-cast to 30
count = "test";     // Runtime error - invalid conversion

// Numeric literals with digit separators
population = 1_000_000;
pi = 3.14_15_92;
mask = 0xDE_AD_BE_EF;

// Arithmetic with power operator
area = 10 ^ 2;       // 100 (10 squared)
cube = 2 ^ 3;        // 8 (2 cubed)

// Financial calculations
price = $99.99;
tax = $12.3456;
total = price * 110%;     // 109.989 (add 10%)
discount = price * 75%;   // 74.9925 (25% off)

// Percent operator
rate = 50%;          // 0.5
tax_amount = 200 * 20%;   // 40

// Objects and prototypes
point : {
    x : integer = 0;
    y : integer = 0;
}

p = ~point;          // Create instance
p.x = 100;
p.y = 200;

// Callable objects (functions)
factorial : (n) {
    = if (n <= 1) {
        1
    } else {
        n * factorial(n - 1)
    }
}

print(factorial(5));  // 120

// Arrays
nums = [10, 20, 30];
print(nums[0]);      // 10
nums[1] = 99;

// Array repetition and append
zeros = [0] * 3;              // [0, 0, 0]
nums = nums + [40, 50];       // append elements

// Control flow
score : integer = 85;

if (score >= 90) {
    print("Grade: A");
} else if (score >= 80) {
    print("Grade: B");
} else {
    print("Grade: C or lower");
};

// Loops
i = 0;
while (i < 5) {
    print(i);
    i++;
}

loop(3) {
    print("hello");
}

loop(3, i) {
    print(i);        // 0, 1, 2
}

for([10, 20, 30], v) {
    print(v);
}

// Blocks as expressions
result = {
    temp = x + y;
    = temp * 2;       // Block returns this value
};

// String concatenation with escapes
greeting = "Hello" \n "World" \t "!";

// Dates
d : date = 0t1971_10_19;
print(now);          // current date/time (parens optional)
print(timestamp);    // current Unix timestamp
```

## Type System

Sard supports **gradual typing** — you choose between dynamic and static typing per variable:

### Untyped Variables (Dynamic)
```sard
x = 10;          // x is integer
x = "test";      // Valid - x becomes string
x = 3.14;        // Valid - x becomes number
```

### Typed Variables (Strict)
```sard
y : integer = 10;    // Strictly typed
y = 20;              // Valid
y = "30";            // Auto-cast to 30
y = "test";          // Runtime error!
```

### Core Types

| Type | Description | Example |
|------|-------------|---------|
| `integer` | Signed integer | `42` |
| `number` | Floating-point | `3.14` |
| `string` | Unicode string | `"hello"` |
| `boolean` | Boolean value | `true`, `false` |
| `color` | RGB (DWORD) | `#ff5733`, `#fff` |
| `currency` | Fixed-point 64-bit | `$99.99` |
| `date` | Date/time value | `0t2024_01_15`, `now()` |
| `array` | Ordered collection | `[1, 2, 3]` |
| `dictionary` | Case-insensitive string-keyed collection | `["a": 1]`, `dict()` |
| `object` | User-defined | `~proto` |

### Type Comparison
```sard
is_int = (x == integer);     // Check if x is an integer
is_str = (x == string);      // Check if x is a string
```

### Type Casting
```sard
i = integer(3.14);        // 3
n = number("42");         // 42.0
s = string(42);           // "42"
b = boolean(1);           // true
c = currency(3.14);       // 3.140000
d = date(0);              // epoch date
```

## Operators

### Arithmetic
| Operator | Description |
|----------|-------------|
| `+` | Addition |
| `-` | Subtraction |
| `*` | Multiplication |
| `/` | Division |
| `^` | Power (exponentiation) |
| `mod` | Modulo (remainder) |
| `%` | Percent (divide by 100) |

### Assignment & Compound
| Operator | Description |
|----------|-------------|
| `=` | Assignment (statement) / Equality (expression) |
| `+=` | Add and assign |
| `-=` | Subtract and assign |
| `++` | Increment (prefix/postfix) |
| `--` | Decrement (prefix/postfix) |

### Comparison
| Operator | Description |
|----------|-------------|
| `=` | Value equality (in expressions) |
| `<>` `!=` | Not equal |
| `<` | Less than |
| `>` | Greater than |
| `<=` | Less or equal |
| `>=` | Greater or equal |
| `==` | Type check (like Pascal `is`) |

### Logical
| Operator | Description |
|----------|-------------|
| `&` `and` | Logical AND |
| `|` `or` | Logical OR |
| `!` `not` | Logical NOT |

### Precedence (high to low)
1. `^` (power) - right-associative
2. `*`, `/`, `mod`
3. `+`, `-`
4. `==` (type comparison - does NOT chain)
5. `=`, `<>`, `!=`, `<`, `>`, `<=`, `>=` (chaining supported)
6. `&`, `and`
7. `|`, `or`

## Special Features

### Accountant Calculator Mode
When `%` is used with `+` or `-` at statement level, percentages are calculated relative to the left operand:

```sard
// Standard mode
result = (100 + 50%);   // 100.5

// Accountant mode (top level)
result = 100 + 50%;     // 150 (100 + 50% of 100)
result = 200 - 20%;     // 160 (200 - 20% of 200)
```

### Currency Type
Fixed-point decimal with 6 fractional digits, stored as 64-bit integer:

```sard
price = $100;           // 100.000000
tax = $12.3456;        // 12.345600
fraction = $0.000001;   // Smallest unit
salary = $1_000_000;    // 1000000.000000
```

### Numeric Literals
Numeric literals can use underscores as digit separators:

```sard
one_million = 1_000_000;
pi = 3.14_15_92;
hex = 0xDE_AD_BE_EF;
red = #FF_57_33;
price = $1_000.99;
```

### Date Arithmetic
Dates support `+`/`-` in days; subtracting two dates gives the day difference:

```sard
start = 0t2026_10_10
end = start + 7             // 2026-10-17
days = end - start          // 7
print(now() + 1)            // tomorrow
```

Dates also compare chronologically (`start < end`).

### Color Shorthand
Colors support 3-digit CSS-like shorthand:

```sard
white = #fff;          // #ffffff
magenta = #f0f;        // #ff00ff
grey = #abc;           // #aabbcc
```

### Object Construction
```sard
p1 = ~point;       // New instance, prototype chain copied onto it
p2 = ~~point;      // New instance, whole chain copied onto it
p3 = @p1;          // Reference to same object
```

### Constructors, Destructors, and `this`
A callable member named `ctor` runs when `~`/`~~` creates an instance;
`dtor` runs when the instance is freed (refcount hits zero). Inside member
calls, `this` is the receiver object:

```sard
count = 0
item : {
    ctor : () { count = count + 1 }
    show : () { print(this) }
    dtor : () { count = count - 1 }
}
a = ~item          // count = 1
a = none           // dtor runs, count = 0
```

### Overloaded Parameter Lists
Redeclaring a callable with parameters keeps the earlier version as an
overload. Calls pick the best candidate: exact arity first, then arity
satisfied via defaults, then open parameters; declared parameter types
break ties, and the most recent declaration wins equal scores:

```sard
add : (a, b) { = a + b }
add : (a, b, c) { = a + b + c }
print(add(1, 2));      // 3
print(add(1, 2, 3));   // 6
```

### Namespaces
`namespace` creates an object holding grouped members; `extend` adds more
later (including overloads). Reach members by qualified name:

```sard
namespace math {
    pi : number = 3.14
    double : (x) { = x * 2 }
}
extend math {
    triple : (x) { = x * 3 }
}
print(math.double(21));    // 42
print(math.triple(21));    // 63
```

### Chained Comparisons (Python-style)
```sard
if (0 <= x < 100) {     // Equivalent to (0 <= x) and (x < 100)
    print("valid index");
}
```

## Callable Objects

Callable parameters support type annotations, default values, open (variadic) parameters, and return type annotations:

```sard
// Simple callable
add : (a, b) {
    = a + b
}

// Typed parameters
divide : number (a: number, b: number) {
    = a / b
}

// Default values
greet : (name: string, suffix: string = "!") {
    = "Hello, " + name + suffix
}

// Open (variadic) parameters
sum : (values...) {
    result = 0
    for(values, v) {
        result += v
    }
    = result
}

print(sum(1, 2, 3, 4));   // 10
```

Declared parameter and return types are **enforced at runtime** using the same
coercion rules as typed variables: a compatible argument is converted
(`n: integer` receiving `3.14` truncates to `3`), and a value that cannot be
converted raises a catchable error. Leave a parameter or return type off to keep
it dynamically typed.

```sard
count : integer (n: integer) { = n }
count(3.14)        // 3   (coerced)
count("World")     // error: Cannot convert string 'World' to integer
```

Parameterless callables can be invoked with or without parentheses:

```sard
greet : { = "Hello" }
print(greet);       // "Hello"
print(greet());     // "Hello"
```

Call sites can pass arguments by parameter name. Positional arguments must
come first; unfilled parameters use their default (or `none`):

```sard
greet : (name, greeting = "Hello") {
    = greeting + ", " + name
}
print(greet(name: "Zed", greeting: "Hi"));  // Hi, Zed
```

## Arrays

### Array Literals
```sard
nums = [10, 20, 30];
mixed = [1, "hello", true];
empty = [];
```

### Array Multiplication
```sard
zeros = [0] * 3;       // [0, 0, 0]
ones = [1] * 5;        // [1, 1, 1, 1, 1]
pairs = [1, 2] * 3;    // [1, 2, 1, 2, 1, 2]
```

### Array Addition
```sard
arr = []
arr = arr + [10];      // [10]
arr += [20];           // [10, 20]
arr = arr + [30, 40];  // [10, 20, 30, 40]
```

Array addition creates a new array; the original is not modified.

## Dictionaries

Dictionaries store values under string keys and look them up by hash instead of
scanning an array. Keys are case-insensitive: `"Name"` and `"name"` are the
same entry.

```sard
scores = ["Alice": 10, "Bob": 20]
print(scores["alice"]);   // 10

scores["CAROL"] = 30;     // add or replace an entry
empty = dict();           // empty dictionary
print(len(scores));       // 3
print(type(scores));      // dictionary
print(scores);            // {alice: 10, bob: 20, carol: 30}

for(scores, value) { print(value) }   // 10, 20, 30 (alphabetical keys)
```

## Object Model

### Prototype-Based
Objects inherit from prototypes via parent chain:

```sard
bank_account : {
    balance : currency = $0;

    deposit : (amount) {
        balance = balance + amount;
        = balance;
    };

    withdraw : (amount) {
        if (amount <= balance) {
            balance = balance - amount;
            = true;
        } else {
            = false;
        }
    };

    get_balance : () {
        = balance;
    };
}

acc = ~bank_account;
acc.deposit($100);
acc.withdraw($30);
print(acc.get_balance());   // $70
```

### Inheritance
An object can inherit from another object by naming it after the `:`:

```sard
animal : {
    sound = "?";
    speak : () { = this.sound };
}
dog : animal {          // dog inherits from animal
    sound = "woof";     //   overrides data
    bark : () { = "ruff" };
}

rex = ~dog;
print(rex.speak());     // woof (inherited method, local data)
print(rex.bark());      // ruff
```

Chains are open-ended (`puppy : dog { }`), and `~`/`~~` give every
instance its own copy of the inherited members, so prototypes are never
modified through instances.

### Block Returns
Use `=` at statement level to set block return value:

```sard
result = {
    x = 10;
    y = 20;
    = x + y;        // Block returns 30
    print("This still executes!");
};
```

## Control Flow

### If/Else
```sard
if (condition) {
    // true branch
} else {
    // false branch
};
```

### While Loop
```sard
while (condition) {
    // loop body
}

// With else (runs if condition initially false)
while (condition) {
    // loop body
} else {
    // runs once if condition starts false
}

// Endless loop
while {
    // infinite loop
}
```

### Loop
```sard
// Repeat a fixed number of times
loop(5) {
    print("hello");
}

// With an index variable
loop(3, i) {
    print(i);        // 0, 1, 2
}

// Endless loop
loop {
    // loop forever until break
}
```

### For
```sard
// Iterate over an array
for([10, 20, 30], v) {
    print(v);
}

// Iterate over a string
for("hello", c) {
    print(c);
}

// Sum elements
sum = 0
for([1, 2, 3, 4, 5], v) {
    sum += v
}
print(sum);          // 15
```

### Break and Continue
```sard
// break stops the nearest loop
for([1, 2, 3, 4], v) {
    if (v = 3) {
        break
    }
    print(v)         // 1, 2
}

// continue starts the next iteration
out = []
for([1, 2, 3, 4], v) {
    if (v = 3) {
        continue
    }
    out = out + [v]
}
print(out)           // [1, 2, 4]
```

Both forms also accept parentheses: `break()` and `continue()`. They affect only the innermost loop and raise a runtime error when used outside one.

## Built-ins

| Object | Description |
|--------|-------------|
| `print` | Print arguments to output |
| `input` | Print an optional prompt and return one line read from the console |
| `len` | Length of array or string |
| `type` | Type name of a value as a string (`integer`, `string`, `array`, ...) |
| `args` / `argv` | Command-line parameters after the script file, as a string array |
| `import` | Load and run a script file once; its definitions stay available |
| `run` | Execute a script file in a fresh scope, every call |
| `upper` / `lower` / `trim` | Case conversion, whitespace trim |
| `split` / `join` | String <-> array on a separator |
| `replace` / `find` / `contains` | Substring replace, 0-based index (-1 = absent), substring test |
| `concat` | Join the text forms of all arguments (also `"x {v} y"` interpolation) |
| `..` | Integer range: `for (1..10, i)` or `nums = 1..4` |
| `now` | Current date/time as `date` |
| `timestamp` | Current Unix timestamp as `integer` |
| `namespace` / `extend` | Create / grow a namespace object with a named block |
| `if` / `while` / `loop` / `for` | Control flow constructs |
| `break` | Terminate the nearest enclosing loop |
| `continue` | Skip the rest of the current loop iteration |
| `exit` | Return a value from the current callable |
| `try` / `catch` / `finally` | Run a block; handle a runtime error with `catch(e)`; `finally` always runs |

```sard
arr = [10, 20, 30];
print(len(arr));       // 3
print(len("hello"));   // 5
print(type(arr));      // array
print(now);            // current date/time
print(timestamp);      // current Unix timestamp
```

`input` writes its optional prompt and returns the line the user types:

```sard
name = input("Your name: ");
print("Hello, " + name + "!");
```

It reads through a host-replaceable Pascal function pointer
(`SardBuiltins.SardInputFunc`). Console programs get the default raw UTF-8 line
reader automatically; embedded hosts (for example a game with its own console
emulation) can install a different reader, including when there is no real
console.

## Comments

```sard
// Single-line comment

/*
 * Multi-line comment
 * (does not nest)
 */
```

## Examples

### Fibonacci
```sard
fib : (n) {
    = if (n <= 1) {
        n
    } else {
        fib(n - 1) + fib(n - 2)
    }
}

print(fib(10));  // 55
```

### Bank Account with Interest
```sard
account : {
    balance : currency = $0;

    deposit : (amount : currency) {
        balance = balance + amount;
        = balance;
    };

    apply_interest : (rate) {
        interest = balance * rate;
        balance = balance + interest;
        = balance;
    };
}

my_acc = ~account;
my_acc.deposit($1000);
my_acc.apply_interest(5%);    // Add 5% interest
print(my_acc.balance);       // $1050
```

### Array Operations
```sard
numbers = [10, 20, 30, 40, 50];

// Sum all elements
sum = 0;
for(numbers, v) {
    sum += v;
}
print(sum);  // 150
```

## Language Philosophy

1. **Consistency**: Everything is an object; blocks are expressions, except operators and flow controls
2. **Flexibility**: Choose dynamic or static typing as needed
3. **Precision**: Built-in support for financial calculations
4. **Extensibility**: All constructs can be overridden or extended
5. **Clarity**: Minimal reserved words; symbols have fixed meanings

## Implementation Notes

- Can be embedded in host applications (Pascal, JS, C, Rust, Python, etc.)
- Supports multi-threaded execution with independent AST trees
- UTF-8 source encoding throughout
- Case-insensitive identifiers
- **Pascal-only runtime**: the implementation lives in `src/` (FPC, Delphi-compatible). The normative grammar is [`grammar.ebnf`](grammar.ebnf), annotated by [`GRAMMAR.md`](GRAMMAR.md); Sard has no Java/ANTLR dependency.
- The runtime performance plan is in [`roadmap/README.md`](roadmap/README.md); interpreter module layout is in [`doc/interpreter-modules.md`](doc/interpreter-modules.md).

---

**Version**: 1.0  
**License**: See LICENSE file  
**Repository**: https://github.com/zaher/sard
