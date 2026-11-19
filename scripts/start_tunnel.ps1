# ============================================================
# Автоматический запуск Cloudflare Tunnel с обновлением server_config.json
# ============================================================

$ErrorActionPreference = "Continue"
$RootDir = Split-Path -Parent $PSScriptRoot
Set-Location $RootDir

$cfCandidates = @(
    "C:\Program Files (x86)\cloudflared\cloudflared.exe",
    "C:\Program Files\cloudflared\cloudflared.exe",
    "cloudflared"
)
$cfPath = "cloudflared"
foreach ($c in $cfCandidates) {
    if (Test-Path $c) {
        $cfPath = $c
        break
    }
}

$logFile = Join-Path $RootDir "tunnel_runtime.log"
if (Test-Path $logFile) { Remove-Item $logFile -Force }

Write-Host "[Tunnel] Запуск $cfPath tunnel --url http://localhost:8000 ..." -ForegroundColor Cyan

$proc = Start-Process -FilePath $cfPath -ArgumentList "tunnel", "--edge-ip-version", "4", "--retries", "10", "--url", "http://127.0.0.1:8000", "--logfile", $logFile -NoNewWindow -PassThru

$discoveredUrl = $null
for ($i = 0; $i -lt 40; $i++) {
    Start-Sleep -Milliseconds 500
    if (Test-Path $logFile) {
        $content = Get-Content $logFile -Raw -ErrorAction SilentlyContinue
        if ($content -match "(https://[a-zA-Z0-9-]+\.trycloudflare\.com)") {
            $discoveredUrl = $Matches[1]
            break
        }
    }
}

if ($discoveredUrl) {
    Write-Host ""
    Write-Host "========================================================" -ForegroundColor Green
    Write-Host "  Активный адрес бэкенда: $discoveredUrl" -ForegroundColor Green
    Write-Host "========================================================" -ForegroundColor Green

    $jsonPayload = @{
        api_url    = $discoveredUrl
        updated_at = (Get-Date).ToUniversalTime().ToString("yyyy-MM-ddTHH:mm:ssZ")
    } | ConvertTo-Json

    $webConfig = Join-Path $RootDir "web\server_config.json"
    Set-Content -Path $webConfig -Value $jsonPayload -Encoding UTF8
    Write-Host "[Config] Обновлен файл: $webConfig" -ForegroundColor Yellow

    $buildWebDir = Join-Path $RootDir "build\web"
    if (Test-Path $buildWebDir) {
        $buildConfig = Join-Path $buildWebDir "server_config.json"
        Set-Content -Path $buildConfig -Value $jsonPayload -Encoding UTF8
        Write-Host "[Config] Обновлен файл: $buildConfig" -ForegroundColor Yellow

        if (Get-Command "npx" -ErrorAction SilentlyContinue) {
            Write-Host "[Cloudflare] Публикация нового адреса на musicmatch.gribocekgrib810.workers.dev (без пересборки Flutter)..." -ForegroundColor Cyan
            npx wrangler deploy
        }
    }

    Write-Host ""
    Write-Host "Постоянная ссылка: https://musicmatch.gribocekgrib810.workers.dev/" -ForegroundColor Green
    Write-Host "Прямая ссылка с параметром: https://musicmatch.gribocekgrib810.workers.dev/?server=$discoveredUrl#/home" -ForegroundColor Cyan
    Write-Host ""
} else {
    Write-Host "[WARN] Не удалось автоматически прочитать URL из лога. Проверьте вывод cloudflared." -ForegroundColor Yellow
}

Wait-Process -Id $proc.Id
