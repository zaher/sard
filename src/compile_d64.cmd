@echo off
rem Build sard.exe with the Delphi Win64 compiler (dcc64, Release-like switches).
rem Output: bin\Win64\Release\sard.exe
call "C:\Program Files (x86)\Embarcadero\Studio\37.0\bin\rsvars.bat"
cd /d "%~dp0"
if not exist Win64\Release mkdir Win64\Release
if not exist ..\bin\Win64\Release mkdir ..\bin\Win64\Release
dcc64 -Q -CC -B --codepage:65001 -NSSystem;Vcl;Winapi -$C- -$D- -$L- -$Y- -$O+ -$R- -$Q- -U..\..\minilib\lib -NUWin64\Release -E..\bin\Win64\Release sard.dpr
