<!--
SPDX-FileCopyrightText: 2019-Present Christian Kußowski
SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
SPDX-FileCopyrightText: 2026 pnutowo

SPDX-License-Identifier: AGPL-3.0-or-later
-->

<img alt="FluffyChat Banner" src="https://raw.githubusercontent.com/krille-chan/fluffychat/refs/heads/main/assets/logo/img/banner.png">

# FluffyChat (Grok Edition)

**English** | [简体中文](docs/README.zh-CN.md)

A community fork of [FluffyChat](https://github.com/krille-chan/fluffychat) — the open source, nonprofit [[matrix](https://matrix.org)] client built with [Flutter](https://flutter.dev).

Built on upstream FluffyChat (`v2.11.6`), this fork remains a full standard Matrix client while adding an optional **Grok-inspired interface style** and power-user extensions. All added UI styles and integrations are optional — you can switch between the classic FluffyChat look and the Grok style at any time.

## Screenshots

### Desktop & Web (Grok Dark)

![Desktop Grok Chat](docs/screenshots/desktop_chat_dark.png)

### Mobile (Grok Dark)

<table>
  <tr>
    <td align="center"><img alt="Mobile Chat List" src="docs/screenshots/mobile_chat_list_dark.png" width="320"></td>
    <td align="center"><img alt="Mobile Chat View" src="docs/screenshots/mobile_chat_dark.png" width="320"></td>
  </tr>
</table>

### CPA Quota Dashboard (Optional)

![CPA Quota Dashboard](docs/screenshots/cpa_dashboard_desktop.png)

## What's Added

- **Switchable Grok UI Style**: Floating headers, rounded surfaces, full-width assistant cards, unified multi-select actions, refined thread/topic views, and responsive desktop/mobile Web layouts.
- **Hermes Agent Integration** *(optional)*: Multi-profile gateway management with local/remote failover, live Matrix status via SSE, quick action bar, model picker, and a structured session message viewer with collapsible tool calls, filters, and search. See the [Hermes Gateway API Contract](docs/HERMES_GATEWAY_API.md) to connect any Hermes version or compatible Matrix agent.
- **CPA Quota Dashboard** *(optional)*: Built-in quota tracking for Codex, Claude, Antigravity, Kimi, and xAI accounts, with desktop two-column layout and encrypted management key storage.
- **Multi-Endpoint Homeserver Pool**: Configure multiple homeserver URLs per account with automatic failover, per-endpoint TLS certificate pinning on native platforms, and safer startup/backup recovery flows.
- **Voice-to-Text Dictation (Android)**: Supports Android native `SpeechRecognizer` and OpenAI-compatible STT providers.
- **UnifiedPush Diagnostics (Android)**: Element-inspired 6-step diagnostic screen under *Extensions* covering permissions, distributor/endpoint status, push gateway checks, homeserver pusher sync, end-to-end loopback tests, and masked report export.
- **Web & LAN Improvements**: Clipboard fallback over LAN HTTP, persistent Web credential encryption, and compact/desktop layout refinements.

## Upstream FluffyChat Features

- End-to-end encryption, encrypted chat backup, emoji verification & cross-signing
- Direct chats, group chats, Spaces, threads, polls, voice messages & Matrix RTC calls
- Custom emotes & stickers, UnifiedPush notifications, Material You theming

## Building from Source

1. Install [Flutter](https://flutter.dev) (version pinned in `.fvmrc`, currently `3.47.9`) and [Rust](https://www.rust-lang.org/tools/install).
2. Fetch dependencies and generate localizations:
   ```sh
   flutter pub get
   flutter gen-l10n
   ```
3. Build for your target platform:
   - **Web**:
     ```sh
     ./scripts/prepare-web.sh # Install Vodozemac WASM bindings (once)
     flutter build web --release
     ```
     Or on Windows PowerShell: `.\scripts\build_and_backup_web.ps1`
   - **Android (ARM64 Release)**:
     Configure signing credentials in `android/key.properties` (gitignored), then run:
     ```sh
     flutter build apk --release --target-platform android-arm64
     ```
     Or on Windows PowerShell: `.\scripts\build_and_backup_apk.ps1`
     - Optional environment variables `FLUFFYCHAT_BACKUP_DIR` and `FLUFFYCHAT_FALLBACK_BACKUP_DIR` archive build outputs automatically.
     - Android uses `chat.fluffy.fluffychat.nutuwu` as its `applicationId` to allow side-by-side installation with official FluffyChat (editable in `android/app/build.gradle.kts` and `lib/config/app_config.dart`).

## Upstream & Credits

- [FluffyChat Website](https://fluffychat.im) · [Upstream Repository](https://github.com/krille-chan/fluffychat) · [Weblate Translations](https://hosted.weblate.org/projects/fluffychat/) · [Support Upstream on Liberapay](https://de.liberapay.com/KrilleChritzelius)
- Created by [Christian Kußowski (krille-chan)](https://github.com/krille-chan) and all [FluffyChat contributors](https://github.com/krille-chan/fluffychat/graphs/contributors).
- Logo & banner by [Fabiyamada](https://github.com/fabiyamada); emoji translations by the Matrix Foundation (Apache 2.0).

## License

Licensed under [AGPL-3.0-or-later](LICENSE), following upstream FluffyChat.
