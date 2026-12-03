unit SardLValues;

{$ifdef FPC}
{$mode delphi}{$H+}
{$endif}

interface

uses
  SardTypes, SardRuntimeAPI;

{ Resolve an assignment/increment target. Returns False when the node is not an
  assignable lvalue. The caller owns Owner when OwnerOwned is True and does not
  own Existing. }
function EvalLValue(Runtime: TSardRuntime; Node: TASTNode; Scope: TSardValue;
  out Owner: TSardValue; out Name: string; out Index: Integer;
  out IsIndexed: Boolean; out OwnerOwned: Boolean;
  out Existing: TSardValue): Boolean;

function EvalMemberAccess(Runtime: TSardRuntime; Node: TASTNode;
  Scope: TSardValue; ForCall: Boolean): TSardValue;
function EvalActualValue(Runtime: TSardRuntime; Node: TASTNode;
  Scope: TSardValue): TSardValue;
function EvalIndexAccess(Runtime: TSardRuntime; Node: TASTNode;
  Scope: TSardValue; ForAssign: Boolean): TSardValue;

function GetArrayElement(Arr: TSardValue; Index: Integer): TSardValue;
procedure SetArrayElement(Arr: TSardValue; Index: Integer; Value: TSardValue);

function EvalAssign(Runtime: TSardRuntime; Node: TASTNode;
  Scope: TSardValue): TSardValue;

implementation

uses
  SysUtils, SardOperators, SardCalls;

function EvalMemberAccess(Runtime: TSardRuntime; Node: TASTNode;
  Scope: TSardValue; ForCall: Boolean): TSardValue;
var
  Base, Member, Owner: TSardValue;
  MemberName: string;
  SavedNoAutoCall: Boolean;
begin
  Member := Default(TSardValue);
  { The base of a member access is used as an object, not invoked, even if it
    happens to be a parameterless callable. }
  SavedNoAutoCall := Runtime.NoAutoCall;
  Runtime.NoAutoCall := True;
  try
    if ForCall then
      Base := EvalActualValue(Runtime, Node.Left, Scope)
    else
      Base := Runtime.EvalExpression(Node.Left, Scope);
  finally
    Runtime.NoAutoCall := SavedNoAutoCall;
  end;
  try
    MemberName := Node.Right.Name;
    Member := Base.LookupMember(MemberName, Owner);
    if Owner = nil then
      raise ESardError.CreateFmt('Member not found: %s', [MemberName]);
    if ForCall then
    begin
      { Return actual member for a direct call. Caller (EvalCall) supplies the receiver. }
      Result := Member;
      Result.AddRef;
    end
    else
    begin
      { Parameterless methods can be invoked without parentheses. }
      if (not Runtime.NoAutoCall) and Member.Callable and (Member.Params.Count = 0) then
      begin
        Result := InvokeImplicitCall(Runtime, Member, Scope, Base);
      end
      else
      begin
        Result := Member.Clone(False);
        Result.SetParent(Base);
      end;
    end;
  finally
    Base.Release;
  end;
end;

function EvalActualValue(Runtime: TSardRuntime; Node: TASTNode;
  Scope: TSardValue): TSardValue;
var
  Base, Member, Owner: TSardValue;
  MemberName: string;
  IndexObj: TSardValue;
  Index: Integer;
begin
  Member := Default(TSardValue);
  case Node.Kind of
    nkIdentifier:
      begin
        Result := Scope.LookupMember(Node.Name, Owner);
        if Result = nil then
          Result := Runtime.Root.LookupMember(Node.Name, Owner);
        if Result = nil then
          raise ESardError.CreateFmt('Undefined identifier: %s', [Node.Name]);
        Result.AddRef;
      end;
    nkMemberAccess:
      begin
        Base := EvalActualValue(Runtime, Node.Left, Scope);
        try
          MemberName := Node.Right.Name;
          Member := Base.LookupMember(MemberName, Owner);
          if Owner = nil then
            raise ESardError.CreateFmt('Member not found: %s', [MemberName]);
          Result := Member;
          Result.AddRef;
        finally
          Base.Release;
        end;
      end;
    nkIndexAccess:
      begin
        Base := EvalActualValue(Runtime, Node.Left, Scope);
        try
          if Base.Kind <> vkArray then
            raise ESardError.Create('Cannot index non-array');
          IndexObj := Runtime.EvalExpression(Node.Right, Scope);
          try
            Index := IndexObj.IntValue;
            Result := GetArrayElement(Base, Index);
            Result.AddRef;
          finally
            IndexObj.Release;
          end;
        finally
          Base.Release;
        end;
      end;
  else
    Result := Runtime.EvalExpression(Node, Scope);
  end;
end;

function EvalIndexAccess(Runtime: TSardRuntime; Node: TASTNode;
  Scope: TSardValue; ForAssign: Boolean): TSardValue;
var
  Base, IndexObj: TSardValue;
  Index: Integer;
  Arr: TSardValue;
  SavedNoAutoCall: Boolean;
begin
  { The base of an index access is used as a container, not invoked. }
  SavedNoAutoCall := Runtime.NoAutoCall;
  Runtime.NoAutoCall := True;
  try
    Base := Runtime.EvalExpression(Node.Left, Scope);
  finally
    Runtime.NoAutoCall := SavedNoAutoCall;
  end;
  try
    if Base.Kind <> vkArray then
      raise ESardError.Create('Cannot index non-array');
    Arr := Base;
    IndexObj := Runtime.EvalExpression(Node.Right, Scope);
    try
      Index := IndexObj.IntValue;
      if ForAssign then
      begin
        Result := Arr;
        Result.AddRef;
      end
      else
      begin
        Result := GetArrayElement(Arr, Index);
        Result.AddRef;
      end;
    finally
      IndexObj.Release;
    end;
  finally
    if not ForAssign then
      Base.Release;
  end;
end;

function EvalLValue(Runtime: TSardRuntime; Node: TASTNode; Scope: TSardValue;
  out Owner: TSardValue; out Name: string; out Index: Integer;
  out IsIndexed: Boolean; out OwnerOwned: Boolean;
  out Existing: TSardValue): Boolean;
var
  IndexObj: TSardValue;

  function EvalActual(ANode: TASTNode): TSardValue;
  var
    LBase, LMember, LOwner: TSardValue;
    LMemberName: string;
  begin
    LMember := Default(TSardValue);
    case ANode.Kind of
      nkIdentifier:
        begin
          Result := Scope.LookupMember(ANode.Name, LBase);
          if Result = nil then
            Result := Runtime.Root.GetMember(ANode.Name);
          if Result = nil then
            raise ESardError.CreateFmt('Undefined identifier: %s', [ANode.Name]);
          Result.AddRef;
        end;
      nkMemberAccess:
        begin
          LBase := EvalActual(ANode.Left);
          try
            LMemberName := ANode.Right.Name;
            LMember := LBase.LookupMember(LMemberName, LOwner);
            if LOwner = nil then
              raise ESardError.CreateFmt('Member not found: %s', [LMemberName]);
            Result := LMember;
            Result.AddRef;
            Result.SetParent(LBase);
          finally
            LBase.Release;
          end;
        end;
      nkIndexAccess:
        begin
          LBase := EvalActual(ANode.Left);
          try
            if LBase.Kind <> vkArray then
              raise ESardError.Create('Cannot index non-array');
            IndexObj := Runtime.EvalExpression(ANode.Right, Scope);
            try
              Result := GetArrayElement(LBase, IndexObj.IntValue);
              Result.AddRef;
            finally
              IndexObj.Release;
            end;
          finally
            LBase.Release;
          end;
        end;
    else
      Result := Runtime.EvalExpression(ANode, Scope);
    end;
  end;

begin
  Result := False;
  Owner := nil;
  Name := '';
  Index := 0;
  IsIndexed := False;
  OwnerOwned := False;
  Existing := nil;

  if Node.Kind = nkIdentifier then
  begin
    Name := Node.Name;
    Existing := Scope.LookupMember(Name, Owner);
    Result := True;
  end
  else if Node.Kind = nkMemberAccess then
  begin
    Owner := EvalActual(Node.Left);
    OwnerOwned := True;
    Name := Node.Right.Name;
    Existing := Owner.GetMember(Name);
    Result := True;
  end
  else if Node.Kind = nkIndexAccess then
  begin
    Owner := EvalActual(Node.Left);
    OwnerOwned := True;
    IndexObj := Runtime.EvalExpression(Node.Right, Scope);
    try
      Index := IndexObj.IntValue;
      IsIndexed := True;
      Result := True;
    finally
      IndexObj.Release;
    end;
  end;
end;

function GetArrayElement(Arr: TSardValue; Index: Integer): TSardValue;
begin
  if Arr.Kind <> vkArray then
    raise ESardError.Create('Not an array');
  if (Index < 0) or (Index >= Arr.ArrayItems.Count) then
    raise ESardError.CreateFmt('Array index out of bounds: %d', [Index]);
  Result := TSardValue(Arr.ArrayItems[Index]);
end;

procedure SetArrayElement(Arr: TSardValue; Index: Integer; Value: TSardValue);
var
  Old: TSardValue;
  NewVal: TSardValue;
begin
  if Arr.Kind <> vkArray then
    raise ESardError.Create('Not an array');
  if (Index < 0) or (Index >= Arr.ArrayItems.Count) then
    raise ESardError.CreateFmt('Array index out of bounds: %d', [Index]);
  Old := TSardValue(Arr.ArrayItems[Index]);
  if Old <> nil then
    Old.Release;
  if IsImmutableKind(Value.Kind) then
  begin
    Value.AddRef;
    Arr.ArrayItems[Index] := Value;
  end
  else
  begin
    NewVal := Value.Clone(True);
    NewVal.AddRef; { array owns it }
    Arr.ArrayItems[Index] := NewVal;
  end;
end;

function EvalAssign(Runtime: TSardRuntime; Node: TASTNode;
  Scope: TSardValue): TSardValue;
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
  if not EvalLValue(Runtime, Node.Left, Scope, Owner, Name, Index, IsIndexed, OwnerOwned, Existing) then
    raise ESardError.Create('Invalid assignment target');

  { Fast accumulator update for `x = x + <integer literal>` and `x += <integer
    literal>`. A uniquely owned integer slot can be updated in place. The RHS
    literal cannot mutate x, so the existing value remains valid. }
  if (not IsIndexed) and (Node.Left.Kind = nkIdentifier) and
     (Existing <> nil) and (Existing.Kind = vkInteger) and
     (Existing.RefCount = 1) and
     ((Existing.DeclaredType = '') or (Existing.DeclaredType = 'integer')) and
     (Node.Right <> nil) and (Node.Right.Kind = nkBinary) and
     ((Node.Right.Op = '+') or (Node.Right.Op = '-')) and
     (Node.Right.Left <> nil) and (Node.Right.Left.Kind = nkIdentifier) and
     (Node.Right.Left.Name = Node.Left.Name) and
     (Node.Right.Right <> nil) and (Node.Right.Right.Kind = nkLiteral) and
     (not Node.Right.Right.IsNone) and
     (not Node.Right.Right.IsString) and (not Node.Right.Right.IsDate) and
     (Node.Right.Right.CurrencyValue = 0) and (Node.Right.Right.ColorValue = 0) and
     (Node.Right.Right.FloatValue >= -1e-15) and
      (Node.Right.Right.FloatValue <= 1e-15) then
  begin
    if Node.Right.Op = '+' then
      Existing.IntValue := Existing.IntValue + Node.Right.Right.IntValue
    else
      Existing.IntValue := Existing.IntValue - Node.Right.Right.IntValue;
    Result := Existing;
    Result.AddRef;
    if OwnerOwned then
      Owner.Release;
    Exit;
  end;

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
      Value := Runtime.EvalExpression(AccountantNode, Scope);
    finally
      AccountantNode.Free;
    end;
  end
  else
    Value := Runtime.EvalExpression(Node.Right, Scope);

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
      { Coerce to declared type if the existing variable has one. The
        declared type lives for the variable's lifetime, so carry it over
        to the stored value; CoerceValue always returns a fresh (never
        shared-singleton) object, so it is safe to set it. }
      if (Existing <> nil) and (Existing.DeclaredType <> '') then
      begin
        TargetType := Existing.DeclaredType;
        Coerced := Runtime.CoerceValue(Value, TargetType);
        Value.Release;
        Value := Coerced;
        Value.DeclaredType := TargetType;
      end;

      { Store value. Mutable values (arrays, objects) are copied so the
        target gets its own state (`@` is the sharing operator). When the
        value is uniquely owned it is a fresh temporary - e.g. the result
        of ~Proto, [..] or a call - so store it directly (move) instead of
        deep copying it only to free the original right away. }
      if IsImmutableKind(Value.Kind) or
         ((Node.Right <> nil) and (Node.Right.Kind = nkReference)) then
      begin
        if Owner = nil then
          Scope.SetMember(Name, Value)
        else
          Owner.SetMember(Name, Value);
      end
      else if Value.RefCount = 1 then
      begin
        if Owner = nil then
          Scope.SetMember(Name, Value)
        else
          Owner.SetMember(Name, Value);
      end
      else
      begin
        CloneValue := Value.Clone(True);
        { Keep the prototype/parent link on object copies so name resolution
          inside their methods, ctors and dtors still reaches outer scopes. }
        if Value.Kind = vkObject then
          CloneValue.SetParent(Value.Parent);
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

end.
