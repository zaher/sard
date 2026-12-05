@echo off
setlocal
cd /d "%~dp0"
if not exist "lib" mkdir "lib"
fpc -MObjFPC -Scghi -B -CX -O3 -Xs -XX -l -vewnhibq -Fu..\src -FUlib -FE. -oembed_demo.exe embed_demo.lpr
if errorlevel 1 exit /b 1
endlocal