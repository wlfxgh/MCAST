//! Wi-Fi Direct advertiser and connection acceptor for MCAST PC.

use std::net::IpAddr;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::mpsc;
use std::time::{Duration, Instant};

use windows::Devices::WiFiDirect::*;
use windows::Foundation::TypedEventHandler;
use windows::Security::Cryptography::CryptographicBuffer;
use windows_future::AsyncStatus;

pub const OUI: [u8; 3] = [0x02, 0x4D, 0x43];

pub struct Link {
    device: WiFiDirectDevice,
    _listener: Option<WiFiDirectConnectionListener>,
    pub local: IpAddr,
    pub remote: IpAddr,
}

fn endpoints(device: &WiFiDirectDevice) -> windows::core::Result<Option<(IpAddr, IpAddr)>> {
    for _ in 0..50 {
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
        Ok(Advertiser { publisher, listener, rx, token, client, tried: false })
    }

    pub fn accept(&mut self, stop: &AtomicBool, cancel: Option<&AtomicBool>, wait: Duration) -> windows::core::Result<Option<Link>> {
        let Ok(req) = self.rx.recv_timeout(wait) else { return Ok(None) };
        self.tried = true;
        let info = req.DeviceInformation()?;
        let p = WiFiDirectConnectionParameters::new()?;
        p.SetGroupOwnerIntent(if self.client { 0 } else { 15 })?;
        p.SetPreferredPairingProcedure(WiFiDirectPairingProcedure::GroupOwnerNegotiation)?;
        p.PreferenceOrderedConfigurationMethods()?.Append(WiFiDirectConfigurationMethod::PushButton)?;
        let op = WiFiDirectDevice::FromIdAsync2(&info.Id()?, &p)?;
        let t = Instant::now();
        let limit = Duration::from_secs(if self.client { 35 } else { 40 });
        while op.Status()? == AsyncStatus::Started
            && t.elapsed() < limit
            && !stop.load(Ordering::Relaxed)
            && !cancel.is_some_and(|c| c.load(Ordering::Relaxed))
        {
            std::thread::sleep(Duration::from_millis(50));
        }
        if op.Status()? == AsyncStatus::Started {
            let _ = op.Cancel();
            let _ = req.Close();
            if cancel.is_some_and(|c| c.load(Ordering::Relaxed)) {
                std::thread::sleep(Duration::from_millis(300));
                return Ok(None);
            }
            self.restart()?;
            return Ok(None);
        }
        let r = op.GetResults();
        let _ = req.Close();
        let device = match r {
            Ok(d) => d,
            Err(_) => {
                self.restart()?;
                return Ok(None);
            }
        };
        if let Some((local, remote)) = endpoints(&device)? {
            let _ = self.publisher.Stop();
            return Ok(Some(Link { device, _listener: Some(self.listener.clone()), local, remote }));
        }
        let _ = device.Close();
        self.restart()?;
        Ok(None)
    }

    fn restart(&mut self) -> windows::core::Result<()> {
        if self.client {
            return Ok(());
        }
        let _ = self.publisher.Stop();
        std::thread::sleep(Duration::from_millis(300));
        *self = Advertiser::open(self.token, self.client)?;
        Ok(())
    }
}
