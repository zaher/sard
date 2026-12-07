unit SardConsole;

{$ifdef FPC}
{$mode objfpc}{$H+}
{$endif}

interface

uses
  SysUtils, SardSupport,
  SardTypes, SardLexer, SardParser, SardInterp, SardMath;

procedure RunConsole;

implementation

{$ifndef FPC}
const
  LineEnding = sLineBreak;
{$endif}

{$IFDEF WINDOWS}
uses
  Windows;
{$ENDIF}

{ Host-selected integer/currency overflow policy (R-11). The language itself has
  no overflow syntax; a host (here, the console) chooses the policy before the
  script runs. opError is the default. Set via the --overflow=<policy> command
  line flag or, for embedders, by assigning Interp.OverflowPolicy directly. }
var
  HostOverflowPolicy: TOverflowPolicy = opError;

{ Parse a policy name (case-insensitive) into a TOverflowPolicy. Returns False
  for an unknown name so the caller can report it. }
function ParseOverflowPolicy(const S: string; out Policy: TOverflowPolicy): Boolean;
begin
  if SameText(S, 'error') then
    Policy := opError
  else if SameText(S, 'wrap') then
    Policy := opWrap
  else if SameText(S, 'promote') then
    Policy := opPromote
  else
    Exit(False);
  Result := True;
end;

{ Prepare the console for UTF-8 output.

  Sard treats source text and string values as UTF-8 byte strings. Two
  things get in the way of that on Windows:

  1. FPC's text layer converts an output string through the console code
     page whenever that differs from the string's own code page, turning
     non-ASCII bytes into '?'. Pointing Output's code page at the system
     default makes it match the strings Sard produces, so their bytes are
     written verbatim instead of converted.

  2. The console interprets output bytes with its output code page. Switch
     it to UTF-8 so the verbatim UTF-8 bytes display correctly. This is
     done only when the output is a real console; redirected output is
     already correct UTF-8 and must keep its bytes. }
procedure SetupConsole;
begin
  {$ifdef WINDOWS}
  if GetFileType(GetStdHandle(STD_OUTPUT_HANDLE)) = FILE_TYPE_CHAR then
    SetConsoleOutputCP(CP_UTF8);
  {$endif}
  {$ifdef FPC}
  SetTextCodePage(Output, DefaultSystemCodePage);
  {$endif}
end;

function StdinIsInteractive: Boolean;
{$IFDEF WINDOWS}
begin
  Result := GetFileType(GetStdHandle(STD_INPUT_HANDLE)) = FILE_TYPE_CHAR;
end;
{$ELSE}
begin
  { No portable detection here: assume a terminal. Redirected input still
    works line by line in the REPL, and "sard -" reads a full script. }
  Result := True;
end;
{$ENDIF}

function ReadStdinAll: string;
var
  C: Char;
begin
  { Read raw bytes: ReadLn into a string runs the bytes through FPC's
    codepage conversion on Windows and corrupts UTF-8 text. The lexer
    handles \n and \r\n line endings and strips a leading BOM. }
  Result := '';
  while not EOF(Input) do
  begin
    Read(C);
    Result := Result + C;
  end;
end;

function EndsContWord(const S: string): Boolean;
var
  J, E: Integer;
  W: string;
begin
  Result := False;
  J := Length(S);
  while (J > 0) and (S[J] <= ' ') do
    Dec(J);
  E := J;
  while (J > 0) and (S[J] > ' ') do
    Dec(J);
  W := LowerCase(Copy(S, J + 1, E - J));
  Result := (W = 'else') or (W = 'catch') or (W = 'finally');
end;

{ REPL statement boundary: a buffer is unfinished while brackets, strings
  or curly comments/regions are still open, or the last word is a block
  continuation (else / catch / finally). }
function BufferIncomplete(const S: string): Boolean;
var
  I, Depth: Integer;
  C, Q, Pending: Char;
  InStr, OpenComment: Boolean;
begin
  Depth := 0;
  InStr := False;
  OpenComment := False;
  Pending := #0;
  Q := #0;
  I := 1;
  while I <= Length(S) do
  begin
    C := S[I];
    if InStr then
    begin
      if C = Q then
        InStr := False;
      Inc(I);
    end
    else if (C = '"') or (C = #39) then
    begin
      InStr := True;
      Q := C;
      Inc(I);
    end
    else if (C = '/') and (I < Length(S)) and (S[I + 1] = '/') then
    begin
      while (I <= Length(S)) and (S[I] <> #10) do
        Inc(I);
    end
    else if (C = '{') and (I < Length(S)) and ((S[I + 1] = '*') or (S[I + 1] = '?')) then
    begin
      { curly comment or preprocessor region: skip to the matching closer }
      OpenComment := True;
      Pending := S[I + 1];
      Inc(I, 2);
      while I <= Length(S) do
      begin
        if (S[I] = Pending) and (I < Length(S)) and (S[I + 1] = '}') then
        begin
          OpenComment := False;
          Inc(I, 2);
          Break;
        end;
        Inc(I);
      end;
    end
    else
    begin
      if (C = '{') or (C = '(') or (C = '[') then
        Inc(Depth)
      else if (C = '}') or (C = ')') or (C = ']') then
        Dec(Depth);
      Inc(I);
    end;
  end;
  Result := (Depth > 0) or InStr or OpenComment or EndsContWord(S);
end;

procedure RunScript(const Source: string; const BaseDir: string;
  const EntryFile: string; const ScriptArgs: array of string);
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
          if Length(ScriptArgs) > 0 then
            Interp.SetProgramArgs(ScriptArgs);
          Interp.ScriptDir := BaseDir;
          Interp.OverflowPolicy := HostOverflowPolicy;
          { Mark the entry script so a run cycle that re-enters it is caught
            by the active-file guard instead of overflowing the stack. }
          Interp.EnterScript(EntryFile);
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

procedure RunREPL(const ScriptArgs: array of string);
var
  Interp: TInterpreter;
  MathLib: TMathLibrary;
  Line, Buf, Cmd: string;
  Lexer: TLexer;
  Parser: TParser;
  AST: TASTNode;
begin
  WriteLn('sard interactive - type exit to leave');
  Interp := TInterpreter.Create;
  try
    MathLib := TMathLibrary.Create;
    try
      MathLib.RegisterIn(Interp);
    finally
      MathLib.Free;
    end;
    if Length(ScriptArgs) > 0 then
      Interp.SetProgramArgs(ScriptArgs);
    Interp.ScriptDir := GetCurrentDir;
    Interp.OverflowPolicy := HostOverflowPolicy;
    Buf := '';
    while True do
    begin
      if Buf = '' then Write('sard> ') else Write('  ... ');
      if not ReadInputLine(Line) then
        Break;
      Cmd := LowerCase(Trim(Line));
      if (Buf = '') and ((Cmd = 'exit') or (Cmd = 'quit')) then
        Break;
      Buf := Buf + Line + LineEnding;
      if BufferIncomplete(Buf) then
        Continue;
      try
        Lexer := TLexer.Create(Buf);
        try
          Parser := TParser.Create(Lexer);
          try
            AST := Parser.ParseProgram;
            try
              Interp.Execute(AST);
            finally
              AST.Free;
            end;
          finally
            Parser.Free;
          end;
        finally
          Lexer.Free;
        end;
        { Top-level "= value" shows its result; exit leaves the REPL. }
        if Interp.HasReturn and (Interp.ReturnValue <> nil) then
          WriteLn(Interp.ReturnValue.AsString);
        if Interp.ReturnValue <> nil then
        begin
          Interp.ReturnValue.Release;
          Interp.ReturnValue := nil;
        end;
        Interp.HasReturn := False;
        if Interp.HasExit then
          Break;
      except
        on E: ESardError do
          WriteLn(E.Message);
        on E: Exception do
          WriteLn('Error: ', E.Message);
      end;
      Buf := '';
    end;
  finally
    Interp.Free;
  end;
end;

procedure Run;
var
  Source, FileName: string;
  ScriptArgs: array of string;
  RawArgs: array of string;
  I, N: Integer;
  Policy: TOverflowPolicy;
begin
  { Collect all parameters, pulling out a host --overflow=<policy> flag (R-11)
    before anything else so it applies to whichever run mode follows. The flag
    is a host option, not script language surface. The remaining parameters
    become ScriptArgs in their original order. }
  SetLength(RawArgs, ParamCount);
  for I := 1 to ParamCount do
    RawArgs[I - 1] := ParamStr(I);

  N := 0;
  SetLength(ScriptArgs, ParamCount);
  for I := 0 to High(RawArgs) do
  begin
    if SameText(Copy(RawArgs[I], 1, Length('--overflow=')), '--overflow=') then
    begin
      if not ParseOverflowPolicy(Copy(RawArgs[I], Length('--overflow=') + 1,
          MaxInt), Policy) then
        raise ESardError.CreateFmt(
          'Unknown overflow policy ''%s'' (use error, wrap, or promote)',
          [Copy(RawArgs[I], Length('--overflow=') + 1, MaxInt)]);
      HostOverflowPolicy := Policy;
    end
    else
    begin
      ScriptArgs[N] := RawArgs[I];
      Inc(N);
    end;
  end;
  SetLength(ScriptArgs, N);

  if (N >= 1) and (ScriptArgs[0] = '-i') then
  begin
    { sard -i: force the REPL even with redirected input. Drop the -i flag and
      pass the rest as script args. }
    Delete(ScriptArgs, 0, 1);
    RunREPL(ScriptArgs);
  end
  else if (N >= 1) and (ScriptArgs[0] <> '-') then
  begin
    FileName := ScriptArgs[0];
    Source := LoadSourceFile(FileName);
    { Drop the script filename; the remaining parameters are the script args. }
    Delete(ScriptArgs, 0, 1);
    RunScript(Source, ExtractFilePath(FileName), FileName, ScriptArgs);
  end
  else if (N >= 1) or (not StdinIsInteractive) then
  begin
    { sard -  or  piped input: run standard input as one script. }
    if N >= 1 then
      Delete(ScriptArgs, 0, 1);
    RunScript(ReadStdinAll, GetCurrentDir, '', ScriptArgs);
  end
  else
    RunREPL(ScriptArgs);
end;

procedure RunConsole;
begin
  SetupConsole;
  try
    Run;
  except
    on E: ESardError do
    begin
      WriteLn(E.Message);
      Halt(1);
    end;
    on E: Exception do
    begin
      WriteLn('Error: ', E.Message);
      Halt(1);
    end;
  end;
end;

end.
