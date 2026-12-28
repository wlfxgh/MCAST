//! Real-time audio packetization, silence suppression, reordering and single-packet NACK.

use std::collections::BTreeMap;

use crate::protocol::{u16at, u32at, u64at};
use crate::video::{MS, Us};

pub const T_AUDIO: u8 = 20;
pub const T_AUDIO_NACK: u8 = 21;

pub const CODEC_PCM16: u8 = 0;
pub const SAMPLE_RATE: u32 = 48_000;
pub const CHANNELS: u8 = 2;
/// 5 ms per channel at 48 kHz.
pub const FRAME_SAMPLES: usize = 240;
pub const FRAME_BYTES: usize = FRAME_SAMPLES * 2 * 2;

const HDR: usize = 16;
const FLAG_SILENCE: u8 = 1;
const FLAG_RTX: u8 = 2;

const SILENCE_PEAK: u16 = 8;
const SILENCE_TAIL_PKTS: u32 = 20;
const HISTORY_PKTS: usize = 40;
const HISTORY_MAX_AGE: Us = 200 * MS;

#[derive(Clone, Debug)]
pub struct AudioChunk {
    pub seq: u32,
    pub pcm: Vec<u8>,
    pub silence: bool,
    pub sent_at: Us,
    pub latency_ms: f64,
}

pub struct Sender {
    next_seq: u32,
    history: BTreeMap<u32, (Us, Vec<u8>)>,
    silent_run: u32,
    suppressed: bool,
    pub sent_pkts: u64,
    pub rtx_pkts: u64,
    pub silent_suppressed: u64,
    pub bytes: u64,
}

impl Sender {
    pub fn new() -> Self {
        Sender {
            next_seq: 0,
            history: BTreeMap::new(),
            silent_run: 0,
            suppressed: false,
            sent_pkts: 0,
            rtx_pkts: 0,
            silent_suppressed: 0,
            bytes: 0,
        }
    }

    pub fn reset(&mut self) {
        self.silent_run = 0;
        self.suppressed = false;
        self.history.clear();
    }

    fn build(&mut self, now: Us, flags: u8, pcm: &[u8]) -> Vec<u8> {
        let seq = self.next_seq;
        self.next_seq = self.next_seq.wrapping_add(1);
        let mut pkt = Vec::with_capacity(HDR + pcm.len());
        pkt.push(T_AUDIO);
        pkt.push(CODEC_PCM16);
        pkt.push(CHANNELS);
        pkt.push(flags);
        pkt.extend_from_slice(&seq.to_be_bytes());
        pkt.extend_from_slice(&now.to_be_bytes());
        pkt.extend_from_slice(pcm);
        self.history.insert(seq, (now, pkt.clone()));
        while self.history.len() > HISTORY_PKTS {
            self.history.pop_first();
        }
        self.sent_pkts += 1;
        self.bytes += pkt.len() as u64;
        pkt
    }

    pub fn offer(&mut self, now: Us, pcm: &[u8]) -> Option<Vec<u8>> {
        if pcm.len() != FRAME_BYTES {
            return None;
        }
        let peak = pcm
            .chunks_exact(2)
            .map(|c| i16::from_le_bytes([c[0], c[1]]).unsigned_abs())
            .max()
            .unwrap_or(0);
        if peak < SILENCE_PEAK {
            self.silent_run = self.silent_run.saturating_add(1);
            if self.silent_run <= SILENCE_TAIL_PKTS {
                return Some(self.build(now, 0, pcm));
            }
            if self.silent_run == SILENCE_TAIL_PKTS + 1 && !self.suppressed {
                self.suppressed = true;
                return Some(self.build(now, FLAG_SILENCE, &[]));
            }
            self.silent_suppressed += 1;
            return None;
        }
        self.silent_run = 0;
        self.suppressed = false;
        Some(self.build(now, 0, pcm))
    }

    pub fn on_nack(&mut self, now: Us, b: &[u8]) -> Vec<Vec<u8>> {
        if b.len() < 3 || b[0] != T_AUDIO_NACK {
            return Vec::new();
        }
        let count = u16at(b, 1) as usize;
        if b.len() < 3 + count * 4 {
            return Vec::new();
        }
        let mut out = Vec::new();
        for i in 0..count {
            let seq = u32at(b, 3 + i * 4);
            if let Some((at, raw)) = self.history.get(&seq) {
                if now.saturating_sub(*at) <= HISTORY_MAX_AGE {
                    let mut p = raw.clone();
                    p[3] |= FLAG_RTX;
                    self.rtx_pkts += 1;
                    out.push(p);
                }
            }
        }
        out
    }
}

pub struct Receiver {
    next_seq: Option<u32>,
    pending: BTreeMap<u32, (Us, AudioChunk)>,
    gap_since: Option<Us>,
    nacked: BTreeMap<u32, (Us, u8)>,
    pub chunks: Vec<AudioChunk>,
    pub feedback: Vec<Vec<u8>>,
    pub rtt: Us,
    pub received: u64,
    pub lost: u64,
    pub recovered: u64,
    pub nacks: u64,
}

impl Receiver {
    pub fn new() -> Self {
        Receiver {
            next_seq: None,
            pending: BTreeMap::new(),
            gap_since: None,
            nacked: BTreeMap::new(),
            chunks: Vec::new(),
            feedback: Vec::new(),
            rtt: 10 * MS,
            received: 0,
            lost: 0,
            recovered: 0,
            nacks: 0,
        }
    }

    pub fn on_data(&mut self, now: Us, b: &[u8], clock_offset: Option<i64>) {
        if b.len() < HDR || b[0] != T_AUDIO || b[1] != CODEC_PCM16 || b[2] != CHANNELS {
            return;
        }
        let flags = b[3];
        let silence = flags & FLAG_SILENCE != 0;
        let is_rtx = flags & FLAG_RTX != 0;
        if silence {
            if b.len() != HDR {
                return;
            }
        } else if b.len() != HDR + FRAME_BYTES {
            return;
        }
        let seq = u32at(b, 4);
        let sent_at = u64at(b, 8);
        let latency_ms = clock_offset.map_or(0.0, |o| ((now as i64 - (sent_at as i64 + o)) as f64 / 1000.0).max(0.0));
        self.received += 1;

        match self.next_seq {
            None => {
                self.pending.clear();
                self.nacked.clear();
                self.gap_since = None;
                self.next_seq = Some(seq);
            }
            Some(next) if seq > next.saturating_add(60) => {
                self.pending.clear();
                self.nacked.clear();
                self.gap_since = None;
                self.next_seq = Some(seq);
            }
            Some(next) if seq < next => return,
            Some(_) => {}
        }

        if is_rtx {
            self.recovered += 1;
        }
        let chunk = AudioChunk {
            seq,
            pcm: if silence { Vec::new() } else { b[HDR..].to_vec() },
            silence,
            sent_at,
            latency_ms,
        };
        self.pending.insert(seq, (now, chunk));
        self.nacked.remove(&seq);
        self.drain();

        if let Some(next) = self.next_seq {
            if seq > next {
                self.gap_since.get_or_insert(now);
                let mut miss = Vec::new();
                for s in next..seq {
                    if !self.pending.contains_key(&s) && !self.nacked.contains_key(&s) {
                        miss.push(s);
                        if miss.len() >= 8 {
                            break;
                        }
                    }
                }
                if !miss.is_empty() {
                    self.emit_nack(now, &miss);
                }
            }
        }
    }

    pub fn tick(&mut self, now: Us) {
        let Some(mut next) = self.next_seq else { return };
        let Some(&high) = self.pending.keys().next_back() else {
            self.gap_since = None;
            return;
        };
        let Some(since) = self.gap_since else { return };
        let retry = (12 * MS).max(self.rtt + 5 * MS);
        let hold = (self.rtt * 2 + 8 * MS).clamp(20 * MS, 55 * MS);

        if now.saturating_sub(since) >= hold {
            while next <= high && !self.pending.contains_key(&next) {
                self.nacked.remove(&next);
                self.lost += 1;
                self.chunks.push(AudioChunk {
                    seq: next,
                    pcm: vec![0u8; FRAME_BYTES],
                    silence: false,
                    sent_at: 0,
                    latency_ms: 0.0,
                });
                next += 1;
            }
            self.next_seq = Some(next);
            self.gap_since = None;
            self.drain();
            if self.next_seq.is_some() && !self.pending.is_empty() {
                self.gap_since = Some(now);
            }
            return;
        }

        let mut miss = Vec::new();
        for s in next..high {
            if self.pending.contains_key(&s) {
                continue;
            }
            if let Some((sent_at, tries)) = self.nacked.get(&s) {
                if *tries < 2 && now.saturating_sub(*sent_at) >= retry {
                    miss.push(s);
                    if miss.len() >= 8 {
                        break;
                    }
                }
            }
        }
        if !miss.is_empty() {
            self.emit_nack(now, &miss);
        }
    }

    fn emit_nack(&mut self, now: Us, seqs: &[u32]) {
        let mut p = Vec::with_capacity(3 + seqs.len() * 4);
        p.push(T_AUDIO_NACK);
        p.extend_from_slice(&(seqs.len() as u16).to_be_bytes());
        for &s in seqs {
            p.extend_from_slice(&s.to_be_bytes());
            self.nacked.entry(s).and_modify(|(t, n)| { *t = now; *n += 1; }).or_insert((now, 1));
        }
        self.nacks += 1;
        self.feedback.push(p);
    }

    fn drain(&mut self) {
        while let Some(next) = self.next_seq {
            let Some((_, c)) = self.pending.remove(&next) else { break };
            let is_silence = c.silence;
            self.chunks.push(c);
            if is_silence {
                self.next_seq = None;
                self.pending.clear();
                self.nacked.clear();
                self.gap_since = None;
                return;
            }
            self.next_seq = Some(next.wrapping_add(1));
        }
        if self.pending.is_empty() {
            self.gap_since = None;
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn pcm_level(v: i16) -> Vec<u8> {
        let b = v.to_le_bytes();
        let mut out = Vec::with_capacity(FRAME_BYTES);
        for _ in 0..(FRAME_BYTES / 2) {
            out.extend_from_slice(&b);
        }
        out
    }

    #[test]
    fn silence_suppression_and_clean_resume() {
        let mut s = Sender::new();
        let mut r = Receiver::new();
        let loud = pcm_level(2000);
        let quiet = pcm_level(0);

        let p0 = s.offer(1000, &loud).unwrap();
        r.on_data(2000, &p0, None);
        assert_eq!(r.chunks.len(), 1);
        assert!(!r.chunks[0].silence);

        let mut sent_tail = 0;
        let mut got_marker = false;
        for i in 0..30 {
            if let Some(p) = s.offer(2000 + i * 5000, &quiet) {
                r.on_data(3000 + i * 5000, &p, None);
                if p[3] & FLAG_SILENCE != 0 {
                    got_marker = true;
                } else {
                    sent_tail += 1;
                }
            }
        }
        assert_eq!(sent_tail, SILENCE_TAIL_PKTS);
        assert!(got_marker);
        assert_eq!(s.silent_suppressed, 9);
        assert!(r.feedback.is_empty());

        let p_resume = s.offer(500_000, &loud).unwrap();
        r.on_data(501_000, &p_resume, None);
        assert!(r.feedback.is_empty());
        assert!(!r.chunks.last().unwrap().silence);
    }

    #[test]
    fn single_and_burst_loss_recovered_by_nack() {
        let mut s = Sender::new();
        let mut r = Receiver::new();
        let loud = pcm_level(3000);
        let mut pkts = Vec::new();
        for i in 0..6u64 {
            pkts.push(s.offer(i * 5 * MS + MS, &loud).unwrap());
        }
        r.on_data(2 * MS, &pkts[0], None);
        r.on_data(22 * MS, &pkts[4], None);
        r.on_data(27 * MS, &pkts[5], None);
        assert_eq!(r.chunks.len(), 1);
        assert_eq!(r.feedback.len(), 1);

        let fb = std::mem::take(&mut r.feedback);
        let mut rtx = Vec::new();
        for f in fb {
            rtx.extend(s.on_nack(25 * MS, &f));
        }
        assert_eq!(rtx.len(), 3);
        for p in rtx {
            r.on_data(30 * MS, &p, None);
        }
        assert_eq!(r.chunks.len(), 6);
        assert_eq!(r.recovered, 3);
        assert_eq!(r.lost, 0);
        let seqs: Vec<u32> = r.chunks.iter().map(|c| c.seq).collect();
        assert_eq!(seqs, vec![0, 1, 2, 3, 4, 5]);
    }

    #[test]
    fn unrecoverable_gap_expires_after_hold() {
        let mut s = Sender::new();
        let mut r = Receiver::new();
        r.rtt = 10 * MS;
        let loud = pcm_level(1500);
        let p0 = s.offer(1 * MS, &loud).unwrap();
        let _p1 = s.offer(6 * MS, &loud).unwrap();
        let p2 = s.offer(11 * MS, &loud).unwrap();

        r.on_data(2 * MS, &p0, None);
        r.on_data(12 * MS, &p2, None);
        assert_eq!(r.chunks.len(), 1);

        r.tick(20 * MS);
        assert_eq!(r.chunks.len(), 1);
        assert_eq!(r.lost, 0);

        r.tick(45 * MS);
        assert_eq!(r.lost, 1);
        assert_eq!(r.chunks.len(), 3);
        assert_eq!(r.chunks[1].seq, 1);
        assert!(r.chunks[1].pcm.iter().all(|&b| b == 0));
        assert_eq!(r.chunks[2].seq, 2);
    }
}
