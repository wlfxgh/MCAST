//! Video frame fragmentation, pacing, NACK retransmission and interleaved FEC recovery.

use std::collections::{BTreeMap, VecDeque};

use crate::fec;
use crate::protocol::{u16at, u32at, u64at};

pub type Us = u64;
pub const MS: Us = 1000;

pub const CHUNK: usize = 1100;
const HDR: usize = 24;
const IDLE: Us = 14 * MS;
const RETRY: Us = 16 * MS;
const GIVE_UP: Us = 150 * MS;
const SEND_LIMIT: Us = 100 * MS;
const PLI_GAP: Us = 300 * MS;
const MAX_FRAGS: usize = 4000;
const FEC_K: usize = 10;
const FEC_MAX: usize = 3;

pub const T_VIDEO: u8 = 1;
pub const T_NACK: u8 = 2;
pub const T_PLI: u8 = 3;
pub const T_NACK_FRAME: u8 = 4;

#[derive(Clone, Debug)]
pub struct Frame {
    pub data: Vec<u8>,
    pub key: bool,
    pub width: u16,
    pub height: u16,
    /// Sender clock timestamp in microseconds when the frame was offered.
    pub sent_at: Us,
}

fn blocks(count: usize) -> usize {
    count.div_ceil(FEC_K)
}

fn members(count: usize, b: usize) -> impl Iterator<Item = usize> {
    (b..count).step_by(blocks(count))
}

fn block_len(count: usize, last: usize, b: usize) -> usize {
    members(count, b).map(|i| if i + 1 == count { last } else { CHUNK }).max().unwrap_or(0)
}

fn total(count: usize, m: usize) -> usize {
    count + blocks(count) * m
}

struct Sent {
    at: Us,
    count: usize,
    frags: Vec<Vec<u8>>,
}

pub struct Sender {
    next: u32,
    history: BTreeMap<u32, Sent>,
    queue: VecDeque<(u32, u16)>,
    rtx: VecDeque<(u32, u16)>,
    pace_next: Us,
    last_key_req: Option<Us>,
    waiting_key: bool,
    pub want_key: bool,
    pub rtx_bytes: u64,
    pub bytes: u64,
    pub fec_bytes: u64,
    /// Parity fragments per block of up to ten data fragments.
    pub fec: usize,
    pub backlog_drops: u64,
    pub pace: f64,
    pub pli_gap: Us,
    turn: bool,
    held: Vec<Us>,
    key_at: Us,
}

impl Sender {
    pub fn new() -> Self {
        Sender {
            next: 0,
            history: BTreeMap::new(),
            queue: VecDeque::new(),
            rtx: VecDeque::new(),
            pace_next: 0,
            last_key_req: None,
            waiting_key: true,
            want_key: false,
            rtx_bytes: 0,
            bytes: 0,
            fec_bytes: 0,
            fec: 0,
            backlog_drops: 0,
            pace: 160.0,
            pli_gap: PLI_GAP,
            turn: false,
            held: Vec::new(),
            key_at: 0,
        }
    }

    fn request_key(&mut self, now: Us) {
        if self.last_key_req.is_none_or(|t| now - t >= self.pli_gap) {
            self.last_key_req = Some(now);
            self.want_key = true;
        }
    }

    pub fn offer(&mut self, now: Us, f: Frame) {
        if f.data.is_empty() {
            return;
        }
        let count = f.data.len().div_ceil(CHUNK);
        if count > MAX_FRAGS {
            return;
        }
        if let Some(&(id, idx)) = self.queue.front() {
            let head = self.history.get(&id);
            let age = head.map_or(0, |s| now - s.at);
            let key_head = head.is_some_and(|s| s.frags[0][1] & 1 == 1);
            let over = if self.pace < 100.0 {
                !key_head && self.queue.len() as f64 * (CHUNK + 80) as f64 * 8.0 / self.pace / 1000.0 > 400.0
            } else {
                age > SEND_LIMIT
            };
            if f.key || over {
                let keep = if idx > 0 { id + 1 } else { id };
                self.queue.retain(|(q, _)| *q < keep);
                self.history.retain(|k, _| *k < keep);
                self.next = keep;
                self.rtx.clear();
                if !f.key {
                    self.waiting_key = true;
                    self.backlog_drops += 1;
                }
            }
        }
        if self.waiting_key && !f.key {
            self.request_key(now);
            return;
        }
        self.waiting_key = false;
        let id = self.next;
        self.next = self.next.wrapping_add(1);
        self.bytes += f.data.len() as u64;
        let m = self.fec.min(FEC_MAX);
        let last = f.data.len() - (count - 1) * CHUNK;
        let mut hdr = Vec::with_capacity(HDR);
        hdr.push(T_VIDEO);
        hdr.push(f.key as u8 | (m as u8) << 1);
        hdr.extend_from_slice(&id.to_be_bytes());
        hdr.extend_from_slice(&[0, 0]);
        hdr.extend_from_slice(&(count as u16).to_be_bytes());
        hdr.extend_from_slice(&f.width.to_be_bytes());
        hdr.extend_from_slice(&f.height.to_be_bytes());
        hdr.extend_from_slice(&now.to_be_bytes());
        hdr.extend_from_slice(&(last as u16).to_be_bytes());
        let packet = |i: usize, c: &[u8]| {
            let mut v = Vec::with_capacity(HDR + c.len());
            v.extend_from_slice(&hdr);
            v[6..8].copy_from_slice(&(i as u16).to_be_bytes());
            v.extend_from_slice(c);
            v
        };
        let chunks: Vec<&[u8]> = f.data.chunks(CHUNK).collect();
        let mut frags = Vec::with_capacity(total(count, m));
        for (i, c) in chunks.iter().enumerate() {
            frags.push(packet(i, c));
        }
        if m > 0 {
            for b in 0..blocks(count) {
                let data: Vec<&[u8]> = members(count, b).map(|i| chunks[i]).collect();
                for (j, p) in fec::encode(&data, m, block_len(count, last, b)).into_iter().enumerate() {
                    self.fec_bytes += p.len() as u64;
                    frags.push(packet(count + b * m + j, &p));
                }
            }
        }
        for i in 0..frags.len() {
            self.queue.push_back((id, i as u16));
        }
        self.history.insert(id, Sent { at: now, count, frags });
        while self.history.len() > 60 {
            self.history.pop_first();
        }
    }

    pub fn take_held(&mut self) -> Us {
        if self.held.is_empty() {
            return 0;
        }
        self.held.sort_unstable();
        let h = self.held[self.held.len() / 2];
        self.held.clear();
        h
    }

    pub fn after_key(&self, now: Us) -> bool {
        self.key_at > 0 && now.saturating_sub(self.key_at) < 1000 * MS
    }

    pub fn pending(&self) -> bool {
        !self.queue.is_empty() || !self.rtx.is_empty()
    }

    pub fn tick(&mut self, now: Us, out: &mut Vec<Vec<u8>>) {
        while now >= self.pace_next {
            self.turn = !self.turn;
            let take_rtx = !self.rtx.is_empty() && (self.queue.is_empty() || self.turn || self.pace >= 100.0);
            let (item, is_rtx) = if take_rtx {
                (self.rtx.pop_front().unwrap(), true)
            } else if let Some(q) = self.queue.pop_front() {
                (q, false)
            } else {
                break;
            };
            let Some(s) = self.history.get(&item.0) else { continue };
            if !is_rtx {
                if s.frags[0][1] & 1 == 1 {
                    self.key_at = now;
                } else if item.1 == 0 && self.held.len() < 256 && now.saturating_sub(self.key_at) > 1000 * MS {
                    self.held.push(now.saturating_sub(s.at));
                }
            }
            let p = s.frags[item.1 as usize].clone();
            if is_rtx {
                self.rtx_bytes += p.len() as u64;
            }
            let cost = ((p.len() + 60) as f64 * 8.0 / self.pace) as Us;
            self.pace_next = self.pace_next.max(now.saturating_sub(3 * MS)) + cost;
            out.push(p);
        }
    }

    pub fn on_feedback(&mut self, now: Us, b: &[u8]) {
        match b[0] {
            T_NACK if b.len() >= 7 => {
                let id = u32at(b, 1);
                let n = u16at(b, 5) as usize;
                if b.len() < 7 + n * 2 {
                    return;
                }
                let keep = if self.pace < 100.0 { 600 * MS } else { GIVE_UP + SEND_LIMIT };
                if let Some(s) = self.history.get(&id) {
                    if now - s.at <= keep {
                        let unsent = self.queue.front().filter(|(q, _)| *q == id).map_or(usize::MAX, |(_, i)| *i as usize);
                        if self.queue.front().is_some_and(|(q, _)| *q < id) {
                            return;
                        }
                        for i in 0..n {
                            let idx = u16at(b, 7 + i * 2);
                            if (idx as usize) < s.count && (idx as usize) < unsent && !self.rtx.contains(&(id, idx)) {
                                self.rtx.push_back((id, idx));
                            }
                        }
                    }
                }
            }
            T_NACK_FRAME if b.len() >= 5 => {
                let id = u32at(b, 1);
                let keep = if self.pace < 100.0 { 600 * MS } else { GIVE_UP + SEND_LIMIT };
                if self.queue.front().is_some_and(|(q, _)| *q <= id) {
                    return;
                }
                if let Some(s) = self.history.get(&id) {
                    if now - s.at <= keep && s.count <= 60 {
                        for i in 0..s.frags.len() {
                            self.rtx.push_back((id, i as u16));
                        }
                    }
                }
            }
            T_PLI => self.request_key(now),
            _ => {}
        }
    }
}

struct Pending {
    first: Us,
    last_rx: Us,
    key: bool,
    width: u16,
    height: u16,
    sent_at: Us,
    last: usize,
    m: usize,
    parts: Vec<Option<Vec<u8>>>,
    parity: Vec<Option<Vec<u8>>>,
    top_parity: Option<usize>,
    got: usize,
    nack_at: Vec<Us>,
    tries: Vec<u8>,
}

impl Pending {
    fn done(&self) -> bool {
        self.got == self.parts.len()
    }
    fn repair(&mut self, b: usize) {
        let count = self.parts.len();
        let idx: Vec<usize> = members(count, b).collect();
        let missing = idx.iter().filter(|&&i| self.parts[i].is_none()).count();
        if missing == 0 {
            return;
        }
        let par = &self.parity[b * self.m..(b + 1) * self.m];
        if par.iter().filter(|p| p.is_some()).count() < missing {
            return;
        }
        let mut data: Vec<Option<Vec<u8>>> = idx.iter().map(|&i| self.parts[i].take()).collect();
        let ok = fec::recover(&mut data, par, block_len(count, self.last, b));
        for (&i, d) in idx.iter().zip(data) {
            self.parts[i] = d;
        }
        if ok {
            if let Some(p) = self.parts[count - 1].as_mut() {
                p.truncate(self.last);
            }
            self.got += missing;
        }
    }
    fn repairable(&self, i: usize, ended: bool) -> bool {
        if self.m == 0 {
            return false;
        }
        let count = self.parts.len();
        let b = i % blocks(count);
        let missing = members(count, b).filter(|&k| self.parts[k].is_none()).count();
        let mut avail = 0;
        for j in 0..self.m {
            let k = b * self.m + j;
            if self.parity[k].is_some() {
                avail += 1;
            } else if !ended && self.top_parity.is_none_or(|t| k + 3 > t) {
                avail += 1;
            }
        }
        missing <= avail
    }
    fn into_frame(self) -> Frame {
        let len = self.parts.iter().map(|p| p.as_ref().map_or(0, |v| v.len())).sum();
        let mut data = Vec::with_capacity(len);
        for p in self.parts.into_iter().flatten() {
            data.extend_from_slice(&p);
        }
        Frame { data, key: self.key, width: self.width, height: self.height, sent_at: self.sent_at }
    }
}

struct Seen {
    at: Us,
    bits: Vec<bool>,
    got: usize,
    closed: bool,
}

pub struct Receiver {
    pending: BTreeMap<u32, Pending>,
    next_show: u32,
    need_key: bool,
    last_pli: Option<Us>,
    highest: Option<u32>,
    lost: BTreeMap<u32, (Us, u8)>,
    seen: BTreeMap<u32, Seen>,
    seen_done: u32,
    base: Option<i64>,
    base_at: Us,
    delay: Vec<i64>,
    pub expected: u64,
    pub missing: u64,
    pub received: u64,
    pub recovered: u64,
    pub frames: Vec<Frame>,
    pub feedback: Vec<Vec<u8>>,
    pub dropped: u64,
    pub nacks: u64,
    pub rtt: Us,
    pub congested: bool,
}

impl Receiver {
    pub fn new() -> Self {
        Receiver {
            pending: BTreeMap::new(),
            next_show: 0,
            need_key: true,
            last_pli: None,
            highest: None,
            lost: BTreeMap::new(),
            seen: BTreeMap::new(),
            seen_done: 0,
            base: None,
            base_at: 0,
            delay: Vec::new(),
            expected: 0,
            missing: 0,
            received: 0,
            recovered: 0,
            frames: Vec::new(),
            feedback: Vec::new(),
            dropped: 0,
            nacks: 0,
            rtt: 10 * MS,
            congested: false,
        }
    }

    pub fn resync(&mut self) {
        self.need_key = true;
    }

    fn observe(&mut self, now: Us, id: u32, idx: usize, n: usize, sent_at: Us, len: usize) {
        self.received += len as u64;
        if id < self.seen_done {
            return;
        }
        if let Some((&old, s)) = self.seen.iter().next_back() {
            if id > old + 1 && !self.seen.contains_key(&(id - 1)) && id - old < 30 {
                let size = s.bits.len();
                for k in old + 1..id {
                    self.seen.entry(k).or_insert_with(|| Seen { at: now, bits: vec![false; size], got: 0, closed: false });
                }
            }
        }
        if self.seen.get(&id).is_some_and(|s| s.closed) {
            return;
        }
        let fresh = self.seen.get(&id).is_none_or(|s| s.got == 0);
        if fresh {
            let owd = now as i64 - sent_at as i64;
            let base = match self.base {
                Some(b) => (b + ((now - self.base_at) / 2000) as i64).min(owd),
                None => owd,
            };
            self.base = Some(base);
            self.base_at = now;
            self.delay.push(owd - base);
            self.seen.insert(id, Seen { at: now, bits: vec![false; n], got: 0, closed: false });
        }
        let s = self.seen.get_mut(&id).unwrap();
        s.at = now;
        if idx < s.bits.len() && !s.bits[idx] {
            s.bits[idx] = true;
            s.got += 1;
        }
    }

    fn settle(&mut self, now: Us) {
        let Some(high) = self.highest else { return };
        while let Some((&id, s)) = self.seen.iter().next() {
            if (id >= high && now - s.at < 150 * MS) || now - s.at < 20 * MS {
                break;
            }
            self.expected += s.bits.len() as u64;
            self.missing += (s.bits.len() - s.got) as u64;
            self.seen.remove(&id);
            self.seen_done = id + 1;
        }
    }

    fn mark_lost(&mut self, id: u32, idx: usize) {
        if let Some(s) = self.seen.get_mut(&id) {
            if idx < s.bits.len() && !s.bits[idx] {
                s.bits[idx] = true;
                s.got += 1;
                self.missing += 1;
            }
        }
    }

    pub fn take_delay(&mut self) -> u64 {
        if self.delay.is_empty() {
            return 0;
        }
        self.delay.sort_unstable();
        let d = self.delay[self.delay.len() / 2].max(0) as u64;
        self.delay.clear();
        d
    }

    pub fn on_data(&mut self, now: Us, b: &[u8]) {
        if b.len() <= HDR {
            return;
        }
        let key = b[1] & 1 == 1;
        let m = (b[1] >> 1) as usize;
        let id = u32at(b, 2);
        let idx = u16at(b, 6) as usize;
        let count = u16at(b, 8) as usize;
        let last = u16at(b, 22) as usize;
        if count == 0 || count > MAX_FRAGS || m > FEC_MAX || last == 0 || last > CHUNK {
            return;
        }
        let n = total(count, m);
        if idx >= n {
            return;
        }
        if self.highest.is_some_and(|h| id > h + 600) {
            return;
        }
        self.observe(now, id, idx, n, u64at(b, 14), b.len());
        if id < self.next_show {
            return;
        }
        self.highest = Some(self.highest.map_or(id, |h| h.max(id)));
        let p = self.pending.entry(id).or_insert_with(|| Pending {
            first: now,
            last_rx: now,
            key,
            width: u16at(b, 10),
            height: u16at(b, 12),
            sent_at: u64at(b, 14),
            last,
            m,
            parts: vec![None; count],
            parity: vec![None; n - count],
            top_parity: None,
            got: 0,
            nack_at: vec![0; count],
            tries: vec![0; count],
        });
        if p.parts.len() != count || p.m != m {
            return;
        }
        let body = &b[HDR..];
        let before = p.got;
        if idx < count {
            let want = if idx + 1 == count { p.last } else { CHUNK };
            if body.len() != want {
                return;
            }
            if p.parts[idx].is_none() {
                p.parts[idx] = Some(body.to_vec());
                p.got += 1;
                if m > 0 && !p.done() {
                    p.repair(idx % blocks(count));
                }
            }
        } else {
            let k = idx - count;
            let blk = k / m;
            if body.len() != block_len(count, p.last, blk) {
                return;
            }
            p.top_parity = Some(p.top_parity.map_or(k, |t| t.max(k)));
            if p.parity[k].is_none() && !p.done() {
                p.parity[k] = Some(body.to_vec());
                p.repair(blk);
            }
        }
        let gained = p.got - before;
        self.recovered += gained.saturating_sub((idx < count) as usize) as u64;
        p.last_rx = now;
        self.drain();
    }

    fn drain(&mut self) {
        let key = self.pending.iter().rev().find(|(_, p)| p.key && p.done()).map(|(id, _)| *id);
        if let Some(k) = key {
            if self.need_key || (k > self.next_show && !self.pending.get(&self.next_show).is_some_and(|p| p.done())) {
                self.pending.retain(|id, _| *id >= k);
                self.next_show = k;
                self.need_key = false;
            }
        }
        if self.need_key {
            return;
        }
        while self.pending.get(&self.next_show).is_some_and(|p| p.done()) {
            let p = self.pending.remove(&self.next_show).unwrap();
            self.frames.push(p.into_frame());
            self.next_show += 1;
        }
    }

    pub fn tick(&mut self, now: Us) {
        let Some(high) = self.highest else { return };
        self.settle(now);
        let give_up = if self.congested { (400 * MS).max(self.rtt * 3) } else { GIVE_UP.max(self.rtt * 3) };
        let idle = if self.congested { 200 * MS } else { IDLE };
        let retry = RETRY.max(self.rtt + self.rtt / 2);
        let pli_gap = if self.congested { 1000 * MS } else { PLI_GAP };

        if !self.need_key && high >= self.next_show {
            let later = self.pending.range(self.next_show + 1..).next().map(|(_, p)| p.first);
            let since = match (self.pending.get(&self.next_show), later) {
                (Some(p), Some(l)) => Some(l.max(p.first)),
                (Some(p), None) if now - p.last_rx > IDLE * 2 => Some(p.last_rx),
                (None, Some(l)) => Some(l),
                _ => None,
            };
            if since.is_some_and(|t| now.saturating_sub(t) > give_up) {
                self.need_key = true;
                self.dropped += 1;
            } else if !self.pending.contains_key(&self.next_show) && later.is_some() {
                let id = self.next_show;
                let e = self.lost.entry(id).or_insert((0, 0));
                if e.1 < 2 && (e.1 == 0 || now - e.0 > retry) {
                    e.0 = now;
                    e.1 += 1;
                    let mut v = vec![T_NACK_FRAME];
                    v.extend_from_slice(&id.to_be_bytes());
                    self.feedback.push(v);
                    self.nacks += 1;
                    if let Some(s) = self.seen.get_mut(&id) {
                        s.closed = true;
                    }
                }
            }
        }
        let ns = self.next_show;
        self.lost.retain(|id, _| *id >= ns);
        if self.need_key {
            self.pending.retain(|_, p| p.key && now - p.last_rx <= give_up);
            if self.pending.is_empty() && self.last_pli.is_none_or(|t| now - t >= pli_gap) {
                self.last_pli = Some(now);
                self.feedback.push(vec![T_PLI]);
            }
        }

        let mut nacked = Vec::new();
        for (&id, p) in self.pending.iter_mut() {
            if p.done() {
                continue;
            }
            let count = p.parts.len();
            let ended = id < high || now - p.last_rx > idle;
            let top = if ended || p.top_parity.is_some() {
                count
            } else {
                p.parts.iter().rposition(|x| x.is_some()).unwrap_or(0).saturating_sub(3)
            };
            let mut missing = Vec::new();
            for i in 0..top {
                if p.parts[i].is_some() || p.tries[i] >= 3 {
                    continue;
                }
                if p.tries[i] > 0 && now - p.nack_at[i] < retry {
                    continue;
                }
                if p.tries[i] == 0 && p.repairable(i, ended) {
                    continue;
                }
                p.tries[i] += 1;
                p.nack_at[i] = now;
                missing.push(i as u16);
                nacked.push((id, i));
                if missing.len() >= 200 {
                    break;
                }
            }
            if !missing.is_empty() {
                let mut v = Vec::with_capacity(7 + missing.len() * 2);
                v.push(T_NACK);
                v.extend_from_slice(&id.to_be_bytes());
                v.extend_from_slice(&(missing.len() as u16).to_be_bytes());
                for m in missing {
                    v.extend_from_slice(&m.to_be_bytes());
                }
                self.feedback.push(v);
                self.nacks += 1;
            }
        }
        for (id, i) in nacked {
            self.mark_lost(id, i);
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn fec_recovers_without_retransmission() {
        let mut s = Sender::new();
        s.fec = 2;
        let mut r = Receiver::new();
        for (n, size) in [700usize, 5000, 23_456, 110_000].into_iter().enumerate() {
            let data: Vec<u8> = (0..size).map(|i| (i * 31 + n) as u8).collect();
            let now = 1000 * MS * (n as u64 + 1);
            s.offer(now, Frame { data: data.clone(), key: n == 0, width: 10, height: 10, sent_at: 0 });
            let mut out = Vec::new();
            let mut t = now;
            while s.pending() {
                s.tick(t, &mut out);
                t += MS;
            }
            let count = size.div_ceil(CHUNK);
            let nb = blocks(count);
            for (i, p) in out.iter().enumerate() {
                if i < count && i / nb < 2 {
                    continue;
                }
                r.on_data(now, p);
            }
            assert_eq!(r.frames.len(), 1);
            assert_eq!(r.frames.pop().unwrap().data, data);
        }
        assert!(r.recovered > 0);
    }
}
