# MCAST

[简体中文](README.md) | English

A low-latency wireless screen casting, remote control, and encrypted file transfer tool between Windows PCs and Android phones. It supports **Direct** (Wi-Fi Direct + BLE discovery—no router required while keeping existing Wi-Fi internet active), **LAN** (same network), and **Hotspot** (self-hosted hotspot LAN) modes, plus a **bidirectional File Transfer Only mode** that skips screen-capture prompts.

Download the latest builds from [GitHub Releases](https://github.com/wlfxgh/MCAST/releases). See [CHANGELOG_EN.md](CHANGELOG_EN.md) for version history.

## Key Features

### Video, Audio & Resilient Transport

- **Hardware-Accelerated Zero-Copy Streaming**: Android `MediaProjection` + hardware H.264 encoding paired with Windows D3D11 + Media Foundation decoding rendered straight to Flutter via triple-buffered DXGI shared GPU textures. Supports live switching across Native / 1080p / 720p / 540p.
- **Display Rotation, Auto-Landscape & Window Controls**: PC toolbar includes 90° rotate left/right buttons (`0° / 90° / 180° / 270°` including upside-down with exact inverse touch mapping and inverted scroll at 180°). Rotating the phone automatically updates PC window orientation at consistent physical scale and restores the pre-landscape portrait position. PC also supports edge/corner drag-to-resize (aspect-locked while casting, free while idle), maximize/restore, borderless fullscreen (`F11` / `Alt+Enter` toggle, `Esc` exit with edge-hover floating controls), remembered window size, and one-click reset size.
- **Low-Latency Audio Sync**: 48 kHz stereo PCM16 (5 ms packets) with silence suppression, single-packet NACK, and adaptive WASAPI shared-mode buffering.
- **Packet-Loss Recovery & Adaptive Bitrate**: Custom UDP transport with NACK retransmission, systematic Reed-Solomon (`GF(2⁸)`) forward error correction (FEC), and congestion-aware bitrate and frame-rate adaptation.

### Connection Modes & Security

- **Three Independent Connection Modes**:
  - **Direct**: Wi-Fi Direct + BLE advertisement discovery defaulting to PC as Group Owner without a router. Detects Wi-Fi bands on both devices for smart dual-band (DBS) conflict switching with automatic fallback on rejection or timeout.
  - **LAN**: Fast same-subnet discovery with a built-in IPv4 numeric touch keypad fallback (independent of system IME); PC automatically filters common virtual adapters.
  - **Hotspot**: One-click Windows Mobile Hotspot toggling (with offline SoftAP fallback and adoption of pre-existing hotspots), or Android `LocalOnlyHotspot` / joining a PC hotspot.
- **End-to-End Encryption & Privacy Pairing**: `Noise_NN_25519_ChaChaPoly_SHA256` transport encryption + SPAKE2 one-time 6-digit pairing code + P-256 identity signatures + `PairID` binding. Rotating privacy BLE hints support multi-device ranking and cooldown backoff.

### Control, Clipboard & Standalone File Transfer

- **Remote Control & Clipboard**: Mouse clicks, swipes, scroll, and keyboard input execute through Android's Accessibility Service, with bottom Android navigation keys (Back / Recents swap supported) and bidirectional clipboard sync.
- **Encrypted File Transfer**: Low-priority streaming transfer with drag-and-drop onto the main window, system file picker, SACK retransmission, SHA-256 verification, and video-first throttling.
- **Bidirectional Cast / File Only Mode**: PC provides a `[Cast | File Only]` switcher on the idle header plus a persisted **File only (no capture)** toggle inside the File Transfer panel; Android provides separate **Connect & Cast** and **File Transfer Only** buttons. When **either** side chooses File Only, connecting skips the phone screen-capture prompt; either side can upgrade to casting at any time with **Start Casting**.

### Default Save Locations

| Platform | Incoming Files | Exported Log ZIPs |
| --- | --- | --- |
| Windows | `MCAST-TRANS` inside the Windows Documents folder (resolved dynamically via `SHGetKnownFolderPath`, respecting redirected folders) | `%USERPROFILE%\Downloads\MCAST\` |
| Android | `Download/MCAST/` | `Download/MCAST/` |

### UI, i18n, System Tray & Diagnostics

- **Themes & Bilingual i18n**: Independent persistent **Classic / Minimal** theme style and `Light / Dark / Auto` appearance selectors (Classic whitepaper/obsidian vs. Minimal pure white and matte dark grey), plus live `中文 / English / Auto` language switching and Lucide SVG icons.
- **System Tray & Telemetry**: Optional PC close-to-tray behavior (automatically restores on incoming pairing/cast). Full-height detached floating PC toolbar paired with an auto-scrolling top telemetry ticker (channel, bandwidth, FPS, RTT).
- **Proactive Checks & Diagnostics**: Non-admin Windows Firewall check via `INetFwPolicy2` COM API evaluating active network profiles alongside Wi-Fi/BLE radio state, with one-click Windows Settings shortcuts and lightweight toasts. About pages include **Check for Updates** (confirmation modal, in-app progress download, and guided install with browser fallback) and sanitized rolling log ZIP export (never logs keys, pairing codes, clipboard text, or hotspot passwords).

## Repository Layout

| Directory | Description |
| --- | --- |
| `core/` | Rust core engine: protocol, pairing, discovery, FEC, video/audio, encrypted file transfer, and sessions |
| `shared/` | Shared Flutter theme, bilingual i18n (`McastStrings`), update checker service, state models, cover art, and Lucide SVG icons |
| `pc/` | Windows Flutter desktop app, `pc/native/` Rust backend, D3D11 shared-texture renderer, and Win32 system tray plugin |
| `mobile/` | Android Flutter app, `mobile/native/` JNI bridge, and Kotlin native services |
| `installer/` | Inno Setup installer script (`mcast.iss`) and PowerShell per-user install/uninstall scripts (preserves CNG key on upgrade; removes it on uninstall) |

## Requirements

- **Windows**: Windows 10 1809 (build 17763) or Windows 11 (64-bit) with a D3D11 / Media Foundation-capable GPU (excludes Windows N editions without Media Feature Pack).
- **Android**: Android 13 (API 33) or later, `arm64-v8a` device.

## Installation & Usage

1. **Download & Install**: Get the latest release from [GitHub Releases](https://github.com/wlfxgh/MCAST/releases).
   - **Windows Installer (recommended)**: Run `MCAST-<version>-windows-x64-setup.exe` for a per-user installation (no admin required, creates shortcuts, preserves identity keys on upgrade, deletes CNG keys and local data on uninstall).
   - **Windows Portable**: Extract `MCAST-<version>-windows-x64.zip` and run `mcast_pc.exe` (includes `install.ps1` / `uninstall.ps1`).
   - **Android**: Install `MCAST-<version>-android-arm64.apk` (release APKs are currently debug-signed) and grant **Accessibility** and **System Audio** permissions as prompted.
2. **Windows Firewall**: Allow MCAST when prompted on first launch. **Direct** and **Hotspot** modes require **Public** network rules; **LAN** mode checks the currently active network profile. Use the PC notice strip's **Firewall** button if a handshake times out.
3. **First Pairing & Connecting**:
   - Launch MCAST on PC first, then pick your connection mode (**Direct / LAN / Hotspot**) and purpose (**Cast / File Only**).
   - Pick the matching connection mode on Android: tap **Connect & Cast** to cast, or **File Transfer Only** to transfer files without screen capture. In LAN mode, use **Manual IP** if auto-discovery does not find your PC.
   - Enter the 6-digit pairing code shown on PC to bind the devices (subsequent reconnects are automatic). If either side selected File Only, no capture prompt appears; tap **Start Casting** on either device to cast later.
4. **Uninstall & Cleanup**: Uninstall via Windows *Apps & Features* or `uninstall.ps1` to actively delete the CNG identity key (`MCAST-identity`) and `%LOCALAPPDATA%\MCAST\`. Uninstalling the Android app automatically removes its Android Keystore key.

## License

Released under the [MIT License](LICENSE).
