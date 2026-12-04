unit SardOperators;

{$ifdef FPC}
{$mode delphi}{$H+}
{$endif}

interface

uses
  SysUtils, Math,
  SardTypes;

{ Pure value helpers. These do not depend on TInterpreter state. }
function IsImmutableKind(K: TValueKind): Boolean; inline;
function ApplyOperator(const Op: string; Left, Right: TSardValue): TSardValue;
function ApplyUnary(const Op: string; Operand: TSardValue): TSardValue;
function CoerceValue(Value: TSardValue; const TargetType: string): TSardValue;
function IsTruthy(Value: TSardValue): Boolean; inline;
function ObjectsEqual(A, B: TSardValue): Boolean;
function CompareValues(A, B: TSardValue): Integer;

implementation

function IsImmutableKind(K: TValueKind): Boolean; inline;
begin
  Result := (K = vkNull) or (K = vkInteger) or (K = vkNumber) or
            (K = vkString) or (K = vkBoolean) or (K = vkColor) or
            (K = vkCurrency) or (K = vkDate) or (K = vkRawArg);
end;

function ApplyOperator(const Op: string; Left, Right: TSardValue): TSardValue;
var
  D1, D2: Double;
  Diff: Double;
  I1, I2: Int64;
  CV1, CV2: Int64;
  IsCurr: Boolean;
  I: Integer;
  V: TSardValue;
begin
  IsCurr := (Left.Kind = vkCurrency) or (Right.Kind = vkCurrency);
  if IsCurr then
  begin
    Result := TSardValue.Create;
    if Left.Kind = vkCurrency then CV1 := Left.CurrencyValue else CV1 := Left.IntValue * 1000000;
    if Right.Kind = vkCurrency then CV2 := Right.CurrencyValue else CV2 := Right.IntValue * 1000000;
    Result.Kind := vkCurrency;
    if Op = '+' then Result.CurrencyValue := CV1 + CV2
    else if Op = '-' then Result.CurrencyValue := CV1 - CV2
    else if Op = '*' then Result.CurrencyValue := (CV1 * CV2) div 1000000
    else if Op = '/' then
        begin
          if CV2 = 0 then raise ESardError.Create('Division by zero');
          Result.CurrencyValue := (CV1 * 1000000) div CV2;
    end
    else if Op = 'mod' then Result.CurrencyValue := CV1 mod CV2
    else if Op = '^' then Result.CurrencyValue := Round(Power(CV1 / 1000000, CV2 / 1000000) * 1000000)
    else raise ESardError.CreateFmt('Unsupported operator %s for currency', [Op]);
    Exit;
  end;

  if (Left.Kind = vkString) or (Right.Kind = vkString) then
  begin
    if Op = '+' then
    begin
      Result := TSardValue.Create;
      Result.Kind := vkString;
      Result.StrValue := Left.AsString + Right.AsString;
      Exit;
    end
    else
      raise ESardError.CreateFmt('Unsupported operator %s for strings', [Op]);
  end;

  { Array + array appends }
  if (Left.Kind = vkArray) and (Right.Kind = vkArray) and (Op = '+') then
  begin
    Result := TSardValue.Create;
    Result.Kind := vkArray;
    for I := 0 to Left.ArrayItems.Count - 1 do
    begin
      V := TSardValue(Left.ArrayItems[I]);
      if V <> nil then
        Result.ArrayItems.Add(V.Clone(True));
    end;
    for I := 0 to Right.ArrayItems.Count - 1 do
    begin
      V := TSardValue(Right.ArrayItems[I]);
      if V <> nil then
        Result.ArrayItems.Add(V.Clone(True));
    end;
    Exit;
  end;

  { Date arithmetic: date +/- days -> date; date - date -> days (integer
    when whole, number otherwise). "number - date" is not defined. }
  if (Left.Kind = vkDate) or (Right.Kind = vkDate) then
  begin
    if (Left.Kind = vkDate) and (Right.Kind = vkDate) then
    begin
      if Op <> '-' then
        raise ESardError.CreateFmt('Unsupported operator %s for dates', [Op]);
      Diff := Left.FloatValue - Right.FloatValue;
      if Abs(Diff - Round(Diff)) < 1e-9 then
        Result := IntegerValue(Round(Diff))
      else
      begin
        Result := TSardValue.Create;
        Result.Kind := vkNumber;
        Result.FloatValue := Diff;
      end;
      Exit;
    end;
    if Left.Kind = vkDate then
    begin
      D1 := Left.FloatValue;
      if Right.Kind = vkNumber then D2 := Right.FloatValue
      else if Right.Kind = vkInteger then D2 := Right.IntValue
      else raise ESardError.Create('Date arithmetic needs a number of days');
      if Op = '+' then Diff := D1 + D2
      else if Op = '-' then Diff := D1 - D2
      else raise ESardError.CreateFmt('Unsupported operator %s for dates', [Op]);
    end
    else
    begin
      D2 := Right.FloatValue;
      if Left.Kind = vkNumber then D1 := Left.FloatValue
      else if Left.Kind = vkInteger then D1 := Left.IntValue
      else raise ESardError.Create('Date arithmetic needs a number of days');
      if Op <> '+' then
        raise ESardError.Create('Cannot subtract a date from a number');
      Diff := D1 + D2;
    end;
    Result := TSardValue.Create;
    Result.Kind := vkDate;
    Result.FloatValue := Diff;
    Exit;
  end;

  if (Left.Kind = vkNumber) or (Right.Kind = vkNumber) then
  begin
    Result := TSardValue.Create;
    if Left.Kind = vkNumber then D1 := Left.FloatValue else D1 := Left.IntValue;
    if Right.Kind = vkNumber then D2 := Right.FloatValue else D2 := Right.IntValue;
    Result.Kind := vkNumber;
    if Op = '+' then Result.FloatValue := D1 + D2
    else if Op = '-' then Result.FloatValue := D1 - D2
    else if Op = '*' then Result.FloatValue := D1 * D2
    else if Op = '/' then
        begin
          if D2 = 0 then raise ESardError.Create('Division by zero');
          Result.FloatValue := D1 / D2;
    end
    else if Op = '^' then Result.FloatValue := Power(D1, D2)
    else if Op = 'mod' then Result.FloatValue := Round(D1) mod Round(D2)
    else raise ESardError.CreateFmt('Unsupported operator %s for numbers', [Op]);
    Exit;
  end;

  { Integer arithmetic: route through the small-int cache so common results
    (counters, n-1, n-2, small sums) return shared singletons with no alloc. }
  I1 := Left.IntValue;
  I2 := Right.IntValue;
  if Op = '+' then Result := IntegerValue(I1 + I2)
  else if Op = '-' then Result := IntegerValue(I1 - I2)
  else if Op = '*' then Result := IntegerValue(I1 * I2)
  else if Op = '/' then
  begin
    if I2 = 0 then raise ESardError.Create('Division by zero');
    Result := TSardValue.Create;
    Result.Kind := vkNumber;
    Result.FloatValue := I1 / I2;
  end
  else if Op = '^' then
  begin
    Result := TSardValue.Create;
    Result.Kind := vkNumber;
    Result.FloatValue := Power(I1, I2);
  end
  else if Op = 'mod' then Result := IntegerValue(I1 mod I2)
  else
    raise ESardError.CreateFmt('Unsupported operator %s', [Op]);
end;

function ApplyUnary(const Op: string; Operand: TSardValue): TSardValue;
begin
  if Op = '-' then
  begin
    if Operand.Kind = vkNumber then
    begin
      Result := TSardValue.Create;
      Result.Kind := vkNumber;
      Result.FloatValue := -Operand.FloatValue;
    end
    else
      Result := IntegerValue(-Operand.IntValue);
    Exit;
  end;
  if Op = '+' then
  begin
    Result := TSardValue.Create;
    Result.Kind := Operand.Kind;
    Result.IntValue := Operand.IntValue;
    Result.FloatValue := Operand.FloatValue;
    Result.StrValue := Operand.StrValue;
    Result.BoolValue := Operand.BoolValue;
    Result.ColorValue := Operand.ColorValue;
    Result.CurrencyValue := Operand.CurrencyValue;
    Exit;
  end;
  if (Op = '!') or (Op = 'not') then
    Exit(BooleanValue(not IsTruthy(Operand)));
  raise ESardError.CreateFmt('Unknown unary operator: %s', [Op]);
end;

function CoerceValue(Value: TSardValue; const TargetType: string): TSardValue;
var
  I: Int64;
  Code: Integer;
  D: Double;
  S: string;
begin
  Result := TSardValue.Create;
  S := LowerCase(TargetType);
  if S = 'integer' then
  begin
    Result.Kind := vkInteger;
    if Value.Kind = vkInteger then Result.IntValue := Value.IntValue
    else if Value.Kind = vkNumber then Result.IntValue := Trunc(Value.FloatValue)
    else if Value.Kind = vkString then
    begin
      Val(Value.StrValue, I, Code);
      if Code <> 0 then
      begin
        Result.Release;
        raise ESardError.CreateFmt('Cannot convert string ''%s'' to integer', [Value.StrValue]);
      end;
      Result.IntValue := I;
    end
    else if Value.Kind = vkBoolean then Result.IntValue := Ord(Value.BoolValue)
    else
    begin
      Result.Release;
      raise ESardError.CreateFmt('Cannot convert %s to integer', [Value.KindName]);
    end;
  end
  else if S = 'number' then
  begin
    Result.Kind := vkNumber;
    if Value.Kind = vkNumber then Result.FloatValue := Value.FloatValue
    else if Value.Kind = vkInteger then Result.FloatValue := Value.IntValue
    else if Value.Kind = vkString then
    begin
      Val(Value.StrValue, D, Code);
      if Code <> 0 then
      begin
        Result.Release;
        raise ESardError.CreateFmt('Cannot convert string ''%s'' to number', [Value.StrValue]);
      end;
      Result.FloatValue := D;
    end
    else
    begin
      Result.Release;
      raise ESardError.CreateFmt('Cannot convert %s to number', [Value.KindName]);
    end;
  end
  else if S = 'string' then
  begin
    Result.Kind := vkString;
    Result.StrValue := Value.AsString;
  end
  else if S = 'boolean' then
  begin
    Result.Kind := vkBoolean;
    Result.BoolValue := IsTruthy(Value);
  end
  else if S = 'currency' then
  begin
    Result.Kind := vkCurrency;
    if Value.Kind = vkCurrency then Result.CurrencyValue := Value.CurrencyValue
    else if Value.Kind = vkInteger then Result.CurrencyValue := Value.IntValue * 1000000
    else if Value.Kind = vkNumber then Result.CurrencyValue := Round(Value.FloatValue * 1000000)
    else
    begin
      Result.Release;
      raise ESardError.CreateFmt('Cannot convert %s to currency', [Value.KindName]);
    end;
  end
  else if S = 'date' then
  begin
    Result.Kind := vkDate;
    if Value.Kind = vkDate then Result.FloatValue := Value.FloatValue
    else
    begin
      Result.Release;
      raise ESardError.CreateFmt('Cannot convert %s to date', [Value.KindName]);
    end;
  end
  else if S = 'color' then
  begin
    Result.Kind := vkColor;
    if Value.Kind = vkColor then Result.ColorValue := Value.ColorValue
    else if Value.Kind = vkInteger then Result.ColorValue := Value.IntValue
    else
    begin
      Result.Release;
      raise ESardError.CreateFmt('Cannot convert %s to color', [Value.KindName]);
    end;
  end
  else if S = 'array' then
  begin
    if Value.Kind <> vkArray then
    begin
      Result.Release;
      raise ESardError.CreateFmt('Cannot convert %s to array', [Value.KindName]);
    end;
    Result.Kind := vkArray;
    Result := Value.Clone(True);
  end
  else if S = 'dictionary' then
  begin
    if Value.Kind <> vkDictionary then
    begin
      Result.Release;
      raise ESardError.CreateFmt('Cannot convert %s to dictionary', [Value.KindName]);
    end;
    Result.Free;
    Result := Value.Clone(True);
  end
  else if S = 'object' then
  begin
    if Value.Kind <> vkObject then
    begin
      Result.Release;
      raise ESardError.CreateFmt('Cannot convert %s to object', [Value.KindName]);
    end;
    Result.Kind := vkObject;
    Result := Value.Clone(False);
  end
  else
  begin
    Result.Release;
    raise ESardError.CreateFmt('Unknown type: %s', [TargetType]);
  end;
end;

function IsTruthy(Value: TSardValue): Boolean;
begin
  case Value.Kind of
    vkNull: Result := False;
    vkInteger: Result := Value.IntValue <> 0;
    vkNumber: Result := Value.FloatValue <> 0;
    vkString: Result := Value.StrValue <> '';
    vkBoolean: Result := Value.BoolValue;
    vkColor: Result := Value.ColorValue <> 0;
    vkCurrency: Result := Value.CurrencyValue <> 0;
    vkArray: Result := Value.ArrayItems.Count > 0;
    vkDictionary: Result := Value.Members.Count > 0;
    vkObject: Result := True;
  else
    Result := False;
  end;
end;

function ObjectsEqual(A, B: TSardValue): Boolean;
var
  I: Integer;
  VA, VB: TSardValue;
  Pair: TSardValuePair;
begin
  if A.Kind <> B.Kind then
  begin
    Result := False;
    Exit;
  end;
  case A.Kind of
    vkNull: Result := True;
    vkInteger: Result := A.IntValue = B.IntValue;
    vkNumber: Result := Abs(A.FloatValue - B.FloatValue) < 1e-9;
    vkString: Result := A.StrValue = B.StrValue;
    vkBoolean: Result := A.BoolValue = B.BoolValue;
    vkColor: Result := A.ColorValue = B.ColorValue;
    vkCurrency: Result := A.CurrencyValue = B.CurrencyValue;
    vkDate: Result := Abs(A.FloatValue - B.FloatValue) < 1e-9;
    vkArray:
      begin
        if A.ArrayItems.Count <> B.ArrayItems.Count then
        begin
          Result := False;
          Exit;
        end;
        for I := 0 to A.ArrayItems.Count - 1 do
        begin
          VA := TSardValue(A.ArrayItems[I]);
          VB := TSardValue(B.ArrayItems[I]);
          if not ObjectsEqual(VA, VB) then
          begin
            Result := False;
            Exit;
          end;
        end;
        Result := True;
      end;
    vkDictionary:
      begin
        Result := False;
        if A.Members.Count <> B.Members.Count then Exit;
        for Pair in A.Members do
        begin
          if not B.TryGetLocalMember(Pair.Key, VB) then Exit;
          if not ObjectsEqual(Pair.Value, VB) then Exit;
        end;
        Result := True;
      end;
    vkObject: Result := A = B;
  else
    Result := False;
  end;
end;

function CompareValues(A, B: TSardValue): Integer;
var
  DA, DB: Double;
  SA, SB: string;
begin
  if A.Kind = vkString then
  begin
    SA := A.StrValue;
    SB := B.AsString;
    if SA < SB then Result := -1
    else if SA > SB then Result := 1
    else Result := 0;
    Exit;
  end;
  if (A.Kind = vkNumber) or (A.Kind = vkDate) then DA := A.FloatValue else DA := A.IntValue;
  if (B.Kind = vkNumber) or (B.Kind = vkDate) then DB := B.FloatValue else DB := B.IntValue;
  if DA < DB then Result := -1
  else if DA > DB then Result := 1
  else Result := 0;
end;

end.
