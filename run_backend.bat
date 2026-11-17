@echo off
chcp 65001 >nul
cd /d "%~dp0backend_go"

echo ========================================================
echo   MusicMatch Backend (High-Performance Go Server)
echo ========================================================
echo.

if exist server.exe (
    echo Запуск server.exe...
    server.exe
) else (
    echo Сборка и запуск Go сервера...
    go run .
)

pause
