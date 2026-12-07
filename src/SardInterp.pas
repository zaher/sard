unit SardInterp;

{$ifdef FPC}
{$mode delphi}{$H+}
{$endif}

interface

uses
  SysUtils, Classes, Generics.Collections, SardSupport,
  SardTypes, SardOperators, SardRuntimeAPI, SardBuiltins, SardLValues, SardCalls,
  SardEval, SardLexer, SardParser;

type
  TInterpreter = class(TSardRuntime)
  private
    FRoot: TSardValue;
    FBreakDepth: Integer;
    FContinueDepth: Integer;
    { Recursion guard state. FRecursionDepth counts nested user-callable
      invocations; FRecursionLimit is the maximum allowed (0 = disabled). }
    FRecursionDepth: Integer;
    FRecursionLimit: Integer;
    { Integer/currency overflow policy (R-11); defaults to opError. }
    FOverflowPolicy: TOverflowPolicy;
    FReturnValue: TSardValue;
    FHasReturn: Boolean;
    FExitValue: TSardValue;
    FHasExit: Boolean;
    FNoAutoCall: Boolean;
    { Set by the "?" safe operator while evaluating its operand; see
      TSardRuntime.SafeMode. }
    FSafeMode: Boolean;
    FScriptDir: string;
    { Already-imported script paths (lowercased absolute names). A hash set
      keeps the once-per-file import guard O(1) instead of scanning a list. }
    FImports: TDictionary<string, Boolean>;
    { Script files currently being executed (lowercased absolute names), innermost
      last. Guards `run` against re-entering a file that is already on the call
      chain, so a self/mutual `run` cycle raises a clean error instead of
      overflowing the native stack. Import relies on FImports (mark-before-run),
      so this list is only consulted for run-style calls. }
    FActiveFiles: TStringList;
  public
    constructor Create;
    destructor Destroy; override;
    procedure Execute(Node: TASTNode);

    { Registration ----------------------------------------------------------- }
    procedure RegisterBuiltin(const Name: string; Handler: TBuiltinHandler); overload;
    procedure RegisterBuiltin(const Name: string; Handler: TBuiltinHandler; const RawArgIndexes: TIntegerArray); overload;

    { Host information -------------------------------------------------------- }
    { Binds the program parameter array to the root members `args` and `argv`
      (both names share one array of strings). Create starts with an empty
      array so embedded hosts need not call this. }
    procedure SetProgramArgs(const Values: array of string);
    procedure InitProgramArgs;
    function ResolveScriptPath(const FileName: string): string;

    { Script file host hook for the import/run builtins. }
    function GetScriptDir: string; override;
    procedure SetScriptDir(const Value: string); override;
    function RunScriptFile(const FileName: string; OncePerFile: Boolean;
      Scope: TSardValue): TSardValue; override;
    function IsImported(const FileName: string): Boolean; override;

    { Marks the top-level entry script as currently executing, so a `run` that
      re-enters it (directly or through a cycle of files) is caught by the same
      active-file guard that protects `run` cycles. The host calls this once
      before executing the entry script; the mark lives for the interpreter's
      lifetime. No-op for an empty name (stdin / REPL). }
    procedure EnterScript(const FileName: string);

    { Shared services exposed to libraries and extracted modules ------------- }
    function NewValue: TSardValue; override;
    function NewScope(Parent: TSardValue): TSardValue; override;
    function EvalExpression(Node: TASTNode; Scope: TSardValue): TSardValue; override;
    function EvalStatements(Node: TASTNode; Scope: TSardValue): TSardValue; override;
    function EvalCall(Node: TASTNode; Scope: TSardValue): TSardValue; override;
    function EvalAssign(Node: TASTNode; Scope: TSardValue): TSardValue; override;
    function ExecuteBlock(Body: TASTNode; Scope: TSardValue): TSardValue; override;
    function CoerceValue(Value: TSardValue; const TargetType: string): TSardValue; override;
    function IsTruthy(Value: TSardValue): Boolean; override;

    { Execution state exposed to control-flow builtins ----------------------- }
    function GetRoot: TSardValue; override;
    function GetNoAutoCall: Boolean; override;
    procedure SetNoAutoCall(Value: Boolean); override;
    function GetSafeMode: Boolean; override;
    procedure SetSafeMode(Value: Boolean); override;
    function GetBreakDepth: Integer; override;
    procedure SetBreakDepth(Value: Integer); override;
    function GetContinueDepth: Integer; override;
    procedure SetContinueDepth(Value: Integer); override;
    function GetRecursionDepth: Integer; override;
    procedure SetRecursionDepth(Value: Integer); override;
    function GetRecursionLimit: Integer; override;
    procedure SetRecursionLimit(Value: Integer); override;
    function GetOverflowPolicy: TOverflowPolicy; override;
    procedure SetOverflowPolicy(Value: TOverflowPolicy); override;
    function GetReturnValue: TSardValue; override;
    procedure SetReturnValue(Value: TSardValue); override;
    function GetHasReturn: Boolean; override;
    procedure SetHasReturn(Value: Boolean); override;
    function GetExitValue: TSardValue; override;
    procedure SetExitValue(Value: TSardValue); override;
    function GetHasExit: Boolean; override;
    procedure SetHasExit(Value: Boolean); override;
  end;

implementation

{ TInterpreter }

constructor TInterpreter.Create;
begin
  inherited;
  FRoot := TSardValue.Create;
  FRoot.Kind := vkObject;
  FBreakDepth := 0;
  FContinueDepth := 0;
  FRecursionDepth := 0;
  { Sensible default: deep enough for legitimate recursion, low enough to
    surface a friendly error before the native stack gives out. The native
    stack overflows around 7000-8000 CallUserCallable frames on a default
    Windows stack, so 5000 leaves headroom. Hosts may override via
    RecursionLimit; 0 disables the guard. }
  FRecursionLimit := 5000;
  { Integer/currency overflow default (R-11): raise a catchable error rather
    than silently wrapping. Hosts may override via OverflowPolicy. }
  FOverflowPolicy := opError;
  FReturnValue := nil;
  FHasReturn := False;
  FExitValue := nil;
  FHasExit := False;
  FNoAutoCall := False;
  FSafeMode := False;
  FScriptDir := '';
  FImports := TDictionary<string, Boolean>.Create;
  FActiveFiles := TStringList.Create;

  { Constants }
  FRoot.SetMember('true', ValueTrue);
  FRoot.SetMember('false', ValueFalse);

  { Core builtins }
  RegisterBuiltin('print',     @BuiltInPrint);
  RegisterBuiltin('input',     @BuiltInInput);
  RegisterBuiltin('if',        @BuiltInIf);
  RegisterBuiltin('while',     @BuiltInWhile, [0]);
  RegisterBuiltin('loop',      @BuiltInLoop, [1]);
  RegisterBuiltin('for',       @BuiltInFor, [0, 1]);
  RegisterBuiltin('break',     @BuiltInBreak);
  RegisterBuiltin('continue',  @BuiltInContinue);
  RegisterBuiltin('exit',      @BuiltInExit);
  RegisterBuiltin('try',       @BuiltInTry);
  RegisterBuiltin('dict',      @BuiltInDict);
  RegisterBuiltin('len',       @BuiltInLen);
  RegisterBuiltin('type',      @BuiltInType);
  RegisterBuiltin('now',       @BuiltInNow);
  RegisterBuiltin('timestamp', @BuiltInTimestamp);
  RegisterBuiltin('sleep',     @BuiltInSleep);
  RegisterBuiltin('clock',     @BuiltInClock);
  RegisterBuiltin('namespace', @BuiltInNamespace);
  RegisterBuiltin('extend',    @BuiltInExtend);
  RegisterBuiltin('import',    @BuiltInImport);
  RegisterBuiltin('run',       @BuiltInRun);
  RegisterBuiltin('upper',     @BuiltInUpper);
  RegisterBuiltin('lower',     @BuiltInLower);
  RegisterBuiltin('trim',      @BuiltInTrim);
  RegisterBuiltin('split',     @BuiltInSplit);
  RegisterBuiltin('join',      @BuiltInJoin);
  RegisterBuiltin('replace',   @BuiltInReplace);
  RegisterBuiltin('find',      @BuiltInFind);
  RegisterBuiltin('contains',  @BuiltInContains);
  RegisterBuiltin('concat',    @BuiltInConcat);

  { Program parameters: embedded hosts replace these via SetProgramArgs. }
  InitProgramArgs;

  { Object destructors: Release calls SardDtorHook while this thread has a
    live interpreter (cleared in Destroy, so shutdown does not run dtors). }
  SardTypes.SardDtorHook := SardCalls.RunDtorHook;
  SardCalls.DtorRuntime := Self;
end;

destructor TInterpreter.Destroy;
begin
  if SardCalls.DtorRuntime = Self then
    SardCalls.DtorRuntime := nil;
  FImports.Free;
  FActiveFiles.Free;
  FRoot.Release;
  if FReturnValue <> nil then
    FReturnValue.Release;
  if FExitValue <> nil then
    FExitValue.Release;
  inherited;
end;

function TInterpreter.NewValue: TSardValue;
begin
  Result := TSardValue.Create;
end;

function TInterpreter.NewScope(Parent: TSardValue): TSardValue;
begin
  Result := TSardValue.Create;
  Result.Kind := vkObject;
  Result.IsScope := True;
  Result.SetParent(Parent);
end;

function TInterpreter.GetBreakDepth: Integer;
begin
  Result := FBreakDepth;
end;

procedure TInterpreter.SetBreakDepth(Value: Integer);
begin
  FBreakDepth := Value;
end;

function TInterpreter.GetContinueDepth: Integer;
begin
  Result := FContinueDepth;
end;

procedure TInterpreter.SetContinueDepth(Value: Integer);
begin
  FContinueDepth := Value;
end;

function TInterpreter.GetRecursionDepth: Integer;
begin
  Result := FRecursionDepth;
end;

procedure TInterpreter.SetRecursionDepth(Value: Integer);
begin
  FRecursionDepth := Value;
end;

function TInterpreter.GetRecursionLimit: Integer;
begin
  Result := FRecursionLimit;
end;

procedure TInterpreter.SetRecursionLimit(Value: Integer);
begin
  FRecursionLimit := Value;
end;

function TInterpreter.GetOverflowPolicy: TOverflowPolicy;
begin
  Result := FOverflowPolicy;
end;

procedure TInterpreter.SetOverflowPolicy(Value: TOverflowPolicy);
begin
  FOverflowPolicy := Value;
end;

function TInterpreter.GetReturnValue: TSardValue;
begin
  Result := FReturnValue;
end;

procedure TInterpreter.SetReturnValue(Value: TSardValue);
begin
  FReturnValue := Value;
end;

function TInterpreter.GetHasReturn: Boolean;
begin
  Result := FHasReturn;
end;

procedure TInterpreter.SetHasReturn(Value: Boolean);
begin
  FHasReturn := Value;
end;

function TInterpreter.GetExitValue: TSardValue;
begin
  Result := FExitValue;
end;

procedure TInterpreter.SetExitValue(Value: TSardValue);
begin
  FExitValue := Value;
end;

function TInterpreter.GetHasExit: Boolean;
begin
  Result := FHasExit;
end;

procedure TInterpreter.SetHasExit(Value: Boolean);
begin
  FHasExit := Value;
end;

function TInterpreter.GetRoot: TSardValue;
begin
  Result := FRoot;
end;

function TInterpreter.GetNoAutoCall: Boolean;
begin
  Result := FNoAutoCall;
end;

procedure TInterpreter.SetNoAutoCall(Value: Boolean);
begin
  FNoAutoCall := Value;
end;

function TInterpreter.GetSafeMode: Boolean;
begin
  Result := FSafeMode;
end;

procedure TInterpreter.SetSafeMode(Value: Boolean);
begin
  FSafeMode := Value;
end;

procedure TInterpreter.Execute(Node: TASTNode);
var
  Ret: TSardValue;
begin
  if FExitValue <> nil then
    FExitValue.Release;
  FExitValue := nil;
  FHasExit := False;
  Ret := EvalStatements(Node, FRoot);
  if Ret <> nil then
    Ret.Release;
end;

procedure TInterpreter.RegisterBuiltin(const Name: string; Handler: TBuiltinHandler);
begin
  RegisterBuiltin(Name, Handler, []);
end;

procedure TInterpreter.RegisterBuiltin(const Name: string; Handler: TBuiltinHandler; const RawArgIndexes: TIntegerArray);
var
  Obj: TSardValue;
  I: Integer;
begin
  Obj := TSardValue.Create;
  Obj.Kind := vkObject;
  Obj.Callable := True;
  Obj.BuiltinHandler := Handler;
  SetLength(Obj.RawArgIndexes, Length(RawArgIndexes));
  for I := 0 to High(RawArgIndexes) do
    Obj.RawArgIndexes[I] := RawArgIndexes[I];
  FRoot.SetMember(lower(Name), Obj);
  Obj.Release;
end;

function TInterpreter.ExecuteBlock(Body: TASTNode; Scope: TSardValue): TSardValue;
var
  NewScopeObj: TSardValue;
  SavedReturn: TSardValue;
  SavedHasReturn: Boolean;
begin
  Result := NullValue;
  if Body = nil then Exit;
  NewScopeObj := NewScope(Scope);
  SavedReturn := FReturnValue;
  SavedHasReturn := FHasReturn;
  FReturnValue := nil;
  FHasReturn := False;
  try
    Result := EvalStatements(Body, NewScopeObj);
  finally
    NewScopeObj.Release;
    if FReturnValue <> nil then
      FReturnValue.Release;
    FReturnValue := SavedReturn;
    FHasReturn := SavedHasReturn;
  end;
end;

function TInterpreter.EvalExpression(Node: TASTNode; Scope: TSardValue): TSardValue;
begin
  Result := SardEval.EvalNode(Self, Node, Scope);
end;

function TInterpreter.EvalStatements(Node: TASTNode; Scope: TSardValue): TSardValue;
begin
  Result := SardEval.EvalStatements(Self, Node, Scope);
end;

function TInterpreter.EvalCall(Node: TASTNode; Scope: TSardValue): TSardValue;
begin
  Result := SardCalls.EvalCall(Self, Node, Scope);
end;

function TInterpreter.EvalAssign(Node: TASTNode; Scope: TSardValue): TSardValue;
begin
  Result := SardLValues.EvalAssign(Self, Node, Scope);
end;

function TInterpreter.CoerceValue(Value: TSardValue; const TargetType: string): TSardValue;
begin
  Result := SardOperators.CoerceValue(Value, TargetType);
end;

function TInterpreter.IsTruthy(Value: TSardValue): Boolean;
begin
  Result := SardOperators.IsTruthy(Value);
end;

{ Build a vkArray of vkString values and bind it to root members `args`
  and `argv` (both names share the one array). The array holds owned
  references to its elements; the creation ref is dropped at the end. }
procedure TInterpreter.SetProgramArgs(const Values: array of string);
var
  Arr, V: TSardValue;
  I: Integer;
begin
  Arr := NewValue;
  Arr.Kind := vkArray;
  for I := Low(Values) to High(Values) do
  begin
    V := NewValue;
    V.Kind := vkString;
    V.StrValue := Values[I];
    Arr.ArrayItems.Add(V); { the array owns the creation reference }
  end;
  FRoot.SetMember('args', Arr);
  FRoot.SetMember('argv', Arr);
  Arr.Release;
end;

procedure TInterpreter.InitProgramArgs;
var
  Empty: array of string;
begin
  SetProgramArgs(Empty);
end;

{ Resolve FileName to an absolute path. The name is first tried relative
  to ScriptDir (module files sit next to the script), then against the
  current directory; absolute names only match through the second route.
  The result is an existing file when one was found; otherwise the
  current-directory expansion is returned for the error message. }
function TInterpreter.ResolveScriptPath(const FileName: string): string;
var
  Candidate: string;
begin
  Result := '';
  if FScriptDir <> '' then
  begin
    Candidate := ExpandFileName(IncludeTrailingPathDelimiter(FScriptDir) + FileName);
    if FileExists(Candidate) then
      Result := Candidate;
  end;
  if Result = '' then
    Result := ExpandFileName(FileName);
end;

{ import/run host hook: load, parse and execute a file. OncePerFile keeps a
  set of already-imported paths (added BEFORE the run, so cyclic imports
  terminate). Scope nil runs the body in the root scope (import); a scope
  runs it there (run passes a fresh child per call). The file body runs with
  its own return state so a trailing `=` sets our value instead of aborting
  the calling block. }
function TInterpreter.RunScriptFile(const FileName: string; OncePerFile: Boolean;
  Scope: TSardValue): TSardValue;
var
  Full, Key, Source: string;
  Lexer: TLexer;
  Parser: TParser;
  AST: TASTNode;
  Ret: TSardValue;
  SavedReturn: TSardValue;
  SavedHasReturn: Boolean;
begin
  if FileName = '' then
    raise ESardError.Create('import/run requires a file name');
  Full := ResolveScriptPath(FileName);
  if not FileExists(Full) then
    raise ESardError.Create('File not found: ' + FileName);
  Key := LowerCase(Full);
  if OncePerFile then
  begin
    if FImports.ContainsKey(Key) then
      Exit(NullValue);
    FImports.AddOrSetValue(Key, True); { mark first: import cycles stop here }
  end
  else
  { `run` executes on every call, so it has no once-per-file mark to stop a
    cycle. Guard it with the active-file chain instead: if this file is already
    being run further up the chain, raise a clean error rather than recursing
    until the native stack overflows. }
  if FActiveFiles.IndexOf(Key) >= 0 then
    raise ESardError.Create('run cycle detected: ' + FileName);
  FActiveFiles.Add(Key);
  try
    Source := LoadSourceFile(Full);
    Lexer := TLexer.Create(Source);
    try
      Parser := TParser.Create(Lexer);
      try
        AST := Parser.ParseProgram;
        try
          SavedReturn := FReturnValue;
          SavedHasReturn := FHasReturn;
          FReturnValue := nil;
          FHasReturn := False;
          try
            if Scope <> nil then
              Ret := EvalStatements(AST, Scope)
            else
              Ret := EvalStatements(AST, FRoot);
          finally
            if FReturnValue <> nil then
              FReturnValue.Release;
            FReturnValue := SavedReturn;
            FHasReturn := SavedHasReturn;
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
  finally
    FActiveFiles.Delete(FActiveFiles.IndexOf(Key));
  end;
  if Ret = nil then
    Ret := NullValue;
  Result := Ret;
end;

function TInterpreter.IsImported(const FileName: string): Boolean;
begin
  Result := FImports.ContainsKey(LowerCase(ResolveScriptPath(FileName)));
end;

procedure TInterpreter.EnterScript(const FileName: string);
var
  Key: string;
begin
  if FileName = '' then
    Exit;
  Key := LowerCase(ResolveScriptPath(FileName));
  if FActiveFiles.IndexOf(Key) < 0 then
    FActiveFiles.Add(Key);
end;

function TInterpreter.GetScriptDir: string;
begin
  Result := FScriptDir;
end;

procedure TInterpreter.SetScriptDir(const Value: string);
begin
  FScriptDir := Value;
end;

end.
