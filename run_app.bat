@echo off
cd /d "%~dp0"
set "PATH=%PATH%;C:\src\flutter\bin"

echo ========================================================
echo   MusicMatch Flutter Web (Edge)
echo ========================================================
echo.
echo Launching MusicMatch in Edge browser...
echo Press R in this console to hot-reload, Q to quit.
echo.

flutter run -d edge

pause
