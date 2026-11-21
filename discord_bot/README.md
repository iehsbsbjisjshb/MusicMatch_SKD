# MusicMatch Discord Bot (`discord_bot/`)

Autonomous Node.js (v22+) voice & slash-command service for Discord (`@discordjs/voice` + DAVE E2EE + `ffmpeg`). Deployed independently to Railway (`discord-bot`).

## Module Layout
- `src/index.js` — Discord client bootstrap, `/health` HTTP server (`:8090`), global slash-command registration, startup branding/emoji sync.
- `src/commands.js` — 22 slash commands (`/play`, `/search`, `/trending`, `/skip`, `/previous`, `/pause`, `/resume`, `/stop`, `/join`, `/leave`, `/queue`, `/nowplaying`, `/volume`, `/loop`, `/shuffle`, `/remove`, `/clear`, `/link`, `/unlink`, `/likes`, `/playlist`, `/help`) + button & select-menu router.
- `src/voiceEngine.js` — Per-guild voice connection, `ffmpeg` PCM pipeline, queue auto-advance, failure recovery, active card tracking (`registerPlayerMessage`), 6s live progress bar refresh, and voice-channel presence map.
- `src/embeds.js` — Now Playing embed card (`buildNowPlayingEmbed`), 2-row control buttons (`buildPlayerControls`), queue pagination, search/playlist pickers, help card.
- `src/iconSync.js` — Syncs 13 PNG icons from `assets/icons/` to Discord Application Emojis and sets `assets/bot_avatar.png` + bot username when unset.
- `src/bridge.js` — Long-poll & heartbeat client talking to `backend_go` (`/api/discord/internal/*`) for site ↔ Discord control.
- `src/queueManager.js` — `GuildQueue` and `QueueRegistry` state (loop modes, history, elapsed playback timer, volume).
- `src/musicApi.js` — URL parsers (YouTube/Spotify/SoundCloud), metadata search/trending & stream URL builder against `MUSICMATCH_API_URL`.
- `src/config.js` — Env loader (`DISCORD_BOT_TOKEN`, `MUSICMATCH_API_URL`, `DISCORD_INTERNAL_SECRET`, `APP_PUBLIC_URL`, `PORT`).
- `scripts/generate_icons.mjs` — Pure-Node generator for `assets/icons/*.png` and `assets/bot_avatar.png`.
- `test/*.test.js` — Node built-in test suite (`node --test`).

## Environment Variables
`DISCORD_BOT_TOKEN`, `MUSICMATCH_API_URL`, `DISCORD_INTERNAL_SECRET`, `APP_PUBLIC_URL`, `PORT` (default `8090`).

## Local Verification & Deploy
```powershell
cd discord_bot
npm run check   # Syntax check all src/*.js modules
npm test        # Run all unit tests
railway up --detach --project e4b4e856-7a3b-4926-8b28-53457e50da2d --environment 1b685305-466f-44c8-85fa-4a853ef2b938 --service 7ac031fb-bd6d-42ef-99cc-d5237e745384
```
