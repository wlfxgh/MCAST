//! Privacy-preserving BLE discovery hints and multi-phone candidate selection.

use std::cmp::Reverse;
use std::collections::HashMap;

use sha2::{Digest, Sha256};

use crate::pairing::PairId;
use crate::protocol::random_bytes;

pub type BlePayload = [u8; 6];

const STALE_MS: u64 = 3_000;
const COOLDOWN_MS: u64 = 25_000;
const RETRY_FLOOR_MS: u64 = 3_000;

/// Computes the rotating 2-byte hint carried after the 4-byte nonce in a BLE advertisement.
pub fn ble_hint(pair_id: &PairId, nonce: &[u8; 4]) -> [u8; 2] {
    let mut h = Sha256::new();
    h.update(b"mcast-ble-hint-v1");
    h.update(pair_id);
    h.update(nonce);
    let out = h.finalize();
    [out[0], out[1]]
}

/// Builds a 6-byte BLE payload: 4 random nonce bytes plus a 2-byte PairID hint or random tag.
pub fn make_ble_payload(pair_id: Option<&PairId>) -> BlePayload {
    let nonce = random_bytes::<4>();
    let tail = match pair_id {
        Some(pid) => ble_hint(pid, &nonce),
        None => random_bytes::<2>(),
    };
    [nonce[0], nonce[1], nonce[2], nonce[3], tail[0], tail[1]]
}

/// Matches a BLE advertisement payload against known trusted PairIDs.
pub fn match_ble_hint(payload: &BlePayload, trusted: &[PairId]) -> Option<PairId> {
    let nonce = [payload[0], payload[1], payload[2], payload[3]];
    let hint = [payload[4], payload[5]];
    trusted.iter().copied().find(|pid| ble_hint(pid, &nonce) == hint)
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Selected {
    pub payload: BlePayload,
    pub trusted: Option<PairId>,
    pub rssi: i16,
    pub candidates: usize,
}

#[derive(Clone, Copy, Debug)]
struct Candidate {
    rssi: i16,
    first_seen: u64,
    last_seen: u64,
}

/// Tracks nearby BLE phone advertisements and selects the best candidate.
#[derive(Default)]
pub struct Selector {
    candidates: HashMap<BlePayload, Candidate>,
    failed: HashMap<BlePayload, u64>,
}

impl Selector {
    pub fn new() -> Self {
        Self::default()
    }

    pub fn observe(&mut self, payload: BlePayload, rssi: i16, now_ms: u64) {
        self.candidates
            .entry(payload)
            .and_modify(|c| {
                c.rssi = ((c.rssi as i32 + rssi as i32) / 2) as i16;
                c.last_seen = now_ms;
            })
            .or_insert(Candidate { rssi, first_seen: now_ms, last_seen: now_ms });
    }

    pub fn mark_failed(&mut self, payload: BlePayload, now_ms: u64) {
        self.failed.insert(payload, now_ms);
    }

    pub fn pick(&mut self, trusted: &[PairId], now_ms: u64) -> Option<Selected> {
        self.candidates.retain(|_, c| now_ms.saturating_sub(c.last_seen) <= STALE_MS);
        self.failed.retain(|_, t| now_ms.saturating_sub(*t) <= COOLDOWN_MS);

        let mut eligible = Vec::new();
        for (&payload, &c) in &self.candidates {
            let failed_at = self.failed.get(&payload).copied();
            if failed_at.is_some_and(|t| now_ms.saturating_sub(t) < RETRY_FLOOR_MS) {
                continue;
            }
            let in_cooldown = failed_at.is_some();
            let matched = match_ble_hint(&payload, trusted);
            eligible.push((payload, matched, c.rssi, c.first_seen, in_cooldown));
        }

        let count = eligible.len();
        eligible
            .into_iter()
            .max_by_key(|(_, matched, rssi, first_seen, in_cooldown)| {
                (!*in_cooldown, matched.is_some(), *rssi, Reverse(*first_seen))
            })
            .map(|(payload, matched, rssi, _, _)| Selected {
                payload,
                trusted: matched,
                rssi,
                candidates: count,
            })
    }
}
