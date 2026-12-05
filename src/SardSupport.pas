unit SardSupport;

{ Small cross-unit support helpers shared by the interpreter units.

  This unit exists so the interpreter has no dependency outside src/:
  the former mnUtils sibling-checkout dependency (D:\lab\pascal\minilib)
  is gone, and only the two helpers Sard actually used are kept here.
  The code stays Delphi-compatible: the FPC-only branches are guarded. }

{$ifdef FPC}
{$mode delphi}{$H+}
{$endif}

interface

uses
  Classes, SysUtils
  {$ifdef FPC}
  , Character
  {$endif};

{ Load a Sard source file as raw text.

  Under FPC the string type is a UTF-8 byte string, so the file's bytes are
  read verbatim: TStringList.LoadFromFile would detect a UTF-8 BOM and
  re-encode the content through the system ANSI code page, corrupting
  non-ASCII text (and leaving a '?' where the BOM was). Under Delphi the
  string type is Unicode and TStringList.LoadFromFile already decodes
  BOM-marked UTF-8 correctly, so it is kept. }
function LoadSourceFile(const FileName: string): string;

{ Read one line from standard input as raw bytes, without the trailing
  line break; returns False at end of input.

  ReadLn into a string runs the bytes through FPC's codepage conversion
  on Windows and corrupts UTF-8 text (non-ASCII bytes become '?'), so
  under FPC the line is read character by character. Under Delphi the
  string type is Unicode and plain ReadLn is correct. }
function ReadInputLine(var S: string): Boolean;

{ Fold S to lowercase.

  Under FPC the string type is a UTF-8 byte string, so non-ASCII text is
  folded through Unicode (UTF8Decode -> UnicodeLowerCase -> UTF8Encode);
  ASCII-only text takes the fast LowerCase path. Under Delphi the string
  type is already Unicode, so LowerCase is enough. }
function Lower(const S: string): string;

implementation

function LoadSourceFile(const FileName: string): string;
{$ifdef FPC}
var
  MS: TMemoryStream;
{$else}
var
  SL: TStringList;
{$endif}
begin
  {$ifdef FPC}
  MS := TMemoryStream.Create;
  try
    MS.LoadFromFile(FileName);
    SetLength(Result, MS.Size);
    if MS.Size > 0 then
      Move(MS.Memory^, Result[1], MS.Size);
  finally
    MS.Free;
  end;
  {$else}
  SL := TStringList.Create;
  try
    SL.LoadFromFile(FileName);
    Result := SL.Text;
  finally
    SL.Free;
  end;
  {$endif}
end;

function ReadInputLine(var S: string): Boolean;
{$ifdef FPC}
var
  C: Char;
{$endif}
begin
  {$ifdef FPC}
  S := '';
  if EOF(Input) then
    Exit(False);
  while not EOF(Input) do
  begin
    Read(C);
    if C = #10 then
      Break;
    S := S + C;
  end;
  { strip the carriage return of a CRLF line, like ReadLn does }
  if (Length(S) > 0) and (S[Length(S)] = #13) then
    Delete(S, Length(S), 1);
  Result := True;
  {$else}
  S := '';
  if EOF(Input) then
    Exit(False);
  ReadLn(S);
  Result := True;
  {$endif}
end;

function Lower(const S: string): string;
{$ifdef FPC}
var
  i: Integer;
{$endif}
begin
  {$ifdef FPC}
  for i := 1 to Length(S) do
    if Ord(S[i]) > 127 then
    begin
      Result := string(UTF8Encode(UnicodeLowerCase(UTF8Decode(S))));
      Exit;
    end;
  Result := LowerCase(S);
  {$else}
  Result := LowerCase(S);
  {$endif}
end;

end.