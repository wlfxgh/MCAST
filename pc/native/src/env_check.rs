//! Proactive Windows environment checks (Wi-Fi radio, BLE radio, Firewall rules) for MCAST PC.

use std::time::{Duration, Instant};

use windows::Devices::Radios::{Radio, RadioKind, RadioState};
use windows::Win32::Foundation::{ERROR_MORE_DATA, ERROR_NO_MORE_ITEMS, ERROR_SUCCESS};
use windows::Win32::System::Registry::{
    HKEY, HKEY_LOCAL_MACHINE, KEY_READ, REG_DWORD, REG_EXPAND_SZ, REG_SZ, REG_VALUE_TYPE,
    RegCloseKey, RegEnumValueW, RegOpenKeyExW, RegQueryValueExW,
};
use windows::core::{PCWSTR, PWSTR, w};
use windows_future::AsyncStatus;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum WifiState {
    On,
    Off,
    NoAdapter,
    Unknown,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct FirewallStatus {
    pub private_ok: bool,
    pub public_ok: bool,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct EnvCheck {
    pub wifi: WifiState,
    pub ble_on: bool,
    pub firewall: FirewallStatus,
}

pub fn check_env() -> EnvCheck {
    EnvCheck {
        wifi: check_wifi(),
        ble_on: crate::ble::available(),
        firewall: check_firewall(),
    }
}

fn check_wifi() -> WifiState {
    let query = || -> windows::core::Result<WifiState> {
        let op = Radio::GetRadiosAsync()?;
        let t = Instant::now();
        while op.Status()? == AsyncStatus::Started {
            if t.elapsed() > Duration::from_secs(2) {
                let _ = op.Cancel();
                return Ok(WifiState::Unknown);
            }
            std::thread::sleep(Duration::from_millis(20));
        }
        let radios = op.GetResults()?;
        let count = radios.Size()?;
        if count == 0 {
            return Ok(WifiState::Unknown);
        }
        let mut saw_wifi = false;
        let mut any_on = false;
        for i in 0..count {
            let r = radios.GetAt(i)?;
            if r.Kind()? == RadioKind::WiFi {
                saw_wifi = true;
                if r.State()? == RadioState::On {
                    any_on = true;
                }
            }
        }
        if !saw_wifi {
            Ok(WifiState::NoAdapter)
        } else if any_on {
            Ok(WifiState::On)
        } else {
            Ok(WifiState::Off)
        }
    };
    query().unwrap_or(WifiState::Unknown)
}

fn read_reg_dword(hkey: HKEY, name: PCWSTR) -> Option<u32> {
    let mut val_type = REG_VALUE_TYPE::default();
    let mut data = [0u8; 4];
    let mut size = data.len() as u32;
    let err = unsafe {
        RegQueryValueExW(
            hkey,
            name,
            None,
            Some(&mut val_type),
            Some(data.as_mut_ptr()),
            Some(&mut size),
        )
    };
    if err == ERROR_SUCCESS && val_type == REG_DWORD && size == 4 {
        Some(u32::from_le_bytes(data))
    } else {
        None
    }
}

fn profile_blocking(subkey: PCWSTR) -> bool {
    let mut hkey = HKEY::default();
    let err = unsafe { RegOpenKeyExW(HKEY_LOCAL_MACHINE, subkey, Some(0), KEY_READ, &mut hkey) };
    if err != ERROR_SUCCESS {
        return false;
    }
    let enable = read_reg_dword(hkey, w!("EnableFirewall"));
    let default_in = read_reg_dword(hkey, w!("DefaultInboundAction"));
    unsafe {
        let _ = RegCloseKey(hkey);
    }
    enable != Some(0) && default_in != Some(0)
}

fn norm_path(s: &str) -> String {
    let mut p = s.trim().trim_matches('"').to_string();
    if let Some(rest) = p.strip_prefix(r"\\?\") {
        p = rest.to_string();
    }
    p.replace('/', "\\").to_ascii_lowercase()
}

fn expand_common_env(raw: &str) -> String {
    let mut out = raw.to_string();
    for var in [
        "LOCALAPPDATA",
        "USERPROFILE",
        "SystemRoot",
        "ProgramFiles",
        "ProgramFiles(x86)",
    ] {
        let token = format!("%{}%", var.to_ascii_lowercase());
        if let Some(val) = std::env::var_os(var) {
            let val_s = val.to_string_lossy();
            loop {
                let lower = out.to_ascii_lowercase();
                let Some(pos) = lower.find(&token) else { break };
                out.replace_range(pos..pos + token.len(), &val_s);
            }
        }
    }
    out
}

fn utf16le_bytes_to_string(bytes: &[u8]) -> String {
    let mut units: Vec<u16> = bytes
        .chunks_exact(2)
        .map(|c| u16::from_le_bytes([c[0], c[1]]))
        .collect();
    while units.last() == Some(&0) {
        units.pop();
    }
    String::from_utf16_lossy(&units)
}

fn check_firewall() -> FirewallStatus {
    let priv_blocking = profile_blocking(w!(
        "SYSTEM\\CurrentControlSet\\Services\\SharedAccess\\Parameters\\FirewallPolicy\\StandardProfile"
    ));
    let pub_blocking = profile_blocking(w!(
        "SYSTEM\\CurrentControlSet\\Services\\SharedAccess\\Parameters\\FirewallPolicy\\PublicProfile"
    ));
    if !priv_blocking && !pub_blocking {
        return FirewallStatus {
            private_ok: true,
            public_ok: true,
        };
    }

    let exe_norm = match std::env::current_exe() {
        Ok(p) => norm_path(&p.to_string_lossy()),
        Err(_) => {
            return FirewallStatus {
                private_ok: true,
                public_ok: true,
            };
        }
    };

    let mut hkey = HKEY::default();
    let err = unsafe {
        RegOpenKeyExW(
            HKEY_LOCAL_MACHINE,
            w!("SYSTEM\\CurrentControlSet\\Services\\SharedAccess\\Parameters\\FirewallPolicy\\FirewallRules"),
            Some(0),
            KEY_READ,
            &mut hkey,
        )
    };
    if err != ERROR_SUCCESS {
        return FirewallStatus {
            private_ok: true,
            public_ok: true,
        };
    }

    let mut private_allowed = false;
    let mut private_blocked = false;
    let mut public_allowed = false;
    let mut public_blocked = false;

    let mut name_buf = vec![0u16; 512];
    let mut data_buf = vec![0u8; 4096];
    let mut index: u32 = 0;

    loop {
        let mut name_len = name_buf.len() as u32;
        let mut data_len = data_buf.len() as u32;
        let mut val_type: u32 = 0;
        let ret = unsafe {
            RegEnumValueW(
                hkey,
                index,
                Some(PWSTR(name_buf.as_mut_ptr())),
                &mut name_len,
                None,
                Some(&mut val_type),
                Some(data_buf.as_mut_ptr()),
                Some(&mut data_len),
            )
        };
        if ret == ERROR_NO_MORE_ITEMS {
            break;
        }
        if ret == ERROR_MORE_DATA {
            if data_buf.len() < 65536 || name_buf.len() < 4096 {
                if data_buf.len() < 65536 {
                    data_buf.resize((data_len as usize).max(data_buf.len() * 2).min(65536), 0);
                }
                if name_buf.len() < 4096 {
                    name_buf.resize((name_buf.len() * 2).min(4096), 0);
                }
                continue;
            }
            index += 1;
            continue;
        }
        index += 1;
        if ret != ERROR_SUCCESS {
            continue;
        }
        if val_type != REG_SZ.0 && val_type != REG_EXPAND_SZ.0 {
            continue;
        }

        let rule = utf16le_bytes_to_string(&data_buf[..data_len as usize]);
        let mut active = false;
        let mut dir_in = false;
        let mut proto_ok = true;
        let mut action_allow: Option<bool> = None;
        let mut app: Option<&str> = None;
        let mut lport: Option<&str> = None;
        let mut any_profile = false;
        let mut covers_private = false;
        let mut covers_public = false;

        for part in rule.split('|') {
            let Some((k, v)) = part.split_once('=') else { continue };
            if k.eq_ignore_ascii_case("Active") {
                active = v.eq_ignore_ascii_case("TRUE");
            } else if k.eq_ignore_ascii_case("Dir") {
                dir_in = v.eq_ignore_ascii_case("In");
            } else if k.eq_ignore_ascii_case("Protocol") {
                proto_ok = v == "17";
            } else if k.eq_ignore_ascii_case("Action") {
                if v.eq_ignore_ascii_case("Allow") {
                    action_allow = Some(true);
                } else if v.eq_ignore_ascii_case("Block") {
                    action_allow = Some(false);
                }
            } else if k.eq_ignore_ascii_case("App") {
                app = Some(v);
            } else if k.eq_ignore_ascii_case("LPort") {
                lport = Some(v);
            } else if k.eq_ignore_ascii_case("Profile") {
                any_profile = true;
                if v.eq_ignore_ascii_case("Private") {
                    covers_private = true;
                } else if v.eq_ignore_ascii_case("Public") {
                    covers_public = true;
                }
            }
        }

        if !active || !dir_in || !proto_ok {
            continue;
        }
        let Some(is_allow) = action_allow else { continue };

        let matched = if let Some(a) = app {
            norm_path(&expand_common_env(a)) == exe_norm
        } else if let Some(lp) = lport {
            lp.split(',').any(|p| p.trim() == "27300")
        } else {
            false
        };
        if !matched {
            continue;
        }

        if !any_profile {
            covers_private = true;
            covers_public = true;
        }
        if covers_private {
            if is_allow {
                private_allowed = true;
            } else {
                private_blocked = true;
            }
        }
        if covers_public {
            if is_allow {
                public_allowed = true;
            } else {
                public_blocked = true;
            }
        }
    }

    unsafe {
        let _ = RegCloseKey(hkey);
    }

    FirewallStatus {
        private_ok: !priv_blocking || (private_allowed && !private_blocked),
        public_ok: !pub_blocking || (public_allowed && !public_blocked),
    }
}
