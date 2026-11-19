@echo off
cd /d "%~dp0"
set "PATH=%PATH%;C:\src\flutter\bin"

echo ========================================================
echo   MusicMatch Flutter Web (Launching in Chrome)
echo ========================================================
echo.
echo Launching Flutter in Chrome...
echo Note: Flutter does not officially support direct 'firefox' target in 'flutter run'.
echo Please copy the localhost URL from the output below and paste it into Firefox.
echo.

flutter run -d chrome
pause
