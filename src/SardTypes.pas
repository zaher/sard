unit SardTypes;

{$ifdef FPC}
{$mode delphi}{$H+}
{$endif}

interface

uses
  SysUtils, Classes, Generics.Collections, RTTI
  {$ifdef FPC}
  , Character
  {$endif};

type
  {$ifndef FPC}
  TStringArray = Array of string;
  {$endif}
  TIntegerArray = Array of Integer;
  TBooleanArray = Array of Boolean;

  ESardError = class(Exception);

  { Token kinds }
  TTokenKind = (
    tkEOF,
    tkInteger, tkNumber, tkHex, tkString, tkColor, tkCurrency, tkDate, tkNone,
    tkIdentifier,
    tkColon, tkSemicolon, tkComma, tkDot, tkRange,
    tkAssign, tkTypeCheck,
    tkLessGreater, tkBangEqual, tkLess, tkGreater, tkLessEqual, tkGreaterEqual,
    tkPlus, tkMinus, tkStar, tkSlash, tkCaret, tkPercent,
    tkMod, tkAmp, tkBar, tkAnd, tkOr, tkNot,
    tkBang, tkTilde, tkTildeTilde, tkAt, tkQuestion,
    tkIncrement, tkDecrement, tkPlusEqual, tkMinusEqual, tkEllipsis,
    tkLParen, tkRParen, tkLBrace, tkRBrace, tkLBracket, tkRBracket,
    tkNewLine
  );

  { AST node kinds }
  TNodeKind = (
    nkLiteral, nkIdentifier,
    nkBinary, nkUnary, nkPrefixIncDec, nkPostfixIncDec,
    nkBlock, nkArray, nkDictionary,
    nkAssign, nkDeclare, nkReturn,
    nkMemberAccess, nkIndexAccess, nkCall,
    nkObjectNew, nkObjectCopy, nkReference,
    nkTypeCast,
    nkNamedArg,
    nkStatements,
    nkRange
  );

  { Runtime value kinds }
  TValueKind = (
    vkNull, vkInteger, vkNumber, vkString, vkBoolean,
    vkColor, vkCurrency, vkDate, vkArray, vkDictionary, vkObject, vkRawArg
  );

  { Integer/currency overflow policy (R-11). Int64 arithmetic (integer and
    currency, both stored as Int64) can exceed its range. The policy decides
    what happens then:
      opWrap    - silently wrap around (the historical behavior, Int64 semantics)
      opError   - raise a catchable ESardError (default; safest for correctness)
      opPromote - promote the result to a `number` (float), losing exactness
                  past 2^53 but keeping the computation running.
    Hosts choose via TInterpreter.OverflowPolicy. }
  TOverflowPolicy = (opWrap, opError, opPromote);

  TASTNode = class;
  TASTNodeArray = array of TASTNode;

  TSardValue = class;

  TSardValueDict = TDictionary<string, TSardValue>;
  TSardValuePair = TPair<string, TSardValue>;

  TSardValueArray = array of TSardValue;

  { Built-in function handler signature used by optional libraries.
    Interp is passed as TObject to avoid a circular unit reference; the
    dispatcher in SardInterp passes the interpreter instance directly. }
  TBuiltinHandler = function(Interp: TObject; Scope: TSardValue; Args: TSardValueArray; Blocks: TASTNode): TSardValue;

  { AST Node }
  TASTNode = class(TObject)
  public
    Kind: TNodeKind;
    TokenText: string;
    TokenLine, TokenCol: Integer;

    StrValue: string;
    IntValue: Int64;
    FloatValue: Double;
    ColorValue: LongWord;
    CurrencyValue: Int64;
    BoolValue: Boolean;
    IsDate: Boolean;
    IsString: Boolean;

    IsNone: Boolean;
    Name: string;
    Op: string;
    Children: TASTNodeArray;
    FChildCount: Integer;
    Left, Right: TASTNode;
    Typ: string;
    Params: TStringArray;
    ParamTypes: TStringArray;
    ParamDefaults: TASTNodeArray;
    ParamOpen: TBooleanArray;
    OpenParamIndex: Integer;
    ReturnType: string;
    HasParamList: Boolean;

    constructor Create(AKind: TNodeKind; const AText: string; ALine, ACol: Integer);
    destructor Destroy; override;
    procedure AddChild(Child: TASTNode);
    procedure ClearChildren;
    function IsLValue: Boolean;
    function DeepClone: TASTNode;
    property ChildCount: Integer read FChildCount;
  end;
  
  { Runtime Value Object }
  TSardValue = class(TObject)
  private
    FArrayItems: TList;
    FMembers: TSardValueDict;
    FParams: TStringList;
    FParamTypes: TStringList;
    FDtorRunning: Boolean;
    function GetArrayItems: TList;
    function GetMembers: TSardValueDict;
    function GetParams: TStringList;
    function GetParamTypes: TStringList;
  public
    RefCount: Integer;
    IsSingleton: Boolean;
    Kind: TValueKind;
    IntValue: Int64;
    FloatValue: Double;
    StrValue: string;
    BoolValue: Boolean;
    ColorValue: LongWord;
    CurrencyValue: Int64;
    Parent: TSardValue;
    Callable: Boolean;
    ParamDefaults: TASTNodeArray;
    ParamOpen: TBooleanArray;
    OpenParamIndex: Integer;
    ReturnType: string;
    Body: TASTNode;
    DeclaredType: string;
    BuiltinName: string;
    BuiltinHandler: TBuiltinHandler;
    RawArgIndexes: TIntegerArray; { argument positions passed as vkRawArg AST wrappers }
    Overloads: TSardValueArray; { earlier same-name user callables reachable
      by call dispatch (most recent first); the value itself is the first
      candidate. Owned references. }
    IsScope: Boolean;
    RawNode: TASTNode; { for vkRawArg values: the raw, unevaluated argument AST node }
    property ArrayItems: TList read GetArrayItems;
    property Members: TSardValueDict read GetMembers;
    property Params: TStringList read GetParams;
    property ParamTypes: TStringList read GetParamTypes;
    constructor Create;
    destructor Destroy; override;
    procedure AddRef;
    procedure Release;
    procedure SetParent(P: TSardValue);
    function Clone(Deep: Boolean = True): TSardValue;
    procedure SetMember(const Name: string; Value: TSardValue);
    procedure ClearMembers;
    function GetMember(const Name: string): TSardValue;
    function HasLocalMember(const Name: string): Boolean;
    function TryGetLocalMember(const Name: string; out Value: TSardValue): Boolean;
    { Walks the parent chain looking up Name. Owner receives the object that
      defines the name, or nil when no object in the chain has it. Both the
      result and Owner are borrowed. This is the single name-resolution walk:
      identifiers start at the current scope, member access starts at the
      object being accessed. }
    function LookupMember(const Name: string; out Owner: TSardValue): TSardValue;
    function KindName: string;
    function AsString: string;
  end;

  { Object destructor hook --------------------------------------------------
    The interpreter installs SardDtorHook (SardCalls.RunDtorHook). Release
    calls it for ordinary objects (Kind=vkObject, not scopes) whose RefCount
    reaches zero, before freeing the value, so a script-level `dtor` member
    can run. Objects still alive at interpreter shutdown do NOT run dtor. }
type
  TSardDtorProc = procedure(Obj: TSardValue);
var
  SardDtorHook: TSardDtorProc = nil;

type
  { Token record }
  TToken = record
    Kind: TTokenKind;
    Text: string;
    Line, Col: Integer;
  end;

function TryHexToLongWord(const S: string; out Value: LongWord): Boolean;
procedure MergeMemberOrOverload(Dest: TSardValue; const Name: string;
  Value: TSardValue);
function IsSpaceChar(C: Char): Boolean;

{ Fold S to lowercase, Unicode-aware under FPC (see the implementation).
  Identifiers, dictionary keys, and the lower() builtin all fold through
  this, so case-insensitive matching works for non-ASCII text too. }
function Lower(const S: string): string;

{ Fold S to uppercase, Unicode-aware under FPC (see the implementation).
  The upper() builtin folds through this, mirroring Lower. }
function Upper(const S: string): string;

function KindToString(K: TTokenKind): string;
procedure DumpAST(Node: TASTNode; Indent: Integer);
{$ifndef FPC}
function BoolToStr(B: boolean; const TrueStr, FalseStr: string): string;
{$endif}

{ Shared immutable singletons. These are never freed. }
var
  ValueTrue: TSardValue = nil;
  ValueFalse: TSardValue = nil;
  ValueNone: TSardValue = nil;

function BooleanValue(V: Boolean): TSardValue; inline;
function NullValue: TSardValue; inline;
function IntegerValue(N: Int64): TSardValue; inline;

implementation

function TryHexToLongWord(const S: string; out Value: LongWord): Boolean;
var
  Code: Integer;
begin
  Val('$' + S, Value, Code);
  Result := Code = 0;
end;

function IsSpaceChar(C: Char): Boolean;
begin
  Result := (C = ' ') or (C = #9) or (C = #13);
end;

function KindToString(K: TTokenKind): string;
begin
  {$ifdef FPC}  
  Str(K, Result);
  {$else}
  Result := TRttiEnumerationType.GetName<TTokenKind>(K)
  {$endif}  
end;

{$ifndef FPC}
function BoolToStr(B: boolean; const TrueStr, FalseStr: string): string;
begin
  if B then Result := TrueStr else Result := FalseStr;
end;
{$endif}

{ TASTNode }

constructor TASTNode.Create(AKind: TNodeKind; const AText: string; ALine, ACol: Integer);
begin
  inherited Create;
  Kind := AKind;
  TokenText := AText;
  TokenLine := ALine;
  TokenCol := ACol;
  StrValue := '';
  IntValue := 0;
  FloatValue := 0;
  ColorValue := 0;
  CurrencyValue := 0;
  BoolValue := False;
  IsDate := False;
  IsString := False;
  IsNone := False;
  Name := '';
  Op := '';
  Typ := '';
  ReturnType := '';
  OpenParamIndex := -1;
  FChildCount := 0;
end;

destructor TASTNode.Destroy;
var
  I: Integer;
begin
  for I := 0 to FChildCount - 1 do
    Children[I].Free;
  for I := 0 to High(ParamDefaults) do
    ParamDefaults[I].Free;
  Left.Free;
  Right.Free;
  inherited;
end;

procedure TASTNode.AddChild(Child: TASTNode);
var
  N, Cap: Integer;
begin
  N := FChildCount;
  Cap := Length(Children);
  if N >= Cap then
  begin
    if Cap < 4 then Cap := 4 else Cap := Cap * 2;
    SetLength(Children, Cap);
  end;
  Children[N] := Child;
  Inc(FChildCount);
end;

procedure TASTNode.ClearChildren;
begin
  FChildCount := 0;
end;

function TASTNode.IsLValue: Boolean;
begin
  Result := (Kind = nkIdentifier) or (Kind = nkMemberAccess) or (Kind = nkIndexAccess);
end;

function TASTNode.DeepClone: TASTNode;
var
  I: Integer;
begin
  Result := TASTNode.Create(Kind, TokenText, TokenLine, TokenCol);

  Result.StrValue := StrValue;
  Result.IntValue := IntValue;
  Result.FloatValue := FloatValue;
  Result.ColorValue := ColorValue;
  Result.CurrencyValue := CurrencyValue;
  Result.BoolValue := BoolValue;
  Result.IsDate := IsDate;
  Result.IsString := IsString;
  Result.IsNone := IsNone;

  Result.Name := Name;
  Result.Op := Op;
  Result.Typ := Typ;
  Result.ReturnType := ReturnType;
  SetLength(Result.Params, Length(Params));
  for I := 0 to High(Params) do
    Result.Params[I] := Params[I];
  SetLength(Result.ParamTypes, Length(ParamTypes));
  for I := 0 to High(ParamTypes) do
    Result.ParamTypes[I] := ParamTypes[I];
  SetLength(Result.ParamDefaults, Length(ParamDefaults));
  for I := 0 to High(ParamDefaults) do
    if ParamDefaults[I] <> nil then
      Result.ParamDefaults[I] := ParamDefaults[I].DeepClone;
  SetLength(Result.ParamOpen, Length(ParamOpen));
  for I := 0 to High(ParamOpen) do
    Result.ParamOpen[I] := ParamOpen[I];
  Result.OpenParamIndex := OpenParamIndex;
  Result.HasParamList := HasParamList;
  if Left <> nil then Result.Left := Left.DeepClone;
  if Right <> nil then Result.Right := Right.DeepClone;
  SetLength(Result.Children, FChildCount);
  Result.FChildCount := FChildCount;
  for I := 0 to FChildCount - 1 do
    Result.Children[I] := Children[I].DeepClone;
end;

procedure DumpAST(Node: TASTNode; Indent: Integer);
var
  I: Integer;
  Prefix: string;
  Info: string;
  K: string;
begin
  if Node = nil then Exit;
  Prefix := StringOfChar(' ', Indent * 2);
  case Node.Kind of
    nkStatements: K := 'Statements';
    nkBlock: K := 'Block';
    nkLiteral: K := 'Literal';
    nkIdentifier: K := 'Identifier';
    nkBinary: K := 'Binary';
    nkUnary: K := 'Unary';
    nkPrefixIncDec: K := 'PrefixIncDec';
    nkPostfixIncDec: K := 'PostfixIncDec';
    nkMemberAccess: K := 'MemberAccess';
    nkIndexAccess: K := 'IndexAccess';
    nkCall: K := 'Call';
    nkAssign: K := 'Assign';
    nkDeclare: K := 'Declare';
    nkReturn: K := 'Return';
    nkArray: K := 'Array';
    nkDictionary: K := 'Dictionary';
    nkObjectNew: K := 'ObjectNew';
    nkObjectCopy: K := 'ObjectCopy';
    nkReference: K := 'Reference';
    nkTypeCast: K := 'TypeCast';
    nkNamedArg: K := 'NamedArg';
  else
    K := 'Unknown';
  end;
  Info := K;
  if Node.Name <> '' then Info := Info + ' name=' + Node.Name;
  if Node.Op <> '' then Info := Info + ' op=' + Node.Op;
  if Node.Typ <> '' then Info := Info + ' type=' + Node.Typ;
  if Node.ReturnType <> '' then Info := Info + ' ret=' + Node.ReturnType;
  if Length(Node.Params) > 0 then Info := Info + ' params=' + IntToStr(Length(Node.Params));
  WriteLn(Prefix, Info);
  if Node.Left <> nil then
  begin
    WriteLn(Prefix, '  Left:');
    DumpAST(Node.Left, Indent + 2);
  end;
  if Node.Right <> nil then
  begin
    WriteLn(Prefix, '  Right:');
    DumpAST(Node.Right, Indent + 2);
  end;
  for I := 0 to Node.ChildCount - 1 do
    DumpAST(Node.Children[I], Indent + 1);
end;

{ TSardValue }

function TSardValue.GetArrayItems: TList;
begin
  if FArrayItems = nil then
    FArrayItems := TList.Create;
  Result := FArrayItems;
end;

function TSardValue.GetMembers: TSardValueDict;
begin
  if FMembers = nil then
    FMembers := TSardValueDict.Create;
  Result := FMembers;
end;

function TSardValue.GetParams: TStringList;
begin
  if FParams = nil then
    FParams := TStringList.Create;
  Result := FParams;
end;

function TSardValue.GetParamTypes: TStringList;
begin
  if FParamTypes = nil then
    FParamTypes := TStringList.Create;
  Result := FParamTypes;
end;

constructor TSardValue.Create;
begin
  inherited;
  RefCount := 1;
  IsSingleton := False;
  Kind := vkNull;
  IntValue := 0;
  FloatValue := 0;
  StrValue := '';
  BoolValue := False;
  ColorValue := 0;
  CurrencyValue := 0;
  FArrayItems := nil;
  FMembers := nil;
  FParams := nil;
  FParamTypes := nil;
  FDtorRunning := False;
  Parent := nil;
  Callable := False;
  SetLength(ParamDefaults, 0);
  SetLength(ParamOpen, 0);
  OpenParamIndex := -1;
  ReturnType := '';
  Body := nil;
  DeclaredType := '';
  BuiltinName := '';
  BuiltinHandler := nil;
  SetLength(RawArgIndexes, 0);
  SetLength(Overloads, 0);
  IsScope := False;
  RawNode := nil;
end;

procedure TSardValue.AddRef;
begin
  Inc(RefCount);
end;

procedure TSardValue.Release;
begin
  Dec(RefCount);
  if IsSingleton then Exit;
  if RefCount <= 0 then
  begin
    { Run the script-level dtor (if any) before freeing. Keep the object
      alive across the call; if the dtor resurrects it (stores a reference)
      RefCount stays above zero and Free is skipped. Callable values (script
      functions) are not instances and never run a dtor. }
    if (Kind = vkObject) and (not IsScope) and (not Callable) and
       (not FDtorRunning) and Assigned(SardDtorHook) then
    begin
      RefCount := 1;
      FDtorRunning := True;
      try
        SardDtorHook(Self);
      finally
        FDtorRunning := False;
        Dec(RefCount);
      end;
    end;
    if RefCount <= 0 then
      Free;
  end;
end;

procedure TSardValue.SetParent(P: TSardValue);
begin
  Parent := P;
end;

destructor TSardValue.Destroy;
var
  I: Integer;
  V: TSardValue;
  Pair: TSardValuePair;
begin
  if FMembers <> nil then
  begin
    for Pair in FMembers do
    begin
      V := Pair.Value;
      if V <> nil then V.Release;
    end;
    FMembers.Free;
  end;
  if FArrayItems <> nil then
  begin
    for I := 0 to FArrayItems.Count - 1 do
    begin
      V := TSardValue(FArrayItems[I]);
      if V <> nil then V.Release;
    end;
    FArrayItems.Free;
  end;
  if FParams <> nil then FParams.Free;
  if FParamTypes <> nil then FParamTypes.Free;
  for I := 0 to High(ParamDefaults) do
    ParamDefaults[I].Free;
  for I := 0 to High(Overloads) do
    if Overloads[I] <> nil then Overloads[I].Release;
  Body.Free;
  inherited;
end;

function TSardValue.Clone(Deep: Boolean): TSardValue;
var
  I: Integer;
  V: TSardValue;
  Pair: TSardValuePair;
begin
  Result := TSardValue.Create;
  Result.Kind := Kind;
  Result.IntValue := IntValue;
  Result.FloatValue := FloatValue;
  Result.StrValue := StrValue;
  Result.BoolValue := BoolValue;
  Result.ColorValue := ColorValue;
  Result.CurrencyValue := CurrencyValue;
  Result.Callable := Callable;
  if FParams <> nil then
    Result.Params.Text := FParams.Text;
  if FParamTypes <> nil then
    Result.ParamTypes.Text := FParamTypes.Text;
  SetLength(Result.ParamDefaults, Length(ParamDefaults));
  for I := 0 to High(ParamDefaults) do
    if ParamDefaults[I] <> nil then
      Result.ParamDefaults[I] := ParamDefaults[I].DeepClone;
  SetLength(Result.ParamOpen, Length(ParamOpen));
  for I := 0 to High(ParamOpen) do
    Result.ParamOpen[I] := ParamOpen[I];
  Result.OpenParamIndex := OpenParamIndex;
  Result.ReturnType := ReturnType;
  Result.DeclaredType := DeclaredType;
  Result.BuiltinName := BuiltinName;
  Result.BuiltinHandler := BuiltinHandler;
  SetLength(Result.RawArgIndexes, Length(RawArgIndexes));
  for I := 0 to High(RawArgIndexes) do
    Result.RawArgIndexes[I] := RawArgIndexes[I];
  { The overload chain is shared, not duplicated. }
  SetLength(Result.Overloads, Length(Overloads));
  for I := 0 to High(Overloads) do
  begin
    Result.Overloads[I] := Overloads[I];
    if Overloads[I] <> nil then Overloads[I].AddRef;
  end;
  Result.IsScope := IsScope;
  if Body <> nil then
    Result.Body := Body.DeepClone;
  if Deep then
  begin
    Result.Parent := nil;
    if FArrayItems <> nil then
      for I := 0 to FArrayItems.Count - 1 do
      begin
        V := TSardValue(FArrayItems[I]);
        if V <> nil then
          Result.ArrayItems.Add(V.Clone(True));
      end;
    if FMembers <> nil then
      for Pair in FMembers do
      begin
        V := Pair.Value;
        if V <> nil then
          Result.Members.AddOrSetValue(Pair.Key, V.Clone(True));
      end;
  end
  else
  begin
    Result.Parent := Parent;
    if FArrayItems <> nil then
      for I := 0 to FArrayItems.Count - 1 do
      begin
        V := TSardValue(FArrayItems[I]);
        if V <> nil then V.AddRef;
        Result.ArrayItems.Add(V);
      end;
    if FMembers <> nil then
      for Pair in FMembers do
      begin
        V := Pair.Value;
        if V <> nil then V.AddRef;
        Result.Members.AddOrSetValue(Pair.Key, V);
      end;
  end;
end;

procedure TSardValue.SetMember(const Name: string; Value: TSardValue);
var
  Old: TSardValue;
begin
  if FMembers <> nil then
    if FMembers.TryGetValue(Name, Old) then
    begin
      if Old = Value then
        Exit;
      if Old <> nil then Old.Release;
      FMembers[Name] := Value;
      if Value <> nil then Value.AddRef;
      Exit;
    end;
  Members.AddOrSetValue(Name, Value);
  if Value <> nil then Value.AddRef;
end;

{ Store an owned Value under Name in Dest. When both the existing local
  member and Value are user callables with parameters, the old one is kept
  as an overload candidate of the new one (newest declaration first). }
procedure MergeMemberOrOverload(Dest: TSardValue; const Name: string;
  Value: TSardValue);
var
  Old: TSardValue;
  K: Integer;
begin
  if (Dest <> nil) and (Value <> nil) and Value.Callable and
     (Value.Body <> nil) and (not Assigned(Value.BuiltinHandler)) and
     (Value.Params.Count > 0) then
  begin
    Old := nil;
    if Dest.TryGetLocalMember(Name, Old) and
       (Old <> nil) and Old.Callable and (Old.Body <> nil) and
       (not Assigned(Old.BuiltinHandler)) and (Old.Params.Count > 0) then
    begin
      SetLength(Value.Overloads, Length(Old.Overloads) + 1);
      Value.Overloads[0] := Old;
      Old.AddRef;
      for K := 0 to High(Old.Overloads) do
      begin
        Value.Overloads[K + 1] := Old.Overloads[K];
        if Old.Overloads[K] <> nil then Old.Overloads[K].AddRef;
      end;
    end;
  end;
  Dest.SetMember(Name, Value);
  Value.Release;
end;

procedure TSardValue.ClearMembers;
var
  V: TSardValue;
  Pair: TSardValuePair;
begin
  if FMembers <> nil then
  begin
    for Pair in FMembers do
    begin
      V := Pair.Value;
      if V <> nil then V.Release;
    end;
    FMembers.Clear;
  end;
end;

function TSardValue.GetMember(const Name: string): TSardValue;
var
  Owner: TSardValue;
begin
  Result := LookupMember(Name, Owner);
end;

function TSardValue.HasLocalMember(const Name: string): Boolean;
begin
  Result := (FMembers <> nil) and FMembers.ContainsKey(Name);
end;

function TSardValue.TryGetLocalMember(const Name: string; out Value: TSardValue): Boolean;
begin
  Result := (FMembers <> nil) and FMembers.TryGetValue(Name, Value);
end;

function TSardValue.LookupMember(const Name: string;
  out Owner: TSardValue): TSardValue;
var
  Curr: TSardValue;
begin
  Curr := Self;
  while Curr <> nil do
  begin
    if Curr.TryGetLocalMember(Name, Result) then
    begin
      Owner := Curr;
      Exit;
    end;
    Curr := Curr.Parent;
  end;
  Owner := nil;
  Result := nil;
end;

function TSardValue.KindName: string;
begin
  case Kind of
    vkNull: Result := 'null';
    vkInteger: Result := 'integer';
    vkNumber: Result := 'number';
    vkString: Result := 'string';
    vkBoolean: Result := 'boolean';
    vkColor: Result := 'color';
    vkCurrency: Result := 'currency';
    vkDate: Result := 'date';
    vkArray: Result := 'array';
    vkDictionary: Result := 'dictionary';
    vkObject: Result := 'object';
    vkRawArg: Result := 'rawarg';
  else
    Result := 'unknown';
  end;
end;

function BooleanValue(V: Boolean): TSardValue;
begin
  if V then Result := ValueTrue else Result := ValueFalse;
end;

function NullValue: TSardValue;
begin
  Result := ValueNone;
end;

function IntegerValue(N: Int64): TSardValue;
begin
  Result := TSardValue.Create;
  Result.Kind := vkInteger;
  Result.IntValue := N;
end;

function Lower(const S: string): string;
{$ifdef FPC}
var
  i: Integer;
  Enc: RawByteString;
  n: Integer;
{$endif}
begin
  {$ifdef FPC}
  { FPC's string is a UTF-8 byte string here: fold non-ASCII text through
    Unicode so identifiers / dict keys / lower() case-fold correctly. ASCII
    takes the fast LowerCase path. }
  for i := 1 to Length(S) do
    if Ord(S[i]) > 127 then
    begin
      { UTF8Encode returns a CP_UTF8-tagged string; FPC's text output layer
        converts such a string through the system code page, turning non-ASCII
        into '?'. Copying the bytes into a freshly sized Result gives it the
        same default code-page tag as every other Sard string, so it is written
        verbatim. RawByteString + Move keep the copy conversion-free. }
      Enc := UTF8Encode(UnicodeLowerCase(UTF8Decode(S)));
      n := Length(Enc);
      SetLength(Result, n);
      if n > 0 then
        Move(Enc[1], Result[1], n);
      Exit;
    end;
  Result := LowerCase(S);
  {$else}
  Result := LowerCase(S);
  {$endif}
end;

function Upper(const S: string): string;
{$ifdef FPC}
var
  i: Integer;
  Enc: RawByteString;
  n: Integer;
{$endif}
begin
  {$ifdef FPC}
  { FPC's string is a UTF-8 byte string here: fold non-ASCII text through
    Unicode so upper() case-folds correctly, mirroring Lower. ASCII takes
    the fast UpperCase path. }
  for i := 1 to Length(S) do
    if Ord(S[i]) > 127 then
    begin
      { UTF8Encode returns a CP_UTF8-tagged string; FPC's text output layer
        converts such a string through the system code page, turning non-ASCII
        into '?'. Copying the bytes into a freshly sized Result gives it the
        same default code-page tag as every other Sard string, so it is written
        verbatim. RawByteString + Move keep the copy conversion-free. }
      Enc := UTF8Encode(UnicodeUpperCase(UTF8Decode(S)));
      n := Length(Enc);
      SetLength(Result, n);
      if n > 0 then
        Move(Enc[1], Result[1], n);
      Exit;
    end;
  Result := UpperCase(S);
  {$else}
  Result := UpperCase(S);
  {$endif}
end;

function TSardValue.AsString: string;
var
  I: Integer;
  S: string;
  V: TSardValue;
  Keys: TStringList;
  Pair: TSardValuePair;
begin
  case Kind of
    vkNull: Result := 'none';
    vkInteger: Result := IntToStr(IntValue);
    vkNumber:
      begin
        if Frac(FloatValue) = 0 then
          Result := FormatFloat('0', FloatValue)
        else
          Result := FloatToStrF(FloatValue, ffGeneral, 15, 0);
      end;
    vkString: Result := StrValue;
    vkBoolean: Result := BoolToStr(BoolValue, 'true', 'false');
    vkColor: Result := '#' + IntToHex(ColorValue, 6);
    vkCurrency: Result := FormatFloat('0.000000', CurrencyValue / 1000000);
    vkDate: Result := FormatDateTime('yyyy-mm-dd hh:nn:ss', FloatValue);
    vkArray:
      begin
        S := '[';
        if FArrayItems <> nil then
        begin
          for I := 0 to FArrayItems.Count - 1 do
          begin
            if I > 0 then S := S + ', ';
            V := TSardValue(FArrayItems[I]);
            if V <> nil then S := S + V.AsString;
          end;
        end;
        S := S + ']';
        Result := S;
      end;
    vkDictionary:
      begin
        { Sort the keys so printing a dictionary is deterministic. }
        S := '{';
        if FMembers <> nil then
        begin
          Keys := TStringList.Create;
          try
            Keys.Sorted := True;
            for Pair in FMembers do
              Keys.Add(Pair.Key);
            for I := 0 to Keys.Count - 1 do
            begin
              if I > 0 then S := S + ', ';
              S := S + Keys[I] + ': ';
              V := TSardValue(FMembers[Keys[I]]);
              if V <> nil then S := S + V.AsString;
            end;
          finally
            Keys.Free;
          end;
        end;
        S := S + '}';
        Result := S;
      end;
    vkObject:
      begin
        if Callable then
          Result := '<callable>'
        else
          Result := '<object>';
      end;
  else
    Result := '?';
  end;
end;

initialization
  ValueTrue := TSardValue.Create;
  ValueTrue.Kind := vkBoolean;
  ValueTrue.BoolValue := True;
  ValueTrue.IsSingleton := True;

  ValueFalse := TSardValue.Create;
  ValueFalse.Kind := vkBoolean;
  ValueFalse.BoolValue := False;
  ValueFalse.IsSingleton := True;

  ValueNone := TSardValue.Create;
  ValueNone.Kind := vkNull;
  ValueNone.IsSingleton := True;

finalization
  FreeAndNil(ValueTrue);
  FreeAndNil(ValueFalse);
  FreeAndNil(ValueNone);
end.
