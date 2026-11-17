@echo off
chcp 65001 >nul
echo ========================================================
echo   MusicMatch Cloudflare Tunnel (HTTPS + WSS)
echo ========================================================
echo.
echo Запуск публичного туннеля для Go сервера (localhost:8000)...
echo.

set "CF=C:\Program Files (x86)\cloudflared\cloudflared.exe"
if not exist "%CF%" set "CF=cloudflared"

echo Скопируйте ссылку вида https://xxxx.trycloudflare.com
echo и вставьте её в приложении (кнопка входа -> значок сети).
echo.

"%CF%" tunnel --url http://localhost:8000

pause
