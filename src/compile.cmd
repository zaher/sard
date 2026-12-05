@echo off
setlocal
cd /d "%~dp0"
if not exist "lib\x86_64-win64" mkdir "lib\x86_64-win64"
if not exist "..\bin" mkdir "..\bin"
fpc -MObjFPC -Scghi -B -CX -O3 -Xs -XX -l -vewnhibq -vm5024 -Filib\x86_64-win64 -Fu"%~dp0" -Fu"%~dp0..\..\minilib\lib" -FUlib\x86_64-win64 -FE..\bin -osard.exe sard.lpr
if errorlevel 1 exit /b 1
endlocal