//! Bluetooth LE scanning for phone discovery and passive fallback-abort beacon monitoring.

use std::sync::Arc;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::mpsc::{self, Receiver};
use std::time::{Duration, Instant};

use mcast_core::PairId;
use mcast_core::discovery::{BlePayload, Selected, Selector, match_ble_hint};
use windows::Devices::Bluetooth::Advertisement::*;
use windows::Devices::Bluetooth::BluetoothAdapter;
use windows::Devices::Radios::RadioState;
use windows::Foundation::TypedEventHandler;
use windows::Security::Cryptography::CryptographicBuffer;
use windows::core::{Array, GUID, Ref, RuntimeType};
use windows_future::{AsyncStatus, IAsyncOperation};

const SERVICE: GUID = GUID::from_u128(0x6d636173_7400_4d43_8a53_540000000001);
const ABORT_SERVICE: GUID = GUID::from_u128(0x6d636173_7400_4d43_8a53_540000000002);
const COMPANY: u16 = 0xFFFF;

pub type Found = BlePayload;

fn wait<T: RuntimeType + 'static>(op: IAsyncOperation<T>, ms: u64) -> windows::core::Result<T> {
    let t = Instant::now();
    while op.Status()? == AsyncStatus::Started {
        if t.elapsed() > Duration::from_millis(ms) {
            let _ = op.Cancel();
            return Err(windows::core::Error::empty());
        }
        std::thread::sleep(Duration::from_millis(5));
    }
    op.GetResults()
}

pub fn available() -> bool {
    let check = || -> windows::core::Result<bool> {
        let a = wait(BluetoothAdapter::GetDefaultAsync()?, 3000)?;
        if !a.IsLowEnergySupported()? {
            return Ok(false);
        }
        let r = wait(a.GetRadioAsync()?, 3000)?;
        Ok(r.State()? == RadioState::On)
    };
    check().unwrap_or(false)
}

pub struct Scanner {
    watcher: BluetoothLEAdvertisementWatcher,
    token: i64,
    rx: Receiver<(Found, i16)>,
}

impl Scanner {
    pub fn start() -> windows::core::Result<Scanner> {
        let watcher = BluetoothLEAdvertisementWatcher::new()?;
        watcher.SetScanningMode(BluetoothLEScanningMode::Active)?;
        watcher.AdvertisementFilter()?.Advertisement()?.ServiceUuids()?.Append(SERVICE)?;
        let (tx, rx) = mpsc::channel();
        let token = watcher.Received(&TypedEventHandler::new(move |_, a: Ref<BluetoothLEAdvertisementReceivedEventArgs>| {
            let a = a.ok()?;
            let list = a.Advertisement()?.GetManufacturerDataByCompanyId(COMPANY)?;
            if list.Size()? == 0 {
                return Ok(());
            }
            let mut buf = Array::<u8>::new();
            CryptographicBuffer::CopyToByteArray(&list.GetAt(0)?.Data()?, &mut buf)?;
            if let Ok(id) = Found::try_from(buf.as_slice()) {
                let _ = tx.send((id, a.RawSignalStrengthInDBm()?));
            }
            Ok(())
        }))?;
        watcher.Start()?;
        Ok(Scanner { watcher, token, rx })
    }

    /// Collects nearby phone advertisements for a short window and selects the best candidate.
    pub fn poll(&self, ms: u64, selector: &mut Selector, trusted: &[PairId], epoch: Instant) -> windows::core::Result<Option<Selected>> {
        if let Ok(first) = self.rx.recv_timeout(Duration::from_millis(ms)) {
            selector.observe(first.0, first.1, epoch.elapsed().as_millis() as u64);
            let until = Instant::now() + Duration::from_millis(350);
            while let Some(left) = until.checked_duration_since(Instant::now()) {
                match self.rx.recv_timeout(left) {
                    Ok(f) => selector.observe(f.0, f.1, epoch.elapsed().as_millis() as u64),
                    Err(_) => break,
                }
            }
            if let Some(best) = selector.pick(trusted, epoch.elapsed().as_millis() as u64) {
                return Ok(Some(best));
            }
            return Ok(None);
        }
        if let Some(best) = selector.pick(trusted, epoch.elapsed().as_millis() as u64) {
            return Ok(Some(best));
        }
        if self.watcher.Status()? == BluetoothLEAdvertisementWatcherStatus::Aborted {
            return Err(windows::core::Error::empty());
        }
        Ok(None)
    }
}

impl Drop for Scanner {
    fn drop(&mut self) {
        let _ = self.watcher.Stop();
        let _ = self.watcher.RemoveReceived(self.token);
    }
}

/// Passive watcher for the paired phone's BLE fallback-abort beacon (zero GATT).
pub struct AbortWatch {
    watcher: BluetoothLEAdvertisementWatcher,
    token: i64,
}

impl AbortWatch {
    pub fn start(pair_id: PairId, cancel: Arc<AtomicBool>) -> windows::core::Result<AbortWatch> {
        let watcher = BluetoothLEAdvertisementWatcher::new()?;
        watcher.SetScanningMode(BluetoothLEScanningMode::Passive)?;
        watcher.AdvertisementFilter()?.Advertisement()?.ServiceUuids()?.Append(ABORT_SERVICE)?;
        let token = watcher.Received(&TypedEventHandler::new(move |_, a: Ref<BluetoothLEAdvertisementReceivedEventArgs>| {
            let a = a.ok()?;
            let list = a.Advertisement()?.GetManufacturerDataByCompanyId(COMPANY)?;
            if list.Size()? == 0 {
                return Ok(());
            }
            let mut buf = Array::<u8>::new();
            CryptographicBuffer::CopyToByteArray(&list.GetAt(0)?.Data()?, &mut buf)?;
            if let Ok(id) = Found::try_from(buf.as_slice()) {
                if match_ble_hint(&id, &[pair_id]).is_some() {
                    cancel.store(true, Ordering::Relaxed);
                }
            }
            Ok(())
        }))?;
        watcher.Start()?;
        Ok(AbortWatch { watcher, token })
    }
}

impl Drop for AbortWatch {
    fn drop(&mut self) {
        let _ = self.watcher.Stop();
        let _ = self.watcher.RemoveReceived(self.token);
    }
}
