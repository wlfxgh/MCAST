//! Persistent PC preferences stored in `%LOCALAPPDATA%\MCAST\settings.ini`.

use std::path::PathBuf;

use mcast_core::{mode, opt};

use crate::identity::data_dir;

pub const ITEMS: [(u32, &str, &str); 8] = [
    (opt::CONTROL, "control", "鼠标键盘操控手机"),
    (opt::CLIPBOARD, "clipboard", "剪贴板同步"),
    (opt::AUDIO, "audio", "声音传输"),
    (opt::ADAPTIVE, "adaptive", "自适应码率"),
    (opt::FEC, "fec", "前向纠错"),
    (opt::CHANNEL, "channel", "延迟较高时提示切换信道"),
    (opt::BLUETOOTH, "bluetooth", "蓝牙发现（下次连接生效）"),
    (opt::AUTO_DBS, "auto_dbs", "信道冲突时自动切异频"),
];

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Settings {
    pub options: u32,
    pub always_on_top: bool,
    pub swap_nav_keys: bool,
    /// Target max short-edge resolution (`0` = native, `1080`, `720`, `540`).
    pub resolution: u16,
    /// Transport mode (`0` = direct P2P, `1` = same LAN, `2` = self-hosted hotspot LAN).
    pub transport_mode: u8,
    /// Minimize to system tray instead of exiting when clicking the window close button.
    pub close_to_tray: bool,
    /// Appearance theme mode (`0` = system, `1` = light, `2` = dark).
    pub theme_mode: u8,
}

impl Default for Settings {
    fn default() -> Self {
        Settings {
            options: opt::DEFAULT,
            always_on_top: false,
            swap_nav_keys: false,
            resolution: 0,
            transport_mode: mode::DIRECT,
            close_to_tray: false,
            theme_mode: 0,
        }
    }
}

pub fn normalize_resolution(v: u16) -> u16 {
    match v {
        540 | 720 | 1080 => v,
        _ => 0,
    }
}

pub fn normalize_transport_mode(v: u8) -> u8 {
    match v {
        mode::LAN | mode::HOTSPOT => v,
        _ => mode::DIRECT,
    }
}

pub fn normalize_theme_mode(v: u8) -> u8 {
    match v {
        1 | 2 => v,
        _ => 0,
    }
}

fn path() -> PathBuf {
    data_dir().join("settings.ini")
}

pub fn parse(text: &str) -> Settings {
    let mut s = Settings::default();
    for line in text.lines() {
        let Some((k, v)) = line.split_once('=') else { continue };
        let key = k.trim();
        let on = v.trim() == "1";
        if key == "always_on_top" {
            s.always_on_top = on;
        } else if key == "swap_nav_keys" {
            s.swap_nav_keys = on;
        } else if key == "resolution" {
            s.resolution = normalize_resolution(v.trim().parse::<u16>().unwrap_or(0));
        } else if key == "transport_mode" {
            s.transport_mode = normalize_transport_mode(v.trim().parse::<u8>().unwrap_or(0));
        } else if key == "close_to_tray" {
            s.close_to_tray = on;
        } else if key == "theme_mode" {
            s.theme_mode = normalize_theme_mode(v.trim().parse::<u8>().unwrap_or(0));
        } else if let Some((bit, _, _)) = ITEMS.iter().find(|i| i.1 == key) {
            if on {
                s.options |= *bit;
            } else {
                s.options &= !*bit;
            }
        }
    }
    s
}

pub fn format(s: &Settings) -> String {
    let mut out: String = ITEMS.iter().map(|(bit, k, _)| format!("{k}={}\n", (s.options & bit != 0) as u8)).collect();
    out.push_str(&format!("always_on_top={}\n", s.always_on_top as u8));
    out.push_str(&format!("swap_nav_keys={}\n", s.swap_nav_keys as u8));
    out.push_str(&format!("resolution={}\n", normalize_resolution(s.resolution)));
    out.push_str(&format!("transport_mode={}\n", normalize_transport_mode(s.transport_mode)));
    out.push_str(&format!("close_to_tray={}\n", s.close_to_tray as u8));
    out.push_str(&format!("theme_mode={}\n", normalize_theme_mode(s.theme_mode)));
    out
}

pub fn load() -> Settings {
    parse(&std::fs::read_to_string(path()).unwrap_or_default())
}

pub fn save(s: &Settings) {
    let _ = std::fs::write(path(), format(s));
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn settings_roundtrip() {
        let s = Settings {
            options: opt::DEFAULT & !opt::AUDIO & !opt::BLUETOOTH,
            always_on_top: true,
            swap_nav_keys: true,
            resolution: 720,
            transport_mode: mode::HOTSPOT,
            close_to_tray: true,
            theme_mode: 2,
        };
        let text = format(&s);
        assert_eq!(parse(&text), s);
        assert_eq!(parse(""), Settings::default());
        assert_eq!(normalize_resolution(999), 0);
        assert_eq!(normalize_resolution(1080), 1080);
        assert_eq!(normalize_transport_mode(9), mode::DIRECT);
        assert_eq!(normalize_transport_mode(mode::LAN), mode::LAN);
        assert_eq!(normalize_transport_mode(mode::HOTSPOT), mode::HOTSPOT);
        assert_eq!(normalize_theme_mode(9), 0);
        assert_eq!(normalize_theme_mode(1), 1);
        assert_eq!(normalize_theme_mode(2), 2);
    }
}
