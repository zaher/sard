unit SardCalls;

{$ifdef FPC}
{$mode delphi}{$H+}
{$endif}

interface

uses
  SardTypes, SardRuntimeAPI;

function EvalCall(Runtime: TSardRuntime; Node: TASTNode;
  Scope: TSardValue): TSardValue;
function InvokeImplicitCall(Runtime: TSardRuntime; Callee: TSardValue;
  Scope: TSardValue; CallBase: TSardValue): TSardValue;
function CallUserCallable(Runtime: TSardRuntime; Callable: TSardValue;
  Scope: TSardValue; CallBase: TSardValue; Args: TSardValueArray;
  Blocks: TASTNode): TSardValue;
function EvalObjectNew(Runtime: TSardRuntime; Node: TASTNode;
  Scope: TSardValue): TSardValue;
function EvalObjectCopy(Runtime: TSardRuntime; Node: TASTNode;
  Scope: TSardValue): TSardValue;
function EvalReference(Runtime: TSardRuntime; Node: TASTNode;
  Scope: TSardValue): TSardValue;

threadvar
  { The interpreter active on the current thread (installed by
    TInterpreter.Create, cleared in its Destroy). Used by RunDtorHook to
    execute a script-level `dtor` when an object's refcount reaches zero. }
  DtorRuntime: TSardRuntime;

{ SardTypes.SardDtorHook implementation: looks up a callable `dtor` member
  on the object being released and runs it with the object as receiver.
  Errors raised inside a destructor are suppressed (release must not fail). }
procedure RunDtorHook(Obj: TSardValue);

implementation

uses
  SysUtils, SardOperators, SardLValues;

function EvalCall(Runtime: TSardRuntime; Node: TASTNode;
  Scope: TSardValue): TSardValue;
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
  NewArgs: TSardValueArray;
  Target: TSardValue;
  HasNamed, SeenNamed: Boolean;
  PosCount, Pi, PIdx, K, N, Size: Integer;
  PName: string;

  function IsBuiltinCallable(Obj: TSardValue): Boolean;
  begin
    Result := (Obj <> nil) and Obj.Callable and Assigned(Obj.BuiltinHandler);
  end;

  function NeedsRawArg(const Callee: TSardValue; Index: Integer): Boolean;
  var
    K: Integer;
  begin
    Result := False;
    if Length(Callee.RawArgIndexes) = 0 then 
    	Exit;
    for K := 0 to High(Callee.RawArgIndexes) do
      if Callee.RawArgIndexes[K] = Index then
      begin
        Result := True;
        Exit;
      end;
  end;

  { Pascal-style implicit `self`: inside a method the receiver is bound to
    `this`. When a bare-name callee (no explicit receiver) names a member of
    the current receiver, the call frames onto that receiver so the callee
    sees the instance's own state (siblings, fields). Returns the receiver
    when it holds the name, else nil. }
  function ImplicitSelf(const Name: string): TSardValue;
  var
    This, Owner: TSardValue;
  begin
    Result := nil;
    This := Scope.LookupMember('this', Owner);
    if (This <> nil) and (This.Kind = vkObject) and (not This.IsScope) then
      if This.GetMember(Name) <> nil then
      begin
        { Return an owned reference: the caller releases CallBase in its
          finally, so we must AddRef to balance (LookupMember/GetMember
          return borrowed references). }
        This.AddRef;
        Result := This;
      end;
  end;

  { Type match score for overload dispatch (0 or 1). }
  function KindMatch(const AType: string; AVal: TSardValue): Integer;
  var
    K: string;
  begin
    Result := 0;
    if (AType = '') or (AVal = nil) then Exit;
    case AVal.Kind of
      vkNull: K := 'none';
      vkInteger: K := 'integer';
      vkNumber: K := 'number';
      vkString: K := 'string';
      vkBoolean: K := 'boolean';
      vkColor: K := 'color';
      vkCurrency: K := 'currency';
      vkDate: K := 'date';
      vkArray: K := 'array';
      vkObject: K := 'object';
    else
      Exit;
    end;
    if SameText(AType, K) then Result := 1;
  end;

  { Overload dispatch: score each candidate (Base first, then its chained
    overloads, all newest declaration first). Exact arity fits best, then
    arity satisfied through defaults, then open-parameter fits; declared
    parameter types add one point per positional match. Ties keep the most
    recent declaration; when no candidate fits, Base is used unchanged. }
  function PickOverload(Base: TSardValue): TSardValue;
  var
    Cand, Best: TSardValue;
    Score, BestScore, Ci, Ai, Ki, PC, NC, T: Integer;
    Ok: Boolean;
  begin
    Best := Base;
    BestScore := Low(Integer);
    for Ci := 0 to Length(Base.Overloads) do
    begin
      if Ci = 0 then
        Cand := Base
      else
        Cand := Base.Overloads[Ci - 1];
      if (Cand = nil) or (not Cand.Callable) then Continue;
      PC := 0;
      NC := 0;
      Ok := True;
      for Ai := 0 to High(ArgNodes) do
        if (ArgNodes[Ai] <> nil) and (ArgNodes[Ai].Kind = nkNamedArg) then
        begin
          Inc(NC);
          if Cand.Params.IndexOf(ArgNodes[Ai].Name) < 0 then
            Ok := False;
        end
        else
          Inc(PC);
      if not Ok then Continue;
      Score := 0;
      if Cand.OpenParamIndex >= 0 then
      begin
        if PC < Cand.OpenParamIndex then Continue;
        Score := 4;
      end
      else if PC + NC = Cand.Params.Count then
        Score := 10
      else if PC + NC < Cand.Params.Count then
      begin
        Ok := True;
        for Ki := PC + NC to Cand.Params.Count - 1 do
          if (Ki > High(Cand.ParamDefaults)) or (Cand.ParamDefaults[Ki] = nil) then
            Ok := False;
        if not Ok then Continue;
        Score := 6;
      end
      else
        Continue;
      if NC = 0 then
        for Ai := 0 to PC - 1 do
        begin
          if Ai >= Cand.Params.Count then Break;
          T := 0;
          if (Cand.ParamTypes <> nil) and (Ai < Cand.ParamTypes.Count) then
            T := KindMatch(Cand.ParamTypes[Ai], Args[Ai]);
          Inc(Score, T);
        end;
      if Score > BestScore then
      begin
        BestScore := Score;
        Best := Cand;
      end;
    end;
    Result := Best;
  end;

begin
  Result := nil;

  { A zero-argument call does not need argument or block wrapper arrays. This
    covers bare break/continue calls and explicit calls such as f(). }
  if Node.ChildCount = 0 then
  begin
    if (Node.Left <> nil) and (Node.Left.Kind = nkMemberAccess) then
      CallBase := EvalActualValue(Runtime, Node.Left.Left, Scope)
    else if Node.Left <> nil then
      CallBase := ImplicitSelf(Node.Left.Name)
    else
      CallBase := nil;
    try
      Runtime.NoAutoCall := True;
      try
        Callee := Runtime.EvalExpression(Node.Left, Scope);
      finally
        Runtime.NoAutoCall := False;
      end;
      try
        if Callee.Callable then
          Result := InvokeImplicitCall(Runtime, Callee, Scope, CallBase)
        else if Runtime.SafeMode then
          Result := Runtime.NewValue   { "?" safe-call: none, do not call }
        else
          raise ESardError.Create('Object is not callable');
      finally
        Callee.Release;
      end;
    finally
      if CallBase <> nil then
        CallBase.Release;
    end;
    Exit;
  end;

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
      body can resolve member names against the real object. Otherwise, a
      bare-name callee that names a member of the current receiver frames onto
      that receiver (Pascal-style implicit `self`). }
    if Node.Left.Kind = nkMemberAccess then
      CallBase := EvalActualValue(Runtime, Node.Left.Left, Scope)
    else
      CallBase := ImplicitSelf(Node.Left.Name);

    { Evaluate callee. Suppress auto-calling of parameterless callables so that
      explicit calls like f() or obj.method() receive the callable object itself. }
    Runtime.NoAutoCall := True;
    try
      Callee := Runtime.EvalExpression(Node.Left, Scope);
    finally
      Runtime.NoAutoCall := False;
    end;
    try
      if Callee.Callable then
      begin
        try
          { Build argument values; raw argument positions are passed as vkRawArg AST wrappers }
          ArgNodes := ArgNodeArr;

        Args := nil;
        SetLength(Args, Length(ArgNodes));
        for I := 0 to High(ArgNodes) do
        begin
          if ArgNodes[I] = nil then
            Args[I] := nil
          else if ArgNodes[I].Kind = nkNamedArg then
          begin
            if ArgNodes[I].Left = nil then
              Args[I] := nil
            else
              Args[I] := Runtime.EvalExpression(ArgNodes[I].Left, Scope);
          end
          else if NeedsRawArg(Callee, I) then
          begin
            RawArg := Runtime.NewValue;
            RawArg.Kind := vkRawArg;
            RawArg.RawNode := ArgNodes[I];
            Args[I] := RawArg;
          end
          else
            Args[I] := Runtime.EvalExpression(ArgNodes[I], Scope);
        end;

        { Overload dispatch: choose the concrete candidate before named
          argument reordering and binding. Without an overload chain the
          callee itself is used, so plain calls are unaffected. }
        Target := Callee;
        if Length(Callee.Overloads) > 0 then
          Target := PickOverload(Callee);

        { Named arguments: move values into the callee's parameter slots.
          Positional arguments fill the first slots in order; a named
          argument fills the slot of its parameter and may not duplicate
          one. Only user callables have parameter names. }
        HasNamed := False;
        for I := 0 to High(ArgNodes) do
          if (ArgNodes[I] <> nil) and (ArgNodes[I].Kind = nkNamedArg) then
          begin
            HasNamed := True;
            Break;
          end;
        if HasNamed then
        begin
          if Assigned(Target.BuiltinHandler) then
            raise ESardError.Create('Named arguments are not supported for built-in objects');
          N := Target.Params.Count;
          PosCount := 0;
          Size := 0;
          SeenNamed := False;
          for I := 0 to High(ArgNodes) do
            if (ArgNodes[I] <> nil) and (ArgNodes[I].Kind = nkNamedArg) then
            begin
              SeenNamed := True;
              PName := ArgNodes[I].Name;
              PIdx := -1;
              for K := 0 to N - 1 do
                if Target.Params[K] = PName then
                begin
                  PIdx := K;
                  Break;
                end;
              if PIdx < 0 then
                raise ESardError.CreateFmt('Unknown parameter: %s', [PName]);
              if PIdx = Target.OpenParamIndex then
                raise ESardError.CreateFmt('Cannot pass open parameter by name: %s', [PName]);
              if PIdx + 1 > Size then
                Size := PIdx + 1;
            end
            else
            begin
              if SeenNamed then
                raise ESardError.Create('Positional argument after named argument');
              Inc(PosCount);
            end;
          if PosCount > Size then
            Size := PosCount;
          SetLength(NewArgs, Size);
          Pi := 0;
          for I := 0 to High(Args) do
            if (ArgNodes[I] = nil) or (ArgNodes[I].Kind <> nkNamedArg) then
            begin
              NewArgs[Pi] := Args[I];
              Args[I] := nil;
              Inc(Pi);
            end;
          for I := 0 to High(Args) do
            if (ArgNodes[I] <> nil) and (ArgNodes[I].Kind = nkNamedArg) then
            begin
              PName := ArgNodes[I].Name;
              PIdx := -1;
              for K := 0 to N - 1 do
                if Target.Params[K] = PName then
                begin
                  PIdx := K;
                  Break;
                end;
              if NewArgs[PIdx] <> nil then
                raise ESardError.CreateFmt('Duplicate argument for parameter: %s', [PName]);
              NewArgs[PIdx] := Args[I];
              Args[I] := nil;
            end;
          for I := 0 to High(Args) do
            if Args[I] <> nil then
              Args[I].Release;
          Args := NewArgs;
        end;

        { Builtins cannot distinguish omitted arguments - supply null for empty slots }
        if IsBuiltinCallable(Target) then
          for I := 0 to High(Args) do
            if Args[I] = nil then
              Args[I] := NullValue;

        if IsBuiltinCallable(Target) then
          Result := Target.BuiltinHandler(Runtime, Scope, Args, Blocks)
        else
          Result := CallUserCallable(Runtime, Target, Scope, CallBase, Args, Blocks);
        finally
          if CallBase <> nil then
            CallBase.Release;
        end;
      end
      else if Runtime.SafeMode then
        Result := Runtime.NewValue   { "?" safe-call: none, do not call }
      else
        raise ESardError.Create('Object is not callable');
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

function InvokeImplicitCall(Runtime: TSardRuntime; Callee: TSardValue;
  Scope: TSardValue; CallBase: TSardValue): TSardValue;
begin
  { Executes an already-resolved callable with no arguments and no blocks.
    Callee is borrowed, like in EvalCall. CallBase is also borrowed and is
    supplied for member calls so the callee body keeps the receiver parent. }
  if Assigned(Callee.BuiltinHandler) then
    Result := Callee.BuiltinHandler(Runtime, Scope, nil, nil)
  else
    Result := CallUserCallable(Runtime, Callee, Scope, CallBase, nil, nil);
  if Result = nil then
    Result := Runtime.NewValue;
end;

{ R-06 type enforcement helper: True when the value's kind already matches the
  declared type natively, so no coercion is required. Used to skip rebuilding an
  identical value (and, for composites, to avoid a needless deep copy). The
  scalar coercions (integer<->number<->string<->boolean, currency, date, color)
  are handled by CoerceValue when this returns False. }
function SameKindAsType(const AType: string; AKind: TValueKind): Boolean;
begin
  if SameText(AType, 'integer') then Result := AKind = vkInteger
  else if SameText(AType, 'number') then Result := AKind = vkNumber
  else if SameText(AType, 'string') then Result := AKind = vkString
  else if SameText(AType, 'boolean') then Result := AKind = vkBoolean
  else if SameText(AType, 'currency') then Result := AKind = vkCurrency
  else if SameText(AType, 'date') then Result := AKind = vkDate
  else if SameText(AType, 'color') then Result := AKind = vkColor
  else
    Result := False;   { unknown / composite type: force the CoerceValue path }
end;

function CallUserCallable(Runtime: TSardRuntime; Callable: TSardValue;
  Scope: TSardValue; CallBase: TSardValue; Args: TSardValueArray;
  Blocks: TASTNode): TSardValue;
var
  CallScope: TSardValue;
  I, J, OpenIdx: Integer;
  ParamName: string;
  ArgValue, Arr, V, Coerced: TSardValue;
  ParamType, RetType: string;
  BlockNode: TASTNode;
  BlocksArray: TSardValue;
  BlockVal: TSardValue;
  SavedReturn: TSardValue;
  SavedHasReturn: Boolean;
  SavedExitValue: TSardValue;
  SavedHasExit: Boolean;
  SavedSafe: Boolean;

begin
  Result := nil;
  { Recursion guard: bound nested user-callable depth so deep recursion
    raises a friendly catchable error instead of overflowing the native
    stack. A non-positive limit disables the guard. The depth is restored
    in the finally so an error (or a caught exception) leaves it balanced. }
  if Runtime.RecursionLimit > 0 then
  begin
    if Runtime.RecursionDepth >= Runtime.RecursionLimit then
      raise ESardError.CreateFmt('Recursion limit exceeded (depth %d)',
        [Runtime.RecursionLimit]);
    Runtime.RecursionDepth := Runtime.RecursionDepth + 1;
  end;
  try
    { A single scope holds both parameters and body locals (one allocation per
      call instead of two). Params and locals share a frame, as in CPython.
      Lexical scoping: a plain call frames onto the callable's defining scope;
      a method call frames onto the receiver so `this` and member access work. }
    if CallBase <> nil then
      CallScope := Runtime.NewScope(CallBase)
    else if Callable.Parent <> nil then
      CallScope := Runtime.NewScope(Callable.Parent)
    else
      CallScope := Runtime.NewScope(Scope);
    { Inside a method / ctor / dtor the receiver is also available by name. }
    if CallBase <> nil then
      CallScope.SetMember('this', CallBase);
    try
    { Bind arguments; omitted arguments use the declared default or null }
    OpenIdx := Callable.OpenParamIndex;
    for I := 0 to Callable.Params.Count - 1 do
    begin
      ParamName := Callable.Params[I];
      if I = OpenIdx then
      begin
        { Open parameter collects all remaining arguments into an array }
        Arr := Runtime.NewValue;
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
            V := Runtime.NewValue;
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
        ArgValue := Runtime.EvalExpression(Callable.ParamDefaults[I], Scope)
      else
      begin
        ArgValue := Runtime.NewValue;
        ArgValue.Kind := vkNull;
      end;

      { Enforce a declared parameter type (R-06). An empty type means the
        parameter is untyped and stays dynamic. Otherwise coerce the argument
        to the declared type using the same CoerceValue rules as typed
        variables, so `n: integer` receiving 3.14 truncates to 3 and a bad
        value raises a catchable error. Composite types (array / object /
        dictionary) only require a kind match — they are already deep-copied
        by the binding above, so we verify rather than clone again. }
      ParamType := '';
      if (Callable.ParamTypes <> nil) and (I < Callable.ParamTypes.Count) then
        ParamType := Callable.ParamTypes[I];
      if (ParamType <> '') and (ArgValue <> nil) and (ArgValue.Kind <> vkNull) then
      begin
        if SameText(ParamType, 'array') then
        begin
          if ArgValue.Kind <> vkArray then
            raise ESardError.CreateFmt('Argument %d: expected array, got %s',
              [I + 1, ArgValue.KindName]);
        end
        else if SameText(ParamType, 'object') then
        begin
          if ArgValue.Kind <> vkObject then
            raise ESardError.CreateFmt('Argument %d: expected object, got %s',
              [I + 1, ArgValue.KindName]);
        end
        else if SameText(ParamType, 'dictionary') then
        begin
          if ArgValue.Kind <> vkDictionary then
            raise ESardError.CreateFmt('Argument %d: expected dictionary, got %s',
              [I + 1, ArgValue.KindName]);
        end
        else
        begin
          { Scalar / numeric / string / boolean / currency / date / color:
            coerce through the shared rules; skip when the kind already
            matches so we do not rebuild an identical value. }
          if not SameKindAsType(ParamType, ArgValue.Kind) then
          begin
            Coerced := CoerceValue(ArgValue, ParamType);
            ArgValue.Release;
            ArgValue := Coerced;
          end;
        end;
      end;

      CallScope.SetMember(ParamName, ArgValue);
      ArgValue.Release;
    end;

    { Bind blocks as array of objects named by block name }
    if (Blocks <> nil) and (Blocks.ChildCount > 0) then
    begin
      BlocksArray := Runtime.NewValue;
      BlocksArray.Kind := vkArray;
      for I := 0 to Blocks.ChildCount - 1 do
      begin
        BlockNode := Blocks.Children[I];
        BlockVal := Runtime.NewValue;
        BlockVal.Kind := vkObject;
        BlockVal.Callable := False;
        if BlockNode.Name <> '' then
          BlockVal.SetMember('name', Runtime.NewValue) { placeholder }
        else
          BlockVal.SetMember('name', Runtime.NewValue);
        { Store AST in a custom way? We don't have a field. Skip for now. }
        BlocksArray.ArrayItems.Add(BlockVal);
        BlockVal.Release;
      end;
      CallScope.SetMember('_blocks', BlocksArray);
      BlocksArray.Release;
    end;

    { Execute body in the same scope. The callable body runs with SafeMode
      cleared, so a "?" at the call site guards only the read/call, not the
      function's own internals. }
    SavedReturn := Runtime.ReturnValue;
    SavedHasReturn := Runtime.HasReturn;
    SavedExitValue := Runtime.ExitValue;
    SavedHasExit := Runtime.HasExit;
    SavedSafe := Runtime.SafeMode;
    Runtime.ReturnValue := nil;
    Runtime.HasReturn := False;
    Runtime.ExitValue := nil;
    Runtime.HasExit := False;
    Runtime.SafeMode := False;
    try
      Result := Runtime.EvalStatements(Callable.Body, CallScope);
      if Runtime.HasExit then
      begin
        if Result <> nil then Result.Release;
        Result := Runtime.ExitValue;
        Runtime.ExitValue := nil;
        Runtime.HasExit := False;
      end;
    finally
      if Runtime.ReturnValue <> nil then Runtime.ReturnValue.Release;
      Runtime.ReturnValue := SavedReturn;
      Runtime.HasReturn := SavedHasReturn;
      if Runtime.ExitValue <> nil then Runtime.ExitValue.Release;
      Runtime.ExitValue := SavedExitValue;
      Runtime.HasExit := SavedHasExit;
      Runtime.SafeMode := SavedSafe;
    end;
    if Result = nil then Result := Runtime.NewValue;

    { Enforce a declared return type (R-06). An empty ReturnType means the
      callable is untyped and returns whatever the body produced. Otherwise
      coerce the result to the declared type with the same rules as typed
      variables / parameters, so a body that yields the wrong kind raises a
      catchable error instead of leaking it to the caller. Composite types
      (array / object / dictionary) only require a kind match. }
    RetType := Callable.ReturnType;
    if (RetType <> '') and (Result <> nil) and (Result.Kind <> vkNull) then
    begin
      if SameText(RetType, 'array') then
      begin
        if Result.Kind <> vkArray then
          raise ESardError.CreateFmt('Return type mismatch: expected array, got %s',
            [Result.KindName]);
      end
      else if SameText(RetType, 'object') then
      begin
        if Result.Kind <> vkObject then
          raise ESardError.CreateFmt('Return type mismatch: expected object, got %s',
            [Result.KindName]);
      end
      else if SameText(RetType, 'dictionary') then
      begin
        if Result.Kind <> vkDictionary then
          raise ESardError.CreateFmt('Return type mismatch: expected dictionary, got %s',
            [Result.KindName]);
      end
      else
        if not SameKindAsType(RetType, Result.Kind) then
        begin
          Coerced := CoerceValue(Result, RetType);
          Result.Release;
          Result := Coerced;
        end;
    end;
  finally
    CallScope.Release;
  end;
  finally
    if Runtime.RecursionLimit > 0 then
      Runtime.RecursionDepth := Runtime.RecursionDepth - 1;
  end;
end;

procedure RunDtorHook(Obj: TSardValue);
var
  Dtor, Ret: TSardValue;
  SavedBreak, SavedContinue: Integer;
begin
  if (Obj = nil) or (DtorRuntime = nil) then Exit;
  Dtor := Obj.GetMember('dtor');
  if (Dtor = nil) or (not Dtor.Callable) then Exit;
  { Isolate loop control so a stray break/continue in a destructor cannot
    affect an enclosing loop the object was released inside. }
  SavedBreak := DtorRuntime.BreakDepth;
  SavedContinue := DtorRuntime.ContinueDepth;
  DtorRuntime.BreakDepth := 0;
  DtorRuntime.ContinueDepth := 0;
  try
    Ret := InvokeImplicitCall(DtorRuntime, Dtor, Obj, Obj);
    if Ret <> nil then Ret.Release;
  except
    { A destructor must never make object release fail. }
  end;
  DtorRuntime.BreakDepth := SavedBreak;
  DtorRuntime.ContinueDepth := SavedContinue;
end;

{ Collect the prototype chain (Proto and its object ancestors, nearest
  first) and copy every member onto Dest, farthest first so the nearest
  definition wins. This gives each instance its own storage for inherited
  data members, matching the direct-prototype behavior of ~. The walk
  stops at scope objects (the declaring scope of a plain object). }
procedure CopyChainMembers(Proto, Dest: TSardValue);
var
  Chain: array of TSardValue;
  Count, K, Cap: Integer;
  Curr: TSardValue;
  Pair: TSardValuePair;
begin
  Count := 0;
  Cap := 4;
  SetLength(Chain, Cap);
  Curr := Proto;
  while (Curr <> nil) and (not Curr.IsScope) and (Curr.Kind = vkObject) do
  begin
    if Count = Cap then
    begin
      Cap := Cap * 2;
      SetLength(Chain, Cap);
    end;
    Chain[Count] := Curr;
    Inc(Count);
    Curr := Curr.Parent;
  end;
  for K := Count - 1 downto 0 do
    for Pair in Chain[K].Members do
      if Pair.Value <> nil then
        Dest.SetMember(Pair.Key, Pair.Value.Clone(False));
end;

function EvalObjectNew(Runtime: TSardRuntime; Node: TASTNode;
  Scope: TSardValue): TSardValue;
var
  Proto: TSardValue;
  Owner: TSardValue;
  RootMem: TSardValue;
  Ctor: TSardValue;
  Ret: TSardValue;
begin
  Proto := Scope.LookupMember(Node.Name, Owner);
  if Proto = nil then
  begin
    RootMem := Runtime.Root.GetMember(Node.Name);
    if RootMem <> nil then Proto := RootMem;
  end;
  if Proto = nil then
    raise ESardError.CreateFmt('Undefined prototype: %s', [Node.Name]);
  Result := Runtime.NewValue;
  Result.Kind := vkObject;
  Result.SetParent(Proto);
  { Copy the prototype chain members into the instance so assignment
    clone preserves them and each instance owns inherited data. }
  CopyChainMembers(Proto, Result);
  { Constructor: a callable `ctor` member runs with the new instance as
    receiver; its return value is ignored and errors propagate. }
  Ctor := Result.GetMember('ctor');
  if (Ctor <> nil) and Ctor.Callable then
  begin
    Ret := InvokeImplicitCall(Runtime, Ctor, Scope, Result);
    if Ret <> nil then Ret.Release;
  end;
end;

function EvalObjectCopy(Runtime: TSardRuntime; Node: TASTNode;
  Scope: TSardValue): TSardValue;
var
  Proto: TSardValue;
  Owner: TSardValue;
  RootMem: TSardValue;
  Ctor: TSardValue;
  Ret: TSardValue;
begin
  Proto := Scope.LookupMember(Node.Name, Owner);
  if Proto = nil then
  begin
    RootMem := Runtime.Root.GetMember(Node.Name);
    if RootMem <> nil then Proto := RootMem;
  end;
  if Proto = nil then
    raise ESardError.CreateFmt('Undefined prototype: %s', [Node.Name]);
  Result := Runtime.NewValue;
  Result.Kind := vkObject;
  Result.SetParent(Proto);
  { Like ~, the copy keeps the prototype as parent for name resolution;
    state is not shared because the whole chain's members are copied
    onto the instance. }
  CopyChainMembers(Proto, Result);
  Ctor := Result.GetMember('ctor');
  if (Ctor <> nil) and Ctor.Callable then
  begin
    Ret := InvokeImplicitCall(Runtime, Ctor, Scope, Result);
    if Ret <> nil then Ret.Release;
  end;
end;

function EvalReference(Runtime: TSardRuntime; Node: TASTNode;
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
  Arr: TSardValue;
  Base: TSardValue;
  Member: TSardValue;
  MemberName: string;
  Curr: TSardValue;
begin
  Member := Default(TSardValue);
  { @expr: for lvalues, return the actual stored object reference; otherwise eval expression }
  if Node.Left = nil then
  begin
    Result := Runtime.EvalExpression(Node.Left, Scope);
    Exit;
  end;

  if Node.Left.Kind = nkIdentifier then
  begin
    Target := Scope.LookupMember(Node.Left.Name, Owner);
    if Target = nil then Target := Runtime.Root.GetMember(Node.Left.Name);
    if Target = nil then
      raise ESardError.CreateFmt('Undefined identifier: %s', [Node.Left.Name]);
    Result := Target;
    Result.AddRef;
  end
  else if Node.Left.Kind = nkMemberAccess then
  begin
    Base := Runtime.EvalExpression(Node.Left.Left, Scope);
    try
      MemberName := Node.Left.Right.Name;
      Member := Base.LookupMember(MemberName, Curr);
      if Curr = nil then
        raise ESardError.CreateFmt('Member not found: %s', [MemberName]);
      Result := Member;
      Result.AddRef;
      Result.SetParent(Base);
    finally
      Base.Release;
    end;
  end
  else if Node.Left.Kind = nkIndexAccess then
  begin
    if not EvalLValue(Runtime, Node.Left, Scope, Owner, Name, Index, IsIndexed, OwnerOwned, Existing, Key) then
      raise ESardError.Create('Invalid reference target');
    try
      if not IsIndexed then
        raise ESardError.Create('Reference target not indexed');
      Arr := Owner;
      if Arr.Kind = vkDictionary then
        Result := GetDictValue(Arr, Key)
      else
        Result := GetArrayElement(Arr, Index);
      Result.AddRef;
    finally
      if OwnerOwned then Owner.Release;
    end;
  end
  else
    Result := Runtime.EvalExpression(Node.Left, Scope);
end;

end.
