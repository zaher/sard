# Sard Examples

Runnable examples for the Sard scripting language.

## Scripts

Plain `.sard` scripts you can run with the interpreter:

```cmd
..\bin\sard.exe hello.sard
```

| File | Shows |
|------|-------|
| `hello.sard` | Printing, a callable object, a `for` loop, arithmetic |

## Embedding demo

`embed_demo.lpr` is a small host program that embeds the Sard interpreter. It
mirrors what the console host (`src/SardConsole.pas`) does internally:

1. Lex the source (`TLexer`).
2. Parse it to an AST (`TParser`).
3. Execute it with a `TInterpreter`, registering the math library.

It also shows how to pass program arguments (exposed to scripts as `args` /
`argv`) and how to load a script from a file.

### Build and run

Needs Free Pascal on `PATH` and the units in `../src`:

```cmd
compile_embed.cmd
embed_demo.exe
```

### The embedding API in brief

```pascal
uses SardTypes, SardLexer, SardParser, SardInterp, SardMath;

var
  Lexer: TLexer;
  Parser: TParser;
  AST: TASTNode;
  Interp: TInterpreter;
  MathLib: TMathLibrary;
begin
  Lexer := TLexer.Create(Source);      // Source: string (UTF-8)
  Parser := TParser.Create(Lexer);
  AST := Parser.ParseProgram;
  Interp := TInterpreter.Create;
  MathLib := TMathLibrary.Create;
  MathLib.RegisterIn(Interp);          // sqrt, round, min, max, ...
  Interp.SetProgramArgs(['a', 'b']);   // optional: script `args`
  Interp.ScriptDir := SomeDir;         // optional: import/run base dir
  Interp.Execute(AST);
  // ... free Interp, AST, Parser, Lexer when done
end;
```

`print` writes to the program's standard output. A host can redirect `Output`
to capture it, and can replace `SardBuiltins.SardInputFunc` to supply its own
`input()` reader (useful when there is no real console).