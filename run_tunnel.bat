@echo off
cd /d "%~dp0"

echo ========================================================
echo   MusicMatch Cloudflare Tunnel + Auto-Discovery
echo ========================================================
echo.
echo Starting public HTTPS tunnel to http://localhost:8000...
echo When the tunnel URL is generated, web/server_config.json
echo will be updated automatically (and deployed to Cloudflare
echo if npx wrangler is logged in).
echo.

powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\start_tunnel.ps1"

pause
