@echo off
cd /d "%~dp0backend_go"

echo ========================================================
echo   MusicMatch Go Backend (:8000)
echo ========================================================
echo.

if exist server.exe (
    echo Starting server.exe...
    server.exe
) else (
    echo Building and starting Go backend...
    go run .
)

pause
