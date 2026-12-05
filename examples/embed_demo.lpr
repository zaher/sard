program EmbedDemo;

{ Minimal example of embedding the Sard interpreter in a host application.

  This mirrors what the console host (src/SardConsole.pas) does internally:
  lex the source, parse it to an AST, then execute it with a TInterpreter.

  Build with compile_embed.cmd (needs Free Pascal on PATH and the units in
  ../src). Run:  embed_demo.exe }

{$mode objfpc}{$H+}

uses
  SysUtils, SardSupport,
  SardTypes, SardLexer, SardParser, SardInterp, SardMath;

{ Run one Sard source string.

  BaseDir is used to resolve import/run module names (pass '' when the script
  does not load files). Args are the program parameters exposed to the script
  as the `args`/`argv` root members. }
procedure RunSardSource(const Source, BaseDir: string; const Args: array of string);
var
  Lexer: TLexer;
  Parser: TParser;
  AST: TASTNode;
  Interp: TInterpreter;
  MathLib: TMathLibrary;
begin
  Lexer := TLexer.Create(Source);
  try
    Parser := TParser.Create(Lexer);
    try
      AST := Parser.ParseProgram;
      try
        Interp := TInterpreter.Create;
        try
          MathLib := TMathLibrary.Create;
          try
            MathLib.RegisterIn(Interp);
          finally
            MathLib.Free;
          end;
          if Length(Args) > 0 then
            Interp.SetProgramArgs(Args);
          Interp.ScriptDir := BaseDir;
          Interp.Execute(AST);
        finally
          Interp.Free;
        end;
      finally
        AST.Free;
      end;
    finally
      Parser.Free;
    end;
  finally
    Lexer.Free;
  end;
end;

begin
  WriteLn('Sard embedding demo');
  WriteLn('===================');
  WriteLn;

  WriteLn('1. An inline script:');
  RunSardSource('print("Hello from an embedded Sard interpreter!")', '', []);
  WriteLn;

  WriteLn('2. A script that reads its program arguments:');
  RunSardSource('for(args, a) { print("  arg: " + a) }', '', ['alpha', 'beta', 'gamma']);
  WriteLn;

  WriteLn('3. A script that uses the math library:');
  RunSardSource('print("  sqrt(144) = " + string(sqrt(144)))', '', []);
  WriteLn;

  WriteLn('4. Loading and running a .sard file (hello.sard):');
  if FileExists('hello.sard') then
    RunSardSource(LoadSourceFile('hello.sard'), '', [])
  else
    WriteLn('  (hello.sard not found; run this demo from the examples directory)');
  WriteLn;

  WriteLn('Done.');
end.