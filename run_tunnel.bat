@echo off
cd /d "%~dp0"

echo ========================================================
echo   MusicMatch Cloudflare Tunnel
echo ========================================================
echo.
echo Starting public HTTPS tunnel to http://localhost:8000...
echo.

set "CF=C:\Program Files (x86)\cloudflared\cloudflared.exe"
if not exist "%CF%" set "CF=cloudflared"

"%CF%" tunnel --url http://localhost:8000

pause
