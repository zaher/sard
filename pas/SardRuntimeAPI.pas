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
  public
    function NewValue: TSardValue; virtual; abstract;
    function NewScope(Parent: TSardValue): TSardValue; virtual; abstract;
    function FindVariable(Scope: TSardValue; const Name: string; out Owner: TSardValue): TSardValue; virtual; abstract;
    function EvalExpression(Node: TASTNode; Scope: TSardValue): TSardValue; virtual; abstract;
    function EvalStatements(Node: TASTNode; Scope: TSardValue): TSardValue; virtual; abstract;
    function EvalCall(Node: TASTNode; Scope: TSardValue): TSardValue; virtual; abstract;
    function EvalAssign(Node: TASTNode; Scope: TSardValue): TSardValue; virtual; abstract;
    function ExecuteBlock(Body: TASTNode; Scope: TSardValue): TSardValue; virtual; abstract;
    function CoerceValue(Value: TSardValue; const TargetType: string): TSardValue; virtual; abstract;
    function IsTruthy(Value: TSardValue): Boolean; virtual; abstract;

    property Root: TSardValue read GetRoot;
    property NoAutoCall: Boolean read GetNoAutoCall write SetNoAutoCall;
    property BreakDepth: Integer read GetBreakDepth write SetBreakDepth;
    property ContinueDepth: Integer read GetContinueDepth write SetContinueDepth;
    property ReturnValue: TSardValue read GetReturnValue write SetReturnValue;
    property HasReturn: Boolean read GetHasReturn write SetHasReturn;
    property ExitValue: TSardValue read GetExitValue write SetExitValue;
    property HasExit: Boolean read GetHasExit write SetHasExit;
  end;

implementation

end.
