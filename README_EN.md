# MCAST

[简体中文](README.md) | English

A low-latency wireless screen casting and remote control tool between Windows PCs and Android phones. It streams video, audio, and input over **Wi-Fi Direct** with **BLE** advertisement discovery—no router or USB cable required—while keeping existing Wi-Fi internet connections active on both devices.

## Key Features

- **Hardware-Accelerated Zero-Copy Streaming**: Android `MediaProjection` + hardware H.264 encoding, paired with Windows D3D11 + Media Foundation decoding rendered straight to Flutter via triple-buffered DXGI shared GPU textures. Supports live resolution switching across Native / 1080p / 720p / 540p.
- **Resilient Transport & Adaptive Bitrate**: Custom UDP protocol featuring NACK retransmission, systematic Reed-Solomon (`GF(2⁸)`) forward error correction (FEC), and congestion-aware adaptive bitrate and frame pacing.
- **Remote Control, Clipboard & Standalone Encrypted File Transfer**: Mouse clicks, swipes, scroll, and keyboard input execute through Android's Accessibility Service, alongside bidirectional clipboard sync and low-priority encrypted streaming file transfer (supports standalone **File Transfer Only** mode with one-tap upgrade to casting, drag-and-drop / picker, SACK retransmission, and SHA-256 verification). Includes bottom Android navigation keys with swap option for Back and Recents, PC toolbar 90° left/right rotation (including upside-down with inverse touch mapping), and automatic landscape resizing when rotating the phone.
- **Low-Latency Audio Sync**: 48 kHz stereo PCM16 (5 ms packets) with silence suppression, single-packet NACK, and adaptive WASAPI shared-mode buffering.
- **End-to-End Encryption & Privacy Pairing**: `Noise_NN_25519_ChaChaPoly_SHA256` transport encryption + SPAKE2 one-time 6-digit pairing code + P-256 identity signatures + `PairID` binding. Rotating privacy BLE hints support multi-device ranking and backoff.
- **Three Independent Connection Modes**: Switch manually between **Direct** (Wi-Fi Direct + BLE), **LAN** (same-network auto-discovery + built-in IPv4 touch keypad fallback), and **Hotspot** (one-click Windows Mobile Hotspot / Android `LocalOnlyHotspot`). All three modes share identical encryption, streaming, control, clipboard, and file transfer features.
- **Smart Dual-Band (DBS) Switching**: Direct mode defaults to PC as Group Owner, detects Wi-Fi bands on both devices to identify same-band conflicts, and prompts (or auto-switches) to an alternate band with automatic fallback on rejection or timeout.
- **Visual Design, i18n, System Tray & Diagnostics**: Cool-tech geometric whitepaper (light) and blueprint obsidian (dark) themes with `Light / Dark / Auto` switching, plus `中文 / English / Auto` interface language switching persisted on both platforms. Features distinct PC/mobile icons and animated covers, Lucide vector icons, full-height floating PC toolbar, auto-scrolling top telemetry ticker, proactive Windows Firewall / radio checks with Toast alerts, optional close-to-tray operation, and About-page update checking plus sanitized log zip export.

## Repository Layout

| Directory | Description |
| --- | --- |
| `core/` | Rust core engine: protocol, pairing, discovery, FEC, video/audio, file transfer, and encrypted sessions |
| `shared/` | Shared Flutter theme, localization (`McastStrings`), state models, whitepaper cover, and Lucide SVG icons |
| `pc/` | Windows Flutter desktop app, `pc/native/` Rust backend, and D3D11 shared-texture / tray Win32 plugin |
| `mobile/` | Android Flutter app, `mobile/native/` JNI bridge, and Kotlin native services |
| `installer/` | Windows per-user install/uninstall scripts (preserves CNG identity key on upgrade; removes it on uninstall) |

## Requirements

- **Windows**: Windows 10 1809 (build 17763) or Windows 11 (64-bit) with a D3D11 / Media Foundation-capable GPU (excludes Windows N editions without Media Feature Pack).
- **Android**: Android 13 (API 33) or later, `arm64-v8a` device.

## Installation & Usage

1. **Windows**:
   - **Installer (recommended)**: Run `MCAST-<version>-windows-x64-setup.exe` for a per-user installation (creates shortcuts, preserves identity keys on upgrade, cleans CNG keys and local data on uninstall; allow MCAST in Windows Firewall when prompted).
   - **Portable**: Extract `MCAST-<version>-windows-x64.zip` and run `mcast_pc.exe` directly (also includes `install.ps1` / `uninstall.ps1`).
2. **Android**: Install `MCAST-<version>-android-arm64.apk`, then enable **Accessibility** and grant **System Audio** permissions as prompted.
3. **First Pairing**: Launch MCAST on PC first, tap **Connect PC** on Android, enter the 6-digit pairing code displayed on the PC window, and approve screen capture. Subsequent reconnects authenticate automatically without a code.
4. **Uninstall & Cleanup**: Uninstall via Windows *Apps & Features* or `uninstall.ps1` to actively delete the CNG identity key (`MCAST-identity`) and `%LOCALAPPDATA%\MCAST\`. Uninstalling the Android app automatically removes its Android Keystore key.

## License

Released under the [MIT License](LICENSE).
