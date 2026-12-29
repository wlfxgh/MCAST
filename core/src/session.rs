//! Encrypted UDP session engine: Noise handshake, SPAKE2 pairing, reliable control, ABR, audio and video.

use std::collections::{BTreeMap, VecDeque};
use std::io::ErrorKind;
use std::net::{SocketAddr, UdpSocket};
use std::sync::mpsc::{self, Receiver as Rx, Sender as Tx};
use std::thread::JoinHandle;
use std::time::{Duration, Instant};

use p256::ecdsa::signature::hazmat::PrehashVerifier;
use p256::ecdsa::{Signature, VerifyingKey};
use spake2::{Ed25519Group, Identity, Password, Spake2};

use crate::audio::{self, AudioChunk};
use crate::file::{self, FileUpdate};
use crate::pairing::{PairId, Role, TrustedPeer, auth_digest, confirm_mac, pair_id};
use crate::protocol::{CLIP_MAX, opt, random_bytes, u16at, u32at, u64at};
use crate::video::{self, Frame, MS, Us};

const O_INIT: u8 = 0xA1;
const O_RESP: u8 = 0xA2;
const O_DATA: u8 = 0xA3;

const T_CTRL: u8 = 10;
const T_ACK: u8 = 11;
const T_MOVE: u8 = 12;
const T_PING: u8 = 13;
const T_PONG: u8 = 14;
const T_BYE: u8 = 15;
const T_REPORT: u8 = 16;

const C_APP: u8 = 0;
const C_AUTH: u8 = 1;
const C_TRUST: u8 = 2;
const C_SPAKE: u8 = 3;
const C_CONFIRM: u8 = 4;
const C_CLIP: u8 = 5;
const C_OPTIONS: u8 = 6;
const C_IMPAIR: u8 = 7;

const NOISE: &str = "Noise_NN_25519_ChaChaPoly_SHA256";
const PAIRING_EXPIRE_US: Us = 120_000 * MS;

pub struct Config {
    pub role: Role,
    pub local: SocketAddr,
    pub peer: SocketAddr,
    /// Uncompressed SEC1 P-256 public key of this device.
    pub identity: Vec<u8>,
    pub trusted: Vec<TrustedPeer>,
    pub file_recv_dir: Option<std::path::PathBuf>,
}

pub enum Command {
    Video(Frame),
    Audio(Vec<u8>),
    Control(Vec<u8>),
    Move(Vec<u8>),
    Signature(Vec<u8>),
    PairCode(String),
    RequestKey,
    Clipboard(String),
    /// Default encoder bitrate in bit/s.
    BaseBitrate(u32),
    /// PC feature switches, mirrored to the phone.
    Options(u32),
    /// Measures round-trip time over the given milliseconds.
    Probe(u32),
    /// Test hook: simulated loss in permille and bandwidth limit in kbit/s on the phone.
    Impair(u16, u32),
    SendFile { path: std::path::PathBuf, name: Option<String> },
    CancelFile(u32),
    Stop,
}

#[derive(Clone, Debug, Default)]
pub struct Stats {
    pub rtt_ms: f64,
    pub fps: f64,
    pub frame_p95_ms: f64,
    pub mbps: f64,
    pub latency_ms: f64,
    pub latency95_ms: f64,
    pub nacks: u64,
    pub dropped: u64,
    pub rtx_kb: u64,
    pub fec_kb: u64,
    pub recovered: u64,
    pub loss: f64,
    pub fec: u8,
    pub rate: u16,
    pub queue_ms: f64,
    pub audio_lost: u64,
    pub audio_recovered: u64,
    pub audio_nacks: u64,
}

#[derive(Debug)]
pub enum Event {
    /// Platform must sign this SHA-256 digest with the identity key.
    Sign(Vec<u8>),
    /// PC displays this 6-digit pairing code.
    ShowCode(String),
    /// Phone prompts the user for the pairing code.
    NeedCode,
    Paired { pair_id: PairId, pub_key: Vec<u8> },
    Ready { pair_id: PairId, pub_key: Vec<u8> },
    Video(Frame),
    Audio(AudioChunk),
    Control(Vec<u8>),
    NeedKey,
    Clipboard(String),
    Options(u32),
    /// Encoder bitrate as permille of the default.
    Bitrate(u16),
    Probe { rtt50_ms: f64, rtt95_ms: f64 },
    Stats(Stats),
    File(FileUpdate),
    Closed(String),
}

pub struct Session {
    tx: Tx<Command>,
    rx: std::sync::Mutex<Rx<Event>>,
    wake: UdpSocket,
    wake_to: SocketAddr,
    thread: Option<JoinHandle<()>>,
}

impl Session {
    pub fn start(cfg: Config) -> std::io::Result<Session> {
        let sock = socket2::Socket::new(socket2::Domain::for_address(cfg.local), socket2::Type::DGRAM, None)?;
        let _ = sock.set_recv_buffer_size(4 << 20);
        let _ = sock.set_send_buffer_size(4 << 20);
        sock.bind(&cfg.local.into())?;
        let sock: UdpSocket = sock.into();
        sock.set_read_timeout(Some(Duration::from_millis(1)))?;
        let local_addr = sock.local_addr()?;
        let wake_ip = if local_addr.ip().is_unspecified() {
            match local_addr.ip() {
                std::net::IpAddr::V4(_) => std::net::IpAddr::V4(std::net::Ipv4Addr::LOCALHOST),
                std::net::IpAddr::V6(_) => std::net::IpAddr::V6(std::net::Ipv6Addr::LOCALHOST),
            }
        } else {
            local_addr.ip()
        };
        let wake_to = SocketAddr::new(wake_ip, local_addr.port());
        let wake = UdpSocket::bind(SocketAddr::new(wake_ip, 0))?;
        let (ctx, crx) = mpsc::channel();
        let (etx, erx) = mpsc::channel();
        let thread = std::thread::Builder::new().name("mcast-session".into()).spawn(move || {
            let mut s = Inner::new(cfg, sock, etx);
            let reason = s.run(crx);
            let _ = s.events.send(Event::Closed(reason));
        })?;
        Ok(Session { tx: ctx, rx: std::sync::Mutex::new(erx), wake, wake_to, thread: Some(thread) })
    }

    pub fn send(&self, c: Command) {
        if self.tx.send(c).is_ok() {
            let _ = self.wake.send_to(&[0], self.wake_to);
        }
    }

    pub fn recv(&self, timeout: Duration) -> Option<Event> {
        self.rx.lock().unwrap().recv_timeout(timeout).ok()
    }

    pub fn try_recv(&self) -> Option<Event> {
        self.rx.lock().unwrap().try_recv().ok()
    }
}

impl Drop for Session {
    fn drop(&mut self) {
        self.send(Command::Stop);
        if let Some(t) = self.thread.take() {
            let _ = t.join();
        }
    }
}

struct Replay {
    top: Option<u64>,
    bits: [u64; 32],
}

impl Replay {
    fn fresh(&self, n: u64) -> bool {
        let Some(top) = self.top else { return true };
        if n > top {
            return true;
        }
        let d = top - n;
        d < 2048 && self.bits[(d / 64) as usize] & (1 << (d % 64)) == 0
    }
    fn mark(&mut self, n: u64) {
        match self.top {
            None => {
                self.top = Some(n);
                self.bits[0] = 1;
            }
            Some(top) if n > top => {
                let shift = n - top;
                if shift >= 2048 {
                    self.bits = [0; 32];
                } else {
                    let (w, b) = ((shift / 64) as usize, (shift % 64) as u32);
                    let old = self.bits;
                    for i in 0..32 {
                        let mut v = 0;
                        if i >= w {
                            v = old[i - w] << b;
                            if b > 0 && i > w {
                                v |= old[i - w - 1] >> (64 - b);
                            }
                        }
                        self.bits[i] = v;
                    }
                }
                self.bits[0] |= 1;
                self.top = Some(n);
            }
            Some(top) => {
                let d = top - n;
                self.bits[(d / 64) as usize] |= 1 << (d % 64);
            }
        }
    }
}

struct Outgoing {
    seq: u32,
    body: Vec<u8>,
    sent: Us,
}

struct Inner {
    cfg: Config,
    sock: UdpSocket,
    events: Tx<Event>,
    epoch: Instant,

    hs: Option<snow::HandshakeState>,
    hs_out: Vec<u8>,
    hs_in: Vec<u8>,
    hs_sent: Us,
    transport: Option<snow::StatelessTransportState>,
    hash: Vec<u8>,
    nonce: u64,
    replay: Replay,

    ctrl_next: u32,
    ctrl_out: VecDeque<Outgoing>,
    ctrl_expect: u32,
    ctrl_in: BTreeMap<u32, Vec<u8>>,
    move_seq: u32,
    move_seen: u32,
    pending_move: Option<Vec<u8>>,
    move_sent: Us,

    peer_id: Option<Vec<u8>>,
    pair_id: Option<PairId>,
    my_trust: bool,
    peer_trust: Option<bool>,
    pending_trust: Option<Vec<u8>>,
    ready: bool,
    code: Option<String>,
    spake: Option<Spake2<Ed25519Group>>,
    confirm_key: Option<Vec<u8>>,
    pairing: bool,
    pairing_at: Us,

    vs: video::Sender,
    vr: video::Receiver,
    asend: audio::Sender,
    arecv: audio::Receiver,
    files: file::Manager,

    rtt: Us,
    offset: Option<i64>,
    best_rtt: Us,
    last_ping: Us,
    last_rx: Us,
    last_stats: Us,
    st_frames: u64,
    st_bytes: u64,
    st_lat: Vec<f64>,
    last_frame_us: Us,
    st_intervals: Vec<f64>,
    buf: Vec<u8>,
    plain: Vec<u8>,

    options: u32,
    clip_in: Vec<u8>,
    probe: Option<(Us, Vec<Us>)>,
    report_at: Us,
    report_prev: (u64, u64, u64),
    adapt: Adapt,
    impair: Impair,
}

struct Adapt {
    loss: f64,
    calm_since: Us,
    rate: f64,
    rate_at: Us,
    bad: u32,
    good_since: Us,
    backlog: u64,
    delay_ms: f64,
    base_kbps: f64,
    sent_bytes: u64,
    sent_at: Us,
    sent_kbps: f64,
    capacity: f64,
    peak: f64,
    rtt_ms: f64,
    jitter: f64,
}

impl Adapt {
    fn new() -> Self {
        Adapt {
            loss: 0.0,
            calm_since: 0,
            rate: 1.0,
            rate_at: 0,
            bad: 0,
            good_since: 0,
            backlog: 0,
            delay_ms: 0.0,
            base_kbps: 16000.0,
            sent_bytes: 0,
            sent_at: 0,
            sent_kbps: 0.0,
            capacity: 0.0,
            peak: 0.0,
            rtt_ms: 0.0,
            jitter: 0.0,
        }
    }

    fn reset(&mut self, vs: &mut video::Sender) {
        self.rate = 1.0;
        self.capacity = 0.0;
        vs.pace = 160.0;
        vs.pli_gap = 300 * MS;
    }

    fn update(&mut self, now: Us, options: u32, loss: f64, delay_ms: f64, recv_kbps: f64, vs: &mut video::Sender) -> Option<u16> {
        self.loss = self.loss * 0.5 + loss * 0.5;
        self.delay_ms = delay_ms;
        let dt = now - self.sent_at;
        let sent = if self.sent_at > 0 && dt < 2000 * MS { (vs.bytes - self.sent_bytes) as f64 * 8000.0 / dt.max(1) as f64 } else { recv_kbps };
        self.sent_bytes = vs.bytes;
        self.sent_at = now;
        self.sent_kbps = if self.sent_kbps == 0.0 || dt >= 2000 * MS { sent } else { self.sent_kbps * 0.5 + sent * 0.5 };
        self.peak = (self.peak * 0.85).max(recv_kbps);

        let held = vs.take_held() as f64 / 1000.0;
        let net = (delay_ms - held).max(0.0);
        self.jitter = if net < self.jitter { net } else { self.jitter * 0.95 + net.min(60.0) * 0.05 };
        let limit = 45.0 + self.jitter;
        let after_key = vs.pace < 100.0 && vs.after_key(now);
        let starved = sent > 1000.0 && recv_kbps < sent * 0.8;
        let queued = if after_key {
            self.rtt_ms > 30.0 && net > limit
        } else {
            (net > limit && (starved || self.rtt_ms > 30.0 || loss > 0.05 || net > limit * 2.5)) || held > 150.0
        };

        if options & opt::FEC == 0 || queued || (self.capacity > 0.0 && now - self.good_since < 5000 * MS) {
            vs.fec = 0;
            self.calm_since = 0;
        } else if self.loss > 0.07 {
            vs.fec = 3;
            self.calm_since = 0;
        } else if self.loss > 0.025 {
            vs.fec = vs.fec.max(2);
            self.calm_since = 0;
        } else if self.loss > 0.002 {
            vs.fec = vs.fec.max(1);
            self.calm_since = 0;
        } else if vs.fec > 0 {
            if self.loss < 0.0005 {
                if self.calm_since == 0 {
                    self.calm_since = now;
                } else if now - self.calm_since > 6000 * MS {
                    vs.fec = 0;
                    self.calm_since = 0;
                }
            } else {
                self.calm_since = 0;
            }
        }

        let dropped = vs.backlog_drops > self.backlog;
        self.backlog = vs.backlog_drops;
        let old = self.rate;
        if options & opt::ADAPTIVE == 0 {
            self.reset(vs);
        } else {
            let congested = queued || self.loss > 0.15 || dropped;
            self.bad = if congested { self.bad + 1 } else { 0 };
            if congested {
                self.good_since = now;
            }
            let severe = queued && net > 100.0 && loss > 0.1;
            if (self.bad >= 3 || dropped || severe) && now - self.rate_at >= 1000 * MS {
                let current = self.rate * self.base_kbps;
                let seen = self.peak.max(sent.min(recv_kbps * 1.2)).max(self.base_kbps * 0.15);
                self.capacity = seen.min(current);
                let target = (self.capacity * 0.75).min(current * 0.85).max(current * 0.65);
                self.rate = (target / self.base_kbps).clamp(0.1, 1.0);
                self.rate_at = now;
                self.bad = 0;
            } else if !congested && (after_key || net < limit * 0.6) && self.rate < 1.0 {
                let current = self.rate * self.base_kbps;
                let near = self.capacity > 0.0 && current >= self.capacity * 0.85;
                let clean = now - self.good_since;
                let wait = if near && clean < 20_000 * MS { 6000 * MS } else { 2500 * MS };
                if now - self.good_since.max(self.rate_at) >= wait {
                    let step = if clean > 20_000 * MS { 1.3 } else { 1.15 };
                    self.rate = (self.rate * step).min(1.0);
                    self.rate_at = now;
                    if near {
                        self.capacity = self.rate * self.base_kbps;
                    }
                    if self.rate >= 1.0 {
                        self.capacity = 0.0;
                    }
                }
            }
            if self.capacity > 0.0 {
                let target = self.rate * self.base_kbps;
                vs.pace = (self.capacity.max(target).max(self.sent_kbps) * 1.6 / 1000.0).clamp(4.0, 160.0);
                vs.pli_gap = 1000 * MS;
            } else {
                vs.pace = 160.0;
                vs.pli_gap = 300 * MS;
            }
        }
        ((self.rate - old).abs() > 1e-6).then(|| (self.rate * 1000.0).round() as u16)
    }
}

struct Impair {
    loss: u16,
    kbps: u32,
    rng: u64,
    queue: VecDeque<(Us, Vec<u8>)>,
    free_at: Us,
}

impl Impair {
    fn new() -> Self {
        Impair { loss: 0, kbps: 0, rng: 0x9E37_79B9_7F4A_7C15, queue: VecDeque::new(), free_at: 0 }
    }
    fn drop_one(&mut self) -> bool {
        if self.loss == 0 {
            return false;
        }
        self.rng ^= self.rng << 13;
        self.rng ^= self.rng >> 7;
        self.rng ^= self.rng << 17;
        (self.rng % 1000) < self.loss as u64
    }
}

impl Inner {
    fn new(cfg: Config, sock: UdpSocket, events: Tx<Event>) -> Inner {
        let is_pc = cfg.role == Role::Pc;
        let recv_dir = cfg.file_recv_dir.clone();
        Inner {
            cfg,
            sock,
            events,
            epoch: Instant::now(),
            hs: None,
            hs_out: Vec::new(),
            hs_in: Vec::new(),
            hs_sent: 0,
            transport: None,
            hash: Vec::new(),
            nonce: 0,
            replay: Replay { top: None, bits: [0; 32] },
            ctrl_next: 0,
            ctrl_out: VecDeque::new(),
            ctrl_expect: 0,
            ctrl_in: BTreeMap::new(),
            move_seq: 0,
            move_seen: 0,
            pending_move: None,
            move_sent: 0,
            peer_id: None,
            pair_id: None,
            my_trust: false,
            peer_trust: None,
            pending_trust: None,
            ready: false,
            code: None,
            spake: None,
            confirm_key: None,
            pairing: false,
            pairing_at: 0,
            vs: video::Sender::new(),
            vr: video::Receiver::new(),
            asend: audio::Sender::new(),
            arecv: audio::Receiver::new(),
            files: file::Manager::new(recv_dir, is_pc),
            rtt: 10 * MS,
            offset: None,
            best_rtt: Us::MAX,
            last_ping: 0,
            last_rx: 0,
            last_stats: 0,
            st_frames: 0,
            st_bytes: 0,
            st_lat: Vec::new(),
            last_frame_us: 0,
            st_intervals: Vec::new(),
            buf: vec![0; 2048],
            plain: vec![0; 2048],
            options: opt::DEFAULT,
            clip_in: Vec::new(),
            probe: None,
            report_at: 0,
            report_prev: (0, 0, 0),
            adapt: Adapt::new(),
            impair: Impair::new(),
        }
    }

    fn now(&self) -> Us {
        self.epoch.elapsed().as_micros() as Us + 1
    }

    fn emit(&self, e: Event) {
        let _ = self.events.send(e);
    }

    fn raw(&self, b: &[u8]) {
        let _ = self.sock.send_to(b, self.cfg.peer);
    }

    fn seal(&mut self, body: &[u8]) {
        let Some(t) = &self.transport else { return };
        let n = self.nonce;
        self.nonce += 1;
        let mut out = vec![0u8; 9 + body.len() + 16];
        out[0] = O_DATA;
        out[1..9].copy_from_slice(&n.to_be_bytes());
        let (head, tail) = out.split_at_mut(9);
        if let Ok(len) = t.write_message_with_additional_data(n, head, body, tail) {
            out.truncate(9 + len);
            if (body[0] == video::T_VIDEO || body[0] == audio::T_AUDIO || body[0] == file::T_FILE_DATA) && self.impair.drop_one() {
                return;
            }
            if self.impair.kbps > 0 && body[0] != T_BYE {
                let now = self.now();
                let im = &mut self.impair;
                let start = im.free_at.max(now);
                if start - now > 200 * MS {
                    return;
                }
                im.free_at = start + (out.len() as u64 + 28) * 8000 / im.kbps as u64;
                im.queue.push_back((im.free_at, out));
                return;
            }
            self.raw(&out);
        }
    }

    fn drain_impair(&mut self, now: Us) {
        while self.impair.queue.front().is_some_and(|(t, _)| *t <= now) {
            let (_, p) = self.impair.queue.pop_front().unwrap();
            self.raw(&p);
        }
    }

    fn run(&mut self, cmds: Rx<Command>) -> String {
        if self.cfg.role == Role::Pc {
            let mut hs = snow::Builder::new(NOISE.parse().unwrap()).prologue(b"mcast-v1").unwrap().build_initiator().unwrap();
            let mut m = vec![0u8; 256];
            let n = hs.write_message(&[], &mut m).unwrap();
            self.hs_out = [&[O_INIT][..], &m[..n]].concat();
            self.hs = Some(hs);
        }
        let start = self.now();
        let mut last_tick = 0;
        loop {
            let mut buf = std::mem::take(&mut self.buf);
            match self.sock.recv_from(&mut buf) {
                Ok((n, from)) => {
                    if self.cfg.peer.ip().is_unspecified() && n > 0 && buf[0] == O_INIT && from.port() == self.cfg.peer.port() {
                        self.cfg.peer = from;
                    }
                    if from == self.cfg.peer && n > 0 {
                        let now = self.now();
                        if let Err(e) = self.on_packet(now, &buf[..n]) {
                            return e;
                        }
                    }
                }
                Err(e) if matches!(e.kind(), ErrorKind::WouldBlock | ErrorKind::TimedOut | ErrorKind::ConnectionReset | ErrorKind::Interrupted) => {}
                Err(e) => return format!("网络错误: {e}"),
            }
            self.buf = buf;

            let now = self.now();
            loop {
                match cmds.try_recv() {
                    Ok(Command::Stop) | Err(mpsc::TryRecvError::Disconnected) => {
                        for _ in 0..3 {
                            self.seal(&[T_BYE]);
                        }
                        return "已断开".into();
                    }
                    Ok(c) => {
                        if let Err(e) = self.on_command(now, c) {
                            return e;
                        }
                    }
                    Err(mpsc::TryRecvError::Empty) => break,
                }
            }

            if self.vs.pending() {
                self.flush_video(now);
            }
            if !self.impair.queue.is_empty() {
                self.drain_impair(now);
            }
            if now - last_tick >= MS {
                last_tick = now;
                if self.transport.is_none() {
                    if now - start > 15_000 * MS {
                        return "握手超时".into();
                    }
                    if self.cfg.role == Role::Pc && (self.hs_sent == 0 || now - self.hs_sent > 150 * MS) {
                        self.hs_sent = now;
                        self.raw(&self.hs_out);
                    }
                    continue;
                }
                if now - self.last_rx > 8_000 * MS {
                    return "连接超时".into();
                }
                if let Err(e) = self.tick(now) {
                    return e;
                }
            }
        }
    }

    fn flush_video(&mut self, now: Us) {
        let mut out = Vec::new();
        self.vs.tick(now, &mut out);
        for p in out {
            self.seal(&p);
        }
    }

    fn flush_files(&mut self) {
        for p in std::mem::take(&mut self.files.out_packets) {
            self.seal(&p);
        }
        for u in std::mem::take(&mut self.files.updates) {
            self.emit(Event::File(u));
        }
    }

    fn on_command(&mut self, now: Us, c: Command) -> Result<(), String> {
        match c {
            Command::Video(f) => {
                if self.ready && self.cfg.role == Role::Phone {
                    self.st_frames += 1;
                    self.st_bytes += f.data.len() as u64;
                    self.vs.offer(now, f);
                }
            }
            Command::Audio(pcm) => {
                if self.ready && self.cfg.role == Role::Phone && self.options & opt::AUDIO != 0 {
                    if let Some(pkt) = self.asend.offer(now, &pcm) {
                        self.seal(&pkt);
                    }
                }
            }
            Command::Control(m) => {
                if self.ready && m.len() <= 1000 {
                    self.pending_move = None;
                    self.reliable(now, C_APP, &m);
                }
            }
            Command::Move(m) => {
                if self.ready && m.len() <= 1000 {
                    self.pending_move = Some(m);
                }
            }
            Command::Signature(sig) => {
                if self.transport.is_some() && sig.len() == 64 {
                    let body = [&self.cfg.identity[..], &sig[..]].concat();
                    self.reliable(now, C_AUTH, &body);
                }
            }
            Command::PairCode(code) => {
                if self.cfg.role == Role::Phone && self.pairing && self.spake.is_none() && self.confirm_key.is_none() {
                    let (a, b) = self.spake_ids();
                    let (s, msg) = Spake2::<Ed25519Group>::start_b(&Password::new(code.trim()), &Identity::new(&a), &Identity::new(&b));
                    self.spake = Some(s);
                    self.reliable(now, C_SPAKE, &msg);
                }
            }
            Command::RequestKey => {
                if self.ready && self.cfg.role == Role::Pc {
                    self.vr.resync();
                }
            }
            Command::Clipboard(s) => {
                let b = s.as_bytes();
                if self.ready && !b.is_empty() && b.len() <= CLIP_MAX {
                    let chunks: Vec<&[u8]> = b.chunks(900).collect();
                    for (i, c) in chunks.iter().enumerate() {
                        let mut v = Vec::with_capacity(c.len() + 1);
                        v.push((i + 1 == chunks.len()) as u8);
                        v.extend_from_slice(c);
                        self.reliable(now, C_CLIP, &v);
                    }
                }
            }
            Command::BaseBitrate(b) => {
                if b > 0 {
                    self.adapt.base_kbps = b as f64 / 1000.0;
                }
            }
            Command::Options(o) => {
                if self.ready && self.cfg.role == Role::Pc {
                    self.options = o;
                    self.reliable(now, C_OPTIONS, &o.to_be_bytes());
                }
            }
            Command::Probe(ms) => {
                if self.ready {
                    self.probe = Some((now + ms as u64 * MS, Vec::new()));
                }
            }
            Command::Impair(loss, kbps) => {
                if self.ready && self.cfg.role == Role::Pc {
                    let mut v = loss.to_be_bytes().to_vec();
                    v.extend_from_slice(&kbps.to_be_bytes());
                    self.reliable(now, C_IMPAIR, &v);
                }
            }
            Command::SendFile { path, name } => {
                if self.ready {
                    self.files.enqueue(path, name);
                    self.flush_files();
                }
            }
            Command::CancelFile(id) => {
                self.files.cancel(id, "已取消");
                self.flush_files();
            }
            Command::Stop => {}
        }
        Ok(())
    }

    fn ids(&self) -> (Vec<u8>, Vec<u8>) {
        let peer = self.peer_id.clone().unwrap_or_default();
        match self.cfg.role {
            Role::Pc => (self.cfg.identity.clone(), peer),
            Role::Phone => (peer, self.cfg.identity.clone()),
        }
    }

    fn spake_ids(&self) -> (Vec<u8>, Vec<u8>) {
        let (pc, ph) = self.ids();
        ([&self.hash[..], &pc[..]].concat(), [&self.hash[..], &ph[..]].concat())
    }

    fn reliable(&mut self, now: Us, kind: u8, body: &[u8]) {
        let seq = self.ctrl_next;
        self.ctrl_next += 1;
        let mut v = Vec::with_capacity(6 + body.len());
        v.push(T_CTRL);
        v.extend_from_slice(&seq.to_be_bytes());
        v.push(kind);
        v.extend_from_slice(body);
        self.seal(&v);
        self.ctrl_out.push_back(Outgoing { seq, body: v, sent: now });
    }

    fn establish(&mut self, now: Us, hs: snow::HandshakeState) -> Result<(), String> {
        self.hash = hs.get_handshake_hash().to_vec();
        self.transport = Some(hs.into_stateless_transport_mode().map_err(|e| e.to_string())?);
        self.last_rx = now;
        self.emit(Event::Sign(auth_digest(self.cfg.role, &self.hash)));
        Ok(())
    }

    fn on_packet(&mut self, now: Us, p: &[u8]) -> Result<(), String> {
        match p[0] {
            O_INIT if self.cfg.role == Role::Phone => {
                if self.transport.is_some() {
                    if p == &self.hs_in[..] {
                        self.raw(&self.hs_out);
                    }
                    return Ok(());
                }
                let mut hs = snow::Builder::new(NOISE.parse().unwrap()).prologue(b"mcast-v1").unwrap().build_responder().unwrap();
                let mut m = vec![0u8; 256];
                if hs.read_message(&p[1..], &mut m).is_err() {
                    return Ok(());
                }
                let n = hs.write_message(&[], &mut m).map_err(|e| e.to_string())?;
                self.hs_in = p.to_vec();
                self.hs_out = [&[O_RESP][..], &m[..n]].concat();
                self.raw(&self.hs_out);
                self.establish(now, hs)?;
            }
            O_RESP if self.cfg.role == Role::Pc && self.transport.is_none() => {
                let mut hs = self.hs.take().unwrap();
                let mut m = vec![0u8; 256];
                hs.read_message(&p[1..], &mut m).map_err(|_| "握手失败".to_string())?;
                self.establish(now, hs)?;
            }
            O_DATA if p.len() > 25 => {
                let Some(t) = &self.transport else { return Ok(()) };
                let n = u64at(p, 1);
                if !self.replay.fresh(n) {
                    return Ok(());
                }
                let Ok(len) = t.read_message_with_additional_data(n, &p[..9], &p[9..], &mut self.plain) else {
                    return Ok(());
                };
                self.replay.mark(n);
                self.last_rx = now;
                let body = self.plain[..len].to_vec();
                if !body.is_empty() {
                    self.on_message(now, &body)?;
                }
            }
            _ => {}
        }
        Ok(())
    }

    fn on_message(&mut self, now: Us, b: &[u8]) -> Result<(), String> {
        match b[0] {
            video::T_VIDEO if self.ready && self.cfg.role == Role::Pc => {
                self.vr.on_data(now, b);
                self.deliver_video(now);
            }
            video::T_NACK | video::T_NACK_FRAME | video::T_PLI if self.ready && self.cfg.role == Role::Phone => {
                self.vs.on_feedback(now, b);
            }
            audio::T_AUDIO if self.ready && self.cfg.role == Role::Pc => {
                self.arecv.on_data(now, b, self.offset);
                for c in std::mem::take(&mut self.arecv.chunks) {
                    self.emit(Event::Audio(c));
                }
                for f in std::mem::take(&mut self.arecv.feedback) {
                    self.seal(&f);
                }
            }
            audio::T_AUDIO_NACK if self.ready && self.cfg.role == Role::Phone => {
                for p in self.asend.on_nack(now, b) {
                    self.seal(&p);
                }
            }
            file::T_FILE_META
            | file::T_FILE_DATA
            | file::T_FILE_ACK
            | file::T_FILE_DONE
            | file::T_FILE_DONE_ACK
            | file::T_FILE_CANCEL
                if self.ready =>
            {
                self.files.on_packet(now, b);
                self.flush_files();
            }
            T_CTRL if b.len() >= 6 => {
                let seq = u32at(b, 1);
                if seq >= self.ctrl_expect && seq < self.ctrl_expect + 1024 {
                    self.ctrl_in.insert(seq, b[5..].to_vec());
                    while let Some(m) = self.ctrl_in.remove(&self.ctrl_expect) {
                        self.ctrl_expect += 1;
                        self.on_ctrl(now, m[0], &m[1..])?;
                    }
                }
                let mut a = vec![T_ACK];
                a.extend_from_slice(&self.ctrl_expect.to_be_bytes());
                self.seal(&a);
            }
            T_ACK if b.len() >= 5 => {
                let next = u32at(b, 1);
                while self.ctrl_out.front().is_some_and(|o| o.seq < next) {
                    self.ctrl_out.pop_front();
                }
            }
            T_MOVE if self.ready && b.len() > 9 => {
                let seq = u32at(b, 1);
                let after = u32at(b, 5);
                if seq > self.move_seen && after == self.ctrl_expect {
                    self.move_seen = seq;
                    self.emit(Event::Control(b[9..].to_vec()));
                }
            }
            T_PING if b.len() >= 9 => {
                let mut r = vec![T_PONG];
                r.extend_from_slice(&b[1..9]);
                r.extend_from_slice(&now.to_be_bytes());
                self.seal(&r);
            }
            T_PONG if b.len() >= 17 => {
                let t0 = u64at(b, 1);
                let remote = u64at(b, 9);
                let rtt = now.saturating_sub(t0).max(1);
                if let Some((_, v)) = &mut self.probe {
                    v.push(rtt);
                }
                self.rtt = (self.rtt * 7 + rtt) / 8;
                self.vr.rtt = self.rtt;
                self.arecv.rtt = self.rtt;
                if self.offset.is_none() || rtt <= self.best_rtt + self.best_rtt / 4 {
                    self.best_rtt = self.best_rtt.min(rtt);
                    let mid = (t0 + rtt / 2) as i64;
                    self.offset = Some(mid - remote as i64);
                }
            }
            T_REPORT if self.ready && self.cfg.role == Role::Phone && b.len() >= 9 => {
                let loss = u16at(b, 1) as f64 / 1000.0;
                let delay = u16at(b, 3) as f64;
                let recv = u32at(b, 5) as f64;
                self.adapt.rtt_ms = self.rtt.saturating_sub(self.best_rtt.min(self.rtt)) as f64 / 1000.0;
                if let Some(r) = self.adapt.update(now, self.options, loss, delay, recv, &mut self.vs) {
                    self.emit(Event::Bitrate(r));
                }
            }
            T_BYE => return Err("对方已断开".into()),
            _ => {}
        }
        Ok(())
    }

    fn deliver_video(&mut self, now: Us) {
        for f in std::mem::take(&mut self.vr.frames) {
            self.st_frames += 1;
            self.st_bytes += f.data.len() as u64;
            if self.last_frame_us > 0 {
                let gap_ms = now.saturating_sub(self.last_frame_us) as f64 / 1000.0;
                self.st_intervals.push(gap_ms);
            }
            self.last_frame_us = now;
            if let Some(o) = self.offset {
                let lat = (now as i64 - (f.sent_at as i64 + o)) as f64 / 1000.0;
                self.st_lat.push(lat.max(0.0));
            }
            self.emit(Event::Video(f));
        }
    }

    fn on_ctrl(&mut self, now: Us, kind: u8, b: &[u8]) -> Result<(), String> {
        let other = if self.cfg.role == Role::Pc { Role::Phone } else { Role::Pc };
        match kind {
            C_APP if self.ready => self.emit(Event::Control(b.to_vec())),
            C_CLIP if self.ready && !b.is_empty() => {
                if self.clip_in.len() + b.len() - 1 <= CLIP_MAX {
                    self.clip_in.extend_from_slice(&b[1..]);
                }
                if b[0] == 1 {
                    let data = std::mem::take(&mut self.clip_in);
                    if let Ok(s) = String::from_utf8(data) {
                        self.emit(Event::Clipboard(s));
                    }
                }
            }
            C_OPTIONS if self.ready && self.cfg.role == Role::Phone && b.len() == 4 => {
                self.options = u32at(b, 0);
                if self.options & opt::FEC == 0 {
                    self.vs.fec = 0;
                }
                if self.options & opt::ADAPTIVE == 0 {
                    let lowered = self.adapt.rate < 1.0;
                    self.adapt.reset(&mut self.vs);
                    if lowered {
                        self.emit(Event::Bitrate(1000));
                    }
                }
                if self.options & opt::AUDIO == 0 {
                    self.asend.reset();
                }
                self.emit(Event::Options(self.options));
            }
            C_IMPAIR if self.ready && self.cfg.role == Role::Phone && b.len() == 6 => {
                self.impair.loss = u16at(b, 0);
                self.impair.kbps = u32at(b, 2);
                if self.impair.kbps == 0 {
                    self.drain_impair(Us::MAX);
                }
            }
            C_AUTH if self.peer_id.is_none() => {
                if b.len() != 65 + 64 {
                    return Err("身份数据无效".into());
                }
                let (pk, sig) = b.split_at(65);
                let key = VerifyingKey::from_sec1_bytes(pk).map_err(|_| "身份公钥无效".to_string())?;
                let sig = Signature::from_slice(sig).map_err(|_| "身份签名无效".to_string())?;
                key.verify_prehash(&auth_digest(other, &self.hash), &sig).map_err(|_| "身份验证失败".to_string())?;
                let pid = match self.cfg.role {
                    Role::Pc => pair_id(&self.cfg.identity, pk),
                    Role::Phone => pair_id(pk, &self.cfg.identity),
                };
                self.pair_id = Some(pid);
                self.my_trust = self.cfg.trusted.iter().any(|t| t.pair_id == pid && t.pub_key == pk);
                self.peer_id = Some(pk.to_vec());
                let mut trust = Vec::with_capacity(33);
                if self.my_trust {
                    trust.push(1);
                    trust.extend_from_slice(&pid);
                } else {
                    trust.push(0);
                }
                self.reliable(now, C_TRUST, &trust);
                if let Some(tb) = self.pending_trust.take() {
                    self.apply_trust(&tb);
                }
                self.check_trust(now);
            }
            C_TRUST if !b.is_empty() && self.peer_trust.is_none() && self.pending_trust.is_none() => {
                if self.pair_id.is_some() {
                    self.apply_trust(b);
                    self.check_trust(now);
                } else {
                    self.pending_trust = Some(b.to_vec());
                }
            }
            C_SPAKE if self.pairing => {
                let (pc, ph) = self.ids();
                let pid = self.pair_id.unwrap();
                match self.cfg.role {
                    Role::Pc => {
                        let Some(code) = self.code.take() else { return Ok(()) };
                        let (a, bb) = self.spake_ids();
                        let (s, msg) = Spake2::<Ed25519Group>::start_a(&Password::new(code), &Identity::new(&a), &Identity::new(&bb));
                        let key = s.finish(b).map_err(|_| "配对失败".to_string())?;
                        self.reliable(now, C_SPAKE, &msg);
                        let c = confirm_mac(&key, &pid, Role::Pc, &self.hash, &pc, &ph);
                        self.reliable(now, C_CONFIRM, &c);
                        self.confirm_key = Some(key);
                    }
                    Role::Phone => {
                        let Some(s) = self.spake.take() else { return Ok(()) };
                        self.confirm_key = Some(s.finish(b).map_err(|_| "配对失败".to_string())?);
                    }
                }
            }
            C_CONFIRM if self.pairing => {
                let Some(key) = self.confirm_key.take() else { return Ok(()) };
                let (pc, ph) = self.ids();
                let pid = self.pair_id.unwrap();
                let want = confirm_mac(&key, &pid, other, &self.hash, &pc, &ph);
                if want.len() != b.len() || want.iter().zip(b).fold(0u8, |a, (x, y)| a | (x ^ y)) != 0 {
                    for _ in 0..3 {
                        self.seal(&[T_BYE]);
                    }
                    return Err("配对码错误".into());
                }
                if self.cfg.role == Role::Phone {
                    let c = confirm_mac(&key, &pid, Role::Phone, &self.hash, &pc, &ph);
                    self.reliable(now, C_CONFIRM, &c);
                }
                self.pairing = false;
                self.emit(Event::Paired { pair_id: pid, pub_key: self.peer_id.clone().unwrap() });
                self.set_ready();
            }
            _ => {}
        }
        Ok(())
    }

    fn apply_trust(&mut self, b: &[u8]) {
        let trusted = b[0] == 1
            && b.len() == 33
            && self.pair_id.as_ref().is_some_and(|pid| &b[1..33] == &pid[..]);
        self.peer_trust = Some(trusted);
    }

    fn check_trust(&mut self, now: Us) {
        let (Some(_), Some(pt)) = (&self.peer_id, self.peer_trust) else { return };
        if self.ready || self.pairing {
            return;
        }
        if self.my_trust && pt {
            self.set_ready();
            return;
        }
        self.pairing = true;
        self.pairing_at = now;
        match self.cfg.role {
            Role::Pc => {
                let n = u32::from_be_bytes(random_bytes::<4>()) % 1_000_000;
                let code = format!("{n:06}");
                self.code = Some(code.clone());
                self.emit(Event::ShowCode(code));
            }
            Role::Phone => self.emit(Event::NeedCode),
        }
    }

    fn set_ready(&mut self) {
        self.ready = true;
        self.emit(Event::Ready {
            pair_id: self.pair_id.unwrap(),
            pub_key: self.peer_id.clone().unwrap(),
        });
    }

    fn tick(&mut self, now: Us) -> Result<(), String> {
        if self.pairing && now.saturating_sub(self.pairing_at) > PAIRING_EXPIRE_US {
            for _ in 0..3 {
                self.seal(&[T_BYE]);
            }
            return Err("配对码已过期".into());
        }
        let rto = (self.rtt * 2 + 5 * MS).clamp(20 * MS, 300 * MS);
        let mut resend = Vec::new();
        for o in self.ctrl_out.iter_mut() {
            if now - o.sent >= rto {
                o.sent = now;
                resend.push(o.body.clone());
            }
        }
        for r in resend {
            self.seal(&r);
        }
        if self.pending_move.is_some() && now - self.move_sent >= 8 * MS {
            let m = self.pending_move.take().unwrap();
            self.move_seq += 1;
            self.move_sent = now;
            let mut v = vec![T_MOVE];
            v.extend_from_slice(&self.move_seq.to_be_bytes());
            v.extend_from_slice(&self.ctrl_next.to_be_bytes());
            v.extend_from_slice(&m);
            self.seal(&v);
        }
        if self.probe.as_ref().is_some_and(|(end, _)| now >= *end) {
            let (_, mut v) = self.probe.take().unwrap();
            v.sort_unstable();
            let q = |x: f64| if v.is_empty() { f64::INFINITY } else { v[((v.len() - 1) as f64 * x) as usize] as f64 / 1000.0 };
            self.emit(Event::Probe { rtt50_ms: q(0.5), rtt95_ms: q(0.95) });
        }
        let gap = if self.probe.is_some() { 20 * MS } else { 250 * MS };
        if now - self.last_ping >= gap || self.last_ping == 0 {
            self.last_ping = now;
            let mut v = vec![T_PING];
            v.extend_from_slice(&now.to_be_bytes());
            self.seal(&v);
        }
        if self.ready {
            if self.files.pending() {
                self.files.tick(now, self.rtt, self.vs.pending());
                self.flush_files();
            }
            match self.cfg.role {
                Role::Pc => {
                    self.vr.tick(now);
                    for f in std::mem::take(&mut self.vr.feedback) {
                        self.seal(&f);
                    }
                    self.arecv.tick(now);
                    for c in std::mem::take(&mut self.arecv.chunks) {
                        self.emit(Event::Audio(c));
                    }
                    for f in std::mem::take(&mut self.arecv.feedback) {
                        self.seal(&f);
                    }
                    if now - self.report_at >= 500 * MS {
                        let dt = now - self.report_at;
                        self.report_at = now;
                        let (e0, m0, r0) = self.report_prev;
                        let (e, m, r) = (self.vr.expected - e0, self.vr.missing - m0, self.vr.received - r0);
                        self.report_prev = (self.vr.expected, self.vr.missing, self.vr.received);
                        let delay = self.vr.take_delay() / MS;
                        if e >= 20 {
                            self.adapt.delay_ms = delay as f64;
                            self.vr.congested = self.options & opt::ADAPTIVE != 0 && (delay > 60 || (self.vr.congested && delay > 20));
                            let loss = (m * 1000 / e).min(1000) as u16;
                            self.adapt.loss = self.adapt.loss * 0.5 + loss as f64 / 2000.0;
                            let mut v = vec![T_REPORT];
                            v.extend_from_slice(&loss.to_be_bytes());
                            v.extend_from_slice(&(delay.min(u16::MAX as u64) as u16).to_be_bytes());
                            v.extend_from_slice(&((r * 8000 / dt.max(1)) as u32).to_be_bytes());
                            self.seal(&v);
                        }
                    }
                }
                Role::Phone => {
                    if self.vs.want_key {
                        self.vs.want_key = false;
                        self.emit(Event::NeedKey);
                    }
                }
            }
        }
        if now - self.last_stats >= 1000 * MS {
            let dt = (now - self.last_stats) as f64 / 1e6;
            self.last_stats = now;
            self.st_lat.sort_by(|a, b| a.total_cmp(b));
            let q = |x: f64| if self.st_lat.is_empty() { 0.0 } else { self.st_lat[((self.st_lat.len() - 1) as f64 * x) as usize] };
            self.st_intervals.sort_by(|a, b| a.total_cmp(b));
            let frame_p95_ms = if self.st_intervals.is_empty() {
                0.0
            } else {
                self.st_intervals[((self.st_intervals.len() - 1) as f64 * 0.95) as usize]
            };
            let s = Stats {
                rtt_ms: self.rtt as f64 / 1000.0,
                fps: self.st_frames as f64 / dt,
                frame_p95_ms,
                mbps: self.st_bytes as f64 * 8.0 / dt / 1e6,
                latency_ms: q(0.5),
                latency95_ms: q(0.95),
                nacks: self.vr.nacks,
                dropped: self.vr.dropped,
                rtx_kb: self.vs.rtx_bytes / 1024,
                fec_kb: self.vs.fec_bytes / 1024,
                recovered: self.vr.recovered,
                loss: self.adapt.loss * 100.0,
                fec: self.vs.fec as u8,
                rate: (self.adapt.rate * 1000.0).round() as u16,
                queue_ms: self.adapt.delay_ms,
                audio_lost: self.arecv.lost,
                audio_recovered: self.arecv.recovered,
                audio_nacks: self.arecv.nacks,
            };
            self.st_frames = 0;
            self.st_bytes = 0;
            self.st_lat.clear();
            self.st_intervals.clear();
            self.emit(Event::Stats(s));
        }
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn adapt_enables_light_fec_on_low_loss_and_clears_after_calm() {
        let mut adapt = Adapt::new();
        let mut vs = video::Sender::new();
        let opts = opt::FEC | opt::ADAPTIVE;

        // First sample smooths 0.0 -> 0.005, second stays above 0.002 -> FEC=1.
        adapt.update(1_000 * MS, opts, 0.01, 5.0, 8000.0, &mut vs);
        assert_eq!(vs.fec, 1);

        // Drive smoothed loss below 0.0005 and wait over 6 s to return to 0.
        for sec in 2..=12 {
            adapt.update(sec * 1_000 * MS, opts, 0.0, 5.0, 8000.0, &mut vs);
        }
        assert_eq!(vs.fec, 0);
    }
}
