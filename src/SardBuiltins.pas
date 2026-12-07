unit SardBuiltins;

{$ifdef FPC}
{$mode delphi}{$H+}
{$endif}

interface

uses
  SysUtils, Classes, DateUtils,
  {$ifndef fpc}
  Windows,
  {$endif}
  SardTypes, SardRuntimeAPI, SardOperators, SardSupport;

type
  { Host-replaceable line reader for the `input` builtin. The default reader
    writes Prompt, then reads one raw line (UTF-8 safe). Embedded hosts
    (a game, a GUI console emulation, ...) can point this at their own reader;
    install one when IsConsole is false to make `input` available there too. }
  TSardInputFunc = function(const Prompt: string): string;

var
  { Assigned to the default raw-line reader at startup when the process has a
    console. Hosts may replace it at any time (and may set it when there is
    no console). When nil, `input` raises a catchable runtime error. }
  SardInputFunc: TSardInputFunc;

function BuiltInPrint(Interp: TObject; Scope: TSardValue; Args: TSardValueArray; Blocks: TASTNode): TSardValue;
function BuiltInInput(Interp: TObject; Scope: TSardValue; Args: TSardValueArray; Blocks: TASTNode): TSardValue;
function BuiltInIf(Interp: TObject; Scope: TSardValue; Args: TSardValueArray; Blocks: TASTNode): TSardValue;
function BuiltInWhile(Interp: TObject; Scope: TSardValue; Args: TSardValueArray; Blocks: TASTNode): TSardValue;
function BuiltInLoop(Interp: TObject; Scope: TSardValue; Args: TSardValueArray; Blocks: TASTNode): TSardValue;
function BuiltInFor(Interp: TObject; Scope: TSardValue; Args: TSardValueArray; Blocks: TASTNode): TSardValue;
function BuiltInBreak(Interp: TObject; Scope: TSardValue; Args: TSardValueArray; Blocks: TASTNode): TSardValue;
function BuiltInContinue(Interp: TObject; Scope: TSardValue; Args: TSardValueArray; Blocks: TASTNode): TSardValue;
function BuiltInExit(Interp: TObject; Scope: TSardValue; Args: TSardValueArray; Blocks: TASTNode): TSardValue;
function BuiltInDict(Interp: TObject; Scope: TSardValue; Args: TSardValueArray; Blocks: TASTNode): TSardValue;
function BuiltInLen(Interp: TObject; Scope: TSardValue; Args: TSardValueArray; Blocks: TASTNode): TSardValue;
function BuiltInType(Interp: TObject; Scope: TSardValue; Args: TSardValueArray; Blocks: TASTNode): TSardValue;
function BuiltInNow(Interp: TObject; Scope: TSardValue; Args: TSardValueArray; Blocks: TASTNode): TSardValue;
function BuiltInTimestamp(Interp: TObject; Scope: TSardValue; Args: TSardValueArray; Blocks: TASTNode): TSardValue;
function BuiltInSleep(Interp: TObject; Scope: TSardValue; Args: TSardValueArray; Blocks: TASTNode): TSardValue;
function BuiltInClock(Interp: TObject; Scope: TSardValue; Args: TSardValueArray; Blocks: TASTNode): TSardValue;
function BuiltInNamespace(Interp: TObject; Scope: TSardValue; Args: TSardValueArray; Blocks: TASTNode): TSardValue;
function BuiltInExtend(Interp: TObject; Scope: TSardValue; Args: TSardValueArray; Blocks: TASTNode): TSardValue;
function BuiltInTry(Interp: TObject; Scope: TSardValue; Args: TSardValueArray; Blocks: TASTNode): TSardValue;
function BuiltInImport(Interp: TObject; Scope: TSardValue; Args: TSardValueArray; Blocks: TASTNode): TSardValue;
function BuiltInRun(Interp: TObject; Scope: TSardValue; Args: TSardValueArray; Blocks: TASTNode): TSardValue;
function BuiltInUpper(Interp: TObject; Scope: TSardValue; Args: TSardValueArray; Blocks: TASTNode): TSardValue;
function BuiltInLower(Interp: TObject; Scope: TSardValue; Args: TSardValueArray; Blocks: TASTNode): TSardValue;
function BuiltInTrim(Interp: TObject; Scope: TSardValue; Args: TSardValueArray; Blocks: TASTNode): TSardValue;
function BuiltInSplit(Interp: TObject; Scope: TSardValue; Args: TSardValueArray; Blocks: TASTNode): TSardValue;
function BuiltInJoin(Interp: TObject; Scope: TSardValue; Args: TSardValueArray; Blocks: TASTNode): TSardValue;
function BuiltInReplace(Interp: TObject; Scope: TSardValue; Args: TSardValueArray; Blocks: TASTNode): TSardValue;
function BuiltInFind(Interp: TObject; Scope: TSardValue; Args: TSardValueArray; Blocks: TASTNode): TSardValue;
function BuiltInContains(Interp: TObject; Scope: TSardValue; Args: TSardValueArray; Blocks: TASTNode): TSardValue;
function BuiltInConcat(Interp: TObject; Scope: TSardValue; Args: TSardValueArray; Blocks: TASTNode): TSardValue;

implementation
function BuiltInPrint(Interp: TObject; Scope: TSardValue; Args: TSardValueArray; Blocks: TASTNode): TSardValue;
var
  I: Integer;
  S: string;
begin
  S := '';
  for I := 0 to High(Args) do
  begin
    if I > 0 then S := S + ' ';
    S := S + Args[I].AsString;
  end;
  WriteLn(S);
  Result := NullValue;
end;

function BuiltInIf(Interp: TObject; Scope: TSardValue; Args: TSardValueArray; Blocks: TASTNode): TSardValue;
var
  CondValue: Boolean;
  I: Integer;
  BlockNode: TASTNode;
  BodyBlock: TASTNode;
  ElseIfCond: TSardValue;
  InterpObj: TSardRuntime;

  function ExecuteBody(Body: TASTNode): TSardValue;
  begin
    Result := InterpObj.ExecuteBlock(Body, Scope);
    if Result = nil then
      Result := InterpObj.NewValue;
  end;

begin
  InterpObj := TSardRuntime(Interp);
  CondValue := True;
  if Length(Args) > 0 then
    CondValue := InterpObj.IsTruthy(Args[0]);

  BodyBlock := nil;
  if Blocks <> nil then
  begin
    for I := 0 to Blocks.ChildCount - 1 do
    begin
      BlockNode := Blocks.Children[I];
      if BlockNode.Name = '' then
        BodyBlock := BlockNode;
    end;
  end;

  Result := NullValue;

  if CondValue then
  begin
    if BodyBlock <> nil then
    begin
      Result.Release;
      Result := ExecuteBody(BodyBlock);
    end;
  end
  else if Blocks <> nil then
  begin
    for I := 0 to Blocks.ChildCount - 1 do
    begin
      BlockNode := Blocks.Children[I];
      if BlockNode.Name = '' then
        Continue;
      if LowerCase(BlockNode.Name) = 'else-if' then
      begin
        ElseIfCond := InterpObj.EvalExpression(BlockNode.Left, Scope);
        try
          if InterpObj.IsTruthy(ElseIfCond) then
          begin
            Result.Release;
            Result := ExecuteBody(BlockNode);
            Break;
          end;
        finally
          ElseIfCond.Release;
        end;
      end
      else if LowerCase(BlockNode.Name) = 'else' then
      begin
        Result.Release;
        Result := ExecuteBody(BlockNode);
        Break;
      end;
    end;
  end;
end;

function BuiltInWhile(Interp: TObject; Scope: TSardValue; Args: TSardValueArray; Blocks: TASTNode): TSardValue;
var
  CondValue: Boolean;
  I: Integer;
  BlockNode: TASTNode;
  BodyBlock, ElseBlock: TASTNode;
  Ret: TSardValue;
  HasCondition: Boolean;
  LoopDepth: Integer;
  LoopContinueDepth: Integer;
  BodyResult: TSardValue;
  InterpObj: TSardRuntime;

  function EvalCondition: Boolean;
  var
    CondVal: TSardValue;
  begin
    if HasCondition then
    begin
      if (Length(Args) > 0) and (Args[0] <> nil) and (Args[0].Kind = vkRawArg) then
      begin
        CondVal := InterpObj.EvalExpression(Args[0].RawNode, Scope);
        try
          Result := InterpObj.IsTruthy(CondVal);
        finally
          CondVal.Release;
        end;
      end
      else if Length(Args) > 0 then
        Result := InterpObj.IsTruthy(Args[0])
      else
        Result := True;
    end
    else
      Result := True;
  end;

begin
  InterpObj := TSardRuntime(Interp);
  HasCondition := Length(Args) > 0;
  BodyBlock := nil;
  ElseBlock := nil;
  if Blocks <> nil then
  begin
    for I := 0 to Blocks.ChildCount - 1 do
    begin
      BlockNode := Blocks.Children[I];
      if BlockNode.Name = '' then
        BodyBlock := BlockNode
      else if LowerCase(BlockNode.Name) = 'else' then
        ElseBlock := BlockNode;
    end;
  end;

  Result := InterpObj.NewValue;
  Result.Kind := vkNull;

  CondValue := EvalCondition;

  if not CondValue then
  begin
    if ElseBlock <> nil then
    begin
      Result.Release;
      Ret := InterpObj.ExecuteBlock(ElseBlock, Scope);
      if Ret <> nil then Result := Ret else Result := InterpObj.NewValue;
    end;
    Exit;
  end;

  if BodyBlock = nil then Exit;

  InterpObj.BreakDepth := InterpObj.BreakDepth + 1;
  LoopDepth := InterpObj.BreakDepth;
  InterpObj.ContinueDepth := InterpObj.ContinueDepth + 1;
  LoopContinueDepth := InterpObj.ContinueDepth;
  try
    while EvalCondition do
    begin
      BodyResult := InterpObj.ExecuteBlock(BodyBlock, Scope);
      if BodyResult <> nil then
      begin
        Result.Release;
        Result := BodyResult;
      end;
      if InterpObj.BreakDepth < LoopDepth then
      begin
        InterpObj.BreakDepth := LoopDepth;
        Break;
      end;
      if InterpObj.HasReturn then Break;
      if InterpObj.HasExit then Break;
      if InterpObj.ContinueDepth < LoopContinueDepth then
        InterpObj.ContinueDepth := LoopContinueDepth;
    end;
  finally
    if InterpObj.BreakDepth >= LoopDepth then
      InterpObj.BreakDepth := InterpObj.BreakDepth - 1;
    if InterpObj.ContinueDepth >= LoopContinueDepth then
      InterpObj.ContinueDepth := InterpObj.ContinueDepth - 1;
  end;
end;

function BuiltInLoop(Interp: TObject; Scope: TSardValue; Args: TSardValueArray; Blocks: TASTNode): TSardValue;
var
  Count: Int64;
  CountKnown: Boolean;
  I: Integer;
  BlockNode: TASTNode;
  BodyBlock: TASTNode;
  NewScopeObj: TSardValue;
  SavedReturn: TSardValue;
  SavedHasReturn: Boolean;
  LoopDepth: Integer;
  LoopContinueDepth: Integer;
  BodyResult: TSardValue;
  CountObj: TSardValue;
  Coerced: TSardValue;
  IndexValue: TSardValue;
  VarName: string;
  HaveVarName: Boolean;
  Iteration: Int64;
  InterpObj: TSardRuntime;

  function BodyFinished: Boolean;
  begin
    Result := False;
    if InterpObj.BreakDepth < LoopDepth then
    begin
      InterpObj.BreakDepth := LoopDepth;
      Result := True;
      Exit;
    end;
    if InterpObj.HasReturn then Result := True;
    if InterpObj.HasExit then Result := True;
  end;

  procedure ExecuteBody(IterationScope: TSardValue);
  begin
    SavedReturn := InterpObj.ReturnValue;
    SavedHasReturn := InterpObj.HasReturn;
    InterpObj.ReturnValue := nil;
    InterpObj.HasReturn := False;
    try
      BodyResult := InterpObj.EvalStatements(BodyBlock, IterationScope);
    finally
      if InterpObj.ReturnValue <> nil then InterpObj.ReturnValue.Release;
      InterpObj.ReturnValue := SavedReturn;
      InterpObj.HasReturn := SavedHasReturn;
    end;
    if BodyResult <> nil then
    begin
      Result.Release;
      Result := BodyResult;
    end;
  end;

begin
  InterpObj := TSardRuntime(Interp);
  BodyBlock := nil;
  if Blocks <> nil then
  begin
    for I := 0 to Blocks.ChildCount - 1 do
    begin
      BlockNode := Blocks.Children[I];
      if BlockNode.Name = '' then
        BodyBlock := BlockNode;
    end;
  end;

  // Determine count. When no argument is supplied (loop { ... } or loop() { ... })
  //  the loop runs forever. A supplied count of 0 or negative still skips the body.
  CountKnown := False;
  Count := 0;
  HaveVarName := False;
  VarName := '';
  if Length(Args) > 0 then
  begin
    CountObj := Args[0];
    if (CountObj <> nil) and (CountObj.Kind <> vkNull) then
    begin
      if CountObj.Kind = vkInteger then
        Count := CountObj.IntValue
      else if CountObj.Kind = vkNumber then
        Count := Trunc(CountObj.FloatValue)
      else if CountObj.Kind = vkString then
      begin
        Coerced := InterpObj.CoerceValue(CountObj, 'integer');
        try
          Count := Coerced.IntValue;
        finally
          Coerced.Release;
        end;
      end
      else
        raise ESardError.CreateFmt('loop count must be an integer, got %s', [CountObj.KindName]);
      CountKnown := True;
    end;
  end;

  { Optional second argument: an identifier that names the loop index variable. }
  if Length(Args) > 1 then
  begin
    if (Args[1] <> nil) and (Args[1].Kind = vkRawArg) and
       (Args[1].RawNode <> nil) and (Args[1].RawNode.Kind = nkIdentifier) then
    begin
      VarName := LowerCase(Args[1].RawNode.Name);
      HaveVarName := True;
    end
    else
      raise ESardError.Create('loop second argument must be a variable name');
  end;

  Result := InterpObj.NewValue;
  Result.Kind := vkNull;

  if BodyBlock = nil then Exit;

  { Pre-allocate index value to avoid per-iteration heap allocation }
  IndexValue := nil;
  if HaveVarName and CountKnown then
  begin
    IndexValue := InterpObj.NewValue;
    IndexValue.Kind := vkInteger;
  end;

  InterpObj.BreakDepth := InterpObj.BreakDepth + 1;
  LoopDepth := InterpObj.BreakDepth;
  InterpObj.ContinueDepth := InterpObj.ContinueDepth + 1;
  LoopContinueDepth := InterpObj.ContinueDepth;
  try
    if not CountKnown then
    begin
      { Reuse a single iteration scope; clear members between iterations to
        preserve fresh-scope semantics. Callables declared in the body record
        this shared scope as their defining scope; true closure capture (a
        callable escaping the loop) requires first-class blocks (R-15). }
      NewScopeObj := InterpObj.NewScope(Scope);
      try
        while True do
        begin
          ExecuteBody(NewScopeObj);
          if BodyFinished then Break;
          if InterpObj.ContinueDepth < LoopContinueDepth then
            InterpObj.ContinueDepth := LoopContinueDepth;
          NewScopeObj.ClearMembers;
        end;
      finally
        NewScopeObj.Release;
      end;
    end
    else
    begin
      NewScopeObj := InterpObj.NewScope(Scope);
      try
        for Iteration := 0 to Count - 1 do
        begin
          if HaveVarName then
          begin
            IndexValue.IntValue := Iteration;
            NewScopeObj.SetMember(VarName, IndexValue);
          end;
          ExecuteBody(NewScopeObj);
          if BodyFinished then Break;
          if InterpObj.ContinueDepth < LoopContinueDepth then
            InterpObj.ContinueDepth := LoopContinueDepth;
          NewScopeObj.ClearMembers;
        end;
      finally
        NewScopeObj.Release;
      end;
    end;
  finally
    if IndexValue <> nil then IndexValue.Release;
    if InterpObj.BreakDepth >= LoopDepth then
      InterpObj.BreakDepth := InterpObj.BreakDepth - 1;
    if InterpObj.ContinueDepth >= LoopContinueDepth then
      InterpObj.ContinueDepth := InterpObj.ContinueDepth - 1;
  end;
end;

function BuiltInFor(Interp: TObject; Scope: TSardValue; Args: TSardValueArray; Blocks: TASTNode): TSardValue;
var
  I: Integer;
  BlockNode: TASTNode;
  BodyBlock: TASTNode;
  NewScopeObj: TSardValue;
  SavedReturn: TSardValue;
  SavedHasReturn: Boolean;
  LoopDepth: Integer;
  LoopContinueDepth: Integer;
  BodyResult: TSardValue;
  Container: TSardValue;
  ContainerOwn: TSardValue;
  RangeNode: TASTNode;
  LoVal, HiVal: TSardValue;
  LoI, HiI, Cur: Int64;
  VarName, KeyName: string;
  ElemValue, DictValue: TSardValue;
  DictKeys: TStringList;
  Pair: TSardValuePair;
  Ch: Char;
  LenValue: Integer;
  StrValue: string;
  InterpObj: TSardRuntime;

  procedure ExecuteBody(IterationScope: TSardValue);
  begin
    SavedReturn := InterpObj.ReturnValue;
    SavedHasReturn := InterpObj.HasReturn;
    InterpObj.ReturnValue := nil;
    InterpObj.HasReturn := False;
    try
      BodyResult := InterpObj.EvalStatements(BodyBlock, IterationScope);
    finally
      if InterpObj.ReturnValue <> nil then InterpObj.ReturnValue.Release;
      InterpObj.ReturnValue := SavedReturn;
      InterpObj.HasReturn := SavedHasReturn;
    end;
    if BodyResult <> nil then
    begin
      Result.Release;
      Result := BodyResult;
    end;
  end;

  function BodyFinished: Boolean;
  begin
    Result := False;
    if InterpObj.BreakDepth < LoopDepth then
    begin
      InterpObj.BreakDepth := LoopDepth;
      Result := True;
      Exit;
    end;
    if InterpObj.HasReturn then Result := True;
    if InterpObj.HasExit then Result := True;
  end;

begin
  InterpObj := TSardRuntime(Interp);
  BodyBlock := nil;
  if Blocks <> nil then
  begin
    for I := 0 to Blocks.ChildCount - 1 do
    begin
      BlockNode := Blocks.Children[I];
      if BlockNode.Name = '' then
        BodyBlock := BlockNode;
    end;
  end;

  if Length(Args) < 2 then
    raise ESardError.Create('for requires two arguments: collection and variable name');

  if (Args[1] = nil) or (Args[1].Kind <> vkRawArg) or (Args[1].RawNode = nil) or (Args[1].RawNode.Kind <> nkIdentifier) then
    raise ESardError.Create('for second argument must be a variable name');

  VarName := LowerCase(Args[1].RawNode.Name);

  Result := InterpObj.NewValue;
  Result.Kind := vkNull;

  if BodyBlock = nil then Exit;

  { The collection arrives raw (it may name a variable that the loop body
    rebinds): a range literal iterates without building an array; anything
    else is evaluated here. A plain value (for example a named argument)
    is used directly and borrowed. }
  Container := nil;
  ContainerOwn := nil;
  RangeNode := nil;
  if Args[0] = nil then
    raise ESardError.Create('for collection is nil');
  if (Args[0].Kind = vkRawArg) and (Args[0].RawNode <> nil) then
  begin
    if Args[0].RawNode.Kind = nkRange then
      RangeNode := Args[0].RawNode
    else
    begin
      Container := InterpObj.EvalExpression(Args[0].RawNode, Scope);
      ContainerOwn := Container;
    end;
  end
  else
    Container := Args[0];
  if (Container = nil) and (RangeNode = nil) then
    raise ESardError.Create('for collection is nil');

  InterpObj.BreakDepth := InterpObj.BreakDepth + 1;
  LoopDepth := InterpObj.BreakDepth;
  InterpObj.ContinueDepth := InterpObj.ContinueDepth + 1;
  LoopContinueDepth := InterpObj.ContinueDepth;
  try
    if RangeNode <> nil then
    begin
      LoVal := InterpObj.EvalExpression(RangeNode.Left, Scope);
      HiVal := InterpObj.EvalExpression(RangeNode.Right, Scope);
      try
        if (LoVal.Kind <> vkInteger) or (HiVal.Kind <> vkInteger) then
          raise ESardError.Create('for range bounds must be integers');
        LoI := LoVal.IntValue;
        HiI := HiVal.IntValue;
      finally
        LoVal.Release;
        HiVal.Release;
      end;
      NewScopeObj := InterpObj.NewScope(Scope);
      try
        Cur := LoI;
        while Cur <= HiI do
        begin
          ElemValue := InterpObj.NewValue;
          ElemValue.Kind := vkInteger;
          ElemValue.IntValue := Cur;
          try
            NewScopeObj.ClearMembers;
            NewScopeObj.SetMember(VarName, ElemValue);
            ExecuteBody(NewScopeObj);
            if BodyFinished then Break;
            if InterpObj.ContinueDepth < LoopContinueDepth then
              InterpObj.ContinueDepth := LoopContinueDepth;
          finally
            ElemValue.Release;
          end;
          Inc(Cur);
        end;
      finally
        NewScopeObj.Release;
      end;
    end
    else if Container.Kind = vkArray then
    begin
      { Reuse a single iteration scope; clear members between iterations. }
      NewScopeObj := InterpObj.NewScope(Scope);
      try
        for I := 0 to Container.ArrayItems.Count - 1 do
        begin
          ElemValue := TSardValue(Container.ArrayItems[I]);
          if IsImmutableKind(ElemValue.Kind) then
            ElemValue.AddRef
          else
            ElemValue := ElemValue.Clone(True);
          try
            NewScopeObj.ClearMembers;
            NewScopeObj.SetMember(VarName, ElemValue);
            ExecuteBody(NewScopeObj);
            if BodyFinished then Break;
            if InterpObj.ContinueDepth < LoopContinueDepth then
              InterpObj.ContinueDepth := LoopContinueDepth;
          finally
            ElemValue.Release;
          end;
        end;
      finally
        NewScopeObj.Release;
      end;
    end
    else if Container.Kind = vkDictionary then
    begin
      { Dictionaries have no stable order; sort keys so iteration is
        deterministic (alphabetical, matching AsString). }
      DictKeys := TStringList.Create;
      try
        DictKeys.Sorted := True;
        for Pair in Container.Members do
          DictKeys.Add(Pair.Key);
        NewScopeObj := InterpObj.NewScope(Scope);
        try
          for I := 0 to DictKeys.Count - 1 do
          begin
            KeyName := DictKeys[I];
            DictValue := TSardValue(Container.Members[KeyName]);
            if DictValue = nil then
            begin
              DictValue := InterpObj.NewValue;
              DictValue.Kind := vkNull;
            end
            else if IsImmutableKind(DictValue.Kind) then
              DictValue.AddRef
            else
              DictValue := DictValue.Clone(True);
            try
              NewScopeObj.ClearMembers;
              NewScopeObj.SetMember(VarName, DictValue);
              ExecuteBody(NewScopeObj);
              if BodyFinished then Break;
              if InterpObj.ContinueDepth < LoopContinueDepth then
                InterpObj.ContinueDepth := LoopContinueDepth;
            finally
              DictValue.Release;
            end;
          end;
        finally
          NewScopeObj.Release;
        end;
      finally
        DictKeys.Free;
      end;
    end
    else if Container.Kind = vkString then
    begin
      StrValue := Container.StrValue;
      LenValue := Length(StrValue);
      NewScopeObj := InterpObj.NewScope(Scope);
      try
        for I := 1 to LenValue do
        begin
          Ch := StrValue[I];
          ElemValue := InterpObj.NewValue;
          ElemValue.Kind := vkString;
          ElemValue.StrValue := Ch;
          try
            NewScopeObj.ClearMembers;
            NewScopeObj.SetMember(VarName, ElemValue);
            ExecuteBody(NewScopeObj);
            if BodyFinished then Break;
            if InterpObj.ContinueDepth < LoopContinueDepth then
              InterpObj.ContinueDepth := LoopContinueDepth;
          finally
            ElemValue.Release;
          end;
        end;
      finally
        NewScopeObj.Release;
      end;
    end
    else
      raise ESardError.CreateFmt('for requires an array, dictionary or string, got %s', [Container.KindName]);
  finally
    if ContainerOwn <> nil then
      ContainerOwn.Release;
    if InterpObj.BreakDepth >= LoopDepth then
      InterpObj.BreakDepth := InterpObj.BreakDepth - 1;
    if InterpObj.ContinueDepth >= LoopContinueDepth then
      InterpObj.ContinueDepth := InterpObj.ContinueDepth - 1;
  end;
end;

function BuiltInBreak(Interp: TObject; Scope: TSardValue; Args: TSardValueArray; Blocks: TASTNode): TSardValue;
var
  InterpObj: TSardRuntime;
begin
  InterpObj := TSardRuntime(Interp);
  if InterpObj.BreakDepth > 0 then
    InterpObj.BreakDepth := InterpObj.BreakDepth - 1
  else
    raise ESardError.Create('break outside loop');
  Result := InterpObj.NewValue;
  Result.Kind := vkNull;
end;

function BuiltInContinue(Interp: TObject; Scope: TSardValue; Args: TSardValueArray; Blocks: TASTNode): TSardValue;
var
  InterpObj: TSardRuntime;
begin
  InterpObj := TSardRuntime(Interp);
  if InterpObj.ContinueDepth > 0 then
    InterpObj.ContinueDepth := InterpObj.ContinueDepth - 1
  else
    raise ESardError.Create('continue outside loop');
  Result := InterpObj.NewValue;
  Result.Kind := vkNull;
end;

function BuiltInExit(Interp: TObject; Scope: TSardValue; Args: TSardValueArray; Blocks: TASTNode): TSardValue;
var
  InterpObj: TSardRuntime;
begin
  InterpObj := TSardRuntime(Interp);
  if InterpObj.ExitValue <> nil then InterpObj.ExitValue.Release;
  if Length(Args) > 0 then
    InterpObj.ExitValue := Args[0].Clone(True)
  else
  begin
    InterpObj.ExitValue := InterpObj.NewValue;
    InterpObj.ExitValue.Kind := vkNull;
  end;
  InterpObj.HasExit := True;
  Result := InterpObj.ExitValue.Clone(False);
end;

function BuiltInDict(Interp: TObject; Scope: TSardValue; Args: TSardValueArray; Blocks: TASTNode): TSardValue;
var
  InterpObj: TSardRuntime;
begin
  InterpObj := TSardRuntime(Interp);
  Result := InterpObj.NewValue;
  Result.Kind := vkDictionary;
end;

function BuiltInLen(Interp: TObject; Scope: TSardValue; Args: TSardValueArray; Blocks: TASTNode): TSardValue;
var
  Arg: TSardValue;
  InterpObj: TSardRuntime;
begin
  InterpObj := TSardRuntime(Interp);
  if Length(Args) < 1 then
    raise ESardError.Create('len requires one argument');
  Arg := Args[0];
  Result := InterpObj.NewValue;
  Result.Kind := vkInteger;
  if Arg.Kind = vkArray then
    Result.IntValue := Arg.ArrayItems.Count
  else if Arg.Kind = vkDictionary then
    Result.IntValue := Arg.Members.Count
  else if Arg.Kind = vkString then
    Result.IntValue := Length(Arg.StrValue)
  else
  begin
    Result.Release;
    raise ESardError.CreateFmt('len requires an array, dictionary or string, got %s', [Arg.KindName]);
  end;
end;

{ type(x) - the type name of a value as a string:
  none, integer, number, string, boolean, color, currency, date, array, object. }
function BuiltInType(Interp: TObject; Scope: TSardValue; Args: TSardValueArray; Blocks: TASTNode): TSardValue;
var
  InterpObj: TSardRuntime;
begin
  InterpObj := TSardRuntime(Interp);
  if Length(Args) <> 1 then
    raise ESardError.Create('type requires one argument');
  Result := InterpObj.NewValue;
  Result.Kind := vkString;
  if (Args[0] = nil) or (Args[0].Kind = vkNull) then
    Result.StrValue := 'none'
  else
    Result.StrValue := Args[0].KindName;
end;

function BuiltInNow(Interp: TObject; Scope: TSardValue; Args: TSardValueArray; Blocks: TASTNode): TSardValue;
var
  InterpObj: TSardRuntime;
begin
  InterpObj := TSardRuntime(Interp);
  Result := InterpObj.NewValue;
  Result.Kind := vkDate;
  Result.FloatValue := Now;
end;

function BuiltInTimestamp(Interp: TObject; Scope: TSardValue; Args: TSardValueArray; Blocks: TASTNode): TSardValue;
var
  InterpObj: TSardRuntime;
begin
  InterpObj := TSardRuntime(Interp);
  Result := InterpObj.NewValue;
  Result.Kind := vkInteger;
  Result.IntValue := DateTimeToUnix(Now);
end;

function BuiltInSleep(Interp: TObject; Scope: TSardValue; Args: TSardValueArray; Blocks: TASTNode): TSardValue;
var
  Ms: Int64;
  InterpObj: TSardRuntime;
begin
  InterpObj := TSardRuntime(Interp);
  if Length(Args) < 1 then
    raise ESardError.Create('sleep requires one argument');
  if Args[0].Kind = vkInteger then
    Ms := Args[0].IntValue
  else if Args[0].Kind = vkNumber then
    Ms := Trunc(Args[0].FloatValue)
  else
    raise ESardError.CreateFmt('sleep requires an integer, got %s', [Args[0].KindName]);
  if Ms < 0 then Ms := 0;
  SysUtils.Sleep(Ms);
  Result := InterpObj.NewValue;
  Result.Kind := vkNull;
end;

function BuiltInClock(Interp: TObject; Scope: TSardValue; Args: TSardValueArray; Blocks: TASTNode): TSardValue;
var
  InterpObj: TSardRuntime;
begin
  InterpObj := TSardRuntime(Interp);
  Result := InterpObj.NewValue;
  Result.Kind := vkInteger;
  Result.IntValue := Int64(GetTickCount64);
end;

{ Shared implementation of `namespace Name ...` and `extend Name ...` block
  builtins. The name comes from the named block (or from a string argument).
  The block body is executed in a fresh scope; its members are merged into
  the target object. namespace creates the object if needed and binds the
  name; extend requires an existing object. }
function RunNamespaceBlock(Interp: TObject; Scope: TSardValue;
  Args: TSardValueArray; Blocks: TASTNode; IsExtend: Boolean): TSardValue;
var
  InterpObj: TSardRuntime;
  BlockNode: TASTNode;
  KindName, Name: string;
  Target, Existing, ExecScope, Ret: TSardValue;
  Pair: TSardValuePair;
  SavedReturn: TSardValue;
  SavedHasReturn: Boolean;
  Fresh: Boolean;
begin
  InterpObj := TSardRuntime(Interp);
  if IsExtend then
    KindName := 'extend'
  else
    KindName := 'namespace';
  if (Blocks = nil) or (Blocks.ChildCount <> 1) then
    raise ESardError.CreateFmt('%s requires exactly one block', [KindName]);
  BlockNode := Blocks.Children[0];
  Name := BlockNode.Name;
  if (Name = '') and (Length(Args) > 0) and (Args[0] <> nil) then
    Name := Args[0].AsString;
  if Name = '' then
    raise ESardError.CreateFmt('%s requires a name', [KindName]);

  Fresh := False;
  Target := nil;
  if IsExtend then
  begin
    Target := Scope.GetMember(Name);
    if Target = nil then
      Target := InterpObj.Root.GetMember(Name);
    if Target = nil then
      raise ESardError.CreateFmt('Undefined namespace: %s', [Name]);
    if Target.Kind <> vkObject then
      raise ESardError.CreateFmt('Cannot extend non-object: %s', [Name]);
  end
  else
  begin
    Existing := nil;
    if Scope.TryGetLocalMember(Name, Existing) and (Existing <> nil) and
       (Existing.Kind = vkObject) then
      Target := Existing
    else
    begin
      Target := InterpObj.NewValue;
      Target.Kind := vkObject;
      Target.Callable := True;
      Target.Parent := Scope;
      Fresh := True;
    end;
  end;

  ExecScope := InterpObj.NewScope(Scope);
  SavedReturn := InterpObj.ReturnValue;
  SavedHasReturn := InterpObj.HasReturn;
  InterpObj.ReturnValue := nil;
  InterpObj.HasReturn := False;
  try
    Ret := InterpObj.EvalStatements(BlockNode, ExecScope);
    if Ret <> nil then
      Ret.Release;
    for Pair in ExecScope.Members do
      if Pair.Value <> nil then
        MergeMemberOrOverload(Target, Pair.Key, Pair.Value.Clone(False));
  finally
    ExecScope.Release;
    if InterpObj.ReturnValue <> nil then
      InterpObj.ReturnValue.Release;
    InterpObj.ReturnValue := SavedReturn;
    InterpObj.HasReturn := SavedHasReturn;
  end;

  if Fresh then
  begin
    Scope.SetMember(Name, Target);
    Target.Release;
  end;
  Result := NullValue;
end;

function BuiltInNamespace(Interp: TObject; Scope: TSardValue; Args: TSardValueArray; Blocks: TASTNode): TSardValue;
begin
  Result := RunNamespaceBlock(Interp, Scope, Args, Blocks, False);
end;

function BuiltInExtend(Interp: TObject; Scope: TSardValue; Args: TSardValueArray; Blocks: TASTNode): TSardValue;
begin
  Result := RunNamespaceBlock(Interp, Scope, Args, Blocks, True);
end;

{ try / catch / finally: run the try block; when it raises a runtime error
  the message becomes a string value bound to the catch parameter and the
  catch block runs. Without a catch block the error propagates. break/
  continue are loop control, not errors, and pass straight through. A
  finally block always runs - on normal completion, after a handled catch,
  and before an error propagates; its own value is discarded. }
function BuiltInTry(Interp: TObject; Scope: TSardValue; Args: TSardValueArray; Blocks: TASTNode): TSardValue;
var
  I, ArgIdx: Integer;
  BlockNode: TASTNode;
  TryBlock, CatchBlock, FinallyBlock, ArgListNode: TASTNode;
  InterpObj: TSardRuntime;
  Ret: TSardValue;
  ErrMsg, ParamName: string;
  Caught: Boolean;
  CatchScope, ErrVal: TSardValue;

  procedure RunFinally;
  var
    FRet: TSardValue;
  begin
    if FinallyBlock = nil then
      Exit;
    FRet := InterpObj.ExecuteBlock(FinallyBlock, Scope);
    if FRet <> nil then
      FRet.Release;
  end;

begin
  InterpObj := TSardRuntime(Interp);
  TryBlock := nil;
  CatchBlock := nil;
  FinallyBlock := nil;
  if Blocks <> nil then
  begin
    for I := 0 to Blocks.ChildCount - 1 do
    begin
      BlockNode := Blocks.Children[I];
      if BlockNode.Name = '' then
        TryBlock := BlockNode
      else if LowerCase(BlockNode.Name) = 'catch' then
        CatchBlock := BlockNode
      else if LowerCase(BlockNode.Name) = 'finally' then
        FinallyBlock := BlockNode;
    end;
  end;
  if TryBlock = nil then
    raise ESardError.Create('try requires a block');

  Caught := False;
  ErrMsg := '';
  Result := nil;
  try
    Result := InterpObj.ExecuteBlock(TryBlock, Scope);
    if Result = nil then
      Result := InterpObj.NewValue;
  except
    on E: ESardError do
    begin
      if CatchBlock = nil then
      begin
        RunFinally;
        raise;
      end;
      ErrMsg := E.Message;
      Caught := True;
    end;
  end;

  if Caught then
  begin
    { Named block argument list: catch(e) binds e; a bare catch block has
      no name. The parser appends the args node after the block's
      statements, so scan all children for it. }
    ParamName := '';
    for I := 0 to CatchBlock.ChildCount - 1 do
    begin
      ArgListNode := CatchBlock.Children[I];
      if (ArgListNode <> nil) and (ArgListNode.Name = 'args') and
         (ArgListNode.ChildCount > 0) and (ArgListNode.Children[0] <> nil) and
         (ArgListNode.Children[0].Kind = nkIdentifier) then
      begin
        ParamName := ArgListNode.Children[0].Name;
        Break;
      end;
    end;
    CatchScope := InterpObj.NewScope(Scope);
    try
      ErrVal := InterpObj.NewValue;
      ErrVal.Kind := vkString;
      ErrVal.StrValue := ErrMsg;
      try
        if ParamName <> '' then
          CatchScope.SetMember(ParamName, ErrVal);
        { Detach the args node so it is not evaluated as a trailing
          statement of the catch body (its value would become the block
          result). Restore right after. }
        ArgIdx := -1;
        ArgListNode := nil;
        for I := 0 to CatchBlock.ChildCount - 1 do
          if (CatchBlock.Children[I] <> nil) and
             (CatchBlock.Children[I].Name = 'args') then
          begin
            ArgIdx := I;
            ArgListNode := CatchBlock.Children[I];
            Break;
          end;
        if ArgIdx >= 0 then
          CatchBlock.Children[ArgIdx] := nil;
        try
          try
            Ret := InterpObj.ExecuteBlock(CatchBlock, CatchScope);
          except
            { an error escaping the catch block still runs finally }
            RunFinally;
            raise;
          end;
        finally
          if ArgIdx >= 0 then
            CatchBlock.Children[ArgIdx] := ArgListNode;
        end;
        if Ret <> nil then
        begin
          if Result <> nil then
            Result.Release;
          Result := Ret;
        end;
      finally
        ErrVal.Release;
      end;
    finally
      CatchScope.Release;
    end;
  end;
  RunFinally;
  if Result = nil then
    Result := InterpObj.NewValue;
end;

{ import "file.sard" - load, parse and run a script file once. Its
  definitions land in the root scope and stay visible to the importer. A
  repeated import of the same file does nothing (cycles terminate), and
  returns none. Relative names resolve against the host's script
  directory, then the current directory. }
function BuiltInImport(Interp: TObject; Scope: TSardValue; Args: TSardValueArray; Blocks: TASTNode): TSardValue;
var
  InterpObj: TSardRuntime;
begin
  InterpObj := TSardRuntime(Interp);
  if (Length(Args) < 1) or (Args[0] = nil) or (Args[0].Kind <> vkString) then
    raise ESardError.Create('import requires a file name string');
  Result := InterpObj.RunScriptFile(Args[0].StrValue, True, nil);
  if Result = nil then
    Result := InterpObj.NewValue;
end;

{ run "file.sard" - execute a script file now, every call in a fresh scope
  that falls back to the root; definitions made by the file are discarded
  when it finishes. Returns the file's last-statement value. }
function BuiltInRun(Interp: TObject; Scope: TSardValue; Args: TSardValueArray; Blocks: TASTNode): TSardValue;
var
  InterpObj: TSardRuntime;
  RunScope: TSardValue;
begin
  InterpObj := TSardRuntime(Interp);
  if (Length(Args) < 1) or (Args[0] = nil) or (Args[0].Kind <> vkString) then
    raise ESardError.Create('run requires a file name string');
  RunScope := InterpObj.NewScope(InterpObj.Root);
  try
    Result := InterpObj.RunScriptFile(Args[0].StrValue, False, RunScope);
    if Result = nil then
      Result := InterpObj.NewValue;
  finally
    RunScope.Release;
  end;
end;

{ String toolbox ------------------------------------------------------------ }

{ Shared: require Args[0] to be a string and return it. }
function StrToolArg(InterpObj: TSardRuntime; Args: TSardValueArray;
  ArgIndex: Integer; const Name: string): string;
begin
  if (Length(Args) <= ArgIndex) or (Args[ArgIndex] = nil) or
     (Args[ArgIndex].Kind <> vkString) then
    raise ESardError.Create(Name + ' requires string arguments');
  Result := Args[ArgIndex].StrValue;
end;

function NewString(InterpObj: TSardRuntime; const S: string): TSardValue;
begin
  Result := InterpObj.NewValue;
  Result.Kind := vkString;
  Result.StrValue := S;
end;

{ Default SardInputFunc: show the prompt, then read a whole line from the
  console input. Flush makes the prompt visible before blocking. The line is
  read through SardSupport.ReadInputLine so UTF-8 text survives. }
function DefaultInput(const Prompt: string): string;
var
  S: string;
begin
  if Prompt <> '' then
  begin
    Write(Prompt);
    Flush(Output);
  end;
  ReadInputLine(S);
  Result := S;
end;

{ input(prompt) - write PROMPT (no newline), read one line, return it as a
  string. The actual read goes through SardInputFunc so embedded hosts can
  emulate a console. Without a reader (no console and no host hook) this
  raises a catchable runtime error instead of blocking on stdin. }
function BuiltInInput(Interp: TObject; Scope: TSardValue; Args: TSardValueArray; Blocks: TASTNode): TSardValue;
var
  InterpObj: TSardRuntime;
  Prompt: string;
begin
  InterpObj := TSardRuntime(Interp);
  Prompt := '';
  if (Length(Args) > 0) and (Args[0] <> nil) then
    Prompt := Args[0].AsString;
  if not Assigned(SardInputFunc) then
    raise ESardError.Create('input is not available: no console input reader');
  Result := NewString(InterpObj, SardInputFunc(Prompt));
end;

function BuiltInUpper(Interp: TObject; Scope: TSardValue; Args: TSardValueArray; Blocks: TASTNode): TSardValue;
var
  InterpObj: TSardRuntime;
begin
  InterpObj := TSardRuntime(Interp);
  Result := NewString(InterpObj, Upper(StrToolArg(InterpObj, Args, 0, 'upper')));
end;

function BuiltInLower(Interp: TObject; Scope: TSardValue; Args: TSardValueArray; Blocks: TASTNode): TSardValue;
var
  InterpObj: TSardRuntime;
begin
  InterpObj := TSardRuntime(Interp);
  Result := NewString(InterpObj, Lower(StrToolArg(InterpObj, Args, 0, 'lower')));
end;

function BuiltInTrim(Interp: TObject; Scope: TSardValue; Args: TSardValueArray; Blocks: TASTNode): TSardValue;
var
  InterpObj: TSardRuntime;
begin
  InterpObj := TSardRuntime(Interp);
  Result := NewString(InterpObj, Trim(StrToolArg(InterpObj, Args, 0, 'trim')));
end;

{ split(s, sep) - array of the pieces between separator occurrences.
  Empty pieces are kept, so round-tripping with join works. }
function BuiltInSplit(Interp: TObject; Scope: TSardValue; Args: TSardValueArray; Blocks: TASTNode): TSardValue;
var
  InterpObj: TSardRuntime;
  S, Sep: string;
  Start, P: Integer;
  Arr: TSardValue;
begin
  InterpObj := TSardRuntime(Interp);
  S := StrToolArg(InterpObj, Args, 0, 'split');
  Sep := StrToolArg(InterpObj, Args, 1, 'split');
  if Sep = '' then
    raise ESardError.Create('split separator must not be empty');
  Arr := InterpObj.NewValue;
  Arr.Kind := vkArray;
  Start := 1;
  while True do
  begin
    P := Pos(Sep, S, Start);
    if P = 0 then
    begin
      Arr.ArrayItems.Add(NewString(InterpObj, Copy(S, Start, Length(S))));
      Break;
    end;
    Arr.ArrayItems.Add(NewString(InterpObj, Copy(S, Start, P - Start)));
    Start := P + Length(Sep);
  end;
  { ArrayItems owns the creation references. }
  Result := Arr;
end;

{ join(arr, sep) - elements rendered with AsString, separated by sep
  (default: none). }
function BuiltInJoin(Interp: TObject; Scope: TSardValue; Args: TSardValueArray; Blocks: TASTNode): TSardValue;
var
  InterpObj: TSardRuntime;
  I: Integer;
  Sep: string;
  S: string;
  V: TSardValue;
begin
  InterpObj := TSardRuntime(Interp);
  if (Length(Args) < 1) or (Args[0] = nil) or (Args[0].Kind <> vkArray) then
    raise ESardError.Create('join requires an array argument');
  Sep := '';
  if Length(Args) > 1 then
    Sep := StrToolArg(InterpObj, Args, 1, 'join');
  S := '';
  for I := 0 to Args[0].ArrayItems.Count - 1 do
  begin
    if I > 0 then
      S := S + Sep;
    V := TSardValue(Args[0].ArrayItems[I]);
    S := S + V.AsString;
  end;
  Result := NewString(InterpObj, S);
end;

{ replace(s, from, to) - every occurrence of FROM in S becomes TO.
  An empty FROM matches nothing and returns S. }
function BuiltInReplace(Interp: TObject; Scope: TSardValue; Args: TSardValueArray; Blocks: TASTNode): TSardValue;
var
  InterpObj: TSardRuntime;
  S, FromS, ToS: string;
begin
  InterpObj := TSardRuntime(Interp);
  S := StrToolArg(InterpObj, Args, 0, 'replace');
  FromS := StrToolArg(InterpObj, Args, 1, 'replace');
  ToS := StrToolArg(InterpObj, Args, 2, 'replace');
  if FromS = '' then
    Result := NewString(InterpObj, S)
  else
    Result := NewString(InterpObj, StringReplace(S, FromS, ToS, [rfReplaceAll]));
end;

{ find(s, sub) - 0-based index of the first occurrence, or -1. }
function BuiltInFind(Interp: TObject; Scope: TSardValue; Args: TSardValueArray; Blocks: TASTNode): TSardValue;
var
  InterpObj: TSardRuntime;
  S, Sub: string;
begin
  InterpObj := TSardRuntime(Interp);
  S := StrToolArg(InterpObj, Args, 0, 'find');
  Sub := StrToolArg(InterpObj, Args, 1, 'find');
  Result := InterpObj.NewValue;
  Result.Kind := vkInteger;
  Result.IntValue := Pos(Sub, S) - 1;
end;

{ contains(s, sub) - true when SUB occurs in S. }
function BuiltInContains(Interp: TObject; Scope: TSardValue; Args: TSardValueArray; Blocks: TASTNode): TSardValue;
var
  InterpObj: TSardRuntime;
  S, Sub: string;
begin
  InterpObj := TSardRuntime(Interp);
  S := StrToolArg(InterpObj, Args, 0, 'contains');
  Sub := StrToolArg(InterpObj, Args, 1, 'contains');
  Result := BooleanValue(Pos(Sub, S) > 0);
end;

{ concat(a, b, ...) - the text form of every argument glued together
  (the same rendering print uses). Also the compilation target of string
  interpolation. }
function BuiltInConcat(Interp: TObject; Scope: TSardValue; Args: TSardValueArray; Blocks: TASTNode): TSardValue;
var
  InterpObj: TSardRuntime;
  I: Integer;
  S: string;
begin
  InterpObj := TSardRuntime(Interp);
  S := '';
  for I := 0 to High(Args) do
    if (Args[I] <> nil) then
      S := S + Args[I].AsString;
  Result := NewString(InterpObj, S);
end;

initialization
  { A console process gets the default raw UTF-8 line reader at startup. A
    host without a console (a game, for example) can install its own reader. }
  if IsConsole then
    SardInputFunc := @DefaultInput;

finalization
  SardInputFunc := nil;

end.
