# MusicMatch Go Backend

Lightweight HTTP/WebSocket API server (`musicmatch-backend`, Go 1.27 + SQLite). Entrypoint: `main.go` (listens on `PORT`, default `8000`, with `/health` check).

## Architecture

- **`db/`** (`db.go`): SQLite (`modernc.org/sqlite`) initialization in WAL mode, schema setup (`users`, `messages`, `stream_cache`, `user_profiles`, `swipes`, `matches`, `liked_tracks`, `playlists`, `playlist_tracks`, `chat_files`, Telegram/Discord links & tokens), and persistence helpers.
- **`models/`** (`models.go`): Shared structs (`User`, `RegisterRequest`, `LoginRequest`, `AuthResponse`, `WSMessage`, `Track`, `UserMusicProfile`).
- **`middleware/`** (`ratelimit.go`): Per-IP token-bucket `IPRateLimiter` (`registerLimiter`, `authLimiter`, `apiLimiter`) and trusted-proxy IP extraction (`TRUST_PROXY`).
- **`handlers/`**:
  - `music_cache.go`: Stream/feed/search RAM caches, singleflight deduplication, `yt-dlp` binary discovery (`init()`), `InitStreamCache`, `WarmupTrending`, `PrewarmTracks`.
  - `music_search.go`: YouTube Music (`WEB_REMIX`) & `yt-dlp` YouTube/SoundCloud search, source merging, and `MusicSearchHandler`.
  - `music_stream.go`: Audio URL extraction (`extractAudioURL*`), direct stream probing, YouTube-to-SoundCloud fallback, `audio_cache/` `.m4a` caching, and `MusicStreamURLHandler` / `MusicPrewarmHandler` / `MusicStreamProxyHandler`.
  - `music_feeds.go`: Curated feeds (`VK`, `Spotify`, `SoundCloud`, `YouTube`, mixed), MusicBrainz metadata, and track likes (`MusicRecommendationsHandler`, `MusicTrendingHandler`, `MusicMetadataHandler`, `MusicLikeHandler`, `MusicLikesHandler`).
  - `music_vk.go`: Public VK Music playlist/album HTML parser (Windows-1251 safe), SSRF-checked URL resolver (`/music/vk/resolve`), and VK chart hits (`/music/vk-hits`).
  - `auth.go`: Strict CORS origin whitelist (`ALLOWED_ORIGIN`), JWT HS256 auth (`/auth/register`, `/auth/login`, `/auth/me`, `/auth/public-key`).
  - `anti_bot.go`: Disposable email blocking, email normalization, credential validation, and honeypot checks.
  - `chat.go`: E2E WebSocket relay (`WebSocketHandler`, client hub, per-connection frame rate limit), `/chat/sync`, `/chat/users`, `/chat/status`.
  - `files.go`: Signed chat file upload/download (`/chat/upload`, `/chat/files/`).
  - `ai_bot.go`: In-chat AI MusicMatch Bot assistant (`ai-proxy` worker + playlist/playback/integration directives).
  - `matching.go`: Music-taste Jaccard matching, profiles, swipes, listen tracking, and candidates (`/matching/*`).
  - `playlists.go`: User playlists CRUD and track management (`/playlists`, `/playlists/`).
  - `telegram.go`: Telegram bot polling, `/link` account binding, inline search, and `.m4a` track delivery (`/telegram/*`).
  - `discord.go`: Discord link codes, heartbeat/voice state, playback command queue, and internal bot bridge (`/discord/*`).

## Configuration & Tests

Key env vars: `PORT` (`8000`), `DB_PATH` (`musicmatch.db`), `YTDLP_PATH`, `TRUST_PROXY`, `ALLOWED_ORIGIN`.
Tests cover `handlers/*_test.go` (`ai_bot`, `anti_bot`, `chat_security`, `discord`, `telegram`) and `stress_test.go`:

```bash
cd backend_go
go run .
go test ./...
go vet ./...
```

## Railway Deploy (`musicmatch-api`)

`backend_go/Dockerfile` builds a multi-stage Alpine image with the Go binary, `ffmpeg`, `python3`, and `yt-dlp` (`PORT=8000`, `DB_PATH=/app/data/musicmatch.db`):

```bash
cd backend_go
railway up --service musicmatch-api
```
