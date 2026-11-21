# MusicMatch Monorepo — Карта модулей

Единый репозиторий, разделённый на независимые модули с понятными границами. При задаче по конкретному модулю достаточно открыть **этот файл** и **`README.md` нужной папки**.

## 1. Модули проекта

| Модуль | Папка | Паспорт | Деплой / Сборка |
| :--- | :--- | :--- | :--- |
| **Go Backend API** | `backend_go/` | [backend_go/README.md](backend_go/README.md) | Railway (`musicmatch-api`) |
| **Discord Voice Bot** | `discord_bot/` | [discord_bot/README.md](discord_bot/README.md) | Railway (`discord-bot`) |
| **Flutter Client (Web + APK)** | `lib/`, `web/`, `android/` | [lib/README.md](lib/README.md) | Cloudflare Workers / Android APK |
| **Security Audit Docs** | [SECURITY_AUDIT_REPORT.md](SECURITY_AUDIT_REPORT.md) | — | Отчёт аудита безопасности |

---

## 2. Зоны ответственности по папкам

### `backend_go/` — Go 1.27 HTTP/WebSocket API + SQLite
- `handlers/music_cache.go` — кэш стримов и ленты, `InitStreamCache`, `WarmupTrending`, `PrewarmTracks`.
- `handlers/music_search.go` — поиск YouTube/SoundCloud и `/music/search`.
- `handlers/music_stream.go` — извлечение аудио, SoundCloud-фолбэк (anti-DRM), `/music/stream/*` прокси и кэш файлов.
- `handlers/music_feeds.go` — рекомендации, чарты, лайки и метаданные.
- `handlers/music_vk.go` — публичный парсер VK Музыки (`Windows-1251`), чарт `/music/vk-hits` и резолвер ссылок `/music/vk/resolve`.
- `handlers/discord.go`, `telegram.go`, `chat.go`, `ai_bot.go`, `playlists.go`, `matching.go`, `auth.go`.

### `discord_bot/` — Node.js 22 Discord Voice + Bridge
- `src/index.js`, `commands.js` (22 slash-команды и кнопки), `voiceEngine.js` (DAVE E2EE + `ffmpeg` + живой прогресс-бар), `embeds.js`, `iconSync.js` (13 SVG/PNG-иконок и брендинг), `bridge.js` (синхронизация с сайтом).

### `lib/` — Flutter клиент (`core/` + `features/`)
- `lib/core/services/discord_service.dart` (+ `discord/discord_models.dart`, `discord/discord_link_dialog.dart`)
- `lib/features/player/presentation/home_screen.dart` (+ `widgets/home_source_selector.dart`, `widgets/home_track_carousel.dart`)
- `lib/features/playlists/presentation/playlists_screen.dart` (+ `widgets/playlist_sheets.dart`, `widgets/playlist_detail_sheets.dart`, `widgets/playlist_track_picker.dart`)
- `lib/features/discover/presentation/discover_screen.dart` (+ `widgets/tinder_profile_card.dart`, `widgets/tinder_profile_editor_sheet.dart`)
- `lib/features/chat/presentation/chat_screen.dart` (+ `widgets/message_bubble.dart`, `widgets/chat_input_bar.dart`)
- `lib/features/chat/presentation/chat_rich_widgets.dart` (+ `widgets/peer_profile_sheet.dart`, `widgets/chat_track_picker_sheet.dart`, `widgets/encrypted_chat_image.dart`)
- `lib/features/profile/presentation/profile_screen.dart` (+ `widgets/profile_discord_controller.dart`)

---

## 3. Команды проверки по модулям

```powershell
# Go Backend
cd backend_go; go test ./...

# Discord Bot
cd discord_bot; npm run check; npm test

# Flutter (Web + Android)
flutter analyze
flutter test
```

## 4. Production Сервисы (Railway Project `e4b4e856-7a3b-4926-8b28-53457e50da2d`)
- **`musicmatch-api`** (`249db2a2-da15-4f75-b0f2-7e4af65c5b8e`) → `https://musicmatch-api-production.up.railway.app`
- **`discord-bot`** (`7ac031fb-bd6d-42ef-99cc-d5237e745384`)
