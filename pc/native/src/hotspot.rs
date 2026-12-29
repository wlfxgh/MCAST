//! Windows Mobile Hotspot manager with Wi-Fi Direct Legacy SoftAP fallback.

use std::time::{Duration, Instant};

use windows::Devices::WiFiDirect::{
    WiFiDirectAdvertisementListenStateDiscoverability, WiFiDirectAdvertisementPublisher,
    WiFiDirectAdvertisementPublisherStatus,
};
use windows::Networking::Connectivity::NetworkInformation;
use windows::Networking::NetworkOperators::{
    NetworkOperatorTetheringManager, TetheringOperationStatus, TetheringOperationalState,
};
use windows::Security::Credentials::PasswordCredential;
use windows::core::HSTRING;
use windows_future::AsyncStatus;

use crate::lan;

#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct HotspotInfo {
    pub active: bool,
    pub ssid: String,
    pub pass: String,
    pub ip: String,
    pub error: String,
}

enum Backend {
    None,
    Tethering {
        manager: NetworkOperatorTetheringManager,
        started_by_us: bool,
    },
    LegacySoftAp {
        publisher: WiFiDirectAdvertisementPublisher,
    },
}

pub struct HotspotManager {
    backend: Backend,
    info: HotspotInfo,
}

impl Default for HotspotManager {
    fn default() -> Self {
        Self::new()
    }
}

impl HotspotManager {
    pub fn new() -> Self {
        HotspotManager {
            backend: Backend::None,
            info: HotspotInfo::default(),
        }
    }

    pub fn is_active(&self) -> bool {
        self.info.active
    }

    pub fn current_ip(&self) -> String {
        lan::hotspot_iface_ip().unwrap_or_else(|| "192.168.137.1".into())
    }

    pub fn sync_state(&mut self) -> Option<HotspotInfo> {
        if let Backend::LegacySoftAp { .. } = self.backend {
            let ip = self.current_ip();
            if self.info.ip != ip {
                self.info.ip = ip;
                return Some(self.info.clone());
            }
            return None;
        }
        let prev_started_by_us = match &self.backend {
            Backend::Tethering { started_by_us, .. } => *started_by_us,
            _ => false,
        };
        if let Ok(profile) = NetworkInformation::GetInternetConnectionProfile() {
            if let Ok(mgr) = NetworkOperatorTetheringManager::CreateFromConnectionProfile(&profile) {
                if mgr.TetheringOperationalState().is_ok_and(|s| s == TetheringOperationalState::On) {
                    let (ssid, pass) = read_tethering_config(&mgr);
                    let ip = self.current_ip();
                    let next = HotspotInfo {
                        active: true,
                        ssid,
                        pass,
                        ip,
                        error: String::new(),
                    };
                    let changed = self.info != next;
                    self.info = next;
                    self.backend = Backend::Tethering {
                        manager: mgr,
                        started_by_us: prev_started_by_us,
                    };
                    return changed.then(|| self.info.clone());
                }
            }
        }
        if self.info.active {
            self.backend = Backend::None;
            self.info = HotspotInfo::default();
            return Some(self.info.clone());
        }
        None
    }

    pub fn probe_existing(&mut self) -> HotspotInfo {
        if let Backend::Tethering { .. } | Backend::LegacySoftAp { .. } = self.backend {
            if self.info.active {
                self.info.ip = self.current_ip();
                return self.info.clone();
            }
        }
        if let Ok(profile) = NetworkInformation::GetInternetConnectionProfile() {
            if let Ok(mgr) = NetworkOperatorTetheringManager::CreateFromConnectionProfile(&profile) {
                if mgr.TetheringOperationalState().is_ok_and(|s| s == TetheringOperationalState::On) {
                    let (ssid, pass) = read_tethering_config(&mgr);
                    let ip = self.current_ip();
                    self.info = HotspotInfo {
                        active: true,
                        ssid,
                        pass,
                        ip,
                        error: String::new(),
                    };
                    self.backend = Backend::Tethering {
                        manager: mgr,
                        started_by_us: false,
                    };
                    return self.info.clone();
                }
            }
        }
        self.info.clone()
    }

    pub fn start(&mut self) -> HotspotInfo {
        if self.info.active {
            self.info.ip = self.current_ip();
            return self.info.clone();
        }

        let tethering_err = match try_start_tethering() {
            Ok((mgr, ssid, pass, started_by_us)) => {
                let ip = wait_for_hotspot_ip(Duration::from_secs(3));
                self.info = HotspotInfo {
                    active: true,
                    ssid,
                    pass,
                    ip,
                    error: String::new(),
                };
                self.backend = Backend::Tethering {
                    manager: mgr,
                    started_by_us,
                };
                return self.info.clone();
            }
            Err(e) => e,
        };

        match try_start_legacy_softap() {
            Ok((publisher, ssid, pass)) => {
                let ip = wait_for_hotspot_ip(Duration::from_secs(3));
                self.info = HotspotInfo {
                    active: true,
                    ssid,
                    pass,
                    ip,
                    error: String::new(),
                };
                self.backend = Backend::LegacySoftAp { publisher };
                self.info.clone()
            }
            Err(e) => {
                self.info = HotspotInfo {
                    active: false,
                    ssid: String::new(),
                    pass: String::new(),
                    ip: String::new(),
                    error: format!("无法开启热点：{tethering_err}；备用方式失败：{e}"),
                };
                self.backend = Backend::None;
                self.info.clone()
            }
        }
    }

    pub fn stop(&mut self) {
        let prev = std::mem::replace(&mut self.backend, Backend::None);
        match prev {
            Backend::None => {}
            Backend::LegacySoftAp { publisher } => {
                let _ = publisher.Stop();
            }
            Backend::Tethering { manager, started_by_us } => {
                if started_by_us {
                    if let Ok(op) = manager.StopTetheringAsync() {
                        let t = Instant::now();
                        while op.Status().is_ok_and(|s| s == AsyncStatus::Started)
                            && t.elapsed() < Duration::from_secs(5)
                        {
                            std::thread::sleep(Duration::from_millis(100));
                        }
                        let _ = op.GetResults();
                    }
                }
            }
        }
        self.info = HotspotInfo::default();
    }
}

impl Drop for HotspotManager {
    fn drop(&mut self) {
        self.stop();
    }
}

fn read_tethering_config(mgr: &NetworkOperatorTetheringManager) -> (String, String) {
    let Ok(cfg) = mgr.GetCurrentAccessPointConfiguration() else {
        return (String::new(), String::new());
    };
    let ssid = cfg.Ssid().map(|s| s.to_string_lossy()).unwrap_or_default();
    let pass = cfg.Passphrase().map(|s| s.to_string_lossy()).unwrap_or_default();
    (ssid, pass)
}

fn try_start_tethering() -> Result<(NetworkOperatorTetheringManager, String, String, bool), String> {
    let profile = NetworkInformation::GetInternetConnectionProfile()
        .map_err(|_| "无可用共享网络连接".to_string())?;
    let mgr = NetworkOperatorTetheringManager::CreateFromConnectionProfile(&profile)
        .map_err(|e| format!("初始化移动热点失败 ({})", e.code()))?;

    if mgr.TetheringOperationalState().is_ok_and(|s| s == TetheringOperationalState::On) {
        let (ssid, pass) = read_tethering_config(&mgr);
        return Ok((mgr, ssid, pass, false));
    }

    let op = mgr
        .StartTetheringAsync()
        .map_err(|e| format!("启动移动热点被拒绝 ({})", e.code()))?;
    let t = Instant::now();
    while op.Status().is_ok_and(|s| s == AsyncStatus::Started) && t.elapsed() < Duration::from_secs(15) {
        std::thread::sleep(Duration::from_millis(100));
    }
    if op.Status().is_ok_and(|s| s == AsyncStatus::Started) {
        let _ = op.Cancel();
        return Err("启动移动热点超时".into());
    }
    let res = op
        .GetResults()
        .map_err(|e| format!("移动热点启动失败 ({})", e.code()))?;
    let status = res
        .Status()
        .map_err(|e| format!("读取热点状态失败 ({})", e.code()))?;
    if status != TetheringOperationStatus::Success {
        let extra = res
            .AdditionalErrorMessage()
            .map(|s| s.to_string_lossy())
            .unwrap_or_default();
        return if extra.is_empty() {
            Err(format!("移动热点状态异常 ({})", status.0))
        } else {
            Err(extra)
        };
    }
    let (ssid, pass) = read_tethering_config(&mgr);
    Ok((mgr, ssid, pass, true))
}

fn random_passphrase() -> String {
    const ALPHA: &[u8] = b"ABCDEFGHJKLMNPQRSTUVWXYZ23456789";
    let raw = mcast_core::random_bytes::<8>();
    raw.into_iter().map(|b| ALPHA[(b as usize) % ALPHA.len()] as char).collect()
}

fn try_start_legacy_softap() -> Result<(WiFiDirectAdvertisementPublisher, String, String), String> {
    let publisher = WiFiDirectAdvertisementPublisher::new()
        .map_err(|e| format!("创建软热点失败 ({})", e.code()))?;
    let adv = publisher
        .Advertisement()
        .map_err(|e| format!("读取软热点配置失败 ({})", e.code()))?;
    adv.SetIsAutonomousGroupOwnerEnabled(true)
        .map_err(|e| format!("启用自主组主失败 ({})", e.code()))?;
    adv.SetListenStateDiscoverability(WiFiDirectAdvertisementListenStateDiscoverability::Intensive)
        .map_err(|e| format!("设置可发现性失败 ({})", e.code()))?;

    let legacy = adv
        .LegacySettings()
        .map_err(|e| format!("读取兼容热点设置失败 ({})", e.code()))?;
    legacy
        .SetIsEnabled(true)
        .map_err(|e| format!("启用兼容热点失败 ({})", e.code()))?;

    let desired_ssid = HSTRING::from("DIRECT-MC-MCAST");
    let desired_pass = HSTRING::from(random_passphrase());
    let _ = legacy.SetSsid(&desired_ssid);
    if let Ok(cred) = PasswordCredential::CreatePasswordCredential(
        &HSTRING::from("mcast"),
        &HSTRING::from("hotspot"),
        &desired_pass,
    ) {
        let _ = legacy.SetPassphrase(&cred);
    }

    publisher
        .Start()
        .map_err(|e| format!("启动兼容热点失败 ({})", e.code()))?;
    let t = Instant::now();
    while publisher
        .Status()
        .is_ok_and(|s| s == WiFiDirectAdvertisementPublisherStatus::Created)
        && t.elapsed() < Duration::from_secs(3)
    {
        std::thread::sleep(Duration::from_millis(50));
    }
    let st = publisher
        .Status()
        .map_err(|e| format!("读取热点状态失败 ({})", e.code()))?;
    if st != WiFiDirectAdvertisementPublisherStatus::Started {
        let _ = publisher.Stop();
        return Err(format!("软热点未就绪 ({})", st.0));
    }

    let ssid = legacy
        .Ssid()
        .map(|s| s.to_string_lossy())
        .ok()
        .filter(|s| !s.is_empty())
        .unwrap_or_else(|| "DIRECT-MC-MCAST".into());
    let pass = legacy
        .Passphrase()
        .and_then(|c| c.Password())
        .map(|s| s.to_string_lossy())
        .unwrap_or_else(|_| desired_pass.to_string_lossy());
    Ok((publisher, ssid, pass))
}

fn wait_for_hotspot_ip(timeout: Duration) -> String {
    let t = Instant::now();
    while t.elapsed() < timeout {
        if let Some(ip) = lan::hotspot_iface_ip() {
            return ip;
        }
        std::thread::sleep(Duration::from_millis(150));
    }
    lan::hotspot_iface_ip().unwrap_or_else(|| "192.168.137.1".into())
}
