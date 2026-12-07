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
  out Existing: TSardValue; out Key: string): Boolean;

function EvalMemberAccess(Runtime: TSardRuntime; Node: TASTNode;
  Scope: TSardValue; ForCall: Boolean): TSardValue;
function EvalActualValue(Runtime: TSardRuntime; Node: TASTNode;
  Scope: TSardValue): TSardValue;
function EvalIndexAccess(Runtime: TSardRuntime; Node: TASTNode;
  Scope: TSardValue; ForAssign: Boolean): TSardValue;

function GetArrayElement(Arr: TSardValue; Index: Integer): TSardValue;
procedure SetArrayElement(Arr: TSardValue; Index: Integer; Value: TSardValue);

{ Dictionary keys are strings folded to lowercase once, so name resolution
  stays case-insensitive without folding on every comparison. }
function NormalizeDictKey(KeyValue: TSardValue): string;
function GetDictValue(Dict: TSardValue; const Key: string): TSardValue;
procedure SetDictValue(Dict: TSardValue; const Key: string; Value: TSardValue);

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
  Key: string;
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
          IndexObj := Runtime.EvalExpression(Node.Right, Scope);
          try
            if Base.Kind = vkDictionary then
            begin
              Key := NormalizeDictKey(IndexObj);
              Result := GetDictValue(Base, Key);
              Result.AddRef;
            end
            else if Base.Kind = vkArray then
            begin
              Index := IndexObj.IntValue;
              Result := GetArrayElement(Base, Index);
              Result.AddRef;
            end
            else
              raise ESardError.Create('Cannot index non-array, non-dictionary');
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
  Key: string;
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
    Arr := Base;
    IndexObj := Runtime.EvalExpression(Node.Right, Scope);
    try
      if Arr.Kind = vkDictionary then
        Key := NormalizeDictKey(IndexObj)
      else if Arr.Kind = vkArray then
        Index := IndexObj.IntValue
      else
        raise ESardError.Create('Cannot index non-array, non-dictionary');
      if ForAssign then
      begin
        Result := Arr;
        Result.AddRef;
      end
      else if Arr.Kind = vkDictionary then
      begin
        Result := GetDictValue(Arr, Key);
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
  out Existing: TSardValue; out Key: string): Boolean;
var
  IndexObj: TSardValue;

  function EvalActual(ANode: TASTNode): TSardValue;
  var
    LBase, LMember, LOwner: TSardValue;
    LMemberName, LKey: string;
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
            IndexObj := Runtime.EvalExpression(ANode.Right, Scope);
            try
              if LBase.Kind = vkDictionary then
              begin
                LKey := NormalizeDictKey(IndexObj);
                Result := GetDictValue(LBase, LKey);
                Result.AddRef;
              end
              else if LBase.Kind = vkArray then
              begin
                Result := GetArrayElement(LBase, IndexObj.IntValue);
                Result.AddRef;
              end
              else
                raise ESardError.Create('Cannot index non-array, non-dictionary');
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
  Key := '';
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
      if Owner.Kind = vkDictionary then
        Key := NormalizeDictKey(IndexObj)
      else if Owner.Kind = vkArray then
        Index := IndexObj.IntValue
      else
        raise ESardError.Create('Cannot index non-array, non-dictionary');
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

function NormalizeDictKey(KeyValue: TSardValue): string;
begin
  if (KeyValue = nil) or (KeyValue.Kind <> vkString) then
    raise ESardError.Create('Dictionary keys must be strings');
  Result := lower(KeyValue.StrValue);
end;

function GetDictValue(Dict: TSardValue; const Key: string): TSardValue;
begin
  if Dict.Kind <> vkDictionary then
    raise ESardError.Create('Not a dictionary');
  if not Dict.TryGetLocalMember(Key, Result) then
    Result := NullValue;
end;

procedure SetDictValue(Dict: TSardValue; const Key: string; Value: TSardValue);
var
  Stored: TSardValue;
begin
  if Dict.Kind <> vkDictionary then
    raise ESardError.Create('Not a dictionary');
  if IsImmutableKind(Value.Kind) then
    Dict.SetMember(Key, Value)
  else
  begin
    Stored := Value.Clone(True);
    try
      Dict.SetMember(Key, Stored);
    finally
      Stored.Release;
    end;
  end;
end;

function EvalAssign(Runtime: TSardRuntime; Node: TASTNode;
  Scope: TSardValue): TSardValue;
var
  Owner: TSardValue;
  Name: string;
  Index: Integer;
  Key: string;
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
  if not EvalLValue(Runtime, Node.Left, Scope, Owner, Name, Index, IsIndexed, OwnerOwned, Existing, Key) then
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
    { Fast in-place accumulator update. This bypasses ApplyOperator, so the
      overflow policy (R-11) must be applied here too: under opError an
      overflow raises before the slot is mutated. Under opPromote we cannot
      mutate an integer slot into a number in place, so we fall through to the
      general path (which evaluates the RHS and stores the result correctly).
      Only opWrap may mutate in place. }
    if SardOperators.Int64AddOverflows(Existing.IntValue,
        Node.Right.Right.IntValue) or
       SardOperators.Int64SubOverflows(Existing.IntValue,
        Node.Right.Right.IntValue) then
    begin
      if Runtime.OverflowPolicy = opError then
      begin
        if Node.Right.Op = '+' then SardOperators.RaiseOverflow('+')
        else SardOperators.RaiseOverflow('-');
      end
      else if Runtime.OverflowPolicy = opPromote then
      begin
        { Fall through to the general path below; it evaluates the RHS binary
          expression (policy-aware) and stores the resulting number. }
      end
      else
      begin
        { opWrap: mutate in place with the wrapped Int64 result. }
        if Node.Right.Op = '+' then
          Existing.IntValue := Existing.IntValue + Node.Right.Right.IntValue
        else
          Existing.IntValue := Existing.IntValue - Node.Right.Right.IntValue;
        Result := Existing;
        Result.AddRef;
        if OwnerOwned then Owner.Release;
        Exit;
      end;
    end
    else
    begin
      { No overflow: mutate in place regardless of policy. }
      if Node.Right.Op = '+' then
        Existing.IntValue := Existing.IntValue + Node.Right.Right.IntValue
      else
        Existing.IntValue := Existing.IntValue - Node.Right.Right.IntValue;
      Result := Existing;
      Result.AddRef;
      if OwnerOwned then Owner.Release;
      Exit;
    end;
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
      if Arr.Kind = vkDictionary then
        SetDictValue(Arr, Key, Value)
      else if Arr.Kind = vkArray then
        SetArrayElement(Arr, Index, Value)
      else
        raise ESardError.Create('Cannot assign to index of non-array, non-dictionary');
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
