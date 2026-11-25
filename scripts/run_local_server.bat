@echo off
chcp 65001 >nul
title MusicMatch Local Server + Telegram Bot

echo ========================================================
echo   MusicMatch - Запуск бэкенда и Telegram-бота на ПК
echo ========================================================
echo.
echo [!] Убедитесь, что в PATH установлены: go, yt-dlp, ffmpeg
echo [!] Не запускайте один и тот же TELEGRAM_BOT_TOKEN
echo     одновременно на Railway и на этом ПК!
echo.

REM === НАСТРОЙКИ (раскомментируйте и укажите свои значения) ===
REM set TELEGRAM_BOT_TOKEN=123456:ABC-DEF...
REM set YT_DLP_PROXY=socks5://127.0.0.1:10808
REM set TELEGRAM_API_BASE_URL=http://127.0.0.1:8081
REM set PORT=8080

if "%TELEGRAM_BOT_TOKEN%"=="" (
    echo [!] Переменная TELEGRAM_BOT_TOKEN не задана.
    set /p TELEGRAM_BOT_TOKEN=Введите TELEGRAM_BOT_TOKEN (или Enter для запуска без бота): 
)

cd /d "%~dp0..\backend_go"
echo.
echo Запуск Go-сервера из %CD% ...
go run .
pause
