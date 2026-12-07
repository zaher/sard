unit SardRuntimeAPI;

{$ifdef FPC}
{$mode delphi}{$H+}
{$endif}

interface

uses
  SardTypes;

type
  { Minimal interpreter surface used by extracted runtime modules.
    TInterpreter descends from this class, so modules can depend on this unit
    without creating a circular reference back to SardInterp. }
  TSardRuntime = class(TObject)
  protected
    function GetBreakDepth: Integer; virtual; abstract;
    procedure SetBreakDepth(Value: Integer); virtual; abstract;
    function GetContinueDepth: Integer; virtual; abstract;
    procedure SetContinueDepth(Value: Integer); virtual; abstract;
    function GetReturnValue: TSardValue; virtual; abstract;
    procedure SetReturnValue(Value: TSardValue); virtual; abstract;
    function GetHasReturn: Boolean; virtual; abstract;
    procedure SetHasReturn(Value: Boolean); virtual; abstract;
    function GetExitValue: TSardValue; virtual; abstract;
    procedure SetExitValue(Value: TSardValue); virtual; abstract;
    function GetHasExit: Boolean; virtual; abstract;
    procedure SetHasExit(Value: Boolean); virtual; abstract;
    function GetRoot: TSardValue; virtual; abstract;
    function GetNoAutoCall: Boolean; virtual; abstract;
    procedure SetNoAutoCall(Value: Boolean); virtual; abstract;
    { SafeMode is set by the "?" safe-read / safe-call operator while it
      evaluates its operand. In SafeMode an undefined-identifier read yields
      none instead of raising, and calling a none / non-callable yields none
      instead of raising. A callable body runs with SafeMode cleared. }
    function GetSafeMode: Boolean; virtual; abstract;
    procedure SetSafeMode(Value: Boolean); virtual; abstract;
    function GetScriptDir: string; virtual; abstract;
    procedure SetScriptDir(const Value: string); virtual; abstract;
    { Recursion guard: depth of nested user-callable invocations and the
      maximum allowed. CallUserCallable increments the depth on entry and
      raises a catchable error when it exceeds the limit, so deep recursion
      surfaces a friendly message instead of a native stack overflow. The
      limit is host-configurable; a non-positive value means "no limit"
      (guard disabled). }
    function GetRecursionDepth: Integer; virtual; abstract;
    procedure SetRecursionDepth(Value: Integer); virtual; abstract;
    function GetRecursionLimit: Integer; virtual; abstract;
    procedure SetRecursionLimit(Value: Integer); virtual; abstract;
    { Integer/currency overflow policy (R-11). Read by ApplyOperator to decide
      whether Int64 arithmetic that exceeds its range wraps, raises a catchable
      error, or promotes to a number. Host-configurable; defaults to opError. }
    function GetOverflowPolicy: TOverflowPolicy; virtual; abstract;
    procedure SetOverflowPolicy(Value: TOverflowPolicy); virtual; abstract;
  public
    function NewValue: TSardValue; virtual; abstract;
    function NewScope(Parent: TSardValue): TSardValue; virtual; abstract;
    function EvalExpression(Node: TASTNode; Scope: TSardValue): TSardValue; virtual; abstract;
    function EvalStatements(Node: TASTNode; Scope: TSardValue): TSardValue; virtual; abstract;
    function EvalCall(Node: TASTNode; Scope: TSardValue): TSardValue; virtual; abstract;
    function EvalAssign(Node: TASTNode; Scope: TSardValue): TSardValue; virtual; abstract;
    function ExecuteBlock(Body: TASTNode; Scope: TSardValue): TSardValue; virtual; abstract;
    function CoerceValue(Value: TSardValue; const TargetType: string): TSardValue; virtual; abstract;
    function IsTruthy(Value: TSardValue): Boolean; virtual; abstract;

    { Loads, parses and executes a script file. Relative names resolve
      against ScriptDir (falling back to the current directory). OncePerFile
      marks the resolved path and skips a file that was already imported, so
      import cycles terminate. The file body runs with the given Scope for
      run-style calls; import passes nil to execute in the root scope so its
      definitions stay visible. Returns the file's last-statement value. }
    function RunScriptFile(const FileName: string; OncePerFile: Boolean;
      Scope: TSardValue): TSardValue; virtual; abstract;
    function IsImported(const FileName: string): Boolean; virtual; abstract;

    property ScriptDir: string read GetScriptDir write SetScriptDir;

    property Root: TSardValue read GetRoot;
    property NoAutoCall: Boolean read GetNoAutoCall write SetNoAutoCall;
    property SafeMode: Boolean read GetSafeMode write SetSafeMode;
    property BreakDepth: Integer read GetBreakDepth write SetBreakDepth;
    property ContinueDepth: Integer read GetContinueDepth write SetContinueDepth;
    property RecursionDepth: Integer read GetRecursionDepth write SetRecursionDepth;
    property RecursionLimit: Integer read GetRecursionLimit write SetRecursionLimit;
    property OverflowPolicy: TOverflowPolicy read GetOverflowPolicy write SetOverflowPolicy;
    property ReturnValue: TSardValue read GetReturnValue write SetReturnValue;
    property HasReturn: Boolean read GetHasReturn write SetHasReturn;
    property ExitValue: TSardValue read GetExitValue write SetExitValue;
    property HasExit: Boolean read GetHasExit write SetHasExit;
  end;

implementation

end.
