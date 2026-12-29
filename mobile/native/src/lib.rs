//! Android JNI exports bridging `com.mine.mcast.Core` to `mcast-core`.

use std::net::{IpAddr, SocketAddr};
use std::path::PathBuf;
use std::sync::{Arc, Mutex};
use std::time::Duration;

use jni::JNIEnv;
use jni::objects::{JByteArray, JClass, JString};
use jni::sys::{jboolean, jbyteArray, jint};
use mcast_core::{Command, Config, Event, Frame, PORT, PairId, Role, Session, TrustedPeer, discovery};

struct Handle {
    session: Session,
    poll: Mutex<()>,
}

static SESSION: Mutex<Option<Arc<Handle>>> = Mutex::new(None);

fn get() -> Option<Arc<Handle>> {
    SESSION.lock().unwrap().clone()
}

fn bytes(env: &JNIEnv, a: &JByteArray) -> Vec<u8> {
    env.convert_byte_array(a).unwrap_or_default()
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

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_mine_mcast_Core_start(
    mut env: JNIEnv,
    _: JClass,
    local: JString,
    peer: JString,
    identity: JByteArray,
    trusted: JByteArray,
    recv_dir: JString,
) -> jboolean {
    let l: String = env.get_string(&local).map(Into::into).unwrap_or_default();
    let p: String = env.get_string(&peer).map(Into::into).unwrap_or_default();
    let rd: String = env.get_string(&recv_dir).map(Into::into).unwrap_or_default();
    let (Ok(l), Ok(p)) = (l.parse::<IpAddr>(), p.parse::<IpAddr>()) else { return 0 };
    let cfg = Config {
        role: Role::Phone,
        local: SocketAddr::new(l, PORT),
        peer: SocketAddr::new(p, PORT),
        identity: bytes(&env, &identity),
        trusted: bytes(&env, &trusted)
            .chunks_exact(97)
            .filter_map(|c| {
                let pid = PairId::try_from(&c[0..32]).ok()?;
                Some(TrustedPeer { pair_id: pid, pub_key: c[32..97].to_vec() })
            })
            .collect(),
        file_recv_dir: (!rd.trim().is_empty()).then(|| PathBuf::from(rd)),
    };
    let old = SESSION.lock().unwrap().take();
    drop(old);
    match Session::start(cfg) {
        Ok(s) => {
            *SESSION.lock().unwrap() = Some(Arc::new(Handle { session: s, poll: Mutex::new(()) }));
            1
        }
        Err(_) => 0,
    }
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_mine_mcast_Core_stop(_: JNIEnv, _: JClass) {
    let old = SESSION.lock().unwrap().take();
    if let Some(h) = old {
        h.session.send(Command::Stop);
    }
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_mine_mcast_Core_video(env: JNIEnv, _: JClass, data: JByteArray, key: jboolean, w: jint, h: jint) {
    if let Some(s) = get() {
        s.session.send(Command::Video(Frame { data: bytes(&env, &data), key: key != 0, width: w as u16, height: h as u16, sent_at: 0 }));
    }
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_mine_mcast_Core_audio(env: JNIEnv, _: JClass, data: JByteArray) {
    if let Some(s) = get() {
        s.session.send(Command::Audio(bytes(&env, &data)));
    }
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_mine_mcast_Core_control(env: JNIEnv, _: JClass, data: JByteArray) {
    if let Some(s) = get() {
        s.session.send(Command::Control(bytes(&env, &data)));
    }
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_mine_mcast_Core_clipboard(env: JNIEnv, _: JClass, data: JByteArray) {
    if let (Some(s), Ok(t)) = (get(), String::from_utf8(bytes(&env, &data))) {
        s.session.send(Command::Clipboard(t));
    }
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_mine_mcast_Core_baseBitrate(_: JNIEnv, _: JClass, bps: jint) {
    if let Some(s) = get() {
        s.session.send(Command::BaseBitrate(bps.max(0) as u32));
    }
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_mine_mcast_Core_signature(env: JNIEnv, _: JClass, data: JByteArray) {
    if let Some(s) = get() {
        s.session.send(Command::Signature(bytes(&env, &data)));
    }
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_mine_mcast_Core_pairCode(mut env: JNIEnv, _: JClass, code: JString) {
    let c: String = env.get_string(&code).map(Into::into).unwrap_or_default();
    if let Some(s) = get() {
        s.session.send(Command::PairCode(c));
    }
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_mine_mcast_Core_sendFile(
    mut env: JNIEnv,
    _: JClass,
    path: JString,
    name: JString,
) {
    let p: String = env.get_string(&path).map(Into::into).unwrap_or_default();
    let n: String = env.get_string(&name).map(Into::into).unwrap_or_default();
    if p.trim().is_empty() {
        return;
    }
    if let Some(s) = get() {
        s.session.send(Command::SendFile {
            path: PathBuf::from(p),
            name: (!n.trim().is_empty()).then_some(n),
        });
    }
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_mine_mcast_Core_cancelFile(_: JNIEnv, _: JClass, id: jint) {
    if id > 0 {
        if let Some(s) = get() {
            s.session.send(Command::CancelFile(id as u32));
        }
    }
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_mine_mcast_Core_blePayload(env: JNIEnv, _: JClass, pair_id: JByteArray) -> jbyteArray {
    let raw = bytes(&env, &pair_id);
    let pid = PairId::try_from(raw.as_slice()).ok();
    let payload = discovery::make_ble_payload(pid.as_ref());
    env.byte_array_from_slice(&payload).map(|a| a.into_raw()).unwrap_or(std::ptr::null_mut())
}

/// Returns `[event_type][payload...]` or null on timeout.
#[unsafe(no_mangle)]
pub extern "system" fn Java_com_mine_mcast_Core_poll(env: JNIEnv, _: JClass, ms: jint) -> jbyteArray {
    let Some(h) = get() else {
        std::thread::sleep(Duration::from_millis(ms.max(1) as u64));
        return std::ptr::null_mut();
    };
    let _g = h.poll.lock().unwrap();
    let Some(e) = h.session.recv(Duration::from_millis(ms.max(1) as u64)) else { return std::ptr::null_mut() };
    let (t, body): (u8, Vec<u8>) = match e {
        Event::Sign(d) => (1, d),
        Event::NeedCode => (2, vec![]),
        Event::Paired { pair_id, pub_key } => (3, [&pair_id[..], &pub_key[..]].concat()),
        Event::Ready { pair_id, pub_key } => (4, [&pair_id[..], &pub_key[..]].concat()),
        Event::Control(c) => (5, c),
        Event::NeedKey => (6, vec![]),
        Event::Stats(s) => (
            7,
            format!(
                "rtt={:.1}ms fps={:.1} rate={:.2}Mbps rtx={}KB fec={}/{}KB loss={:.1}% queue={:.0}ms bitrate={}%",
                s.rtt_ms, s.fps, s.mbps, s.rtx_kb, s.fec, s.fec_kb, s.loss, s.queue_ms, s.rate / 10
            )
            .into_bytes(),
        ),
        Event::Closed(r) => (8, r.into_bytes()),
        Event::Clipboard(s) => (9, s.into_bytes()),
        Event::Options(o) => (10, o.to_be_bytes().to_vec()),
        Event::Bitrate(r) => (11, r.to_be_bytes().to_vec()),
        Event::File(u) => (
            12,
            format!(
                "{{\"id\":{},\"name\":{},\"size\":{},\"done\":{},\"incoming\":{},\"status\":{},\"path\":{},\"error\":{}}}",
                u.id,
                json_escape(&u.name),
                u.size,
                u.done,
                u.incoming,
                json_escape(u.status.as_str()),
                json_escape(&u.path),
                json_escape(&u.error),
            )
            .into_bytes(),
        ),
        Event::ShowCode(_) | Event::Video(_) | Event::Audio(_) | Event::Probe { .. } => return std::ptr::null_mut(),
    };
    let mut out = Vec::with_capacity(body.len() + 1);
    out.push(t);
    out.extend_from_slice(&body);
    env.byte_array_from_slice(&out).map(|a| a.into_raw()).unwrap_or(std::ptr::null_mut())
}
