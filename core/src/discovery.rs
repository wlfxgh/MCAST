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

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn trusted_beats_stronger_untrusted() {
        let pid = [7u8; 32];
        let trusted_p = make_ble_payload(Some(&pid));
        let untrusted_p = make_ble_payload(None);
        let mut sel = Selector::new();
        sel.observe(untrusted_p, -40, 100);
        sel.observe(trusted_p, -65, 120);
        let picked = sel.pick(&[pid], 200).unwrap();
        assert_eq!(picked.payload, trusted_p);
        assert_eq!(picked.trusted, Some(pid));
        assert_eq!(picked.candidates, 2);
    }

    #[test]
    fn stronger_rssi_wins_within_same_trust_tier() {
        let p1 = [1u8; 32];
        let p2 = [2u8; 32];
        let a = make_ble_payload(Some(&p1));
        let b = make_ble_payload(Some(&p2));
        let mut sel = Selector::new();
        sel.observe(a, -70, 100);
        sel.observe(b, -50, 120);
        assert_eq!(sel.pick(&[p1, p2], 200).unwrap().payload, b);

        let u1 = [10, 11, 12, 13, 14, 15];
        let u2 = [20, 21, 22, 23, 24, 25];
        let mut sel2 = Selector::new();
        sel2.observe(u1, -60, 100);
        sel2.observe(u2, -45, 110);
        assert_eq!(sel2.pick(&[], 200).unwrap().payload, u2);
    }

    #[test]
    fn failed_candidate_yields_and_retries_after_floor() {
        let p1 = [3u8; 32];
        let p2 = [4u8; 32];
        let a = make_ble_payload(Some(&p1));
        let b = make_ble_payload(Some(&p2));
        let mut sel = Selector::new();
        sel.observe(a, -40, 100);
        sel.observe(b, -60, 110);
        sel.mark_failed(a, 200);
        assert_eq!(sel.pick(&[p1, p2], 500).unwrap().payload, b);
        sel.observe(a, -40, 4_000);
        sel.observe(b, -60, 4_000);
        assert_eq!(sel.pick(&[p1, p2], 4_000).unwrap().payload, b);

        let mut solo = Selector::new();
        solo.observe(a, -45, 100);
        solo.mark_failed(a, 200);
        assert!(solo.pick(&[p1], 2_000).is_none());
        solo.observe(a, -45, 3_500);
        assert_eq!(solo.pick(&[p1], 3_500).unwrap().payload, a);
    }

    #[test]
    fn stale_candidates_expire() {
        let a = make_ble_payload(None);
        let mut sel = Selector::new();
        sel.observe(a, -45, 100);
        assert!(sel.pick(&[], 3_200).is_none());
    }

    #[test]
    fn payload_rotates_and_matches_only_owner() {
        let pid = [9u8; 32];
        let other = [8u8; 32];
        let mut p1 = make_ble_payload(Some(&pid));
        let p2 = make_ble_payload(Some(&pid));
        if p1 == p2 {
            p1 = make_ble_payload(Some(&pid));
        }
        assert_ne!(p1, p2);
        assert_eq!(match_ble_hint(&p1, &[pid]), Some(pid));
        assert_eq!(match_ble_hint(&p2, &[pid]), Some(pid));
        assert_eq!(match_ble_hint(&p1, &[other]), None);
    }
}
