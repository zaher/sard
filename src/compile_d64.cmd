@echo off
setlocal
rem Build sard.exe with the Delphi Win64 compiler (dcc64, Release-like switches).
rem Output: bin\Win64\Release\sard.exe
rem
rem Toolchain lookup order:
rem   1. SARD_RSVARS  (explicit path to rsvars.bat)
rem   2. BDS          (Embarcadero Studio install directory)
rem   3. Newest Embarcadero Studio found under Program Files

set "RSVARS="
if defined SARD_RSVARS if exist "%SARD_RSVARS%" set "RSVARS=%SARD_RSVARS%"
if not defined RSVARS if defined BDS if exist "%BDS%\bin\rsvars.bat" set "RSVARS=%BDS%\bin\rsvars.bat"
if not defined RSVARS call :find_rsvars "%ProgramFiles(x86)%"
if not defined RSVARS call :find_rsvars "%ProgramFiles%"
if not defined RSVARS (
    echo ERROR: rsvars.bat not found.
    echo Set BDS or SARD_RSVARS to your Embarcadero Studio installation.
    exit /b 1
)

call "%RSVARS%"
if errorlevel 1 exit /b 1

cd /d "%~dp0"
if not exist Win64\Release mkdir Win64\Release
if not exist ..\bin\Win64\Release mkdir ..\bin\Win64\Release
dcc64 -Q -CC -B --codepage:65001 -NSSystem;Vcl;Winapi -$C- -$D- -$L- -$Y- -$O+ -$R- -$Q- -U..\..\minilib\lib -NUWin64\Release -E..\bin\Win64\Release sard.dpr
if errorlevel 1 exit /b 1

endlocal
exit /b 0

:find_rsvars
for /d %%D in ("%~1\Embarcadero\Studio\*") do if exist "%%~fD\bin\rsvars.bat" set "RSVARS=%%~fD\bin\rsvars.bat"
exit /b 0
