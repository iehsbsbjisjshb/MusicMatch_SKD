#!/bin/bash
set -e

echo "=== Установка Flutter SDK для Cloudflare ==="
if [ ! -d "_flutter" ]; then
  git clone https://github.com/flutter/flutter.git --depth 1 -b stable _flutter
fi

export PATH="$PATH:$(pwd)/_flutter/bin"

echo "=== Проверка папок ассетов ==="
mkdir -p assets/images assets/animations

echo "=== Версия Flutter ==="
flutter --version

echo "=== Получение зависимостей ==="
flutter pub get

echo "=== Сборка Flutter Web ==="
if [ -n "$API_URL" ]; then
  echo "Используется API_URL: $API_URL"
  flutter build web --release --no-tree-shake-icons --dart-define=API_URL="$API_URL"
else
  flutter build web --release --no-tree-shake-icons
fi

# Подготовка SPA fallback для Cloudflare Pages и Workers
cp build/web/index.html build/web/404.html
cp build/web/index.html build/web/200.html
rm -f build/web/_redirects

echo "=== Сборка build/web завершена успешно! ==="
