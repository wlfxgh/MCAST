# Changelog

[简体中文](CHANGELOG.md) | English

All notable changes to MCAST are documented in this file, loosely following [Keep a Changelog](https://keepachangelog.com/en/1.1.0/).

## [0.3.0] - 2026-12-29

### Added

- **Three Independent Connection Modes (Direct / LAN / Hotspot)**: Added stateless UDP LAN discovery and handshake protocol (`MCL1`, port `27301`) plus multi-NIC `0.0.0.0` session binding. Both clients support manual, persistent switching across all three modes while sharing Noise encryption, SPAKE2 6-digit pairing, zero-copy video/audio, remote control, clipboard sync, and encrypted file transfer.
- **LAN Mode (Same Network)**: Fast same-subnet discovery with manual IPv4 fallback. PC automatically filters VMware / Hyper-V virtual adapters and shows copyable local IPs; Android includes a built-in IPv4 numeric + dot touch keypad (independent of system IME, with live validity badge and long-press clear).
- **Hotspot Mode (Self-Hosted Hotspot LAN)**: PC supports one-click Windows Mobile Hotspot toggling (`NetworkOperatorTetheringManager` with offline Wi-Fi Direct Legacy SoftAP fallback, adopts pre-existing system hotspots without stopping them on exit, syncs every 2 s) and shows copyable SSID / password / IP. Android supports `LocalOnlyHotspot` and joining a PC hotspot.
- **PC Close-to-Tray**: Added a **Close Button** preference (`Exit App` / `To Tray`) using native Win32 `Shell_NotifyIconW` with click/double-click restore, context menu (`Show Window` / `Exit MCAST`), `TaskbarCreated` recovery, clean icon removal on exit, and auto-restore when a phone pairs or connects.
- **Dark Mode & Theme Switching**: Added cool-tech whitepaper (light) and blueprint obsidian (dark) palettes with live persistent `Light / Dark / Auto` switching on both PC (Settings popover) and Android (open **Device & Permissions** card syncing system bar icon brightness).

### Improved

- Trusted paired PCs are prioritized during LAN discovery; Android adds a 5 s failed-peer cooldown and instant no-LAN feedback. Eliminated the initial status flash during manual IP connect. Top ticker shows link band in LAN/Hotspot modes (e.g., `LAN · 5G` / `Hotspot · 2.4G`).
- Removed the top-left decorative black bar from both covers and adjusted the PC idle mode switcher position so it does not overlap the monitor illustration.

### Note

- Android release APKs are currently debug-signed; future formal distributions will migrate to a dedicated release keystore.

## [0.2.0] - 2026-12-29

### Added

- **Dynamic Casting Resolution**: Switch live between Native / 1080p / 720p / 540p with persistence and unchanged PC frame aspect ratio.
- **Encrypted Bidirectional File Transfer**: Low-priority streaming file transfer protocol (SACK retransmission, SHA-256 verification, filename sanitization, video-first throttling); PC drag-and-drop, file picker, and progress popover; Android picker saving incoming files to `Download/MCAST`.
- **Phone Wi-Fi Band Awareness & Smart DBS Switching**: Detects dual-5 GHz / dual-2.4 GHz / mixed-band conflicts, adds an **Auto Switch Band** setting, monitors frame pacing jitter over 10 s windows, and displays phone Wi-Fi band and topology in Link Info.
- **Minimal About Entry**: Added About views on both PC and Android displaying only the version number and a **Releases** button.

### Improved

- Replaced icon set with 25 crisp `24×24` Lucide vector SVGs tinted via `ColorMapper`; aligned the detached floating toolbar to the full main window height.
- Converted the PC top telemetry strip into an auto-scrolling ticker (pauses on hover, scrollable with mouse wheel).
- Upgraded PC output to triple-buffered DXGI shared textures with `timeBeginPeriod(1)`, enabled lightweight `FEC=1` above `0.2%` loss, tightened NACK pacing and 15 s keyframe interval, and added Frame P95 and GPU decode time telemetry.

### Fixed

- Fixed the PC window extending below the taskbar when entering streaming and fixed the band-switch banner squeezing the bottom navigation bar.
- Fixed toolbar hover tooltips clipping outside the `52 px` floating window.
- Fixed Android `CastService` state reuse and stalled Wi-Fi Direct invites during rapid reconnects.
- Extended the wait window for system Wi-Fi Direct invitation prompts during band switching while ignoring early sticky broadcasts.

### Note

- Android release APKs are currently debug-signed; future formal distributions will migrate to a dedicated release keystore.

## [0.1.1] - 2026-12-29

### Fixed

- **Android (`mobile/`)**:
  - Fixed blank/missing soft keyboards on certain ROMs/IMEs (e.g., FlymeOS + WeType) preventing entry of the 6-digit pairing code by replacing system IME input with a built-in 6-slot code display and 3×4 touch keypad (haptic feedback, backspace, tap/long-press clear, cancel, and gated **Verify Code** button).
  - Unified the mobile root layout under `CustomScrollView` + `SliverFillRemaining` so viewport changes do not unmount pairing state.

## [0.1.0] - 2026-12-29

### Added

- **Core Engine (`core/`)**:
  - Custom low-latency UDP transport, reliable control channel, and `Noise_NN_25519_ChaChaPoly_SHA256` encryption.
  - SPAKE2 one-time 6-digit pairing, symmetric `PairID` binding, and P-256 identity signatures.
  - Rotating privacy BLE `PairHint` and multi-device candidate ranking with cooldown backoff.
  - Video packet NACK retransmission, systematic `GF(2⁸)` Reed-Solomon FEC, and adaptive bitrate/frame-rate control.
  - 48 kHz stereo 5 ms PCM16 audio streaming with silence suppression, jitter reordering, and single-packet NACK.
- **Windows Client (`pc/`)**:
  - CNG identity keystore (`MCAST-identity`), `MCP1` trust store, and `%LOCALAPPDATA%\MCAST\settings.ini` persistence.
  - BLE scanning, passive fallback-abort beacon monitoring, and Wi-Fi Direct Group Owner hosting.
  - D3D11 + Media Foundation low-latency H.264 decoding with double-buffered DXGI shared GPU textures.
  - WASAPI shared-mode adaptive audio playback and background bidirectional clipboard sync.
  - Frameless sharp-cornered main frame, detached floating toolbar, bottom Android navigation keys (swappable Back/Recents), real-time top telemetry strip, and Link Info / Settings popovers.
  - Default `440×620` idle window that scales proportionally to the phone resolution inside the work area while streaming.
- **Android Client (`mobile/`)**:
  - Package `com.mine.mcast` (`minSdk 33` / `targetSdk 35` / `compileSdk 36`, `arm64-v8a`).
  - `MediaProjection` + `MediaCodec` hardware H.264 capture and `AudioPlaybackCapture` audio streaming.
  - Wi-Fi Direct linking, 2.4 GHz fallback autonomous group creation, BLE advertise/abort beacons, Accessibility input injection, and clipboard sync.
  - Two-stage whitepaper mobile UI with full-bleed animated cover above and open controls below.
- **Visuals & Installer (`shared/`, `installer/`)**:
  - Cool-tech whitepaper design system with separate PC monitor and mobile phone icons and crisp outlined vector icons.
  - Inno Setup single-file Windows installer (`MCAST-0.1.0-windows-x64-setup.exe`), portable archive (`MCAST-0.1.0-windows-x64.zip`), and `install.ps1` / `uninstall.ps1`; preserves identity keys on upgrade and deletes CNG keys plus local data on uninstall.

### Note

- `0.1.0` is the initial public preview; Android release APKs are currently debug-signed and will move to a dedicated release keystore in future formal builds.
