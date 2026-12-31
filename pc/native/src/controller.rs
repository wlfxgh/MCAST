//! High-level PC session controller coordinating BLE, Wi-Fi Direct, D3D11 decode, WASAPI audio and clipboard.

use std::net::{IpAddr, Ipv4Addr, SocketAddr};
use std::path::PathBuf;
use std::sync::atomic::{AtomicBool, AtomicU8, Ordering};
use std::sync::mpsc::{self, Receiver, Sender};
use std::sync::{Arc, Mutex};
use std::thread::JoinHandle;
use std::time::{Duration, Instant};

use mcast_core::{CLIP_MAX, Command, Config, Event, FileUpdate, Frame, PORT, PairId, Role, Session, ctl, discovery, mode, opt};
use windows::Win32::Media::MediaFoundation::*;
use windows::Win32::Media::{timeBeginPeriod, timeEndPeriod};
use windows::Win32::System::Com::*;
use windows::Win32::UI::Shell::{FOLDERID_Documents, KF_FLAG_DEFAULT, SHGetKnownFolderPath};

struct HiResTimer;

impl HiResTimer {
    fn new() -> Self {
        unsafe {
            let _ = timeBeginPeriod(1);
        }
        HiResTimer
    }
}

impl Drop for HiResTimer {
    fn drop(&mut self) {
        unsafe {
            let _ = timeEndPeriod(1);
        }
    }
}

fn downloads_dir() -> PathBuf {
    if let Some(profile) = std::env::var_os("USERPROFILE") {
        return PathBuf::from(profile).join("Downloads").join("MCAST");
    }
    identity::data_dir().join("Downloads")
}

fn transfer_dir() -> PathBuf {
    if let Ok(pw) = unsafe { SHGetKnownFolderPath(&FOLDERID_Documents, KF_FLAG_DEFAULT, None) } {
        let s = unsafe { pw.to_string() }.unwrap_or_default();
        unsafe {
            CoTaskMemFree(Some(pw.0 as _));
        }
        if !s.trim().is_empty() {
            return PathBuf::from(s).join("MCAST-TRANS");
        }
    }
    if let Some(profile) = std::env::var_os("USERPROFILE") {
        return PathBuf::from(profile).join("Documents").join("MCAST-TRANS");
    }
    identity::data_dir().join("MCAST-TRANS")
}

use crate::audio::{self, AudioMsg};
use crate::clip::{self, ClipMonitor};
use crate::render::{self, FrameCallback};
use crate::settings::{self, Settings};
use crate::{applog, ble, env_check, hotspot, identity, lan, link};

/// Notice target action codes (`>= 100` open Windows system settings).
pub const NOTICE_OPEN_FIREWALL: u8 = 101;
pub const NOTICE_OPEN_WIFI: u8 = 102;
pub const NOTICE_OPEN_BLUETOOTH: u8 = 103;

/// Callback invoked whenever `PcSnapshot` changes.
pub type StateCallback = extern "C" fn(user_data: usize);

#[derive(Clone, Debug, Default)]
pub struct Notice {
    pub text: String,
    /// `0` = info only, `1` = offer PHONE_OWNER, `2` = offer PC_OWNER, `101..=103` = system settings.
    pub target: u8,
}

#[derive(Clone, Debug)]
pub struct PcSnapshot {
    pub phase: &'static str,
    pub status: String,
    pub pairing_code: String,
    pub gpu_name: String,
    pub streaming: bool,
    pub video_w: u32,
    pub video_h: u32,
    pub options: u32,
    pub always_on_top: bool,
    pub swap_nav_keys: bool,
    pub close_to_tray: bool,
    pub remember_window_size: bool,
    pub window_idle_w: u16,
    pub window_idle_h: u16,
    pub window_live_long: u16,
    pub theme_mode: u8,
    pub theme_style: u8,
    pub language: u8,
    pub resolution: u16,
    pub transport_mode: u8,
    pub file_only: bool,
    pub local_ips: Vec<String>,
    pub peer_ip: String,
    pub hotspot_active: bool,
    pub hotspot_busy: bool,
    pub hotspot_ssid: String,
    pub hotspot_pass: String,
    pub hotspot_ip: String,
    pub hotspot_error: String,
    pub link_freq: u16,
    pub phone_sta_freq: u16,
    pub link_owner: &'static str,
    pub channel_target: u8,
    pub notice: Option<Notice>,
    pub toast_seq: u64,
    pub toast_text: String,
    pub toast_kind: &'static str,
    pub fps: f64,
    pub frame_p95_ms: f64,
    pub decode_ms: f64,
    pub mbps: f64,
    pub rtt_ms: f64,
    pub lat50_ms: f64,
    pub lat95_ms: f64,
    pub loss: f64,
    pub nacks: u64,
    pub dropped: u64,
    pub fec_recovered: u64,
    pub audio_lost: u64,
    pub audio_recovered: u64,
    pub pair_id_short: String,
    pub paired_peers: Vec<String>,
    pub download_dir: String,
    pub transfers: Vec<FileUpdate>,
}

impl Default for PcSnapshot {
    fn default() -> Self {
        let s = settings::load();
        PcSnapshot {
            phase: "idle",
            status: "正在启动".into(),
            pairing_code: String::new(),
            gpu_name: String::new(),
            streaming: false,
            video_w: 0,
            video_h: 0,
            options: s.options,
            always_on_top: s.always_on_top,
            swap_nav_keys: s.swap_nav_keys,
            close_to_tray: s.close_to_tray,
            remember_window_size: s.remember_window_size,
            window_idle_w: s.window_idle_w,
            window_idle_h: s.window_idle_h,
            window_live_long: s.window_live_long,
            theme_mode: s.theme_mode,
            theme_style: s.theme_style,
            language: s.language,
            resolution: s.resolution,
            transport_mode: s.transport_mode,
            file_only: s.file_only,
            local_ips: Vec::new(),
            peer_ip: String::new(),
            hotspot_active: false,
            hotspot_busy: false,
            hotspot_ssid: String::new(),
            hotspot_pass: String::new(),
            hotspot_ip: String::new(),
            hotspot_error: String::new(),
            link_freq: 0,
            phone_sta_freq: 0,
            link_owner: "",
            channel_target: 0,
            notice: None,
            toast_seq: 0,
            toast_text: String::new(),
            toast_kind: "info",
            fps: 0.0,
            frame_p95_ms: 0.0,
            decode_ms: 0.0,
            mbps: 0.0,
            rtt_ms: 0.0,
            lat50_ms: 0.0,
            lat95_ms: 0.0,
            loss: 0.0,
            nacks: 0,
            dropped: 0,
            fec_recovered: 0,
            audio_lost: 0,
            audio_recovered: 0,
            pair_id_short: String::new(),
            paired_peers: Vec::new(),
            download_dir: transfer_dir().to_string_lossy().into_owned(),
            transfers: Vec::new(),
        }
    }
}

fn json_escape(s: &str) -> String {
    let mut out = String::with_capacity(s.len() + 2);
    out.push('"');
    for ch in s.chars() {
        match ch {
            '"' => out.push_str("\\\""),
            '\\' => out.push_str("\\\\"),
            '\n' => out.push_str("\\n"),
            '\r' => out.push_str("\\r"),
            '\t' => out.push_str("\\t"),
            c if (c as u32) < 0x20 => out.push_str(&format!("\\u{:04x}", c as u32)),
            c => out.push(c),
        }
    }
    out.push('"');
    out
}

impl PcSnapshot {
    pub fn to_json(&self) -> String {
        let notice = match &self.notice {
            Some(n) => format!("{{\"text\":{},\"target\":{}}}", json_escape(&n.text), n.target),
            None => "null".into(),
        };
        let peers: Vec<String> = self.paired_peers.iter().map(|p| json_escape(p)).collect();
        let local_ips: Vec<String> = self.local_ips.iter().map(|ip| json_escape(ip)).collect();
        let transfers: Vec<String> = self
            .transfers
            .iter()
            .map(|t| {
                format!(
                    "{{\"id\":{},\"name\":{},\"size\":{},\"done\":{},\"incoming\":{},\"status\":{},\"path\":{},\"error\":{}}}",
                    t.id,
                    json_escape(&t.name),
                    t.size,
                    t.done,
                    t.incoming,
                    json_escape(t.status.as_str()),
                    json_escape(&t.path),
                    json_escape(&t.error),
                )
            })
            .collect();
        format!(
            concat!(
                "{{",
                "\"phase\":{},\"status\":{},\"pairingCode\":{},\"gpuName\":{},",
                "\"streaming\":{},\"videoW\":{},\"videoH\":{},",
                "\"options\":{},\"alwaysOnTop\":{},\"swapNavKeys\":{},\"closeToTray\":{},\"rememberWindowSize\":{},\"windowIdleW\":{},\"windowIdleH\":{},\"windowLiveLong\":{},\"themeMode\":{},\"themeStyle\":{},\"language\":{},\"resolution\":{},",
                "\"transportMode\":{},\"fileOnly\":{},\"localIps\":[{}],\"peerIp\":{},",
                "\"hotspotActive\":{},\"hotspotBusy\":{},\"hotspotSsid\":{},\"hotspotPass\":{},\"hotspotIp\":{},\"hotspotError\":{},",
                "\"linkFreq\":{},\"phoneStaFreq\":{},\"linkOwner\":{},\"channelTarget\":{},\"notice\":{},",
                "\"toastSeq\":{},\"toastText\":{},\"toastKind\":{},",
                "\"fps\":{:.1},\"frameP95Ms\":{:.1},\"decodeMs\":{:.2},\"mbps\":{:.2},\"rttMs\":{:.1},\"lat50Ms\":{:.1},\"lat95Ms\":{:.1},",
                "\"loss\":{:.1},\"nacks\":{},\"dropped\":{},\"fecRecovered\":{},",
                "\"audioLost\":{},\"audioRecovered\":{},",
                "\"pairIdShort\":{},\"pairedPeers\":[{}],\"downloadDir\":{},\"transfers\":[{}]",
                "}}"
            ),
            json_escape(self.phase),
            json_escape(&self.status),
            json_escape(&self.pairing_code),
            json_escape(&self.gpu_name),
            self.streaming,
            self.video_w,
            self.video_h,
            self.options,
            self.always_on_top,
            self.swap_nav_keys,
            self.close_to_tray,
            self.remember_window_size,
            self.window_idle_w,
            self.window_idle_h,
            self.window_live_long,
            self.theme_mode,
            self.theme_style,
            self.language,
            self.resolution,
            self.transport_mode,
            self.file_only,
            local_ips.join(","),
            json_escape(&self.peer_ip),
            self.hotspot_active,
            self.hotspot_busy,
            json_escape(&self.hotspot_ssid),
            json_escape(&self.hotspot_pass),
            json_escape(&self.hotspot_ip),
            json_escape(&self.hotspot_error),
            self.link_freq,
            self.phone_sta_freq,
            json_escape(self.link_owner),
            self.channel_target,
            notice,
            self.toast_seq,
            json_escape(&self.toast_text),
            json_escape(self.toast_kind),
            self.fps,
            self.frame_p95_ms,
            self.decode_ms,
            self.mbps,
            self.rtt_ms,
            self.lat50_ms,
            self.lat95_ms,
            self.loss,
            self.nacks,
            self.dropped,
            self.fec_recovered,
            self.audio_lost,
            self.audio_recovered,
            json_escape(&self.pair_id_short),
            peers.join(","),
            json_escape(&self.download_dir),
            transfers.join(","),
        )
    }
}

enum RenderCmd {
    Frame(Frame),
    Clear,
    Quit,
}

#[derive(Clone, Copy, Default)]
struct FrameHook {
    cb: Option<FrameCallback>,
    user: usize,
}

#[derive(Clone, Copy, Default)]
struct StateHook {
    cb: Option<StateCallback>,
    user: usize,
}

struct Shared {
    snap: PcSnapshot,
    session: Option<Arc<Session>>,
    switch_req: Option<u8>,
    notice_dismissed_at: Option<Instant>,
    env_notice_dismissed_mode: Option<u8>,
    env_notice_active: bool,
    clip_last: Option<String>,
    id_pub: Vec<u8>,
    frame_hook: FrameHook,
    state_hook: StateHook,
}

impl Shared {
    fn notify(&self) {
        if let Some(cb) = self.state_hook.cb {
            cb(self.state_hook.user);
        }
    }
    fn refresh_peers(&mut self) {
        if !self.id_pub.is_empty() {
            self.snap.paired_peers = identity::peers(&self.id_pub)
                .into_iter()
                .map(|p| identity::hex_short(&p.pair_id))
                .collect();
        }
    }
}

type State = Arc<Mutex<Shared>>;

pub struct PcController {
    state: State,
    stop: Arc<AtomicBool>,
    mode_cancel: Arc<AtomicBool>,
    hotspot_req: Arc<AtomicU8>,
    render_tx: Sender<RenderCmd>,
    audio_tx: Sender<AudioMsg>,
    started: AtomicBool,
    render_thread: Mutex<Option<JoinHandle<()>>>,
    audio_thread: Mutex<Option<JoinHandle<()>>>,
    session_thread: Mutex<Option<JoinHandle<()>>>,
    clip_monitor: Mutex<Option<ClipMonitor>>,
    clip_thread: Mutex<Option<JoinHandle<()>>>,
    rx_holders: Mutex<Option<(Receiver<RenderCmd>, Receiver<AudioMsg>)>>,
}

impl PcController {
    pub fn new() -> Self {
        let initial = PcSnapshot::default();
        let (rtx, rrx) = mpsc::channel();
        let (atx, arx) = mpsc::channel();
        let state = Arc::new(Mutex::new(Shared {
            snap: initial,
            session: None,
            switch_req: None,
            notice_dismissed_at: None,
            env_notice_dismissed_mode: None,
            env_notice_active: false,
            clip_last: None,
            id_pub: Vec::new(),
            frame_hook: FrameHook::default(),
            state_hook: StateHook::default(),
        }));
        PcController {
            state,
            stop: Arc::new(AtomicBool::new(false)),
            mode_cancel: Arc::new(AtomicBool::new(false)),
            hotspot_req: Arc::new(AtomicU8::new(0)),
            render_tx: rtx,
            audio_tx: atx,
            started: AtomicBool::new(false),
            render_thread: Mutex::new(None),
            audio_thread: Mutex::new(None),
            session_thread: Mutex::new(None),
            clip_monitor: Mutex::new(None),
            clip_thread: Mutex::new(None),
            rx_holders: Mutex::new(Some((rrx, arx))),
        }
    }

    pub fn set_frame_callback(&self, cb: Option<FrameCallback>, user: usize) {
        self.state.lock().unwrap().frame_hook = FrameHook { cb, user };
    }

    pub fn set_state_callback(&self, cb: Option<StateCallback>, user: usize) {
        self.state.lock().unwrap().state_hook = StateHook { cb, user };
    }

    pub fn start(&self) {
        if self.started.swap(true, Ordering::SeqCst) {
            return;
        }
        let Some((rrx, arx)) = self.rx_holders.lock().unwrap().take() else { return };
        let initial_opts = self.state.lock().unwrap().snap.options;

        let rs = self.state.clone();
        let rt = std::thread::Builder::new()
            .name("mcast-render".into())
            .spawn(move || render_worker(rrx, rs))
            .ok();
        *self.render_thread.lock().unwrap() = rt;

        let at = std::thread::Builder::new()
            .name("mcast-audio".into())
            .spawn(move || audio::thread(arx, initial_opts & opt::AUDIO != 0))
            .ok();
        *self.audio_thread.lock().unwrap() = at;

        let (ctx, crx) = mpsc::channel::<String>();
        if let Ok(mon) = ClipMonitor::start(ctx) {
            *self.clip_monitor.lock().unwrap() = Some(mon);
            let cs = self.state.clone();
            let ct = std::thread::Builder::new()
                .name("mcast-clip-fwd".into())
                .spawn(move || {
                    while let Ok(text) = crx.recv() {
                        send_local_clipboard(&cs, text);
                    }
                })
                .ok();
            *self.clip_thread.lock().unwrap() = ct;
        }

        let ss = self.state.clone();
        let stop = self.stop.clone();
        let mode_cancel = self.mode_cancel.clone();
        let hotspot_req = self.hotspot_req.clone();
        let rtx = self.render_tx.clone();
        let atx = self.audio_tx.clone();
        let st = std::thread::Builder::new()
            .name("mcast-session-mgr".into())
            .spawn(move || session_worker(ss, rtx, atx, stop, mode_cancel, hotspot_req))
            .ok();
        *self.session_thread.lock().unwrap() = st;
    }

    pub fn snapshot_json(&self) -> String {
        self.state.lock().unwrap().snap.to_json()
    }

    fn send_cmd(&self, cmd: Command) {
        if let Some(s) = self.state.lock().unwrap().session.clone() {
            s.send(cmd);
        }
    }

    pub fn send_control(&self, bytes: &[u8]) {
        if self.state.lock().unwrap().snap.options & opt::CONTROL != 0 {
            self.send_cmd(Command::Control(bytes.to_vec()));
        }
    }

    pub fn send_move(&self, bytes: &[u8]) {
        if self.state.lock().unwrap().snap.options & opt::CONTROL != 0 {
            self.send_cmd(Command::Move(bytes.to_vec()));
        }
    }

    pub fn toggle_option(&self, bit: u32) {
        let opts = {
            let mut st = self.state.lock().unwrap();
            let next = st.snap.options ^ bit;
            self.apply_options_locked(&mut st, next);
            next
        };
        self.send_cmd(Command::Options(opts));
    }

    pub fn set_options(&self, opts: u32) {
        {
            let mut st = self.state.lock().unwrap();
            self.apply_options_locked(&mut st, opts);
        }
        self.send_cmd(Command::Options(opts));
    }

    fn save_settings(snap: &PcSnapshot) {
        settings::save(&Settings {
            options: snap.options,
            always_on_top: snap.always_on_top,
            swap_nav_keys: snap.swap_nav_keys,
            resolution: snap.resolution,
            transport_mode: snap.transport_mode,
            file_only: snap.file_only,
            close_to_tray: snap.close_to_tray,
            remember_window_size: snap.remember_window_size,
            window_idle_w: snap.window_idle_w,
            window_idle_h: snap.window_idle_h,
            window_live_long: snap.window_live_long,
            theme_mode: snap.theme_mode,
            theme_style: snap.theme_style,
            language: snap.language,
        });
    }

    fn apply_options_locked(&self, st: &mut Shared, opts: u32) {
        let prev = st.snap.options;
        st.snap.options = opts;
        Self::save_settings(&st.snap);
        if (prev ^ opts) & opt::AUDIO != 0 {
            let _ = self.audio_tx.send(AudioMsg::Enable(opts & opt::AUDIO != 0));
        }
        if opts & opt::CHANNEL == 0 {
            st.snap.notice = None;
        }
        st.notify();
    }

    pub fn set_always_on_top(&self, on: bool) {
        let mut st = self.state.lock().unwrap();
        st.snap.always_on_top = on;
        Self::save_settings(&st.snap);
        st.notify();
    }

    pub fn set_swap_nav_keys(&self, on: bool) {
        let mut st = self.state.lock().unwrap();
        st.snap.swap_nav_keys = on;
        Self::save_settings(&st.snap);
        st.notify();
    }

    pub fn set_close_to_tray(&self, on: bool) {
        let mut st = self.state.lock().unwrap();
        st.snap.close_to_tray = on;
        Self::save_settings(&st.snap);
        st.notify();
    }

    pub fn set_remember_window_size(&self, on: bool) {
        let mut st = self.state.lock().unwrap();
        st.snap.remember_window_size = on;
        Self::save_settings(&st.snap);
        st.notify();
    }

    pub fn set_window_idle_size(&self, w: u16, h: u16) {
        let nw = settings::normalize_window_idle_w(w);
        let nh = settings::normalize_window_idle_h(h);
        let mut st = self.state.lock().unwrap();
        st.snap.window_idle_w = nw;
        st.snap.window_idle_h = nh;
        Self::save_settings(&st.snap);
        st.notify();
    }

    pub fn set_window_live_long(&self, long_edge: u16) {
        let val = settings::normalize_window_live_long(long_edge);
        let mut st = self.state.lock().unwrap();
        st.snap.window_live_long = val;
        Self::save_settings(&st.snap);
        st.notify();
    }

    pub fn reset_window_size(&self) {
        let mut st = self.state.lock().unwrap();
        st.snap.window_idle_w = 0;
        st.snap.window_idle_h = 0;
        st.snap.window_live_long = 0;
        Self::save_settings(&st.snap);
        st.notify();
    }

    pub fn set_theme_mode(&self, next_mode: u8) {
        let val = settings::normalize_theme_mode(next_mode);
        let mut st = self.state.lock().unwrap();
        st.snap.theme_mode = val;
        Self::save_settings(&st.snap);
        st.notify();
    }

    pub fn set_theme_style(&self, next_style: u8) {
        let val = settings::normalize_theme_style(next_style);
        let mut st = self.state.lock().unwrap();
        st.snap.theme_style = val;
        Self::save_settings(&st.snap);
        st.notify();
    }

    pub fn set_language(&self, next_lang: u8) {
        let val = settings::normalize_language(next_lang);
        let mut st = self.state.lock().unwrap();
        st.snap.language = val;
        Self::save_settings(&st.snap);
        st.notify();
    }

    pub fn set_resolution(&self, max_short: u16) {
        let val = settings::normalize_resolution(max_short);
        {
            let mut st = self.state.lock().unwrap();
            st.snap.resolution = val;
            Self::save_settings(&st.snap);
            st.notify();
        }
        self.send_cmd(Command::Control(ctl::resolution(val)));
    }

    pub fn set_transport_mode(&self, next_mode: u8) {
        let val = settings::normalize_transport_mode(next_mode);
        let changed = {
            let mut st = self.state.lock().unwrap();
            let diff = st.snap.transport_mode != val;
            st.snap.transport_mode = val;
            st.snap.notice = None;
            st.env_notice_dismissed_mode = None;
            st.env_notice_active = false;
            st.snap.channel_target = 0;
            Self::save_settings(&st.snap);
            st.notify();
            diff
        };
        if changed {
            self.mode_cancel.store(true, Ordering::Relaxed);
            self.send_cmd(Command::Stop);
        }
    }

    pub fn set_file_only(&self, on: bool) {
        let mut st = self.state.lock().unwrap();
        st.snap.file_only = on;
        Self::save_settings(&st.snap);
        st.notify();
    }

    pub fn request_start_cast(&self) {
        let session = {
            let mut st = self.state.lock().unwrap();
            if st.snap.streaming {
                return;
            }
            let Some(sess) = st.session.clone() else { return };
            st.snap.status = "已请求投屏\n请在手机上允许录屏".into();
            push_toast(&mut st, "info", "已向手机发送投屏请求，请在手机上允许录屏");
            st.notify();
            sess
        };
        session.send(Command::Control(vec![ctl::START_CAST]));
    }

    pub fn set_hotspot(&self, on: bool) {
        let req = if on { 1 } else { 2 };
        self.hotspot_req.store(req, Ordering::Relaxed);
        let mut st = self.state.lock().unwrap();
        st.snap.hotspot_busy = true;
        st.snap.hotspot_error.clear();
        st.notify();
    }

    pub fn request_channel_switch(&self, mode: u8) {
        let mut st = self.state.lock().unwrap();
        if st.snap.channel_target == mode && st.snap.options & opt::CHANNEL != 0 {
            st.switch_req = Some(mode);
            st.snap.notice = None;
            st.notify();
        }
    }

    pub fn dismiss_notice(&self) {
        let mut st = self.state.lock().unwrap();
        if st.snap.notice.as_ref().is_some_and(|n| n.target >= 100) {
            st.env_notice_dismissed_mode = Some(st.snap.transport_mode);
        }
        st.env_notice_active = false;
        st.snap.notice = None;
        st.notice_dismissed_at = Some(Instant::now());
        st.notify();
    }

    pub fn pull_clipboard(&self) {
        if self.state.lock().unwrap().snap.options & opt::CLIPBOARD != 0 {
            self.send_cmd(Command::Control(vec![ctl::CLIP_PULL]));
        }
    }

    pub fn sync_clipboard_out(&self) {
        if let Some(text) = clip::read(None) {
            send_local_clipboard(&self.state, text);
        }
    }

    pub fn send_file(&self, path: &str) {
        if path.trim().is_empty() {
            return;
        }
        let pb = PathBuf::from(path);
        let name = pb.file_name().map(|n| n.to_string_lossy().into_owned());
        self.send_cmd(Command::SendFile { path: pb, name });
    }

    pub fn cancel_file(&self, id: u32) {
        self.send_cmd(Command::CancelFile(id));
    }

    pub fn disconnect(&self) {
        self.send_cmd(Command::Stop);
    }

    pub fn export_logs(&self) -> Result<String, String> {
        let snap = self.state.lock().unwrap().snap.clone();
        applog::export_recent_logs(&snap, &downloads_dir()).map(|p| p.to_string_lossy().into_owned())
    }

    pub fn unpair_peer(&self, short_hex: &str) {
        let mut st = self.state.lock().unwrap();
        if st.id_pub.is_empty() {
            return;
        }
        let target = identity::peers(&st.id_pub)
            .into_iter()
            .find(|p| identity::hex_short(&p.pair_id).eq_ignore_ascii_case(short_hex));
        if let Some(p) = target {
            identity::remove_peer(&st.id_pub, &p.pair_id);
            st.refresh_peers();
            st.notify();
        }
    }

    pub fn shutdown(&self) {
        if self.stop.swap(true, Ordering::SeqCst) {
            return;
        }
        self.send_cmd(Command::Stop);
        drop(self.clip_monitor.lock().unwrap().take());
        if let Some(t) = self.clip_thread.lock().unwrap().take() {
            let _ = t.join();
        }
        if let Some(t) = self.session_thread.lock().unwrap().take() {
            let _ = t.join();
        }
        let _ = self.audio_tx.send(AudioMsg::Quit);
        if let Some(t) = self.audio_thread.lock().unwrap().take() {
            let _ = t.join();
        }
        let _ = self.render_tx.send(RenderCmd::Quit);
        if let Some(t) = self.render_thread.lock().unwrap().take() {
            let _ = t.join();
        }
    }
}

impl Default for PcController {
    fn default() -> Self {
        Self::new()
    }
}

impl Drop for PcController {
    fn drop(&mut self) {
        self.shutdown();
    }
}

fn send_local_clipboard(state: &State, text: String) {
    if text.is_empty() || text.len() > CLIP_MAX {
        return;
    }
    let session = {
        let mut st = state.lock().unwrap();
        if st.snap.options & opt::CLIPBOARD == 0 || st.session.is_none() || st.clip_last.as_ref() == Some(&text) {
            return;
        }
        st.clip_last = Some(text.clone());
        st.session.clone()
    };
    if let Some(s) = session {
        s.send(Command::Clipboard(text));
    }
}

fn update_status(state: &State, phase: &'static str, text: &str, pairing_code: Option<&str>) {
    let mut st = state.lock().unwrap();
    st.snap.phase = phase;
    st.snap.status = text.to_string();
    if let Some(code) = pairing_code {
        st.snap.pairing_code = code.to_string();
    } else if phase != "pairing" {
        st.snap.pairing_code.clear();
    }
    st.notify();
}

fn emit_frame(state: &State, handle: usize, w: u32, h: u32) {
    let hook = state.lock().unwrap().frame_hook;
    if let Some(cb) = hook.cb {
        cb(handle, w, h, hook.user);
    }
}

fn render_worker(rx: Receiver<RenderCmd>, state: State) {
    unsafe {
        let _ = CoInitializeEx(None, COINIT_MULTITHREADED);
        let _ = MFStartup(MF_VERSION, MFSTARTUP_FULL);
    }
    let mut gpu = match render::Gpu::new() {
        Ok(g) => g,
        Err(e) => {
            update_status(&state, "error", &format!("显卡初始化失败\n{e}"), None);
            return;
        }
    };
    {
        let mut st = state.lock().unwrap();
        st.snap.gpu_name = gpu.name.clone();
        st.notify();
    }
    let mut dec: Option<render::Decoder> = None;
    while let Ok(first) = rx.recv() {
        let mut batch = vec![first];
        batch.extend(rx.try_iter());
        let last_frame = batch.iter().rposition(|r| matches!(r, RenderCmd::Frame(_)));
        for (i, cmd) in batch.into_iter().enumerate() {
            match cmd {
                RenderCmd::Quit => return,
                RenderCmd::Clear => {
                    dec = None;
                    gpu.clear();
                    emit_frame(&state, 0, 0, 0);
                }
                RenderCmd::Frame(f) => {
                    let (fw, fh) = (f.width as u32, f.height as u32);
                    if dec.as_ref().is_none_or(|d| d.w != fw || d.h != fh) {
                        if !f.key {
                            continue;
                        }
                        dec = None;
                        match render::Decoder::new(&gpu, fw, fh) {
                            Ok(d) => dec = Some(d),
                            Err(_) => continue,
                        }
                    }
                    let t_dec = Instant::now();
                    match dec.as_mut().unwrap().decode(&mut gpu, &f.data, Some(i) == last_frame) {
                        Ok((_, Some(handle))) => {
                            let ms = t_dec.elapsed().as_secs_f64() * 1000.0;
                            {
                                let mut st = state.lock().unwrap();
                                st.snap.decode_ms = if st.snap.decode_ms == 0.0 {
                                    ms
                                } else {
                                    st.snap.decode_ms * 0.85 + ms * 0.15
                                };
                            }
                            emit_frame(&state, handle, fw, fh);
                        }
                        Ok((_, None)) => {}
                        Err(_) => {
                            dec = None;
                            if let Some(s) = state.lock().unwrap().session.clone() {
                                s.send(Command::RequestKey);
                            }
                        }
                    }
                }
            }
        }
    }
}

#[derive(Clone, Copy, Debug)]
struct Quality {
    rtt50: f64,
    rtt95: f64,
}

impl Quality {
    fn poor(&self) -> bool {
        self.rtt50 > 25.0 || self.rtt95 > 70.0
    }
    fn score(&self) -> f64 {
        self.rtt50 + self.rtt95 / 2.0
    }
    fn rtt_text(&self) -> String {
        if self.rtt50.is_finite() {
            format!("往返 {:.0}–{:.0} ms", self.rtt50, self.rtt95)
        } else {
            "连接无响应".into()
        }
    }
}

enum ActiveLink {
    Direct(link::Link),
    Network { remote: IpAddr, mode: u8 },
}

impl ActiveLink {
    fn local(&self) -> IpAddr {
        match self {
            ActiveLink::Direct(l) => l.local,
            ActiveLink::Network { .. } => IpAddr::V4(Ipv4Addr::UNSPECIFIED),
        }
    }

    fn remote(&self) -> IpAddr {
        match self {
            ActiveLink::Direct(l) => l.remote,
            ActiveLink::Network { remote, .. } => *remote,
        }
    }

    fn alive(&self) -> bool {
        match self {
            ActiveLink::Direct(l) => l.alive(),
            ActiveLink::Network { .. } => true,
        }
    }

    fn is_network(&self) -> bool {
        matches!(self, ActiveLink::Network { .. })
    }

    fn network_mode(&self) -> Option<u8> {
        match self {
            ActiveLink::Network { mode, .. } => Some(*mode),
            ActiveLink::Direct(_) => None,
        }
    }
}

fn push_toast(st: &mut Shared, kind: &'static str, text: impl Into<String>) {
    st.snap.toast_seq = st.snap.toast_seq.wrapping_add(1);
    st.snap.toast_kind = kind;
    st.snap.toast_text = text.into();
}

fn evaluate_env_notice(state: &State, transport_mode: u8, use_ble: bool, emit_toast: bool) {
    let check = env_check::check_env();
    if emit_toast {
        applog::log(
            "env",
            &format!(
                "mode={} wifi={:?} ble_on={} fw_active={} dom={} priv={} pub={}",
                transport_mode,
                check.wifi,
                check.ble_on,
                check.firewall.active_profiles,
                check.firewall.domain_ok,
                check.firewall.private_ok,
                check.firewall.public_ok
            ),
        );
    }
    let mut st = state.lock().unwrap();
    if st.snap.transport_mode != transport_mode {
        return;
    }
    let no_local_ips = st.snap.local_ips.is_empty();
    let fw = check.firewall;

    let fw_issue: Option<(Notice, &'static str, &'static str)> =
        if transport_mode == mode::DIRECT || transport_mode == mode::HOTSPOT {
            if !fw.public_ok {
                Some((
                    Notice {
                        text: "Windows 防火墙尚未放行 MCAST 公用网络，直连与热点可能握手超时。".into(),
                        target: NOTICE_OPEN_FIREWALL,
                    },
                    "warn",
                    "Windows 防火墙尚未放行 MCAST 公用网络",
                ))
            } else {
                None
            }
        } else if !fw.active_lan_ok() {
            let active = fw.active_profiles;
            let miss_priv = (active & 2 != 0) && !fw.private_ok;
            let miss_pub = (active & 4 != 0) && !fw.public_ok;
            if miss_priv && miss_pub {
                Some((
                    Notice {
                        text: "Windows 防火墙尚未放行 MCAST（专用/公用网络），可能导致连接或握手超时。".into(),
                        target: NOTICE_OPEN_FIREWALL,
                    },
                    "warn",
                    "Windows 防火墙尚未放行 MCAST，请点击上方按钮检查",
                ))
            } else if miss_pub {
                Some((
                    Notice {
                        text: "Windows 防火墙尚未放行 MCAST 公用网络，当前网络可能拦截同网连接。".into(),
                        target: NOTICE_OPEN_FIREWALL,
                    },
                    "warn",
                    "Windows 防火墙尚未放行 MCAST 公用网络",
                ))
            } else if miss_priv {
                Some((
                    Notice {
                        text: "Windows 防火墙尚未放行 MCAST 专用网络，当前网络可能拦截同网连接。".into(),
                        target: NOTICE_OPEN_FIREWALL,
                    },
                    "warn",
                    "Windows 防火墙尚未放行 MCAST 专用网络",
                ))
            } else {
                Some((
                    Notice {
                        text: "Windows 防火墙尚未放行 MCAST，当前网络可能拦截连接。".into(),
                        target: NOTICE_OPEN_FIREWALL,
                    },
                    "warn",
                    "Windows 防火墙尚未放行 MCAST，请点击上方按钮检查",
                ))
            }
        } else {
            None
        };

    let issue: Option<(Notice, &'static str, &'static str)> = if transport_mode == mode::DIRECT
        && check.wifi == env_check::WifiState::Off
    {
        Some((
            Notice {
                text: "电脑 Wi-Fi 未开启，无法使用直接连接。".into(),
                target: NOTICE_OPEN_WIFI,
            },
            "error",
            "电脑 Wi-Fi 未开启，请先开启无线网络",
        ))
    } else if transport_mode == mode::DIRECT && check.wifi == env_check::WifiState::NoAdapter {
        Some((
            Notice {
                text: "未检测到无线网卡，直接连接不可用，请改用同网连接。".into(),
                target: 0,
            },
            "warn",
            "未检测到无线网卡，请改用同网连接",
        ))
    } else if let Some(fw_it) = fw_issue {
        Some(fw_it)
    } else if transport_mode == mode::LAN && no_local_ips {
        Some((
            Notice {
                text: "未检测到可用局域网地址，请确认电脑已接入 Wi-Fi 或网线。".into(),
                target: NOTICE_OPEN_WIFI,
            },
            "warn",
            "未检测到可用局域网地址，请检查网络连接",
        ))
    } else {
        None
    };

    let mut changed = false;
    match issue {
        Some((notice, toast_kind, toast_msg)) => {
            if st.env_notice_dismissed_mode != Some(transport_mode)
                && (st.snap.notice.is_none() || st.env_notice_active)
            {
                let text_changed = st
                    .snap
                    .notice
                    .as_ref()
                    .is_none_or(|n| n.text != notice.text || n.target != notice.target);
                if text_changed {
                    st.snap.notice = Some(notice);
                    st.env_notice_active = true;
                    changed = true;
                }
            }
            if emit_toast {
                push_toast(&mut st, toast_kind, toast_msg);
                changed = true;
            }
        }
        None => {
            if st.env_notice_active {
                let prev_target = st.snap.notice.as_ref().map(|n| n.target).unwrap_or(0);
                st.snap.notice = None;
                st.env_notice_active = false;
                st.env_notice_dismissed_mode = None;
                let msg = if prev_target == NOTICE_OPEN_FIREWALL {
                    "Windows 防火墙已放行 MCAST"
                } else {
                    "电脑网络环境已就绪"
                };
                push_toast(&mut st, "ok", msg);
                changed = true;
            }
            if emit_toast && transport_mode == mode::DIRECT && use_ble && !check.ble_on {
                push_toast(&mut st, "warn", "电脑蓝牙未开启，直连将使用较慢的回退发现");
                changed = true;
            }
        }
    }
    if changed {
        st.notify();
    }
}

fn apply_hotspot_info(state: &State, info: &hotspot::HotspotInfo) {
    let mut st = state.lock().unwrap();
    let was_active = st.snap.hotspot_active;
    st.snap.hotspot_active = info.active;
    st.snap.hotspot_busy = false;
    st.snap.hotspot_ssid = info.ssid.clone();
    st.snap.hotspot_pass = info.pass.clone();
    st.snap.hotspot_ip = info.ip.clone();
    st.snap.hotspot_error = info.error.clone();
    if !was_active && info.active {
        applog::log("hotspot", &format!("active ip={}", info.ip));
        push_toast(&mut st, "ok", "电脑热点已开启");
    } else if !info.error.is_empty() {
        applog::log("hotspot", &format!("error={}", info.error));
        push_toast(&mut st, "error", info.error.clone());
    }
    st.notify();
}

fn clear_hotspot_state(state: &State) {
    let mut st = state.lock().unwrap();
    if st.snap.hotspot_active
        || st.snap.hotspot_busy
        || !st.snap.hotspot_ssid.is_empty()
        || !st.snap.hotspot_pass.is_empty()
        || !st.snap.hotspot_ip.is_empty()
        || !st.snap.hotspot_error.is_empty()
    {
        st.snap.hotspot_active = false;
        st.snap.hotspot_busy = false;
        st.snap.hotspot_ssid.clear();
        st.snap.hotspot_pass.clear();
        st.snap.hotspot_ip.clear();
        st.snap.hotspot_error.clear();
        st.notify();
    }
}

fn process_hotspot_req(state: &State, hotspot_mgr: &mut hotspot::HotspotManager, hotspot_req: &AtomicU8) {
    match hotspot_req.swap(0, Ordering::Relaxed) {
        1 => {
            let info = hotspot_mgr.start();
            apply_hotspot_info(state, &info);
        }
        2 => {
            hotspot_mgr.stop();
            clear_hotspot_state(state);
        }
        _ => {}
    }
}

fn refresh_local_ips(state: &State, transport_mode: u8, hotspot_mgr: &hotspot::HotspotManager) {
    let ips = lan::display_ips(transport_mode);
    let mut st = state.lock().unwrap();
    let mut changed = false;
    if st.snap.local_ips != ips {
        st.snap.local_ips = ips;
        changed = true;
    }
    if transport_mode == mode::HOTSPOT && hotspot_mgr.is_active() {
        let hip = hotspot_mgr.current_ip();
        if st.snap.hotspot_ip != hip {
            st.snap.hotspot_ip = hip;
            changed = true;
        }
    }
    if changed {
        st.notify();
    }
}

fn connect(
    state: &State,
    stop: &AtomicBool,
    cancel: &AtomicBool,
    use_ble: bool,
    selector: &mut discovery::Selector,
    trusted: &[PairId],
    epoch: Instant,
) -> windows::core::Result<Option<link::Link>> {
    let mut scanner = if use_ble && ble::available() { ble::Scanner::start().ok() } else { None };
    let mut fallback: Option<link::Advertiser> = None;
    let mut idle = Instant::now();
    let mut last_env_check = Instant::now();
    update_status(state, "scanning", "等待手机连接\n请在手机上打开 MCAST", None);
    while !stop.load(Ordering::Relaxed) && !cancel.load(Ordering::Relaxed) {
        if last_env_check.elapsed() >= Duration::from_secs(3) {
            last_env_check = Instant::now();
            evaluate_env_notice(state, mode::DIRECT, use_ble, false);
        }
        let Some(s) = &scanner else {
            let mut adv = match fallback.take() {
                Some(a) => a,
                None => link::Advertiser::start(None)?,
            };
            while !stop.load(Ordering::Relaxed) && !cancel.load(Ordering::Relaxed) {
                if last_env_check.elapsed() >= Duration::from_secs(3) {
                    last_env_check = Instant::now();
                    evaluate_env_notice(state, mode::DIRECT, use_ble, false);
                }
                match adv.accept(stop, Some(cancel), Duration::from_millis(200))? {
                    Some(l) => return Ok(Some(l)),
                    None => {
                        if let Some(err) = adv.last_error.take() {
                            let mut st = state.lock().unwrap();
                            st.env_notice_active = false;
                            st.snap.notice = Some(Notice {
                                text: format!("直连建链失败（{err}），正在重试；也可改用同网或热点连接。"),
                                target: 0,
                            });
                            push_toast(&mut st, "warn", format!("直连建链失败（{err}），正在重试"));
                            st.notify();
                        }
                    }
                }
            }
            break;
        };
        if fallback.is_none() && idle.elapsed() > Duration::from_secs(10) {
            fallback = Some(link::Advertiser::start(None)?);
        }
        if let Some(f) = &mut fallback {
            if let Some(l) = f.accept(stop, Some(cancel), Duration::ZERO)? {
                return Ok(Some(l));
            }
            if let Some(err) = f.last_error.take() {
                let mut st = state.lock().unwrap();
                st.env_notice_active = false;
                st.snap.notice = Some(Notice {
                    text: format!("直连建链失败（{err}），正在重试；也可改用同网或热点连接。"),
                    target: 0,
                });
                push_toast(&mut st, "warn", format!("直连建链失败（{err}），正在重试"));
                st.notify();
            }
        }
        let found = match s.poll(100, selector, trusted, epoch) {
            Ok(Some(f)) => f,
            Ok(None) => continue,
            Err(_) => {
                scanner = None;
                continue;
            }
        };
        drop(scanner.take());
        fallback = None;
        update_status(state, "linking", "发现手机\n正在建立直连", None);
        let mut adv = link::Advertiser::start(Some(found.payload))?;
        let t = Instant::now();
        while !stop.load(Ordering::Relaxed) && !cancel.load(Ordering::Relaxed) && t.elapsed() < Duration::from_secs(45) {
            if let Some(l) = adv.accept(stop, Some(cancel), Duration::from_millis(200))? {
                return Ok(Some(l));
            }
            if let Some(err) = adv.last_error.take() {
                let mut st = state.lock().unwrap();
                st.env_notice_active = false;
                st.snap.notice = Some(Notice {
                    text: format!("直连建链失败（{err}），正在重试；也可改用同网或热点连接。"),
                    target: 0,
                });
                push_toast(&mut st, "warn", format!("直连建链失败（{err}），正在重试"));
                st.notify();
            }
        }
        drop(adv);
        if stop.load(Ordering::Relaxed) || cancel.load(Ordering::Relaxed) {
            break;
        }
        selector.mark_failed(found.payload, epoch.elapsed().as_millis() as u64);
        scanner = ble::Scanner::start().ok();
        idle = Instant::now();
        update_status(state, "scanning", "等待手机连接\n请在手机上打开 MCAST", None);
    }
    Ok(None)
}

fn connect_lan(
    state: &State,
    stop: &AtomicBool,
    cancel: &AtomicBool,
    transport_mode: u8,
    trusted: &[PairId],
    listener: &mut Option<lan::LanListener>,
    hotspot_mgr: &mut hotspot::HotspotManager,
    hotspot_req: &AtomicU8,
) -> Option<ActiveLink> {
    let prompt = if transport_mode == mode::HOTSPOT {
        "热点连接就绪\n请连接热点并在手机选择「热点连接」"
    } else {
        "同网连接就绪\n请在手机选择「同网连接」并连接"
    };
    refresh_local_ips(state, transport_mode, hotspot_mgr);
    update_status(state, "scanning", prompt, None);
    let mut last_refresh = Instant::now();
    let mut last_env_check = Instant::now();
    let mut last_bind_try = Instant::now() - Duration::from_secs(5);
    while !stop.load(Ordering::Relaxed) && !cancel.load(Ordering::Relaxed) {
        process_hotspot_req(state, hotspot_mgr, hotspot_req);
        if last_refresh.elapsed() >= Duration::from_secs(2) {
            last_refresh = Instant::now();
            if transport_mode == mode::HOTSPOT {
                if let Some(info) = hotspot_mgr.sync_state() {
                    apply_hotspot_info(state, &info);
                }
            }
            refresh_local_ips(state, transport_mode, hotspot_mgr);
        }
        if last_env_check.elapsed() >= Duration::from_secs(3) {
            last_env_check = Instant::now();
            evaluate_env_notice(state, transport_mode, false, false);
        }
        if listener.is_none() && last_bind_try.elapsed() >= Duration::from_secs(2) {
            last_bind_try = Instant::now();
            match lan::LanListener::bind_default() {
                Ok(l) => {
                    *listener = Some(l);
                    update_status(state, "scanning", prompt, None);
                }
                Err(e) => {
                    update_status(state, "error", &format!("局域网发现端口被占用\n{e}"), None);
                }
            }
        }
        if let Some(l) = listener.as_mut() {
            let announce_gw = transport_mode == mode::HOTSPOT && !hotspot_mgr.is_active();
            if let Some(peer) = l.poll_once(transport_mode, announce_gw, trusted) {
                update_status(state, "linking", &format!("发现手机 {}\n正在建立连接", peer.name), None);
                return Some(ActiveLink::Network {
                    remote: peer.remote_ip,
                    mode: transport_mode,
                });
            }
        } else {
            std::thread::sleep(Duration::from_millis(150));
        }
    }
    None
}

fn relink(mode: u8, stop: &AtomicBool, state: &State, pair_id: Option<PairId>, use_ble: bool) -> Option<link::Link> {
    std::thread::sleep(Duration::from_millis(if mode == ctl::PC_OWNER { 3000 } else { 1000 }));
    if mode == ctl::PHONE_OWNER || mode == ctl::PHONE_OWNER_5G {
        let cancel = Arc::new(AtomicBool::new(false));
        let abort = if use_ble && ble::available() {
            pair_id.and_then(|pid| ble::AbortWatch::start(pid, cancel.clone()).ok())
        } else {
            None
        };
        let mut adv = link::Advertiser::open(None, true).ok()?;
        let t = Instant::now();
        while !stop.load(Ordering::Relaxed) && !cancel.load(Ordering::Relaxed) && t.elapsed() < Duration::from_secs(30) {
            match adv.accept(stop, Some(&cancel), Duration::from_millis(200)) {
                Ok(Some(l)) => return Some(l),
                _ if adv.tried => break,
                _ => {}
            }
        }
        update_status(state, "switching", "未能切换到异频信道\n正在恢复默认信道", None);
        drop(abort);
        drop(adv);
        std::thread::sleep(Duration::from_millis(500));
    }
    let mut adv = link::Advertiser::start(None).ok()?;
    let t = Instant::now();
    while !stop.load(Ordering::Relaxed) && t.elapsed() < Duration::from_secs(80) {
        if let Ok(Some(l)) = adv.accept(stop, None, Duration::from_millis(200)) {
            return Some(l);
        }
    }
    None
}

fn classify_conflict(owner: bool, p2p: u16, sta: u16) -> (bool, u8) {
    let is_5g = |f: u16| f >= 5000;
    let is_2g = |f: u16| (2400..3000).contains(&f);
    let is_dbs = (is_5g(p2p) && is_2g(sta)) || (is_2g(p2p) && is_5g(sta));
    let conflict_target = if !owner && is_5g(p2p) && is_5g(sta) && p2p != sta {
        ctl::PHONE_OWNER
    } else if !owner && is_2g(p2p) && is_2g(sta) {
        ctl::PHONE_OWNER_5G
    } else {
        0
    };
    (is_dbs, conflict_target)
}

fn past_cooldown(dismissed_at: Option<Instant>) -> bool {
    dismissed_at.is_none_or(|t| t.elapsed() >= Duration::from_secs(300))
}

fn conflict_notice(target: u8) -> Notice {
    if target == ctl::PHONE_OWNER {
        Notice {
            text: "检测到同频段 5G 信道冲突。\n建议切换到 2.4 GHz 异频信道，需在手机上确认。".into(),
            target,
        }
    } else {
        Notice {
            text: "检测到双端均在 2.4 GHz。\n建议切换到 5 GHz 异频信道，需在手机上确认。".into(),
            target,
        }
    }
}

fn session_worker(
    state: State,
    render_tx: Sender<RenderCmd>,
    audio_tx: Sender<AudioMsg>,
    stop: Arc<AtomicBool>,
    mode_cancel: Arc<AtomicBool>,
    hotspot_req: Arc<AtomicU8>,
) {
    unsafe {
        let _ = CoInitializeEx(None, COINIT_MULTITHREADED);
    }
    let id = match identity::Identity::load() {
        Ok(i) => i,
        Err(e) => {
            update_status(&state, "error", &format!("无法读取身份密钥\n{e}"), None);
            return;
        }
    };
    {
        let mut st = state.lock().unwrap();
        st.id_pub = id.public.clone();
        st.refresh_peers();
        st.notify();
    }

    let mut next: Option<link::Link> = None;
    let epoch = Instant::now();
    let mut selector = discovery::Selector::new();
    let mut switched: Option<(u8, Option<Quality>)> = None;
    let mut hotspot_mgr = hotspot::HotspotManager::new();
    let mut lan_listener: Option<lan::LanListener> = None;
    let mut last_mode: Option<u8> = None;

    while !stop.load(Ordering::Relaxed) {
        mode_cancel.store(false, Ordering::Relaxed);
        let cur_mode = state.lock().unwrap().snap.transport_mode;
        if last_mode != Some(cur_mode) {
            applog::log("mgr", &format!("enter mode={cur_mode}"));
            last_mode = Some(cur_mode);
            next = None;
            switched = None;
            if cur_mode != mode::HOTSPOT {
                hotspot_req.store(0, Ordering::Relaxed);
                hotspot_mgr.stop();
                clear_hotspot_state(&state);
            } else {
                let existing = hotspot_mgr.probe_existing();
                apply_hotspot_info(&state, &existing);
            }
            if cur_mode == mode::DIRECT {
                lan_listener = None;
            }
            refresh_local_ips(&state, cur_mode, &hotspot_mgr);
            let use_ble = state.lock().unwrap().snap.options & opt::BLUETOOTH != 0;
            evaluate_env_notice(&state, cur_mode, use_ble, true);
        }

        let trusted = identity::peers(&id.public);
        let link = if cur_mode == mode::DIRECT {
            if let Some(l) = next.take() {
                ActiveLink::Direct(l)
            } else {
                switched = None;
                let use_ble = state.lock().unwrap().snap.options & opt::BLUETOOTH != 0;
                let trusted_ids: Vec<PairId> = trusted.iter().map(|t| t.pair_id).collect();
                match connect(&state, &stop, &mode_cancel, use_ble, &mut selector, &trusted_ids, epoch) {
                    Ok(Some(l)) => ActiveLink::Direct(l),
                    Ok(None) => {
                        if mode_cancel.load(Ordering::Relaxed) {
                            continue;
                        }
                        break;
                    }
                    Err(e) => {
                        update_status(&state, "error", &format!("Wi-Fi Direct 启动失败\n{e}"), None);
                        std::thread::sleep(Duration::from_secs(3));
                        continue;
                    }
                }
            }
        } else {
            switched = None;
            let trusted_ids: Vec<PairId> = trusted.iter().map(|t| t.pair_id).collect();
            match connect_lan(
                &state,
                &stop,
                &mode_cancel,
                cur_mode,
                &trusted_ids,
                &mut lan_listener,
                &mut hotspot_mgr,
                &hotspot_req,
            ) {
                Some(l) => l,
                None => {
                    if mode_cancel.load(Ordering::Relaxed) {
                        continue;
                    }
                    break;
                }
            }
        };

        let is_network = link.is_network();
        let net_mode = link.network_mode();
        {
            let mut st = state.lock().unwrap();
            st.snap.peer_ip = link.remote().to_string();
            if let Some(nm) = net_mode {
                st.snap.link_owner = if nm == mode::HOTSPOT { "hotspot" } else { "lan" };
            }
            st.notify();
        }

        update_status(&state, "handshaking", "正在建立加密连接", None);
        let cfg = Config {
            role: Role::Pc,
            local: SocketAddr::new(link.local(), PORT),
            peer: SocketAddr::new(link.remote(), PORT),
            identity: id.public.clone(),
            trusted,
            file_recv_dir: Some(transfer_dir()),
        };
        let session = match Session::start(cfg) {
            Ok(s) => Arc::new(s),
            Err(e) => {
                update_status(&state, "error", &format!("无法打开端口\n{e}"), None);
                std::thread::sleep(Duration::from_secs(2));
                continue;
            }
        };
        state.lock().unwrap().session = Some(session.clone());
        let _timer = HiResTimer::new();

        let mut check = Instant::now();
        let mut info: Option<(bool, u16)> = None;
        let mut quality: Option<Quality> = None;
        let mut decided = false;
        let mut switch_to: Option<(u8, Instant)> = None;
        let mut session_pair_id: Option<PairId> = None;
        let mut bad_secs: u32 = 0;
        let mut handshake_timeout = false;
        let close_reason: String;

        loop {
            if stop.load(Ordering::Relaxed) || mode_cancel.load(Ordering::Relaxed) {
                session.send(Command::Stop);
            }
            if cur_mode == mode::HOTSPOT {
                process_hotspot_req(&state, &mut hotspot_mgr, &hotspot_req);
            }
            if check.elapsed() > Duration::from_secs(1) {
                check = Instant::now();
                if !link.alive() {
                    session.send(Command::Stop);
                }
            }
            if switch_to.is_some_and(|(_, t)| t.elapsed() > Duration::from_secs(1)) {
                session.send(Command::Stop);
            }
            if !is_network && decided && switch_to.is_none() {
                let req = state.lock().unwrap().switch_req.take();
                if let Some(m) = req {
                    {
                        let mut st = state.lock().unwrap();
                        st.snap.streaming = false;
                        st.snap.channel_target = 0;
                        st.snap.notice = None;
                    }
                    let _ = render_tx.send(RenderCmd::Clear);
                    let _ = audio_tx.send(AudioMsg::Clear);
                    update_status(
                        &state,
                        "switching",
                        if m == ctl::PHONE_OWNER || m == ctl::PHONE_OWNER_5G {
                            "正在切换到异频信道\n请在手机弹出的连接邀请中点“接受”"
                        } else {
                            "正在切回默认信道"
                        },
                        None,
                    );
                    session.send(Command::Control(vec![ctl::SWITCH, m]));
                    switch_to = Some((m, Instant::now()));
                }
            }
            if !decided
                && let (Some((owner, freq)), Some(q)) = (info, quality)
            {
                decided = true;
                let auto_switch = {
                    let mut st = state.lock().unwrap();
                    let enabled = st.snap.options & opt::CHANNEL != 0;
                    if q.rtt50.is_finite() {
                        st.snap.rtt_ms = q.rtt50;
                    }
                    st.snap.channel_target = match (owner, freq) {
                        (_, 0) => 0,
                        (true, _) => ctl::PC_OWNER,
                        (false, f) if f >= 5000 => ctl::PHONE_OWNER,
                        (false, f) if (2400..3000).contains(&f) => ctl::PHONE_OWNER_5G,
                        _ => 0,
                    };
                    let sta_freq = st.snap.phone_sta_freq;
                    let (is_dbs, conflict_target) = classify_conflict(owner, freq, sta_freq);
                    let auto_target = if !st.snap.file_only
                        && switched.is_none()
                        && (st.snap.options & opt::AUTO_DBS != 0)
                        && conflict_target != 0
                    {
                        Some(conflict_target)
                    } else {
                        None
                    };
                    if let Some(m) = auto_target {
                        st.switch_req = Some(m);
                        st.snap.notice = None;
                    } else if enabled {
                        st.snap.notice = match (switched, st.snap.channel_target) {
                            (Some((ctl::PHONE_OWNER | ctl::PHONE_OWNER_5G, _)), _) if !owner => Some(Notice {
                                text: "未能切换到异频信道，已恢复默认信道。".into(),
                                target: 0,
                            }),
                            (None, _) if !is_dbs && conflict_target != 0 => Some(conflict_notice(conflict_target)),
                            (None, ctl::PHONE_OWNER) if !is_dbs && q.poor() => Some(Notice {
                                text: format!("当前连接延迟较高（{}）。\n可切换到 2.4 GHz 异频信道，需在手机上确认。", q.rtt_text()),
                                target: ctl::PHONE_OWNER,
                            }),
                            (None, ctl::PHONE_OWNER_5G) if !is_dbs && q.poor() => Some(Notice {
                                text: format!("当前连接延迟较高（{}）。\n可切换到 5 GHz 异频信道，需在手机上确认。", q.rtt_text()),
                                target: ctl::PHONE_OWNER_5G,
                            }),
                            (Some((ctl::PHONE_OWNER | ctl::PHONE_OWNER_5G, Some(before))), ctl::PC_OWNER) if q.score() > before.score() => Some(Notice {
                                text: format!("异频信道延迟更高（{}）。\n可切回默认信道。", q.rtt_text()),
                                target: ctl::PC_OWNER,
                            }),
                            _ => None,
                        };
                    }
                    st.notify();
                    auto_target.is_some()
                };
                if !auto_switch {
                    let pc_file_only = state.lock().unwrap().snap.file_only;
                    update_status(
                        &state,
                        "connected",
                        if pc_file_only { "已连接（文件传输模式）" } else { "已连接\n等待手机画面" },
                        None,
                    );
                    session.send(Command::Control(ctl::go(pc_file_only)));
                }
            }

            let Some(e) = session.recv(Duration::from_millis(100)) else { continue };
            match e {
                Event::Sign(d) => match id.sign(&d) {
                    Ok(sig) => session.send(Command::Signature(sig)),
                    Err(_) => session.send(Command::Stop),
                },
                Event::ShowCode(c) => update_status(&state, "pairing", "请在手机上输入配对码", Some(&c)),
                Event::Paired { pair_id, pub_key } => {
                    identity::add_peer(&id.public, pair_id, &pub_key);
                    let short = identity::hex_short(&pair_id);
                    applog::log("session", &format!("paired peer={short}"));
                    let mut st = state.lock().unwrap();
                    st.refresh_peers();
                    push_toast(&mut st, "ok", "设备配对成功");
                    st.notify();
                }
                Event::Ready { pair_id, .. } => {
                    session_pair_id = Some(pair_id);
                    applog::log("session", &format!("ready peer={}", identity::hex_short(&pair_id)));
                    let (opts, res) = {
                        let mut st = state.lock().unwrap();
                        st.snap.pair_id_short = identity::hex_short(&pair_id);
                        (st.snap.options, st.snap.resolution)
                    };
                    session.send(Command::Options(opts));
                    session.send(Command::Control(ctl::resolution(res)));
                    if is_network {
                        decided = true;
                        {
                            let mut st = state.lock().unwrap();
                            st.snap.channel_target = 0;
                            st.snap.notice = None;
                            if let Some(nm) = net_mode {
                                st.snap.link_owner = if nm == mode::HOTSPOT { "hotspot" } else { "lan" };
                            }
                            st.notify();
                        }
                        let pc_file_only = state.lock().unwrap().snap.file_only;
                        update_status(
                            &state,
                            "connected",
                            if pc_file_only { "已连接（文件传输模式）" } else { "已连接\n等待手机画面" },
                            None,
                        );
                        session.send(Command::Control(ctl::go(pc_file_only)));
                    } else {
                        update_status(&state, "probing", "正在检测连接质量", None);
                        if opts & opt::CHANNEL != 0 {
                            session.send(Command::Probe(1500));
                        } else {
                            quality = Some(Quality { rtt50: 0.0, rtt95: 0.0 });
                            info = Some((false, 0));
                        }
                    }
                }
                Event::Probe { rtt50_ms, rtt95_ms } => quality = Some(Quality { rtt50: rtt50_ms, rtt95: rtt95_ms }),
                Event::Clipboard(s) => {
                    let mut st = state.lock().unwrap();
                    if st.snap.options & opt::CLIPBOARD != 0 && st.clip_last.as_ref() != Some(&s) {
                        st.clip_last = Some(s.clone());
                        drop(st);
                        clip::write(&s);
                    }
                }
                Event::Video(_) if !decided || switch_to.is_some() => {}
                Event::Video(f) => {
                    let (w, h) = (f.width as u32, f.height as u32);
                    {
                        let mut st = state.lock().unwrap();
                        let was = st.snap.streaming;
                        let changed = !was || st.snap.video_w != w || st.snap.video_h != h;
                        st.snap.video_w = w;
                        st.snap.video_h = h;
                        st.snap.streaming = true;
                        st.snap.phase = "streaming";
                        if changed {
                            st.notify();
                        }
                    }
                    let _ = render_tx.send(RenderCmd::Frame(f));
                }
                Event::Audio(_) if !decided || switch_to.is_some() => {}
                Event::Audio(c) => {
                    let _ = audio_tx.send(AudioMsg::Chunk(c));
                }
                Event::Control(c) => {
                    if c.first() == Some(&ctl::LINK) && c.len() >= 4 {
                        let kind = c[1];
                        let freq = u16::from_be_bytes([c[2], c[3]]);
                        let sta_freq = if c.len() >= 6 { u16::from_be_bytes([c[4], c[5]]) } else { 0 };
                        if is_network || matches!(kind, ctl::LINK_LAN | ctl::LINK_HOTSPOT) {
                            let mut st = state.lock().unwrap();
                            st.snap.link_freq = freq;
                            st.snap.phone_sta_freq = sta_freq;
                            if kind == ctl::LINK_HOTSPOT {
                                st.snap.link_owner = "hotspot";
                            } else if kind == ctl::LINK_LAN {
                                st.snap.link_owner = "lan";
                            }
                            st.notify();
                        } else {
                            let owner = kind == ctl::LINK_PHONE_P2P;
                            info = Some((owner, freq));
                            let mut st = state.lock().unwrap();
                            let prev_sta = st.snap.phone_sta_freq;
                            st.snap.link_freq = freq;
                            st.snap.phone_sta_freq = sta_freq;
                            st.snap.link_owner = if owner { "phone" } else { "pc" };
                            if decided && switch_to.is_none() && switched.is_none() && sta_freq != prev_sta {
                                let (is_dbs, conflict_target) = classify_conflict(owner, freq, sta_freq);
                                if !is_dbs
                                    && conflict_target != 0
                                    && st.snap.options & opt::CHANNEL != 0
                                    && st.snap.notice.is_none()
                                    && past_cooldown(st.notice_dismissed_at)
                                {
                                    st.snap.notice = Some(conflict_notice(conflict_target));
                                }
                            }
                            st.notify();
                        }
                    } else if c.first() == Some(&ctl::SWITCH_ACK) {
                        session.send(Command::Stop);
                    } else if c.first() == Some(&ctl::STATUS) {
                        let s = String::from_utf8_lossy(&c[1..]).to_string();
                        if switch_to.is_none() && !state.lock().unwrap().snap.streaming {
                            update_status(&state, "connected", &s, None);
                        }
                    }
                }
                Event::Stats(s) => {
                    let mut st = state.lock().unwrap();
                    st.snap.fps = s.fps;
                    st.snap.frame_p95_ms = s.frame_p95_ms;
                    st.snap.mbps = s.mbps;
                    st.snap.rtt_ms = s.rtt_ms;
                    st.snap.lat50_ms = s.latency_ms;
                    st.snap.lat95_ms = s.latency95_ms;
                    st.snap.loss = s.loss;
                    st.snap.nacks = s.nacks;
                    st.snap.dropped = s.dropped;
                    st.snap.fec_recovered = s.recovered;
                    st.snap.audio_lost = s.audio_lost;
                    st.snap.audio_recovered = s.audio_recovered;
                    if !is_network && st.snap.streaming && switch_to.is_none() && switched.is_none() {
                        let is_phone = st.snap.link_owner == "phone";
                        let (is_dbs, _) = classify_conflict(is_phone, st.snap.link_freq, st.snap.phone_sta_freq);
                        let can_switch = matches!(st.snap.channel_target, ctl::PHONE_OWNER | ctl::PHONE_OWNER_5G);
                        let degraded = s.fps > 15.0 && (s.frame_p95_ms > 70.0 || s.rtt_ms > 30.0 || s.latency95_ms > 80.0);
                        if !is_dbs && can_switch && degraded {
                            bad_secs += 1;
                        } else {
                            bad_secs = 0;
                        }
                        if bad_secs >= 10
                            && st.snap.options & opt::CHANNEL != 0
                            && st.snap.notice.is_none()
                            && past_cooldown(st.notice_dismissed_at)
                        {
                            bad_secs = 0;
                            let target = st.snap.channel_target;
                            let band = if target == ctl::PHONE_OWNER { "2.4 GHz" } else { "5 GHz" };
                            st.snap.notice = Some(Notice {
                                text: format!(
                                    "运行中帧率波动较大（帧间隔 P95 {:.0} ms），可切至 {} 异频信道。",
                                    s.frame_p95_ms, band
                                ),
                                target,
                            });
                        }
                    } else {
                        bad_secs = 0;
                    }
                    st.notify();
                }
                Event::File(u) => {
                    let mut st = state.lock().unwrap();
                    if let Some(pos) = st.snap.transfers.iter().position(|t| t.id == u.id) {
                        st.snap.transfers.remove(pos);
                    }
                    st.snap.transfers.insert(0, u);
                    st.snap.transfers.truncate(12);
                    st.notify();
                }
                Event::Closed(reason) => {
                    applog::log("session", &format!("closed reason={reason}"));
                    if reason == "握手超时" && !state.lock().unwrap().snap.streaming {
                        handshake_timeout = true;
                    }
                    close_reason = reason;
                    break;
                }
                _ => {}
            }
        }

        {
            let mut st = state.lock().unwrap();
            st.session = None;
            st.snap.streaming = false;
            st.snap.video_w = 0;
            st.snap.video_h = 0;
            st.snap.peer_ip.clear();
            st.snap.link_freq = 0;
            st.snap.phone_sta_freq = 0;
            st.snap.link_owner = "";
            st.snap.pairing_code.clear();
            st.snap.channel_target = 0;
            st.env_notice_active = false;
            st.snap.notice = if handshake_timeout {
                Some(Notice {
                    text: "加密握手超时，请在 Windows 防火墙中允许 MCAST 访问专用和公用网络。".into(),
                    target: NOTICE_OPEN_FIREWALL,
                })
            } else {
                None
            };
            match close_reason.as_str() {
                "握手超时" if handshake_timeout => {
                    push_toast(&mut st, "error", "加密握手超时，请检查 Windows 防火墙公用网络放行");
                }
                "配对码错误" => {
                    push_toast(&mut st, "error", "配对码错误，请重新连接并核对 6 位配对码");
                }
                "配对码已过期" => {
                    push_toast(&mut st, "warn", "配对码已过期，请重新连接");
                }
                "连接超时" => {
                    push_toast(&mut st, "warn", "手机连接已超时断开");
                }
                "身份验证失败" => {
                    push_toast(&mut st, "error", "设备身份验证失败，可清除配对后重试");
                }
                _ => {}
            }
            st.switch_req = None;
            st.snap.fps = 0.0;
            st.snap.frame_p95_ms = 0.0;
            st.snap.decode_ms = 0.0;
            st.snap.mbps = 0.0;
            st.snap.rtt_ms = 0.0;
            st.snap.lat50_ms = 0.0;
            st.snap.lat95_ms = 0.0;
            st.snap.loss = 0.0;
            st.snap.nacks = 0;
            st.snap.dropped = 0;
            st.snap.fec_recovered = 0;
            st.snap.audio_lost = 0;
            st.snap.audio_recovered = 0;
            st.notify();
        }
        let _ = render_tx.send(RenderCmd::Clear);
        let _ = audio_tx.send(AudioMsg::Clear);
        drop(session);
        drop(link);

        if !is_network && !mode_cancel.load(Ordering::Relaxed) {
            if let Some((m, _)) = switch_to {
                switched = Some((m, quality));
                let ble_on = state.lock().unwrap().snap.options & opt::BLUETOOTH != 0;
                next = relink(m, &stop, &state, session_pair_id, ble_on);
            }
        }
    }
    hotspot_mgr.stop();
}
