# MusicMatch Flutter App (`lib/` & `web/` & `android/`)

Single Flutter client codebase compiled for **Web** (Cloudflare Workers) and **Android APK**, organized into shared `core/` primitives and isolated `features/`.

## Module Layout
- `lib/main.dart` — App entry point, Riverpod `ProviderScope`, audio service initialization.
- `lib/core/`:
  - `domain/` — Core `Track` and `User` models.
  - `presentation/` — Theme, liquid-glass cards, animations, navigation scaffold, `user_provider`.
  - `router/` — GoRouter / navigation routes (`app_router.dart`).
  - `services/` — API config (`api_config.dart`), auth, music streaming, E2EE, Telegram, and Discord integration (`discord_service.dart` + `discord/discord_models.dart`, `discord/discord_link_dialog.dart`).
  - `utils/` — Platform web/native action adapters.
- `lib/features/`:
  - `auth/` — Login & registration screens.
  - `player/` — Home feed (`home_screen.dart` + `widgets/home_source_selector.dart`, `widgets/home_track_carousel.dart`), search, full-screen player, track action sheets.
  - `playlists/` — Liked & custom playlists (`playlists_screen.dart` + `widgets/playlist_sheets.dart`, `widgets/playlist_detail_sheets.dart`, `widgets/playlist_track_picker.dart`).
  - `discover/` — Music Tinder matching (`discover_screen.dart` + `widgets/tinder_profile_card.dart`, `widgets/tinder_profile_editor_sheet.dart`) + received likes sheet.
  - `chat/` — WebSocket E2EE chat & AI Bot (`chat_screen.dart` + `widgets/message_bubble.dart`, `widgets/chat_input_bar.dart`; `chat_rich_widgets.dart` + `widgets/peer_profile_sheet.dart`, `widgets/chat_track_picker_sheet.dart`, `widgets/encrypted_chat_image.dart`).
  - `profile/` — User profile, Telegram & Discord link/voice controls (`profile_screen.dart` + `widgets/profile_discord_controller.dart`).

## Pattern for Large UI Files
Heavy screens use Dart `part` / `part of` directives into `widgets/` (or `discord/`) subdirectories so callers keep a single parent import while each UI concern lives in a small, readable file.

## Local Verification & Build
```powershell
flutter analyze
flutter test
flutter build web --release
flutter build apk --release
```
