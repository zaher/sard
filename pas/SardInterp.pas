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

    { Shared services exposed to libraries and extracted modules ------------- }
    function NewValue: TSardValue; override;
    function NewScope(Parent: TSardValue): TSardValue; override;
    function FindVariable(Scope: TSardValue; const Name: string; out Owner: TSardValue): TSardValue; override;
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
  RegisterBuiltin('len',       @BuiltInLen);
  RegisterBuiltin('now',       @BuiltInNow);
  RegisterBuiltin('timestamp', @BuiltInTimestamp);
  RegisterBuiltin('sleep',     @BuiltInSleep);
  RegisterBuiltin('clock',     @BuiltInClock);
end;

destructor TInterpreter.Destroy;
begin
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

function TInterpreter.FindVariable(Scope: TSardValue; const Name: string; out Owner: TSardValue): TSardValue;
var
  Curr: TSardValue;
  V: TSardValue;
begin
  Curr := Scope;
  while Curr <> nil do
  begin
    if Curr.TryGetLocalMember(Name, V) then
    begin
      Owner := Curr;
      Result := V;
      Exit;
    end;
    Curr := Curr.Parent;
  end;
  Owner := nil;
  Result := nil;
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

end.
