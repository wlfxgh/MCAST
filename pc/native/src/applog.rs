//! Rolling file logger and zero-dependency PKZIP log exporter for MCAST PC.

use std::fs::{self, OpenOptions};
use std::io::Write;
use std::path::{Path, PathBuf};
use std::sync::Mutex;
use std::time::{SystemTime, UNIX_EPOCH};

use crate::controller::PcSnapshot;
use crate::{env_check, identity};

const MAX_LOG_BYTES: u64 = 512 * 1024;
const EXPORT_TAIL_BYTES: usize = 256 * 1024;
static LOG_LOCK: Mutex<()> = Mutex::new(());

fn logs_dir() -> PathBuf {
    let dir = identity::data_dir().join("logs");
    let _ = fs::create_dir_all(&dir);
    dir
}

fn log_path() -> PathBuf {
    logs_dir().join("mcast-pc.log")
}

fn backup_log_path() -> PathBuf {
    logs_dir().join("mcast-pc.log.1")
}

/// Converts days since 1970-01-01 to Gregorian (year, month, day) (Howard Hinnant algorithm).
fn civil_from_days(z: i64) -> (i64, u32, u32) {
    let z = z + 719_468;
    let era = if z >= 0 { z } else { z - 146_096 } / 146_097;
    let doe = (z - era * 146_097) as u64;
    let yoe = (doe - doe / 1460 + doe / 36_524 - doe / 146_096) / 365;
    let y = yoe as i64 + era * 400;
    let doy = doe - (365 * yoe + yoe / 4 - yoe / 100);
    let mp = (5 * doy + 2) / 153;
    let d = doy - (153 * mp + 2) / 5 + 1;
    let m = if mp < 10 { mp + 3 } else { mp - 9 };
    let y = y + if m <= 2 { 1 } else { 0 };
    (y, m as u32, d as u32)
}

fn utc_now_parts() -> (i64, u32, u32, u32, u32, u32, u32) {
    let dur = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .unwrap_or_default();
    let total_secs = dur.as_secs() as i64;
    let millis = dur.subsec_millis();
    let days = total_secs.div_euclid(86_400);
    let sod = total_secs.rem_euclid(86_400) as u32;
    let (y, m, d) = civil_from_days(days);
    let hh = sod / 3600;
    let mm = (sod % 3600) / 60;
    let ss = sod % 60;
    (y, m, d, hh, mm, ss, millis)
}

fn format_timestamp() -> String {
    let (y, m, d, hh, mm, ss, ms) = utc_now_parts();
    format!("{y:04}-{m:02}-{d:02} {hh:02}:{mm:02}:{ss:02}.{ms:03}Z")
}

fn format_zip_stamp() -> String {
    let (y, m, d, hh, mm, ss, _) = utc_now_parts();
    format!("{y:04}{m:02}{d:02}-{hh:02}{mm:02}{ss:02}")
}

/// Appends a single timestamped diagnostic line to `%LOCALAPPDATA%\MCAST\logs\mcast-pc.log`.
/// Callers must never pass pairing codes, keys, clipboard text, or hotspot passwords.
pub fn log(tag: &str, msg: &str) {
    let Ok(_g) = LOG_LOCK.lock() else { return };
    let path = log_path();
    if let Ok(meta) = fs::metadata(&path) {
        if meta.len() >= MAX_LOG_BYTES {
            let bak = backup_log_path();
            let _ = fs::remove_file(&bak);
            let _ = fs::rename(&path, &bak);
        }
    }
    let clean = msg.replace('\r', " ").replace('\n', " | ");
    if let Ok(mut f) = OpenOptions::new().create(true).append(true).open(&path) {
        let _ = writeln!(f, "[{}] [{}] {}", format_timestamp(), tag, clean);
    }
}

fn read_tail(path: &Path, max_bytes: usize) -> Option<Vec<u8>> {
    let data = fs::read(path).ok()?;
    if data.len() <= max_bytes {
        Some(data)
    } else {
        Some(data[data.len() - max_bytes..].to_vec())
    }
}

fn crc32(bytes: &[u8]) -> u32 {
    let mut crc: u32 = 0xFFFF_FFFF;
    for &b in bytes {
        crc ^= b as u32;
        for _ in 0..8 {
            let mask = (crc & 1).wrapping_neg();
            crc = (crc >> 1) ^ (0xEDB8_8320 & mask);
        }
    }
    !crc
}

/// Minimal PKZIP writer (STORED + CRC32 + UTF-8 flag) with zero external crates.
fn write_zip(dest: &Path, entries: &[(&str, &[u8])]) -> Result<(), String> {
    let mut out = Vec::new();
    let mut central = Vec::new();
    // DOS date/time: 2026-01-01 00:00:00
    let dos_time: u16 = 0;
    let dos_date: u16 = ((2026 - 1980) << 9) | (1 << 5) | 1;

    for (name, data) in entries {
        let name_b = name.as_bytes();
        let checksum = crc32(data);
        let size = data.len() as u32;
        let offset = out.len() as u32;

        // Local file header (30 bytes)
        out.extend_from_slice(&0x0403_4B50u32.to_le_bytes());
        out.extend_from_slice(&20u16.to_le_bytes());
        out.extend_from_slice(&0x0800u16.to_le_bytes()); // UTF-8
        out.extend_from_slice(&0u16.to_le_bytes()); // STORED
        out.extend_from_slice(&dos_time.to_le_bytes());
        out.extend_from_slice(&dos_date.to_le_bytes());
        out.extend_from_slice(&checksum.to_le_bytes());
        out.extend_from_slice(&size.to_le_bytes());
        out.extend_from_slice(&size.to_le_bytes());
        out.extend_from_slice(&(name_b.len() as u16).to_le_bytes());
        out.extend_from_slice(&0u16.to_le_bytes());
        out.extend_from_slice(name_b);
        out.extend_from_slice(data);

        // Central directory header (46 bytes)
        central.extend_from_slice(&0x0201_4B50u32.to_le_bytes());
        central.extend_from_slice(&20u16.to_le_bytes());
        central.extend_from_slice(&20u16.to_le_bytes());
        central.extend_from_slice(&0x0800u16.to_le_bytes()); // UTF-8
        central.extend_from_slice(&0u16.to_le_bytes()); // STORED
        central.extend_from_slice(&dos_time.to_le_bytes());
        central.extend_from_slice(&dos_date.to_le_bytes());
        central.extend_from_slice(&checksum.to_le_bytes());
        central.extend_from_slice(&size.to_le_bytes());
        central.extend_from_slice(&size.to_le_bytes());
        central.extend_from_slice(&(name_b.len() as u16).to_le_bytes());
        central.extend_from_slice(&0u16.to_le_bytes());
        central.extend_from_slice(&0u16.to_le_bytes());
        central.extend_from_slice(&0u16.to_le_bytes());
        central.extend_from_slice(&0u16.to_le_bytes());
        central.extend_from_slice(&0u32.to_le_bytes());
        central.extend_from_slice(&offset.to_le_bytes());
        central.extend_from_slice(name_b);
    }

    let cd_offset = out.len() as u32;
    let cd_size = central.len() as u32;
    out.extend_from_slice(&central);

    // End of central directory (22 bytes)
    out.extend_from_slice(&0x0605_4B50u32.to_le_bytes());
    out.extend_from_slice(&0u16.to_le_bytes());
    out.extend_from_slice(&0u16.to_le_bytes());
    out.extend_from_slice(&(entries.len() as u16).to_le_bytes());
    out.extend_from_slice(&(entries.len() as u16).to_le_bytes());
    out.extend_from_slice(&cd_size.to_le_bytes());
    out.extend_from_slice(&cd_offset.to_le_bytes());
    out.extend_from_slice(&0u16.to_le_bytes());

    if let Some(parent) = dest.parent() {
        fs::create_dir_all(parent).map_err(|e| format!("create dir failed: {e}"))?;
    }
    fs::write(dest, out).map_err(|e| format!("write zip failed: {e}"))
}

pub fn export_recent_logs(snap: &PcSnapshot, download_dir: &Path) -> Result<PathBuf, String> {
    let env = env_check::check_env();
    let summary = format!(
        concat!(
            "MCAST PC Diagnostic Summary\n",
            "Version: {}\n",
            "Exported (UTC): {}\n",
            "Platform: Windows x64\n",
            "GPU: {}\n",
            "Transport Mode: {}\n",
            "File Only Mode: {}\n",
            "Phase: {}\n",
            "Status: {}\n",
            "Local IPs: {}\n",
            "Hotspot Active: {}\n",
            "Options Bitmask: {}\n",
            "Resolution Cap: {}\n",
            "Theme Mode: {}\n",
            "Theme Style: {}\n",
            "Language: {}\n",
            "Close To Tray: {}\n",
            "Remember Window Size: {}\n",
            "Paired Devices Count: {}\n",
            "Wi-Fi Radio: {:?}\n",
            "BLE Available: {}\n",
            "Firewall Active Profiles: {}\n",
            "Firewall Domain OK: {}\n",
            "Firewall Private OK: {}\n",
            "Firewall Public OK: {}\n",
        ),
        env!("CARGO_PKG_VERSION"),
        format_timestamp(),
        snap.gpu_name,
        snap.transport_mode,
        snap.file_only,
        snap.phase,
        snap.status.replace('\n', " "),
        snap.local_ips.join(", "),
        snap.hotspot_active,
        snap.options,
        snap.resolution,
        snap.theme_mode,
        snap.theme_style,
        snap.language,
        snap.close_to_tray,
        snap.remember_window_size,
        snap.paired_peers.len(),
        env.wifi,
        env.ble_on,
        env.firewall.active_profiles,
        env.firewall.domain_ok,
        env.firewall.private_ok,
        env.firewall.public_ok,
    );

    let (main_log, bak_log) = {
        let Ok(_g) = LOG_LOCK.lock() else {
            return Err("log lock poisoned".into());
        };
        (
            read_tail(&log_path(), EXPORT_TAIL_BYTES),
            read_tail(&backup_log_path(), EXPORT_TAIL_BYTES),
        )
    };

    let mut owned: Vec<(&str, Vec<u8>)> = vec![("summary.txt", summary.into_bytes())];
    if let Some(d) = main_log {
        owned.push(("mcast-pc.log", d));
    } else {
        owned.push(("mcast-pc.log", b"(no log entries yet)\n".to_vec()));
    }
    if let Some(b) = bak_log {
        owned.push(("mcast-pc.log.1", b));
    }
    let refs: Vec<(&str, &[u8])> = owned.iter().map(|(n, b)| (*n, b.as_slice())).collect();

    let file_name = format!("mcast-pc-logs-{}.zip", format_zip_stamp());
    let primary = download_dir.join(&file_name);
    if write_zip(&primary, &refs).is_ok() {
        return Ok(primary);
    }
    let fallback = logs_dir().join(&file_name);
    write_zip(&fallback, &refs)?;
    Ok(fallback)
}
