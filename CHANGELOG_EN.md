# Changelog

[简体中文](CHANGELOG.md) | English

All notable changes to MCAST are documented in this file, loosely following [Keep a Changelog](https://keepachangelog.com/en/1.1.0/).

## [0.3.7] - 2027-01-02

### Fixed

- **Blurry Control Borders (PC & Android)**: Added `McastBorder.px` to snap hairline borders to integer physical pixels across 125% / 150% / 175% DPI scaling; moved borders on clipped containers to `foregroundDecoration` (using `Clip.hardEdge` on sharp outer frames) so child fills no longer bleed over borders; inset `ChamferPanel` and `McastLogo` strokes; replaced `FittedBox` scaling on maximized/fullscreen PC popovers with `maxHeight` scrolling and snapped idle eyebrow/headline heights to integer pixels.
- **PC Single-Instance Enforcement**: Added a per-user named mutex so `mcast_pc.exe` cannot launch duplicate processes; relaunching activates the existing window (restoring from tray or minimized state) and exits cleanly.

## [0.3.6] - 2026-12-31

### Added

- **In-App Update Confirmation, Progress Download & Guided Install (PC & Android)**: When manually checking for updates finds a newer GitHub Release, a modal dialog displays version comparison, asset filename/size, and release notes (no automatic popup on launch). Added a zero-dependency HTTPS streaming downloader supporting redirects, `.part` atomic replacement, Windows system HTTP/HTTPS proxy detection, live progress/percentage, and cancellation. After download, Windows launches the setup `.exe` (with **Show in Folder**), Android guides `REQUEST_INSTALL_PACKAGES` permission and launches the APK installer via `FileProvider` (resuming automatically on return), and failures offer **Retry** or **Open in Browser**.

## [0.3.5] - 2026-12-31

### Added

- **PC Drag-to-Resize, Maximize, Fullscreen, Remember & Reset Window Size**: Added 7-edge/corner drag-to-resize in normal mode (aspect-ratio locked while casting, free resize while idle); added a title-bar maximize/restore button and double-click toggle; added toolbar **Fullscreen** (`F11` / `Alt+Enter` toggle, `Esc` exit, borderless immersive view with edge-hover floating top bar and right toolbar) and **Reset Size** buttons; added a **Remember Window Size** toggle in Settings persisting idle dimensions and live casting long-edge size.
- **Classic / Minimal Theme Style (PC & Android)**: Added a persistent theme style selector independent of Light/Dark/Auto mode; **Minimal** removes decorative cover polygons, accent strips, and chamfer cuts, turning Light mode clean pure white (`#FFFFFF`) and Dark mode clean matte dark grey (`#1F2023` / `#26272B`, not pure black).

### Fixed

- **PC Auto-Landscape Oversizing & Portrait Position Drift**: Capped landscape width to the portrait long-edge budget to keep physical display scale consistent across orientations, and remembered the pre-landscape portrait window coordinates so returning to portrait restores the original position unless dragged in landscape.

## [0.3.4] - 2026-12-30

### Added

- **Bidirectional Cast / File Transfer Only Mode**: Added a single-row `[Cast | File Only]` switcher alongside the transport mode bar on PC (persisted via `file_only`) plus a **File only (no capture)** toggle inside the idle File Transfer panel. Extended `ctl::GO` with a backward-compatible file-only flag so when **either** side selects File Transfer Only, the phone skips the screen-capture prompt (and auto-DBS channel switching). Either side can upgrade to casting at any time via `ctl::START_CAST` (**Start Casting**).

### Improved & Fixed

- Renamed the Android primary button from **Connect PC** to **Connect & Cast** and increased the **File Transfer Only** button height to prevent accidental casting prompts; added `File Only Mode` to the PC diagnostic summary.
- Preserved file-only state until `MediaProjection` is actually granted, reported capture cancellation back to PC, and added a **Disconnect** button on Android when capture is canceled in Cast mode.

## [0.3.3] - 2026-12-30

### Changed

- **PC Default File Transfer Directory**: Changed the default incoming file directory from `Downloads\MCAST` to `Documents\MCAST-TRANS`, resolved dynamically via `SHGetKnownFolderPath(FOLDERID_Documents)` to respect redirected Windows Documents folders; exported log ZIP archives remain in `Downloads`.

## [0.3.2] - 2026-12-30

### Fixed

- **PC Firewall False-Positive Warning**: Replaced static registry parsing with Windows' read-only `INetFwPolicy2` COM API (no admin required) to evaluate live rules against `CurrentProfileTypes()` (Direct/Hotspot check Public; LAN checks active profiles only), eliminating warnings after MCAST is already allowed. Diagnostic summaries now also include `Firewall Active Profiles` and `Firewall Domain OK`.
- **PC "Firewall" Button Error**: Fixed the Control Panel Allowed Apps canonical page name from `pageAllowApps` to `pageConfigureApps` so clicking the button opens the Allowed Apps page cleanly.

## [0.3.1] - 2026-12-30

### Added

- **Standalone File Transfer Mode (No Screen Casting)**: Added a **File Transfer Only** option on Android to skip screen capture prompts and audio/accessibility warnings when only transferring files, with one-tap upgrade to **Start Casting**; PC automatically opens the file transfer popover upon entering file-only mode.
- **PC Toolbar 90° Rotate Left/Right & Auto-Landscape**: Added left/right 90° rotation buttons (`0° / 90° / 180° / 270°` including upside-down) with proportional window resizing, exact four-quadrant inverse touch mapping, and inverted scroll at 180°. Rotating the phone to landscape/portrait while casting resets manual rotation and resizes the PC window automatically.
- **Bilingual i18n (`中文 / English / Auto`) & English Docs**: Live persistent language switching across both clients, covering UI, dialogs, toasts, Win32 tray menu, and Android notifications/permission prompts. Added [README_EN.md](README_EN.md) and [CHANGELOG_EN.md](CHANGELOG_EN.md) with cross-links.
- **PC Proactive Environment Checks & Lightweight Toasts**: Automatically inspects Windows Firewall Private/Public rules (read-only, non-admin registry scan), Wi-Fi/BLE radio state, and LAN addresses with one-click shortcuts to Windows Firewall / Network / Bluetooth settings. Added non-blocking auto-dismissing PC toasts laid out to avoid overlapping the mode bar or IP card.
- **Android Full Permission Toasts & Settings Guidance**: Clear toast prompts for Nearby Devices, Bluetooth, Location, Notifications, Audio, Accessibility, screen-capture denials, and unpair actions, including permanent-denial detection opening App Settings.
- **Check for Updates & Export Recent Logs in About**: Added **Check for Updates** (GitHub Releases API with redirect fallback and numeric SemVer comparison) and **Export Recent Logs**; PC writes 512 KB rolling logs and exports a sanitized pure-Rust PKZIP revealed in Explorer, while Android exports summary, rolling logs, and own-PID `logcat` to `Download/MCAST/` and opens the system share sheet (never logging keys, pairing codes, clipboard text, or hotspot passwords).

### Fixed

- Fixed Wi-Fi Direct pairing failures where devices discovered the PC but failed link negotiation (e.g., Realme UI / ColorOS Android 16 with Windows 11): PC lowers GO Intent from `15` to `14`, advertises WPS PushButton, handles WinRT `DeviceInformationCustomPairing`, auto-clears stale pairings, and falls back to `FromIdAsync`; Android supports dual-role phone-as-GO links, retries `BUSY` connects, adds `p2p*` interface fallback, shows failure reasons on `IDLE`, and fixes audio permission requests accidentally triggering connect.
- Fixed Android 14–16 failing to rebuild capture dimensions on rotation by registering `DisplayListener` across all API levels with `maximumWindowMetrics` and a 1 s rotation fallback check.

### Changed

- Removed test code, boilerplate Flutter READMEs, and benchmark environment hooks from the repository, and added test/artifact ignore rules to `.gitignore`.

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
