unit SardEval;

{$ifdef FPC}
{$mode delphi}{$H+}
{$endif}

interface

uses
  SardTypes, SardRuntimeAPI;

function EvalNode(Runtime: TSardRuntime; Node: TASTNode;
  Scope: TSardValue): TSardValue;
function EvalStatements(Runtime: TSardRuntime; Node: TASTNode;
  Scope: TSardValue): TSardValue;

implementation

uses
  SysUtils, Math,
  SardOperators, SardLValues, SardCalls;

function EvalLiteral(Runtime: TSardRuntime; Node: TASTNode): TSardValue; forward;
function EvalIdentifier(Runtime: TSardRuntime; Node: TASTNode; Scope: TSardValue): TSardValue; forward;
function EvalBinary(Runtime: TSardRuntime; Node: TASTNode; Scope: TSardValue): TSardValue; forward;
function EvalUnary(Runtime: TSardRuntime; Node: TASTNode; Scope: TSardValue): TSardValue; forward;
function EvalPrefixIncDec(Runtime: TSardRuntime; Node: TASTNode; Scope: TSardValue): TSardValue; forward;
function EvalPostfixIncDec(Runtime: TSardRuntime; Node: TASTNode; Scope: TSardValue): TSardValue; forward;
function EvalDeclare(Runtime: TSardRuntime; Node: TASTNode; Scope: TSardValue): TSardValue; forward;
function EvalReturn(Runtime: TSardRuntime; Node: TASTNode; Scope: TSardValue): TSardValue; forward;
function EvalArray(Runtime: TSardRuntime; Node: TASTNode; Scope: TSardValue): TSardValue; forward;
function EvalDictionary(Runtime: TSardRuntime; Node: TASTNode; Scope: TSardValue): TSardValue; forward;
function EvalRange(Runtime: TSardRuntime; Node: TASTNode; Scope: TSardValue): TSardValue; forward;
function EvalTypeCast(Runtime: TSardRuntime; Node: TASTNode; Scope: TSardValue): TSardValue; forward;

function EvalStatements(Runtime: TSardRuntime; Node: TASTNode;
  Scope: TSardValue): TSardValue;
var
  I: Integer;
  StartBreakDepth: Integer;
  StartContinueDepth: Integer;
  Called: TSardValue;
begin
  Result := nil;
  Runtime.HasReturn := False;
  StartBreakDepth := Runtime.BreakDepth;
  StartContinueDepth := Runtime.ContinueDepth;
  for I := 0 to Node.ChildCount - 1 do
  begin
    if Result <> nil then
      Result.Release;
    Result := EvalNode(Runtime, Node.Children[I], Scope);
    { Implicit call: a bare identifier statement that resolves to a callable
      object is invoked with no arguments (Grammar.md §4.7). A nil child is a
      detached node (EvalNode returns null for it) and is never callable. }
    if (Node.Children[I] <> nil) and (Node.Children[I].Kind = nkIdentifier) and
       (Result <> nil) and Result.Callable then
    begin
      Called := InvokeImplicitCall(Runtime, Result, Scope, nil);
      Result.Release;
      Result := Called;
    end;
    if Runtime.HasReturn then Break;
    if Runtime.HasExit then Break;
    if Runtime.BreakDepth < StartBreakDepth then Break;
    if Runtime.ContinueDepth < StartContinueDepth then Break;
  end;
  if Result = nil then
    Result := NullValue;
end;

function EvalNode(Runtime: TSardRuntime; Node: TASTNode;
  Scope: TSardValue): TSardValue;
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
    nkStatements: Result := EvalStatements(Runtime, Node, Scope);
    nkBlock:
      begin
        { A block's return statement sets the block's value; it must not
          propagate the return flag to the enclosing statement list. }
        SavedReturn := Runtime.ReturnValue;
        SavedHasReturn := Runtime.HasReturn;
        Runtime.ReturnValue := nil;
        Runtime.HasReturn := False;
        BlockScope := Runtime.NewScope(Scope);
        try
          Result := EvalStatements(Runtime, Node, BlockScope);
        finally
          BlockScope.Release;
          if Runtime.ReturnValue <> nil then
            Runtime.ReturnValue.Release;
          Runtime.ReturnValue := SavedReturn;
          Runtime.HasReturn := SavedHasReturn;
        end;
      end;
    nkLiteral: Result := EvalLiteral(Runtime, Node);
    nkIdentifier: Result := EvalIdentifier(Runtime, Node, Scope);
    nkBinary: Result := EvalBinary(Runtime, Node, Scope);
    nkUnary: Result := EvalUnary(Runtime, Node, Scope);
    nkPrefixIncDec: Result := EvalPrefixIncDec(Runtime, Node, Scope);
    nkPostfixIncDec: Result := EvalPostfixIncDec(Runtime, Node, Scope);
    nkMemberAccess: Result := SardLValues.EvalMemberAccess(Runtime, Node, Scope, False);
    nkIndexAccess: Result := SardLValues.EvalIndexAccess(Runtime, Node, Scope, False);
    nkCall: Result := SardCalls.EvalCall(Runtime, Node, Scope);
    nkAssign: Result := Runtime.EvalAssign(Node, Scope);
    nkDeclare: Result := EvalDeclare(Runtime, Node, Scope);
    nkReturn: Result := EvalReturn(Runtime, Node, Scope);
    nkArray: Result := EvalArray(Runtime, Node, Scope);
    nkDictionary: Result := EvalDictionary(Runtime, Node, Scope);
    nkRange: Result := EvalRange(Runtime, Node, Scope);
    nkObjectNew: Result := SardCalls.EvalObjectNew(Runtime, Node, Scope);
    nkObjectCopy: Result := SardCalls.EvalObjectCopy(Runtime, Node, Scope);
    nkReference: Result := SardCalls.EvalReference(Runtime, Node, Scope);
    nkTypeCast: Result := EvalTypeCast(Runtime, Node, Scope);
  else
    raise ESardError.Create('Unknown AST node kind');
  end;
end;

function EvalLiteral(Runtime: TSardRuntime; Node: TASTNode): TSardValue;
begin
  if Node.IsNone then
    Exit(NullValue);
  if Node.IsString then
  begin
    Result := Runtime.NewValue;
    Result.Kind := vkString;
    Result.StrValue := Node.StrValue;
    Exit;
  end;
  if Node.CurrencyValue <> 0 then
  begin
    Result := Runtime.NewValue;
    Result.Kind := vkCurrency;
    Result.CurrencyValue := Node.CurrencyValue;
    Exit;
  end;
  if Node.ColorValue <> 0 then
  begin
    Result := Runtime.NewValue;
    Result.Kind := vkColor;
    Result.ColorValue := Node.ColorValue;
    Exit;
  end;
  if Node.StrValue <> '' then
  begin
    Result := Runtime.NewValue;
    Result.Kind := vkString;
    Result.StrValue := Node.StrValue;
    Exit;
  end;
  if Node.IsDate then
  begin
    Result := Runtime.NewValue;
    Result.Kind := vkDate;
    Result.FloatValue := Node.FloatValue;
    Exit;
  end;
  if Abs(Node.FloatValue) > 1e-15 then
  begin
    Result := Runtime.NewValue;
    Result.Kind := vkNumber;
    Result.FloatValue := Node.FloatValue;
    Exit;
  end;
  { Integer literal: use the small-int cache when in range (no heap alloc). }
  Result := IntegerValue(Node.IntValue);
end;

function EvalIdentifier(Runtime: TSardRuntime; Node: TASTNode;
  Scope: TSardValue): TSardValue;
var
  Obj: TSardValue;
  Owner: TSardValue;
  RootMem: TSardValue;
  Called: TSardValue;
begin
  Obj := Scope.LookupMember(Node.Name, Owner);
  if Obj = nil then
  begin
    RootMem := Runtime.Root.GetMember(Node.Name);
    if RootMem <> nil then
      Obj := RootMem;
  end;
  if Obj = nil then
  { Reading an undefined identifier is an error (GRAMMAR.md §7.2) - no
    auto-none, no root pollution. The "?" safe operator sets SafeMode, which
    downgrades this to a none read instead of raising. }
  if Runtime.SafeMode then
  begin
    Result := Runtime.NewValue;
    Result.Kind := vkNull;   { none }
    Exit;
  end
  else
    raise ESardError.CreateFmt('Unknown identifier: %s', [Node.Name]);

  Obj.AddRef;
  Result := Obj;

  { Parameterless callables can be invoked without parentheses, like in Pascal. }
  if (not Runtime.NoAutoCall) and Result.Callable and (Result.Params.Count = 0) then
  begin
    Called := InvokeImplicitCall(Runtime, Result, Scope, nil);
    Result.Release;
    Result := Called;
  end;
end;

function EvalBinary(Runtime: TSardRuntime; Node: TASTNode;
  Scope: TSardValue): TSardValue;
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
  Left := Runtime.EvalExpression(Node.Left, Scope);
  try
    if Node.Op = '==' then
    begin
      if Node.Right.Kind = nkIdentifier then
        TypeName := LowerCase(Node.Right.Name)
      else
      begin
        Right := Runtime.EvalExpression(Node.Right, Scope);
        try
          TypeName := Right.KindName;
        finally
          Right.Release;
        end;
      end;
      Result := BooleanValue(TypeMatches(Left, TypeName));
      Exit;
    end;

    Right := Runtime.EvalExpression(Node.Right, Scope);
    try
      if (Node.Op = 'and') or (Node.Op = '&') then
        Result := BooleanValue(SardOperators.IsTruthy(Left) and SardOperators.IsTruthy(Right))
      else if (Node.Op = 'or') or (Node.Op = '|') then
        Result := BooleanValue(SardOperators.IsTruthy(Left) or SardOperators.IsTruthy(Right))
      else if Node.Op = '=' then
        Result := BooleanValue(SardOperators.ObjectsEqual(Left, Right))
      else if (Node.Op = '<>') or (Node.Op = '!=') then
        Result := BooleanValue(not SardOperators.ObjectsEqual(Left, Right))
      else if Node.Op = '<' then
        Result := BooleanValue(SardOperators.CompareValues(Left, Right) < 0)
      else if Node.Op = '>' then
        Result := BooleanValue(SardOperators.CompareValues(Left, Right) > 0)
      else if Node.Op = '<=' then
        Result := BooleanValue(SardOperators.CompareValues(Left, Right) <= 0)
      else if Node.Op = '>=' then
        Result := BooleanValue(SardOperators.CompareValues(Left, Right) >= 0)
      else
        Result := SardOperators.ApplyOperator(Node.Op, Left, Right,
          Runtime.OverflowPolicy);
    finally
      Right.Release;
    end;
  finally
    Left.Release;
  end;
end;

function EvalUnary(Runtime: TSardRuntime; Node: TASTNode;
  Scope: TSardValue): TSardValue;
var
  Operand: TSardValue;
  SavedSafe: Boolean;
begin
  if Node.Op = '?' then
  { "?" safe-read / safe-call: evaluate the operand with SafeMode set, so an
    undefined read or a none / non-callable call yields none instead of
    raising. SafeMode is restored afterwards, and a callable body clears it
    (see CallUserCallable), so the guard covers only this read/call site. }
  begin
    SavedSafe := Runtime.SafeMode;
    Runtime.SafeMode := True;
    try
      Result := Runtime.EvalExpression(Node.Left, Scope);
    finally
      Runtime.SafeMode := SavedSafe;
    end;
    Exit;
  end;
  Operand := Runtime.EvalExpression(Node.Left, Scope);
  try
    Result := SardOperators.ApplyUnary(Node.Op, Operand, Runtime.OverflowPolicy);
  finally
    Operand.Release;
  end;
end;

function EvalPrefixIncDec(Runtime: TSardRuntime; Node: TASTNode;
  Scope: TSardValue): TSardValue;
var
  Owner: TSardValue;
  Name: string;
  Index: Integer;
  Key: string;
  IsIndexed: Boolean;
  OwnerOwned: Boolean;
  Existing: TSardValue;
  Target, NewVal: TSardValue;
  OldInt: Int64;
  NewInt: Int64;
  Arr: TSardValue;
begin
  if not SardLValues.EvalLValue(Runtime, Node.Left, Scope, Owner, Name, Index, IsIndexed, OwnerOwned, Existing, Key) then
    raise ESardError.Create('Prefix inc/dec requires lvalue');

  try
    if IsIndexed then
    begin
      Arr := Owner;
      if Arr.Kind = vkDictionary then
      begin
        Target := SardLValues.GetDictValue(Arr, Key);
        OldInt := Target.IntValue;
        if Node.Op = '++' then NewInt := OldInt + 1 else NewInt := OldInt - 1;
        NewVal := IntegerValue(NewInt);
        SardLValues.SetDictValue(Arr, Key, NewVal);
      end
      else if Arr.Kind = vkArray then
      begin
        Target := SardLValues.GetArrayElement(Arr, Index);
        OldInt := Target.IntValue;
        if Node.Op = '++' then NewInt := OldInt + 1 else NewInt := OldInt - 1;
        NewVal := IntegerValue(NewInt);
        SardLValues.SetArrayElement(Arr, Index, NewVal);
      end
      else
        raise ESardError.Create('Cannot index non-array, non-dictionary');
      Result := NewVal;
      Result.AddRef;
      NewVal.Release;
    end
    else
    begin
      if (Existing <> nil) and (Existing.Kind = vkInteger) and
         (Existing.RefCount = 1) then
      begin
        { Uniquely owned integer objects can be updated in place. This keeps
          ordinary loop counters from allocating a new value object each
          iteration while preserving copy behavior when another value refers
          to the same object. }
        if Node.Op = '++' then
          Existing.IntValue := Existing.IntValue + 1
        else
          Existing.IntValue := Existing.IntValue - 1;
        Result := Existing;
        Result.AddRef;
      end
      else
      begin
        { Shared or non-integer values are replaced rather than mutated. }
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
    end;
  finally
    if OwnerOwned then Owner.Release;
  end;
end;

function EvalPostfixIncDec(Runtime: TSardRuntime; Node: TASTNode;
  Scope: TSardValue): TSardValue;
var
  Owner: TSardValue;
  Name: string;
  Index: Integer;
  Key: string;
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
    Operand := Runtime.EvalExpression(Node.Left, Scope);
    try
      Result := Runtime.NewValue;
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

  if not SardLValues.EvalLValue(Runtime, Node.Left, Scope, Owner, Name, Index, IsIndexed, OwnerOwned, Existing, Key) then
    raise ESardError.Create('Postfix inc/dec requires lvalue');

  try
    if IsIndexed then
    begin
      Arr := Owner;
      if Arr.Kind = vkDictionary then
      begin
        Target := SardLValues.GetDictValue(Arr, Key);
        OldInt := Target.IntValue;
        if Node.Op = '++' then NewInt := OldInt + 1 else NewInt := OldInt - 1;
        NewVal := IntegerValue(NewInt);
        SardLValues.SetDictValue(Arr, Key, NewVal);
      end
      else if Arr.Kind = vkArray then
      begin
        Target := SardLValues.GetArrayElement(Arr, Index);
        OldInt := Target.IntValue;
        if Node.Op = '++' then NewInt := OldInt + 1 else NewInt := OldInt - 1;
        NewVal := IntegerValue(NewInt);
        SardLValues.SetArrayElement(Arr, Index, NewVal);
      end
      else
        raise ESardError.Create('Cannot index non-array, non-dictionary');
      NewVal.Release;
      Result := IntegerValue(OldInt);
    end
    else
    begin
      if (Existing <> nil) and (Existing.Kind = vkInteger) and
         (Existing.RefCount = 1) then
      begin
        OldInt := Existing.IntValue;
        if Node.Op = '++' then
          Existing.IntValue := OldInt + 1
        else
          Existing.IntValue := OldInt - 1;
        Result := IntegerValue(OldInt);
      end
      else
      begin
        { Shared or non-integer values are replaced (see EvalPrefixIncDec). }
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
    end;
  finally
    if OwnerOwned then Owner.Release;
  end;
end;

function EvalDeclare(Runtime: TSardRuntime; Node: TASTNode;
  Scope: TSardValue): TSardValue;
var
  Value, Callable, Old, Proto: TSardValue;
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
    Value := Runtime.NewValue;
    Value.Kind := vkNull;
    Value.DeclaredType := LowerCase(Node.Typ);
    Scope.SetMember(Node.Name, Value);
    Value.Release;
    Result := Runtime.NewValue;
    Exit;
  end;

  if Node.ChildCount > 0 then
  begin
    BodyNode := Node.Children[0];
    if BodyNode.Kind = nkBlock then
    begin
      { Callable / Object declaration }
      Callable := Runtime.NewValue;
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
        { `name : proto ...` - inherit from an existing object: the
          new object's parent becomes the prototype instead of the
          declaring scope, so member lookup falls through to it. }
        if Node.Typ <> '' then
        begin
          Proto := Scope.GetMember(Node.Typ);
          if Proto = nil then
            Proto := Runtime.Root.GetMember(Node.Typ);
          if Proto = nil then
            raise ESardError.CreateFmt('Unknown prototype: %s', [Node.Typ]);
          if Proto.Kind <> vkObject then
            raise ESardError.CreateFmt('Cannot inherit from non-object: %s', [Node.Typ]);
          Callable.Parent := Proto;
        end;
        ExecScope := Runtime.NewScope(Scope);
        SavedReturn := Runtime.ReturnValue;
        SavedHasReturn := Runtime.HasReturn;
        Runtime.ReturnValue := nil;
        Runtime.HasReturn := False;
        try
          ExecRet := EvalStatements(Runtime, Callable.Body, ExecScope);
          if ExecRet <> nil then
            ExecRet.Release;
          { Copy members from execution scope to callable object }
          for Pair in ExecScope.Members do
            if Pair.Value <> nil then
              Callable.SetMember(Pair.Key, Pair.Value.Clone(False));
        finally
          ExecScope.Release;
          if Runtime.ReturnValue <> nil then
            Runtime.ReturnValue.Release;
          Runtime.ReturnValue := SavedReturn;
          Runtime.HasReturn := SavedHasReturn;
        end;
      end;

      { Overloaded parameter lists: MergeMemberOrOverload chains the
        previous same-scope user callable as an overload candidate of the
        new one; the new definition is the representative. }
      MergeMemberOrOverload(Scope, Node.Name, Callable);
      Result := Runtime.NewValue;
      Exit;
    end;
  end;

  { Variable declaration with initializer }
  Value := Runtime.EvalExpression(Node.Children[0], Scope);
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
  Result := Runtime.NewValue;
end;

function EvalReturn(Runtime: TSardRuntime; Node: TASTNode;
  Scope: TSardValue): TSardValue;
begin
  if Runtime.ReturnValue <> nil then Runtime.ReturnValue.Release;
  if Node.ChildCount > 0 then
    Runtime.ReturnValue := Runtime.EvalExpression(Node.Children[0], Scope)
  else
    Runtime.ReturnValue := NullValue;
  Runtime.HasReturn := True;
  Result := Runtime.ReturnValue;
  Result.AddRef;
end;

function EvalArray(Runtime: TSardRuntime; Node: TASTNode;
  Scope: TSardValue): TSardValue;
var
  I, J, Count: Integer;
  RepeatCount: Integer;
  Elem: TSardValue;
  HasRepeat: Boolean;
  RepeatNode: TASTNode;
  ElemClone: TSardValue;
begin
  Result := Runtime.NewValue;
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
    Elem := Runtime.EvalExpression(Node.Children[I], Scope);
    try
      if SardOperators.IsImmutableKind(Elem.Kind) then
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

{ Dictionary literal: children alternate key and value expressions. Keys are
  folded to lowercase once by NormalizeDictKey, so every lookup is case-
  insensitive without folding strings on each access. }
function EvalDictionary(Runtime: TSardRuntime; Node: TASTNode;
  Scope: TSardValue): TSardValue;
var
  I: Integer;
  Key: string;
  KeyObj, ValObj: TSardValue;
begin
  Result := Runtime.NewValue;
  Result.Kind := vkDictionary;
  I := 0;
  while I < Node.ChildCount - 1 do
  begin
    KeyObj := Runtime.EvalExpression(Node.Children[I], Scope);
    try
      Key := SardLValues.NormalizeDictKey(KeyObj);
      ValObj := Runtime.EvalExpression(Node.Children[I + 1], Scope);
      try
        SardLValues.SetDictValue(Result, Key, ValObj);
      finally
        ValObj.Release;
      end;
    finally
      KeyObj.Release;
    end;
    Inc(I, 2);
  end;
end;

{ Range: Lo .. Hi evaluates to an integer array [Lo..Hi] ascending; an
  empty array when Lo > Hi. Both bounds must be integers. }
function EvalRange(Runtime: TSardRuntime; Node: TASTNode;
  Scope: TSardValue): TSardValue;
var
  Lo, Hi, Item: TSardValue;
  I, N: Int64;
begin
  Lo := Runtime.EvalExpression(Node.Left, Scope);
  Hi := Runtime.EvalExpression(Node.Right, Scope);
  try
    if (Lo.Kind <> vkInteger) or (Hi.Kind <> vkInteger) then
      raise ESardError.Create('range bounds must be integers');
    Result := Runtime.NewValue;
    Result.Kind := vkArray;
    N := Hi.IntValue - Lo.IntValue + 1;
    for I := 0 to N - 1 do
    begin
      Item := Runtime.NewValue;
      Item.Kind := vkInteger;
      Item.IntValue := Lo.IntValue + I;
      Result.ArrayItems.Add(Item);
    end;
  finally
    Lo.Release;
    Hi.Release;
  end;
end;

function EvalTypeCast(Runtime: TSardRuntime; Node: TASTNode;
  Scope: TSardValue): TSardValue;
var
  Val: TSardValue;
begin
  Val := Runtime.EvalExpression(Node.Left, Scope);
  try
    Result := Runtime.CoerceValue(Val, Node.Name);
  finally
    Val.Release;
  end;
end;

end.
