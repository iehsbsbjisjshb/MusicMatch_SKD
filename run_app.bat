@echo off
chcp 65001 >nul
cd /d "%~dp0"
set "PATH=%PATH%;C:\src\flutter\bin"

echo ========================================================
echo   MusicMatch Flutter Web (Edge)
echo ========================================================
echo.
echo Запуск приложения в браузере Edge...
echo Нажмите R для перезагрузки или Q для выхода.
echo.

flutter run -d edge

pause
