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
    FReturnValue: TSardValue;
    FHasReturn: Boolean;
    FExitValue: TSardValue;
    FHasExit: Boolean;
    FNoAutoCall: Boolean;
    function EvalLValue(Node: TASTNode; Scope: TSardValue; out Owner: TSardValue; out Name: string; out Index: Integer; out IsIndexed: Boolean; out OwnerOwned: Boolean; out Existing: TSardValue): Boolean;
    function EvalMemberAccess(Node: TASTNode; Scope: TSardValue; ForCall: Boolean): TSardValue;
    function EvalActualValue(Node: TASTNode; Scope: TSardValue): TSardValue;
    function EvalIndexAccess(Node: TASTNode; Scope: TSardValue; ForAssign: Boolean): TSardValue;
    function EvalObjectNew(Node: TASTNode; Scope: TSardValue): TSardValue;
    function EvalObjectCopy(Node: TASTNode; Scope: TSardValue): TSardValue;
    function EvalReference(Node: TASTNode; Scope: TSardValue): TSardValue;
    function ApplyOperator(const Op: string; Left, Right: TSardValue): TSardValue;
    function ApplyUnary(const Op: string; Operand: TSardValue): TSardValue;
    function ObjectsEqual(A, B: TSardValue): Boolean;
    function CompareValues(A, B: TSardValue): Integer;
    function GetArrayElement(Arr: TSardValue; Index: Integer): TSardValue;
    procedure SetArrayElement(Arr: TSardValue; Index: Integer; Value: TSardValue);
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
    function GetReturnValue: TSardValue; override;
    procedure SetReturnValue(Value: TSardValue); override;
    function GetHasReturn: Boolean; override;
    procedure SetHasReturn(Value: Boolean); override;
    function GetExitValue: TSardValue; override;
    procedure SetExitValue(Value: TSardValue); override;
    function GetHasExit: Boolean; override;
    procedure SetHasExit(Value: Boolean); override;
  end;

function IsImmutableKind(K: TValueKind): Boolean; inline;

implementation

{ TInterpreter }

constructor TInterpreter.Create;
begin
  inherited;
  FRoot := TSardValue.Create;
  FRoot.Kind := vkObject;
  FBreakDepth := 0;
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

function TInterpreter.EvalMemberAccess(Node: TASTNode; Scope: TSardValue; ForCall: Boolean): TSardValue;
begin
  Result := SardLValues.EvalMemberAccess(Self, Node, Scope, ForCall);
end;

function TInterpreter.EvalActualValue(Node: TASTNode; Scope: TSardValue): TSardValue;
begin
  Result := SardLValues.EvalActualValue(Self, Node, Scope);
end;

function TInterpreter.EvalIndexAccess(Node: TASTNode; Scope: TSardValue; ForAssign: Boolean): TSardValue;
begin
  Result := SardLValues.EvalIndexAccess(Self, Node, Scope, ForAssign);
end;

function TInterpreter.EvalCall(Node: TASTNode; Scope: TSardValue): TSardValue;
begin
  Result := SardCalls.EvalCall(Self, Node, Scope);
end;

function TInterpreter.EvalAssign(Node: TASTNode; Scope: TSardValue): TSardValue;
var
  Owner: TSardValue;
  Name: string;
  Index: Integer;
  IsIndexed: Boolean;
  OwnerOwned: Boolean;
  Existing: TSardValue;
  Value, Coerced: TSardValue;
  TargetType: string;
  Arr: TSardValue;
  CloneValue: TSardValue;
  AccountantOp: string;
  PercentNode: TASTNode;
  LeftExpr: TASTNode;
  AccountantNode: TASTNode;
  AccountantMul: TASTNode;
  AccountantDiv: TASTNode;
  AccountantOne: TASTNode;

  function IsAccountantPattern(N: TASTNode; out Op: string; out PercentChild: TASTNode; out LeftSide: TASTNode): Boolean;
  begin
    Result := False;
    Op := '';
    PercentChild := nil;
    LeftSide := nil;
    if N = nil then Exit;
    if (N.Kind <> nkBinary) then Exit;
    if (N.Op <> '+') and (N.Op <> '-') then Exit;
    if N.Right = nil then Exit;
    if N.Right.Kind <> nkPostfixIncDec then Exit;
    if N.Right.Op <> '%' then Exit;
    Op := N.Op;
    PercentChild := N.Right;
    LeftSide := N.Left;
    Result := True;
  end;

begin
  if not EvalLValue(Node.Left, Scope, Owner, Name, Index, IsIndexed, OwnerOwned, Existing) then
    raise ESardError.Create('Invalid assignment target');

  { Accountant calculator mode at top level: check RHS pattern }
  AccountantOp := '';
  PercentNode := nil;
  LeftExpr := nil;
  if IsAccountantPattern(Node.Right, AccountantOp, PercentNode, LeftExpr) then
  begin
    { Transform: Left +/- Right% => Left + Left * (Right/100) }
    AccountantMul := TASTNode.Create(nkBinary, '', 0, 0);
    AccountantMul.Op := '*';
    AccountantMul.Left := LeftExpr.DeepClone;
    AccountantDiv := TASTNode.Create(nkBinary, '', 0, 0);
    AccountantDiv.Op := '/';
    AccountantDiv.Left := PercentNode.Left.DeepClone;
    AccountantOne := TASTNode.Create(nkLiteral, '', 0, 0);
    AccountantOne.IntValue := 100;
    AccountantDiv.Right := AccountantOne;
    AccountantMul.Right := AccountantDiv;
    AccountantNode := TASTNode.Create(nkBinary, '', 0, 0);
    AccountantNode.Op := AccountantOp;
    AccountantNode.Left := LeftExpr.DeepClone;
    AccountantNode.Right := AccountantMul;
    try
      Value := EvalExpression(AccountantNode, Scope);
    finally
      AccountantNode.Free;
    end;
  end
  else
    Value := EvalExpression(Node.Right, Scope);

  try
    if IsIndexed then
    begin
      Arr := Owner;
      if Arr.Kind <> vkArray then
        raise ESardError.Create('Cannot assign to index of non-array');
      SetArrayElement(Arr, Index, Value);
      Result := Value;
      Result.AddRef;
    end
    else
    begin
      { Coerce to declared type if the existing variable has one }
      if (Existing <> nil) and (Existing.DeclaredType <> '') then
      begin
        TargetType := Existing.DeclaredType;
        Coerced := CoerceValue(Value, TargetType);
        Value.Release;
        Value := Coerced;
      end;

      { Store value. }
      if IsImmutableKind(Value.Kind) then
      begin
        if Owner = nil then
          Scope.SetMember(Name, Value)
        else
          Owner.SetMember(Name, Value);
      end
      else
      begin
        CloneValue := Value.Clone(True);
        if Owner = nil then
          Scope.SetMember(Name, CloneValue)
        else
          Owner.SetMember(Name, CloneValue);
        CloneValue.Release;
      end;

      Result := Value;
      Result.AddRef;
    end;
  finally
    if OwnerOwned then
      Owner.Release;
    if Value <> nil then
      Value.Release;
  end;
end;

function TInterpreter.EvalObjectNew(Node: TASTNode; Scope: TSardValue): TSardValue;
begin
  Result := SardCalls.EvalObjectNew(Self, Node, Scope);
end;

function TInterpreter.EvalObjectCopy(Node: TASTNode; Scope: TSardValue): TSardValue;
begin
  Result := SardCalls.EvalObjectCopy(Self, Node, Scope);
end;

function TInterpreter.EvalReference(Node: TASTNode; Scope: TSardValue): TSardValue;
begin
  Result := SardCalls.EvalReference(Self, Node, Scope);
end;

function TInterpreter.EvalLValue(Node: TASTNode; Scope: TSardValue; out Owner: TSardValue; out Name: string; out Index: Integer; out IsIndexed: Boolean; out OwnerOwned: Boolean; out Existing: TSardValue): Boolean;
begin
  Result := SardLValues.EvalLValue(Self, Node, Scope, Owner, Name, Index, IsIndexed, OwnerOwned, Existing);
end;

function TInterpreter.ApplyOperator(const Op: string; Left, Right: TSardValue): TSardValue;
begin
  Result := SardOperators.ApplyOperator(Op, Left, Right);
end;

function TInterpreter.ApplyUnary(const Op: string; Operand: TSardValue): TSardValue;
begin
  Result := SardOperators.ApplyUnary(Op, Operand);
end;

function TInterpreter.CoerceValue(Value: TSardValue; const TargetType: string): TSardValue;
begin
  Result := SardOperators.CoerceValue(Value, TargetType);
end;

function TInterpreter.IsTruthy(Value: TSardValue): Boolean;
begin
  Result := SardOperators.IsTruthy(Value);
end;

function TInterpreter.ObjectsEqual(A, B: TSardValue): Boolean;
begin
  Result := SardOperators.ObjectsEqual(A, B);
end;

function TInterpreter.CompareValues(A, B: TSardValue): Integer;
begin
  Result := SardOperators.CompareValues(A, B);
end;

function IsImmutableKind(K: TValueKind): Boolean; inline;
begin
  Result := SardOperators.IsImmutableKind(K);
end;

function TInterpreter.GetArrayElement(Arr: TSardValue; Index: Integer): TSardValue;
begin
  Result := SardLValues.GetArrayElement(Arr, Index);
end;

procedure TInterpreter.SetArrayElement(Arr: TSardValue; Index: Integer; Value: TSardValue);
begin
  SardLValues.SetArrayElement(Arr, Index, Value);
end;

end.
