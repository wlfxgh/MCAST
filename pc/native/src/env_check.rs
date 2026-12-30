//! Proactive Windows environment checks (Wi-Fi radio, BLE radio, Firewall rules) for MCAST PC.

use std::time::{Duration, Instant};

use windows::Devices::Radios::{Radio, RadioKind, RadioState};
use windows::Win32::NetworkManagement::WindowsFirewall::{
    INetFwPolicy2, INetFwRule, NET_FW_ACTION_ALLOW, NET_FW_ACTION_BLOCK,
    NET_FW_IP_PROTOCOL_ANY, NET_FW_IP_PROTOCOL_UDP, NET_FW_PROFILE2_DOMAIN,
    NET_FW_PROFILE2_PRIVATE, NET_FW_PROFILE2_PUBLIC, NET_FW_PROFILE_TYPE2,
    NET_FW_RULE_DIR_IN, NetFwPolicy2,
};
use windows::Win32::System::Com::{
    CLSCTX_INPROC_SERVER, COINIT_MULTITHREADED, CoCreateInstance, CoInitializeEx,
};
use windows::Win32::System::Ole::IEnumVARIANT;
use windows::Win32::System::Variant::{VARIANT, VT_DISPATCH, VT_UNKNOWN};
use windows::core::Interface;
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
    pub active_profiles: i32,
    pub domain_ok: bool,
    pub private_ok: bool,
    pub public_ok: bool,
}

impl FirewallStatus {
    /// Returns `true` when all currently active firewall profiles allow MCAST inbound UDP traffic.
    pub fn active_lan_ok(&self) -> bool {
        let mask = self.active_profiles & (NET_FW_PROFILE2_DOMAIN.0 | NET_FW_PROFILE2_PRIVATE.0 | NET_FW_PROFILE2_PUBLIC.0);
        if mask == 0 {
            return self.private_ok || self.public_ok;
        }
        let dom = (mask & NET_FW_PROFILE2_DOMAIN.0) == 0 || self.domain_ok;
        let priv_ok = (mask & NET_FW_PROFILE2_PRIVATE.0) == 0 || self.private_ok;
        let pub_ok = (mask & NET_FW_PROFILE2_PUBLIC.0) == 0 || self.public_ok;
        dom && priv_ok && pub_ok
    }

    fn all_ok(active_profiles: i32) -> Self {
        FirewallStatus {
            active_profiles,
            domain_ok: true,
            private_ok: true,
            public_ok: true,
        }
    }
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

unsafe fn is_profile_blocking(policy: &INetFwPolicy2, profile: NET_FW_PROFILE_TYPE2) -> bool {
    let enabled = unsafe { policy.get_FirewallEnabled(profile) }
        .map(|b| b.as_bool())
        .unwrap_or(false);
    if !enabled {
        return false;
    }
    let default_action = unsafe { policy.get_DefaultInboundAction(profile) }
        .unwrap_or(NET_FW_ACTION_ALLOW);
    default_action != NET_FW_ACTION_ALLOW
}

fn port_matches_27300(ports: &str) -> bool {
    ports.split(',').any(|p| p.trim() == "27300")
}

fn check_firewall() -> FirewallStatus {
    let query = || -> windows::core::Result<FirewallStatus> {
        let exe_norm = match std::env::current_exe() {
            Ok(p) => norm_path(&p.to_string_lossy()),
            Err(_) => return Ok(FirewallStatus::all_ok(0)),
        };

        unsafe {
            let _ = CoInitializeEx(None, COINIT_MULTITHREADED);
            let policy: INetFwPolicy2 = CoCreateInstance(&NetFwPolicy2, None, CLSCTX_INPROC_SERVER)?;
            let active_profiles = policy.CurrentProfileTypes().unwrap_or(0);

            let dom_blocking = is_profile_blocking(&policy, NET_FW_PROFILE2_DOMAIN);
            let priv_blocking = is_profile_blocking(&policy, NET_FW_PROFILE2_PRIVATE);
            let pub_blocking = is_profile_blocking(&policy, NET_FW_PROFILE2_PUBLIC);
            if !dom_blocking && !priv_blocking && !pub_blocking {
                return Ok(FirewallStatus::all_ok(active_profiles));
            }

            let rules = policy.Rules()?;
            let enum_var: IEnumVARIANT = rules._NewEnum()?.cast()?;

            let mut allowed_mask: i32 = 0;
            let mut blocked_mask: i32 = 0;
            let mut var = [VARIANT::default()];

            loop {
                let mut fetched: u32 = 0;
                let hr = enum_var.Next(&mut var, &mut fetched);
                if hr.is_err() || fetched == 0 {
                    var[0] = VARIANT::default();
                    break;
                }

                let rule_opt: Option<INetFwRule> = {
                    let inner = &var[0].Anonymous.Anonymous;
                    if inner.vt == VT_DISPATCH {
                        inner.Anonymous.pdispVal.as_ref().and_then(|d| d.cast().ok())
                    } else if inner.vt == VT_UNKNOWN {
                        inner.Anonymous.punkVal.as_ref().and_then(|u| u.cast().ok())
                    } else {
                        None
                    }
                };

                if let Some(rule) = rule_opt {
                    let enabled = rule.Enabled().map(|b| b.as_bool()).unwrap_or(false);
                    let dir = rule.Direction().unwrap_or(NET_FW_RULE_DIR_IN);
                    let proto = rule.Protocol().unwrap_or(0);
                    let proto_ok = proto == NET_FW_IP_PROTOCOL_UDP.0 || proto == NET_FW_IP_PROTOCOL_ANY.0;
                    if enabled && dir == NET_FW_RULE_DIR_IN && proto_ok {
                        let app = rule.ApplicationName().map(|b| String::from_utf16_lossy(&b)).unwrap_or_default();
                        let matched = if !app.trim().is_empty() {
                            norm_path(&expand_common_env(&app)) == exe_norm
                        } else {
                            let ports = rule.LocalPorts().map(|b| String::from_utf16_lossy(&b)).unwrap_or_default();
                            !ports.trim().is_empty() && port_matches_27300(&ports)
                        };
                        if matched {
                            let profiles = rule.Profiles().unwrap_or(0);
                            if let Ok(action) = rule.Action() {
                                if action == NET_FW_ACTION_ALLOW {
                                    allowed_mask |= profiles;
                                } else if action == NET_FW_ACTION_BLOCK {
                                    blocked_mask |= profiles;
                                }
                            }
                        }
                    }
                }

                // Clear VARIANT each iteration so VariantClear releases the COM object immediately.
                var[0] = VARIANT::default();
            }

            let ok_for = |blocking: bool, bit: i32| -> bool {
                !blocking || (((allowed_mask & bit) != 0) && ((blocked_mask & bit) == 0))
            };

            Ok(FirewallStatus {
                active_profiles,
                domain_ok: ok_for(dom_blocking, NET_FW_PROFILE2_DOMAIN.0),
                private_ok: ok_for(priv_blocking, NET_FW_PROFILE2_PRIVATE.0),
                public_ok: ok_for(pub_blocking, NET_FW_PROFILE2_PUBLIC.0),
            })
        }
    };

    query().unwrap_or_else(|_| FirewallStatus::all_ok(0))
}
