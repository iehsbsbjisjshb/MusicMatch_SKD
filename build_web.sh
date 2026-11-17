#!/bin/bash
set -e

echo "=== Установка Flutter SDK для Cloudflare Pages ==="
if [ ! -d "_flutter" ]; then
  git clone https://github.com/flutter/flutter.git --depth 1 -b stable _flutter
fi

export PATH="$PATH:$(pwd)/_flutter/bin"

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

echo "=== Сборка завершена успешно! ==="
