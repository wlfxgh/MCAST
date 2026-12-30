//! Wi-Fi Direct advertiser and connection acceptor for MCAST PC.

use std::net::IpAddr;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::mpsc;
use std::time::{Duration, Instant};

use windows::Devices::Enumeration::{
    DeviceInformationPairing, DevicePairingKinds, DevicePairingProtectionLevel,
    DevicePairingRequestedEventArgs, DevicePairingResultStatus,
};
use windows::Devices::WiFiDirect::*;
use windows::Foundation::TypedEventHandler;
use windows::Security::Cryptography::CryptographicBuffer;
use windows_future::{AsyncStatus, IAsyncOperation};

pub const OUI: [u8; 3] = [0x02, 0x4D, 0x43];

pub struct Link {
    device: WiFiDirectDevice,
    _listener: Option<WiFiDirectConnectionListener>,
    pub local: IpAddr,
    pub remote: IpAddr,
}

fn is_interrupted(stop: &AtomicBool, cancel: Option<&AtomicBool>) -> bool {
    stop.load(Ordering::Relaxed) || cancel.is_some_and(|c| c.load(Ordering::Relaxed))
}

fn wait_op<T: windows::core::RuntimeType + 'static>(
    op: &IAsyncOperation<T>,
    limit: Duration,
    stop: &AtomicBool,
    cancel: Option<&AtomicBool>,
) -> windows::core::Result<Option<T>> {
    let t = Instant::now();
    while op.Status()? == AsyncStatus::Started && t.elapsed() < limit && !is_interrupted(stop, cancel) {
        std::thread::sleep(Duration::from_millis(50));
    }
    if op.Status()? == AsyncStatus::Started {
        let _ = op.Cancel();
        return Ok(None);
    }
    op.GetResults().map(Some)
}

fn custom_pair(
    pairing: &DeviceInformationPairing,
    params: &WiFiDirectConnectionParameters,
    limit: Duration,
    stop: &AtomicBool,
    cancel: Option<&AtomicBool>,
) -> Option<DevicePairingResultStatus> {
    let custom = pairing.Custom().ok()?;
    let token = custom
        .PairingRequested(&TypedEventHandler::new(
            move |_, args: windows::core::Ref<DevicePairingRequestedEventArgs>| {
                let args = args.ok()?;
                match args.PairingKind()? {
                    DevicePairingKinds::ConfirmOnly | DevicePairingKinds::DisplayPin => {
                        let _ = args.Accept();
                    }
                    _ => {}
                }
                Ok(())
            },
        ))
        .ok()?;
    let kinds = WiFiDirectConnectionParameters::GetDevicePairingKinds(
        WiFiDirectConfigurationMethod::PushButton,
    )
    .unwrap_or(DevicePairingKinds::ConfirmOnly);
    let res = custom
        .PairWithProtectionLevelAndSettingsAsync(kinds, DevicePairingProtectionLevel::Default, params)
        .ok()
        .and_then(|op| wait_op(&op, limit, stop, cancel).ok().flatten())
        .and_then(|r| r.Status().ok());
    let _ = custom.RemovePairingRequested(token);
    res
}

fn unpair_with_timeout(
    pairing: &DeviceInformationPairing,
    stop: &AtomicBool,
    cancel: Option<&AtomicBool>,
) {
    if let Ok(op) = pairing.UnpairAsync() {
        let _ = wait_op(&op, Duration::from_secs(5), stop, cancel);
    }
}

fn endpoints(
    device: &WiFiDirectDevice,
    stop: &AtomicBool,
    cancel: Option<&AtomicBool>,
) -> windows::core::Result<Option<(IpAddr, IpAddr)>> {
    for _ in 0..100 {
        if is_interrupted(stop, cancel) {
            return Ok(None);
        }
        if device.ConnectionStatus().is_ok_and(|s| s == WiFiDirectConnectionStatus::Disconnected) {
            return Ok(None);
        }
        if let Ok(pairs) = device.GetConnectionEndpointPairs() {
            for e in pairs {
                let l = e.LocalHostName()?.CanonicalName()?.to_string_lossy().parse::<IpAddr>();
                let r = e.RemoteHostName()?.CanonicalName()?.to_string_lossy().parse::<IpAddr>();
                if let (Ok(local), Ok(remote)) = (l, r) {
                    if local.is_ipv4() && remote.is_ipv4() {
                        return Ok(Some((local, remote)));
                    }
                }
            }
        }
        std::thread::sleep(Duration::from_millis(100));
    }
    Ok(None)
}

impl Link {
    pub fn alive(&self) -> bool {
        self.device.ConnectionStatus().is_ok_and(|s| s == WiFiDirectConnectionStatus::Connected)
    }
}

impl Drop for Link {
    fn drop(&mut self) {
        let _ = self.device.Close();
    }
}

pub struct Advertiser {
    publisher: WiFiDirectAdvertisementPublisher,
    listener: WiFiDirectConnectionListener,
    rx: mpsc::Receiver<WiFiDirectConnectionRequest>,
    token: Option<crate::ble::Found>,
    client: bool,
    pub tried: bool,
    pub last_error: Option<String>,
}

impl Drop for Advertiser {
    fn drop(&mut self) {
        // Stopping advertising immediately after connecting avoids severe latency spikes.
        let _ = self.publisher.Stop();
    }
}

impl Advertiser {
    pub fn start(token: Option<crate::ble::Found>) -> windows::core::Result<Advertiser> {
        Self::open(token, false)
    }

    pub fn open(token: Option<crate::ble::Found>, client: bool) -> windows::core::Result<Advertiser> {
        let (tx, rx) = mpsc::channel::<WiFiDirectConnectionRequest>();
        let listener = WiFiDirectConnectionListener::new()?;
        listener.ConnectionRequested(&TypedEventHandler::new(move |_, args: windows::core::Ref<WiFiDirectConnectionRequestedEventArgs>| {
            let _ = tx.send(args.ok()?.GetConnectionRequest()?);
            Ok(())
        }))?;
        let publisher = WiFiDirectAdvertisementPublisher::new()?;
        let adv = publisher.Advertisement()?;
        adv.SetIsAutonomousGroupOwnerEnabled(false)?;
        adv.SetListenStateDiscoverability(WiFiDirectAdvertisementListenStateDiscoverability::Normal)?;
        if let Ok(methods) = adv.SupportedConfigurationMethods() {
            let _ = methods.Clear();
            let _ = methods.Append(WiFiDirectConfigurationMethod::PushButton);
        }
        let ie = WiFiDirectInformationElement::new()?;
        ie.SetOui(&CryptographicBuffer::CreateFromByteArray(&OUI)?)?;
        ie.SetOuiType(1)?;
        let mut tag = if client { b"MCASC".to_vec() } else if token.is_some() { b"MCASP".to_vec() } else { b"MCAST".to_vec() };
        match token {
            Some(t) => tag.extend_from_slice(&t),
            None => tag.extend_from_slice(&mcast_core::random_bytes::<8>()),
        }
        ie.SetValue(&CryptographicBuffer::CreateFromByteArray(&tag)?)?;
        adv.InformationElements()?.Append(&ie)?;
        publisher.Start()?;
        let t = Instant::now();
        while publisher.Status()? == WiFiDirectAdvertisementPublisherStatus::Created && t.elapsed() < Duration::from_secs(2) {
            std::thread::sleep(Duration::from_millis(20));
        }
        crate::applog::log(
            "wfd",
            &format!("advertiser opened client={} status={:?}", client, publisher.Status().ok()),
        );
        Ok(Advertiser { publisher, listener, rx, token, client, tried: false, last_error: None })
    }

    pub fn accept(&mut self, stop: &AtomicBool, cancel: Option<&AtomicBool>, wait: Duration) -> windows::core::Result<Option<Link>> {
        let Ok(req) = self.rx.recv_timeout(wait) else { return Ok(None) };
        self.tried = true;
        self.last_error = None;
        let info = req.DeviceInformation()?;
        let id = info.Id()?;
        let pairing = info.Pairing().ok();
        let is_paired = pairing.as_ref().and_then(|pr| pr.IsPaired().ok()).unwrap_or(false);
        let can_pair = pairing.as_ref().and_then(|pr| pr.CanPair().ok()).unwrap_or(false);
        crate::applog::log(
            "wfd",
            &format!("incoming request client={} is_paired={} can_pair={}", self.client, is_paired, can_pair),
        );

        let p = WiFiDirectConnectionParameters::new()?;
        // Use GO Intent 14 instead of 15 to avoid FAIL_BOTH_GO_INTENT_15 deadlock on OEM ROMs.
        p.SetGroupOwnerIntent(if self.client { 0 } else { 14 })?;
        p.SetPreferredPairingProcedure(WiFiDirectPairingProcedure::GroupOwnerNegotiation)?;
        p.PreferenceOrderedConfigurationMethods()?.Append(WiFiDirectConfigurationMethod::PushButton)?;

        let limit = Duration::from_secs(if self.client { 45 } else { 28 });
        let mut pair_status: Option<DevicePairingResultStatus> = None;
        if !is_paired && can_pair {
            if let Some(pr) = &pairing {
                let mut st = custom_pair(pr, &p, Duration::from_secs(20), stop, cancel);
                crate::applog::log("wfd", &format!("custom_pair status={st:?}"));
                if st == Some(DevicePairingResultStatus::RemoteDeviceHasAssociation) && !is_interrupted(stop, cancel) {
                    unpair_with_timeout(pr, stop, cancel);
                    std::thread::sleep(Duration::from_millis(250));
                    st = custom_pair(pr, &p, Duration::from_secs(20), stop, cancel);
                    crate::applog::log("wfd", &format!("custom_pair retry status={st:?}"));
                }
                pair_status = st;
            }
        }

        let mut timed_out = false;
        let mut device = if !is_interrupted(stop, cancel) {
            match WiFiDirectDevice::FromIdAsync2(&id, &p).and_then(|op| wait_op(&op, limit, stop, cancel)) {
                Ok(Some(d)) => {
                    crate::applog::log("wfd", "FromIdAsync2 succeeded");
                    Some(d)
                }
                Ok(None) => {
                    timed_out = !is_interrupted(stop, cancel);
                    crate::applog::log("wfd", &format!("FromIdAsync2 returned None timed_out={timed_out}"));
                    None
                }
                Err(e) => {
                    crate::applog::log("wfd", &format!("FromIdAsync2 error={}", e.code()));
                    None
                }
            }
        } else {
            None
        };

        if device.is_none() && is_paired && !is_interrupted(stop, cancel) {
            if let Some(pr) = &pairing {
                crate::applog::log("wfd", "clearing stale pairing and retrying");
                unpair_with_timeout(pr, stop, cancel);
                std::thread::sleep(Duration::from_millis(250));
                pair_status = custom_pair(pr, &p, Duration::from_secs(20), stop, cancel);
                crate::applog::log("wfd", &format!("custom_pair after unpair status={pair_status:?}"));
                if !is_interrupted(stop, cancel) {
                    timed_out = false;
                    device = match WiFiDirectDevice::FromIdAsync2(&id, &p).and_then(|op| wait_op(&op, limit, stop, cancel)) {
                        Ok(Some(d)) => {
                            crate::applog::log("wfd", "FromIdAsync2 retry succeeded");
                            Some(d)
                        }
                        Ok(None) => {
                            timed_out = !is_interrupted(stop, cancel);
                            crate::applog::log("wfd", &format!("FromIdAsync2 retry None timed_out={timed_out}"));
                            None
                        }
                        Err(e) => {
                            crate::applog::log("wfd", &format!("FromIdAsync2 retry error={}", e.code()));
                            None
                        }
                    };
                }
            }
        }

        if device.is_none() && !is_interrupted(stop, cancel) {
            crate::applog::log("wfd", "trying FromIdAsync fallback");
            device = match WiFiDirectDevice::FromIdAsync(&id).and_then(|op| wait_op(&op, limit, stop, cancel)) {
                Ok(Some(d)) => {
                    timed_out = false;
                    crate::applog::log("wfd", "FromIdAsync fallback succeeded");
                    Some(d)
                }
                Ok(None) => {
                    timed_out = timed_out || !is_interrupted(stop, cancel);
                    crate::applog::log("wfd", &format!("FromIdAsync fallback None timed_out={timed_out}"));
                    None
                }
                Err(e) => {
                    crate::applog::log("wfd", &format!("FromIdAsync fallback error={}", e.code()));
                    None
                }
            };
        }

        let _ = req.Close();

        if is_interrupted(stop, cancel) {
            if let Some(d) = device {
                let _ = d.Close();
            }
            if cancel.is_some_and(|c| c.load(Ordering::Relaxed)) {
                std::thread::sleep(Duration::from_millis(300));
            }
            return Ok(None);
        }

        if let Some(d) = device {
            if let Some((local, remote)) = endpoints(&d, stop, cancel)? {
                crate::applog::log("wfd", &format!("endpoints ready local={local} remote={remote}"));
                let _ = self.publisher.Stop();
                self.last_error = None;
                return Ok(Some(Link { device: d, _listener: Some(self.listener.clone()), local, remote }));
            }
            let _ = d.Close();
            if !is_interrupted(stop, cancel) {
                crate::applog::log("wfd", "endpoints timed out");
                self.last_error = Some("未获取到直连 IP".into());
                self.restart()?;
            }
            return Ok(None);
        }

        let err_msg = if timed_out {
            "配对超时"
        } else if matches!(
            pair_status,
            Some(
                DevicePairingResultStatus::ConnectionRejected
                    | DevicePairingResultStatus::AuthenticationFailure
                    | DevicePairingResultStatus::RejectedByHandler
            )
        ) {
            "系统配对被拒/失败"
        } else {
            "系统配对失败"
        };
        crate::applog::log("wfd", &format!("accept failed: {err_msg} timed_out={timed_out} pair_status={pair_status:?}"));
        self.last_error = Some(err_msg.into());
        self.restart()?;
        Ok(None)
    }

    fn restart(&mut self) -> windows::core::Result<()> {
        while let Ok(stale) = self.rx.try_recv() {
            let _ = stale.Close();
        }
        if self.client {
            return Ok(());
        }
        let prev_err = self.last_error.take();
        let _ = self.publisher.Stop();
        std::thread::sleep(Duration::from_millis(300));
        *self = Advertiser::open(self.token, self.client)?;
        self.last_error = prev_err;
        Ok(())
    }
}
