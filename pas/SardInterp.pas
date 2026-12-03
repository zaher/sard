unit SardInterp;

{$ifdef FPC}
{$mode delphi}{$H+}
{$endif}

interface

uses
  SysUtils,
  SardTypes, SardOperators, SardRuntimeAPI, SardBuiltins, SardLValues, SardCalls,
  SardEval;

type
  TInterpreter = class(TSardRuntime)
  private
    FRoot: TSardValue;
    FBreakDepth: Integer;
    FContinueDepth: Integer;
    FReturnValue: TSardValue;
    FHasReturn: Boolean;
    FExitValue: TSardValue;
    FHasExit: Boolean;
    FNoAutoCall: Boolean;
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
    function GetBreakDepth: Integer; override;
    procedure SetBreakDepth(Value: Integer); override;
    function GetContinueDepth: Integer; override;
    procedure SetContinueDepth(Value: Integer); override;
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
  FReturnValue := nil;
  FHasReturn := False;
  FExitValue := nil;
  FHasExit := False;
  FNoAutoCall := False;

  { Constants }
  FRoot.SetMember('true', ValueTrue);
  FRoot.SetMember('false', ValueFalse);

  { Core builtins }
  RegisterBuiltin('print',     @BuiltInPrint);
  RegisterBuiltin('if',        @BuiltInIf);
  RegisterBuiltin('while',     @BuiltInWhile, [0]);
  RegisterBuiltin('loop',      @BuiltInLoop, [1]);
  RegisterBuiltin('for',       @BuiltInFor, [1]);
  RegisterBuiltin('break',     @BuiltInBreak);
  RegisterBuiltin('continue',  @BuiltInContinue);
  RegisterBuiltin('exit',      @BuiltInExit);
  RegisterBuiltin('try',       @BuiltInTry);
  RegisterBuiltin('len',       @BuiltInLen);
  RegisterBuiltin('type',      @BuiltInType);
  RegisterBuiltin('now',       @BuiltInNow);
  RegisterBuiltin('timestamp', @BuiltInTimestamp);
  RegisterBuiltin('sleep',     @BuiltInSleep);
  RegisterBuiltin('clock',     @BuiltInClock);
  RegisterBuiltin('namespace', @BuiltInNamespace);
  RegisterBuiltin('extend',    @BuiltInExtend);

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
  FRoot.SetMember(Name, Obj);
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

end.
