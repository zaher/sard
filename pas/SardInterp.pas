unit SardInterp;

{$ifdef FPC}
{$mode delphi}{$H+}
{$endif}

interface

uses
  SysUtils, Classes, Math,
  SardTypes, SardOperators, SardRuntimeAPI, SardBuiltins, SardLValues;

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
    function EvalNode(Node: TASTNode; Scope: TSardValue): TSardValue;
    function EvalLiteral(Node: TASTNode): TSardValue;
    function EvalIdentifier(Node: TASTNode; Scope: TSardValue): TSardValue;
    function EvalBinary(Node: TASTNode; Scope: TSardValue): TSardValue;
    function EvalUnary(Node: TASTNode; Scope: TSardValue): TSardValue;
    function EvalPrefixIncDec(Node: TASTNode; Scope: TSardValue): TSardValue;
    function EvalPostfixIncDec(Node: TASTNode; Scope: TSardValue): TSardValue;
    function EvalLValue(Node: TASTNode; Scope: TSardValue; out Owner: TSardValue; out Name: string; out Index: Integer; out IsIndexed: Boolean; out OwnerOwned: Boolean; out Existing: TSardValue): Boolean;
    function EvalMemberAccess(Node: TASTNode; Scope: TSardValue; ForCall: Boolean): TSardValue;
    function EvalActualValue(Node: TASTNode; Scope: TSardValue): TSardValue;
    function EvalIndexAccess(Node: TASTNode; Scope: TSardValue; ForAssign: Boolean): TSardValue;
    function CallUserCallable(Callable: TSardValue; Scope: TSardValue; CallBase: TSardValue; Args: TSardValueArray; Blocks: TASTNode): TSardValue;
    function EvalAssign(Node: TASTNode; Scope: TSardValue): TSardValue;
    function EvalDeclare(Node: TASTNode; Scope: TSardValue): TSardValue;
    function EvalReturn(Node: TASTNode; Scope: TSardValue): TSardValue;
    function EvalArray(Node: TASTNode; Scope: TSardValue): TSardValue;
    function EvalObjectNew(Node: TASTNode; Scope: TSardValue): TSardValue;
    function EvalObjectCopy(Node: TASTNode; Scope: TSardValue): TSardValue;
    function EvalReference(Node: TASTNode; Scope: TSardValue): TSardValue;
    function EvalTypeCast(Node: TASTNode; Scope: TSardValue): TSardValue;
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
  Result := EvalNode(Node, Scope);
end;

function TInterpreter.EvalStatements(Node: TASTNode; Scope: TSardValue): TSardValue;
var
  I: Integer;
  StartBreakDepth: Integer;
  CallNode: TASTNode;
begin
  Result := nil;
  FHasReturn := False;
  StartBreakDepth := FBreakDepth;
  for I := 0 to Node.ChildCount - 1 do
  begin
    if Result <> nil then
      Result.Release;
    Result := EvalNode(Node.Children[I], Scope);
    { Implicit call: a bare identifier statement that resolves to a callable
      object is invoked with no arguments (Grammar.md §4.7). }
    if (Node.Children[I].Kind = nkIdentifier) and (Result <> nil) and Result.Callable then
    begin
      Result.Release;
      CallNode := TASTNode.Create(nkCall, '', 0, 0);
      try
        CallNode.Left := Node.Children[I]; { borrow the original AST node }
        Result := EvalCall(CallNode, Scope);
      finally
        CallNode.Left := nil; { detach so freeing the synthetic node does not free the AST child }
        CallNode.Free;
      end;
    end;
    if FHasReturn then Break;
    if FHasExit then Break;
    if FBreakDepth < StartBreakDepth then Break;
  end;
  if Result = nil then
    Result := NullValue;
end;

function TInterpreter.EvalNode(Node: TASTNode; Scope: TSardValue): TSardValue;
var
  SavedReturn: TSardValue;
  SavedHasReturn: Boolean;
  BlockScope: TSardValue;
begin
  if Node = nil then
  begin
    Result := NullValue;
    Exit;
  end;

  case Node.Kind of
    nkStatements: Result := EvalStatements(Node, Scope);
    nkBlock:
      begin
        { A block's return statement sets the block's value; it must not
          propagate the return flag to the enclosing statement list. }
        SavedReturn := FReturnValue;
        SavedHasReturn := FHasReturn;
        FReturnValue := nil;
        FHasReturn := False;
        BlockScope := NewScope(Scope);
        try
          Result := EvalStatements(Node, BlockScope);
        finally
          BlockScope.Release;
          if FReturnValue <> nil then
            FReturnValue.Release;
          FReturnValue := SavedReturn;
          FHasReturn := SavedHasReturn;
        end;
      end;
    nkLiteral: Result := EvalLiteral(Node);
    nkIdentifier: Result := EvalIdentifier(Node, Scope);
    nkBinary: Result := EvalBinary(Node, Scope);
    nkUnary: Result := EvalUnary(Node, Scope);
    nkPrefixIncDec: Result := EvalPrefixIncDec(Node, Scope);
    nkPostfixIncDec: Result := EvalPostfixIncDec(Node, Scope);
    nkMemberAccess: Result := EvalMemberAccess(Node, Scope, False);
    nkIndexAccess: Result := EvalIndexAccess(Node, Scope, False);
    nkCall: Result := EvalCall(Node, Scope);
    nkAssign: Result := EvalAssign(Node, Scope);
    nkDeclare: Result := EvalDeclare(Node, Scope);
    nkReturn: Result := EvalReturn(Node, Scope);
    nkArray: Result := EvalArray(Node, Scope);
    nkObjectNew: Result := EvalObjectNew(Node, Scope);
    nkObjectCopy: Result := EvalObjectCopy(Node, Scope);
    nkReference: Result := EvalReference(Node, Scope);
    nkTypeCast: Result := EvalTypeCast(Node, Scope);
  else
    raise ESardError.Create('Unknown AST node kind');
  end;
end;

function TInterpreter.EvalLiteral(Node: TASTNode): TSardValue;
begin
  if Node.IsNone then
    Exit(NullValue);
  if Node.CurrencyValue <> 0 then
  begin
    Result := NewValue;
    Result.Kind := vkCurrency;
    Result.CurrencyValue := Node.CurrencyValue;
    Exit;
  end;
  if Node.ColorValue <> 0 then
  begin
    Result := NewValue;
    Result.Kind := vkColor;
    Result.ColorValue := Node.ColorValue;
    Exit;
  end;
  if Node.StrValue <> '' then
  begin
    Result := NewValue;
    Result.Kind := vkString;
    Result.StrValue := Node.StrValue;
    Exit;
  end;
  if Node.IsDate then
  begin
    Result := NewValue;
    Result.Kind := vkDate;
    Result.FloatValue := Node.FloatValue;
    Exit;
  end;
  if Abs(Node.FloatValue) > 1e-15 then
  begin
    Result := NewValue;
    Result.Kind := vkNumber;
    Result.FloatValue := Node.FloatValue;
    Exit;
  end;
  { Integer literal: use the small-int cache when in range (no heap alloc). }
  Result := IntegerValue(Node.IntValue);
end;

function TInterpreter.EvalIdentifier(Node: TASTNode; Scope: TSardValue): TSardValue;
var
  Obj: TSardValue;
  Owner: TSardValue;
  RootMem: TSardValue;
  CallNode: TASTNode;
begin
  Obj := FindVariable(Scope, Node.Name, Owner);
  if Obj = nil then
  begin
    RootMem := FRoot.GetMember(Node.Name);
    if RootMem <> nil then
      Obj := RootMem;
  end;
  if Obj = nil then
  begin
    { Auto-create undefined identifiers as null (matches demo expectations) }
    Obj := NewValue;
    Obj.Kind := vkNull;
    FRoot.SetMember(Node.Name, Obj);
    Obj.Release;
  end;
  Obj.AddRef;
  Result := Obj;

  { Parameterless callables can be invoked without parentheses, like in Pascal. }
  if (not FNoAutoCall) and Result.Callable and (Result.Params.Count = 0) then
  begin
    Result.Release;
    CallNode := TASTNode.Create(nkCall, '', Node.TokenLine, Node.TokenCol);
    try
      CallNode.Left := Node;
      Result := EvalCall(CallNode, Scope);
    finally
      CallNode.Left := nil;
      CallNode.Free;
    end;
  end;
end;

function TInterpreter.EvalBinary(Node: TASTNode; Scope: TSardValue): TSardValue;
var
  Left, Right: TSardValue;
  TypeName: string;

  function TypeMatches(Val: TSardValue; const TName: string): Boolean;
  begin
    Result := (Val.KindName = TName) or
              ((TName = 'integer') and (Val.Kind = vkInteger)) or
              ((TName = 'number') and (Val.Kind = vkNumber)) or
              ((TName = 'string') and (Val.Kind = vkString)) or
              ((TName = 'boolean') and (Val.Kind = vkBoolean)) or
              ((TName = 'color') and (Val.Kind = vkColor)) or
              ((TName = 'currency') and (Val.Kind = vkCurrency)) or
              ((TName = 'array') and (Val.Kind = vkArray)) or
              ((TName = 'object') and (Val.Kind = vkObject));
  end;

begin
  Left := EvalExpression(Node.Left, Scope);
  try
    if Node.Op = '==' then
    begin
      if Node.Right.Kind = nkIdentifier then
        TypeName := LowerCase(Node.Right.Name)
      else
      begin
        Right := EvalExpression(Node.Right, Scope);
        try
          TypeName := Right.KindName;
        finally
          Right.Release;
        end;
      end;
      Result := BooleanValue(TypeMatches(Left, TypeName));
      Exit;
    end;

    Right := EvalExpression(Node.Right, Scope);
    try
      if (Node.Op = 'and') or (Node.Op = '&') then
        Result := BooleanValue(IsTruthy(Left) and IsTruthy(Right))
      else if (Node.Op = 'or') or (Node.Op = '|') then
        Result := BooleanValue(IsTruthy(Left) or IsTruthy(Right))
      else if Node.Op = '=' then
        Result := BooleanValue(ObjectsEqual(Left, Right))
      else if (Node.Op = '<>') or (Node.Op = '!=') then
        Result := BooleanValue(not ObjectsEqual(Left, Right))
      else if Node.Op = '<' then
        Result := BooleanValue(CompareValues(Left, Right) < 0)
      else if Node.Op = '>' then
        Result := BooleanValue(CompareValues(Left, Right) > 0)
      else if Node.Op = '<=' then
        Result := BooleanValue(CompareValues(Left, Right) <= 0)
      else if Node.Op = '>=' then
        Result := BooleanValue(CompareValues(Left, Right) >= 0)
      else
        Result := ApplyOperator(Node.Op, Left, Right);
    finally
      Right.Release;
    end;
  finally
    Left.Release;
  end;
end;

function TInterpreter.EvalUnary(Node: TASTNode; Scope: TSardValue): TSardValue;
var
  Operand: TSardValue;
begin
  Operand := EvalExpression(Node.Left, Scope);
  try
    Result := ApplyUnary(Node.Op, Operand);
  finally
    Operand.Release;
  end;
end;

function TInterpreter.EvalPrefixIncDec(Node: TASTNode; Scope: TSardValue): TSardValue;
var
  Owner: TSardValue;
  Name: string;
  Index: Integer;
  IsIndexed: Boolean;
  OwnerOwned: Boolean;
  Existing: TSardValue;
  Target, NewVal: TSardValue;
  OldInt: Int64;
  NewInt: Int64;
  Arr: TSardValue;
begin
  if not EvalLValue(Node.Left, Scope, Owner, Name, Index, IsIndexed, OwnerOwned, Existing) then
    raise ESardError.Create('Prefix inc/dec requires lvalue');

  try
    if IsIndexed then
    begin
      Arr := Owner;
      if Arr.Kind <> vkArray then
        raise ESardError.Create('Cannot index non-array');
      Target := GetArrayElement(Arr, Index);
      OldInt := Target.IntValue;
      if Node.Op = '++' then NewInt := OldInt + 1 else NewInt := OldInt - 1;
      NewVal := IntegerValue(NewInt);
      SetArrayElement(Arr, Index, NewVal);
      Result := NewVal;
      Result.AddRef;
      NewVal.Release;
    end
    else
    begin
      { Non-mutating: replace the stored value rather than writing in place.
        This is required because the stored value may be a shared singleton
        (small-int cache / true/false/none) which must never be mutated. }
      if Existing = nil then
        OldInt := 0
      else
        OldInt := Existing.IntValue;
      if Node.Op = '++' then NewInt := OldInt + 1 else NewInt := OldInt - 1;
      NewVal := IntegerValue(NewInt);
      if Owner = nil then
        Scope.SetMember(Name, NewVal)
      else
        Owner.SetMember(Name, NewVal);
      Result := NewVal;
      Result.AddRef;
      NewVal.Release;
    end;
  finally
    if OwnerOwned then Owner.Release;
  end;
end;

function TInterpreter.EvalPostfixIncDec(Node: TASTNode; Scope: TSardValue): TSardValue;
var
  Owner: TSardValue;
  Name: string;
  Index: Integer;
  IsIndexed: Boolean;
  OwnerOwned: Boolean;
  Existing: TSardValue;
  Target: TSardValue;
  NewVal: TSardValue;
  OldInt: Int64;
  NewInt: Int64;
  Arr: TSardValue;
  Operand: TSardValue;
begin
  if Node.Op = '%' then
  begin
    Operand := EvalExpression(Node.Left, Scope);
    try
      Result := NewValue;
      Result.Kind := vkNumber;
      if Operand.Kind = vkNumber then
        Result.FloatValue := Operand.FloatValue / 100.0
      else
        Result.FloatValue := Operand.IntValue / 100.0;
    finally
      Operand.Release;
    end;
    Exit;
  end;

  if not EvalLValue(Node.Left, Scope, Owner, Name, Index, IsIndexed, OwnerOwned, Existing) then
    raise ESardError.Create('Postfix inc/dec requires lvalue');

  try
    if IsIndexed then
    begin
      Arr := Owner;
      if Arr.Kind <> vkArray then
        raise ESardError.Create('Cannot index non-array');
      Target := GetArrayElement(Arr, Index);
      OldInt := Target.IntValue;
      if Node.Op = '++' then NewInt := OldInt + 1 else NewInt := OldInt - 1;
      NewVal := IntegerValue(NewInt);
      SetArrayElement(Arr, Index, NewVal);
      NewVal.Release;
      Result := IntegerValue(OldInt);
    end
    else
    begin
      { Non-mutating replacement (see EvalPrefixIncDec). }
      if Existing = nil then
        OldInt := 0
      else
        OldInt := Existing.IntValue;
      if Node.Op = '++' then NewInt := OldInt + 1 else NewInt := OldInt - 1;
      NewVal := IntegerValue(NewInt);
      if Owner = nil then
        Scope.SetMember(Name, NewVal)
      else
        Owner.SetMember(Name, NewVal);
      NewVal.Release;
      Result := IntegerValue(OldInt);
    end;
  finally
    if OwnerOwned then Owner.Release;
  end;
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
var
  Callee: TSardValue;
  Args: TSardValueArray;
  ArgNodes: TASTNodeArray;
  Blocks: TASTNode;
  I, J: Integer;
  ArgListNode: TASTNode;
  ArgNodeArr: TASTNodeArray;
  BlockArr: TASTNodeArray;
  BlockCount: Integer;
  RawArg: TSardValue;
  CallBase: TSardValue;

  function IsBuiltinCallable(Obj: TSardValue): Boolean;
  begin
    Result := (Obj <> nil) and Obj.Callable and Assigned(Obj.BuiltinHandler);
  end;

  function NeedsRawArg(const Callee: TSardValue; Index: Integer): Boolean;
  var
    K: Integer;
  begin
    Result := False;
    for K := 0 to High(Callee.RawArgIndexes) do
      if Callee.RawArgIndexes[K] = Index then
      begin
        Result := True;
        Exit;
      end;
  end;

begin
  Result := nil;
  BlockCount := 0;
  BlockArr := nil;
  ArgNodeArr := nil;
  SetLength(ArgNodeArr, 0);
  try
    { Separate argument lists and blocks from children.
      BlockArr is allocated lazily: the common call f(args) has no blocks,
      so we avoid a per-call dynamic array allocation. }
    for I := 0 to Node.ChildCount - 1 do
    begin
      if Node.Children[I].Name = 'args' then
      begin
        ArgListNode := Node.Children[I];
        SetLength(ArgNodeArr, ArgListNode.ChildCount);
        for J := 0 to ArgListNode.ChildCount - 1 do
          ArgNodeArr[J] := ArgListNode.Children[J];
      end
      else
      begin
        if BlockCount = 0 then
          SetLength(BlockArr, Node.ChildCount);
        BlockArr[BlockCount] := Node.Children[I];
        Inc(BlockCount);
      end;
    end;

    Blocks := nil;
    if BlockCount > 0 then
    begin
      Blocks := TASTNode.Create(nkStatements, '', 0, 0);
      Blocks.Name := 'blocks';
      for I := 0 to BlockCount - 1 do
        Blocks.AddChild(BlockArr[I]);
    end;

    { If the callee is a member access, evaluate its receiver once so the method
      body can resolve member names against the real object. }
    if Node.Left.Kind = nkMemberAccess then
      CallBase := EvalActualValue(Node.Left.Left, Scope)
    else
      CallBase := nil;

    { Evaluate callee. Suppress auto-calling of parameterless callables so that
      explicit calls like f() or obj.method() receive the callable object itself. }
    FNoAutoCall := True;
    try
      Callee := EvalExpression(Node.Left, Scope);
    finally
      FNoAutoCall := False;
    end;
    try
      if not Callee.Callable then
        raise ESardError.Create('Object is not callable');

      try
        { Build argument values; raw argument positions are passed as vkRawArg AST wrappers }
        ArgNodes := ArgNodeArr;

        Args := nil;
        SetLength(Args, Length(ArgNodes));
        for I := 0 to High(ArgNodes) do
        begin
          if ArgNodes[I] = nil then
            Args[I] := nil
          else if NeedsRawArg(Callee, I) then
          begin
            RawArg := NewValue;
            RawArg.Kind := vkRawArg;
            RawArg.RawNode := ArgNodes[I];
            Args[I] := RawArg;
          end
          else
            Args[I] := EvalExpression(ArgNodes[I], Scope);
        end;

        { Builtins cannot distinguish omitted arguments - supply null for empty slots }
        if IsBuiltinCallable(Callee) then
          for I := 0 to High(Args) do
            if Args[I] = nil then
              Args[I] := NullValue;

        if IsBuiltinCallable(Callee) then
          Result := Callee.BuiltinHandler(Self, Scope, Args, Blocks)
        else
          Result := CallUserCallable(Callee, Scope, CallBase, Args, Blocks);
      finally
        if CallBase <> nil then
          CallBase.Release;
      end;
    finally
      Callee.Release;
      for I := 0 to High(Args) do
        if Args[I] <> nil then
          Args[I].Release;
      if Blocks <> nil then
      begin
        { Blocks is a temporary wrapper; do not free the original AST children }
        Blocks.ClearChildren;
        Blocks.Free;
      end;
    end;
  finally
  end;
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

function TInterpreter.EvalDeclare(Node: TASTNode; Scope: TSardValue): TSardValue;
var
  Value, Callable: TSardValue;
  Cloned: TSardValue;
  I: Integer;
  Pair: TSardValuePair;
  BodyNode: TASTNode;
  ExecScope: TSardValue;
  ExecRet: TSardValue;
  SavedReturn: TSardValue;
  SavedHasReturn: Boolean;
begin
  if (Node.ChildCount = 0) and (Node.ReturnType = '') then
  begin
    { Variable declaration without initializer }
    Value := NewValue;
    Value.Kind := vkNull;
    Value.DeclaredType := LowerCase(Node.Typ);
    Scope.SetMember(Node.Name, Value);
    Value.Release;
    Result := NewValue;
    Exit;
  end;

  if Node.ChildCount > 0 then
  begin
    BodyNode := Node.Children[0];
    if BodyNode.Kind = nkBlock then
    begin
      { Callable / Object declaration }
      Callable := NewValue;
      Callable.Kind := vkObject;
      Callable.Callable := True;
      for I := 0 to High(Node.Params) do
        Callable.Params.Add(Node.Params[I]);
      for I := 0 to High(Node.ParamTypes) do
        Callable.ParamTypes.Add(Node.ParamTypes[I]);
      SetLength(Callable.ParamDefaults, Length(Node.ParamDefaults));
      for I := 0 to High(Node.ParamDefaults) do
        if Node.ParamDefaults[I] <> nil then
          Callable.ParamDefaults[I] := Node.ParamDefaults[I].DeepClone;
      SetLength(Callable.ParamOpen, Length(Node.ParamOpen));
      for I := 0 to High(Node.ParamOpen) do
        Callable.ParamOpen[I] := Node.ParamOpen[I];
      Callable.OpenParamIndex := Node.OpenParamIndex;
      Callable.ReturnType := Node.ReturnType;
      Callable.Body := BodyNode.DeepClone;
      Callable.Parent := Scope;

      { Parameterless block: execute it to initialize object members.
        A callable with explicit empty param list () is not executed at declaration. }
      if (Callable.Params.Count = 0) and not Node.HasParamList then
      begin
        ExecScope := NewScope(Scope);
        SavedReturn := FReturnValue;
        SavedHasReturn := FHasReturn;
        FReturnValue := nil;
        FHasReturn := False;
        try
          ExecRet := EvalStatements(Callable.Body, ExecScope);
          if ExecRet <> nil then
            ExecRet.Release;
          { Copy members from execution scope to callable object }
          for Pair in ExecScope.Members do
            if Pair.Value <> nil then
              Callable.SetMember(Pair.Key, Pair.Value.Clone(False));
        finally
          ExecScope.Release;
          if FReturnValue <> nil then
            FReturnValue.Release;
          FReturnValue := SavedReturn;
          FHasReturn := SavedHasReturn;
        end;
      end;

      Scope.SetMember(Node.Name, Callable);
      Callable.Release;
      Result := NewValue;
      Exit;
    end;
  end;

  { Variable declaration with initializer }
  Value := EvalExpression(Node.Children[0], Scope);
  { DeclaredType is set on the value object; never mutate a shared singleton
    (small-int cache / true / false / none) in place - clone it first. }
  if (Value <> nil) and Value.IsSingleton then
  begin
    Cloned := Value.Clone(False);
    Value.Release;
    Value := Cloned;
  end;
  Value.DeclaredType := LowerCase(Node.Typ);
  Scope.SetMember(Node.Name, Value);
  Value.Release;
  Result := NewValue;
end;

function TInterpreter.EvalReturn(Node: TASTNode; Scope: TSardValue): TSardValue;
begin
  if FReturnValue <> nil then FReturnValue.Release;
  if Node.ChildCount > 0 then
    FReturnValue := EvalExpression(Node.Children[0], Scope)
  else
    FReturnValue := NullValue;
  FHasReturn := True;
  Result := FReturnValue;
  Result.AddRef;
end;

function TInterpreter.EvalArray(Node: TASTNode; Scope: TSardValue): TSardValue;
var
  I, J, Count: Integer;
  RepeatCount: Integer;
  Elem: TSardValue;
  HasRepeat: Boolean;
  RepeatNode: TASTNode;
  ElemClone: TSardValue;
begin
  Result := NewValue;
  Result.Kind := vkArray;
  HasRepeat := False;
  RepeatCount := 1;
  if (Node.ChildCount > 0) and (Node.Children[Node.ChildCount - 1].Name = 'repeat') then
  begin
    HasRepeat := True;
    RepeatNode := Node.Children[Node.ChildCount - 1];
    RepeatCount := RepeatNode.IntValue;
    if RepeatCount < 0 then RepeatCount := 0;
  end;

  Count := Node.ChildCount;
  if HasRepeat then Dec(Count);

  for I := 0 to Count - 1 do
  begin
    Elem := EvalExpression(Node.Children[I], Scope);
    try
      if IsImmutableKind(Elem.Kind) then
      begin
        for J := 1 to RepeatCount do
        begin
          Elem.AddRef;
          Result.ArrayItems.Add(Elem);
        end;
      end
      else
      begin
        for J := 1 to RepeatCount do
        begin
          ElemClone := Elem.Clone(True);
          Result.ArrayItems.Add(ElemClone);
        end;
      end;
    finally
      Elem.Release;
    end;
  end;
end;

function TInterpreter.EvalObjectNew(Node: TASTNode; Scope: TSardValue): TSardValue;
var
  Proto: TSardValue;
  Owner: TSardValue;
  RootMem: TSardValue;
  Pair: TSardValuePair;
begin
  Proto := FindVariable(Scope, Node.Name, Owner);
  if Proto = nil then
  begin
    RootMem := FRoot.GetMember(Node.Name);
    if RootMem <> nil then Proto := RootMem;
  end;
  if Proto = nil then
    raise ESardError.CreateFmt('Undefined prototype: %s', [Node.Name]);
  Result := NewValue;
  Result.Kind := vkObject;
  Result.Parent := Proto;
  { Copy prototype members into instance so assignment clone preserves them }
  for Pair in Proto.Members do
    if Pair.Value <> nil then
      Result.SetMember(Pair.Key, Pair.Value.Clone(False));
end;

function TInterpreter.EvalObjectCopy(Node: TASTNode; Scope: TSardValue): TSardValue;
var
  Proto, Obj: TSardValue;
  Owner: TSardValue;
  RootMem: TSardValue;
  Pair: TSardValuePair;
begin
  Proto := FindVariable(Scope, Node.Name, Owner);
  if Proto = nil then
  begin
    RootMem := FRoot.GetMember(Node.Name);
    if RootMem <> nil then Proto := RootMem;
  end;
  if Proto = nil then
    raise ESardError.CreateFmt('Undefined prototype: %s', [Node.Name]);
  Result := NewValue;
  Result.Kind := vkObject;
  Result.Parent := nil;
  for Pair in Proto.Members do
  begin
    Obj := Pair.Value;
    if Obj <> nil then
      Result.SetMember(Pair.Key, Obj.Clone(False));
  end;
end;

function TInterpreter.EvalReference(Node: TASTNode; Scope: TSardValue): TSardValue;
var
  Owner: TSardValue;
  Name: string;
  Index: Integer;
  IsIndexed: Boolean;
  OwnerOwned: Boolean;
  Existing: TSardValue;
  Target: TSardValue;
  Arr: TSardValue;
  Base: TSardValue;
  Member: TSardValue;
  MemberName: string;
  Curr: TSardValue;
  Found: Boolean;
begin
  Member := Default(TSardValue);
  { @expr: for lvalues, return the actual stored object reference; otherwise eval expression }
  if Node.Left = nil then
  begin
    Result := EvalExpression(Node.Left, Scope);
    Exit;
  end;

  if Node.Left.Kind = nkIdentifier then
  begin
    Target := FindVariable(Scope, Node.Left.Name, Owner);
    if Target = nil then Target := FRoot.GetMember(Node.Left.Name);
    if Target = nil then
      raise ESardError.CreateFmt('Undefined identifier: %s', [Node.Left.Name]);
    Result := Target;
    Result.AddRef;
  end
  else if Node.Left.Kind = nkMemberAccess then
  begin
    Base := EvalExpression(Node.Left.Left, Scope);
    try
      MemberName := Node.Left.Right.Name;
      Found := False;
      Curr := Base;
      while Curr <> nil do
      begin
        if Curr.TryGetLocalMember(MemberName, Member) then
        begin
          Found := True;
          Break;
        end;
        Curr := Curr.Parent;
      end;
      if not Found then
        raise ESardError.CreateFmt('Member not found: %s', [MemberName]);
      Result := Member;
      Result.AddRef;
      Result.Parent := Base;
      Base.AddRef; { keep base alive as parent? Risk of leak. For now accept. }
    finally
      Base.Release;
    end;
  end
  else if Node.Left.Kind = nkIndexAccess then
  begin
    if not EvalLValue(Node.Left, Scope, Owner, Name, Index, IsIndexed, OwnerOwned, Existing) then
      raise ESardError.Create('Invalid reference target');
    try
      if not IsIndexed then
        raise ESardError.Create('Reference target not indexed');
      Arr := Owner;
      Result := GetArrayElement(Arr, Index);
      Result.AddRef;
    finally
      if OwnerOwned then Owner.Release;
    end;
  end
  else
    Result := EvalExpression(Node.Left, Scope);
end;

function TInterpreter.EvalTypeCast(Node: TASTNode; Scope: TSardValue): TSardValue;
var
  Val: TSardValue;
begin
  Val := EvalExpression(Node.Left, Scope);
  try
    Result := CoerceValue(Val, Node.Name);
  finally
    Val.Release;
  end;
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
function TInterpreter.CallUserCallable(Callable: TSardValue; Scope: TSardValue; CallBase: TSardValue; Args: TSardValueArray; Blocks: TASTNode): TSardValue;
var
  CallScope: TSardValue;
  I, J, OpenIdx: Integer;
  ParamName: string;
  ArgValue, Arr, V: TSardValue;
  BlockNode: TASTNode;
  BlocksArray: TSardValue;
  BlockVal: TSardValue;
  SavedReturn: TSardValue;
  SavedHasReturn: Boolean;
  SavedExitValue: TSardValue;
  SavedHasExit: Boolean;

begin
  Result := nil;
  { A single scope holds both parameters and body locals (one allocation per
    call instead of two). Params and locals share a frame, as in CPython. }
  if CallBase <> nil then
    CallScope := NewScope(CallBase)
  else
    CallScope := NewScope(Scope);
  try
    { Bind arguments; omitted arguments use the declared default or null }
    OpenIdx := Callable.OpenParamIndex;
    for I := 0 to Callable.Params.Count - 1 do
    begin
      ParamName := Callable.Params[I];
      if I = OpenIdx then
      begin
        { Open parameter collects all remaining arguments into an array }
        Arr := NewValue;
        Arr.Kind := vkArray;
        for J := I to High(Args) do
        begin
          if Args[J] <> nil then
          begin
            if IsImmutableKind(Args[J].Kind) then
            begin
              Args[J].AddRef;
              Arr.ArrayItems.Add(Args[J]);
            end
            else
              Arr.ArrayItems.Add(Args[J].Clone(True));
          end
          else
          begin
            V := NewValue;
            V.Kind := vkNull;
            Arr.ArrayItems.Add(V);
          end;
        end;
        ArgValue := Arr;
      end
      else if (I <= High(Args)) and (Args[I] <> nil) then
      begin
        if IsImmutableKind(Args[I].Kind) then
        begin
          Args[I].AddRef;
          ArgValue := Args[I];
        end
        else
          ArgValue := Args[I].Clone(True);
      end
      else if (I <= High(Callable.ParamDefaults)) and (Callable.ParamDefaults[I] <> nil) then
        ArgValue := EvalExpression(Callable.ParamDefaults[I], Scope)
      else
      begin
        ArgValue := NewValue;
        ArgValue.Kind := vkNull;
      end;
      CallScope.SetMember(ParamName, ArgValue);
      ArgValue.Release;
    end;

    { Bind blocks as array of objects named by block name }
    if (Blocks <> nil) and (Blocks.ChildCount > 0) then
    begin
      BlocksArray := NewValue;
      BlocksArray.Kind := vkArray;
      for I := 0 to Blocks.ChildCount - 1 do
      begin
        BlockNode := Blocks.Children[I];
        BlockVal := NewValue;
        BlockVal.Kind := vkObject;
        BlockVal.Callable := False;
        if BlockNode.Name <> '' then
          BlockVal.SetMember('name', NewValue) { placeholder }
        else
          BlockVal.SetMember('name', NewValue);
        { Store AST in a custom way? We don't have a field. Skip for now. }
        BlocksArray.ArrayItems.Add(BlockVal);
        BlockVal.Release;
      end;
      CallScope.SetMember('_blocks', BlocksArray);
      BlocksArray.Release;
    end;

    { Execute body in the same scope }
    SavedReturn := FReturnValue;
    SavedHasReturn := FHasReturn;
    SavedExitValue := FExitValue;
    SavedHasExit := FHasExit;
    FReturnValue := nil;
    FHasReturn := False;
    FExitValue := nil;
    FHasExit := False;
    try
      Result := EvalStatements(Callable.Body, CallScope);
      if FHasExit then
      begin
        if Result <> nil then Result.Release;
        Result := FExitValue;
        FExitValue := nil;
        FHasExit := False;
      end;
    finally
      if FReturnValue <> nil then FReturnValue.Release;
      FReturnValue := SavedReturn;
      FHasReturn := SavedHasReturn;
      if FExitValue <> nil then FExitValue.Release;
      FExitValue := SavedExitValue;
      FHasExit := SavedHasExit;
    end;
    if Result = nil then Result := NewValue;
  finally
    CallScope.Release;
  end;
end;

end.
