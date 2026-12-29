//! Cross-platform MCAST core crate: protocol, pairing, discovery, FEC, video, audio and encrypted session.

pub mod audio;
pub mod discovery;
mod fec;
pub mod file;
pub mod lan;
pub mod pairing;
pub mod protocol;
pub mod session;
pub mod video;

pub use audio::AudioChunk;
pub use file::{FileStatus, FileUpdate};
pub use lan::LanPacket;
pub use pairing::{PairId, Role, TrustedPeer, pair_id, pair_id_short_hex};
pub use protocol::{CLIP_MAX, DISCOVERY_PORT, PORT, ctl, mode, opt, random_bytes};
pub use session::{Command, Config, Event, Session, Stats};
pub use video::Frame;

#[cfg(test)]
mod tests {
    use super::*;
    use p256::ecdsa::signature::hazmat::PrehashSigner;
    use p256::ecdsa::{Signature, SigningKey};
    use std::time::{Duration, Instant};

    fn key(n: u8) -> (SigningKey, Vec<u8>) {
        let k = SigningKey::from_bytes(&[n; 32].into()).unwrap();
        let p = k.verifying_key().to_encoded_point(false).as_bytes().to_vec();
        (k, p)
    }

    fn pair(port: u16, trusted: bool) -> (Session, Session, SigningKey, SigningKey, PairId) {
        let (a, ap) = key(1);
        let (b, bp) = key(2);
        let pid = pair_id(&ap, &bp);
        let pa = format!("127.0.0.1:{port}").parse().unwrap();
        let pb = format!("127.0.0.1:{}", port + 1).parse().unwrap();
        let phone = Session::start(Config {
            role: Role::Phone,
            local: pb,
            peer: pa,
            identity: bp.clone(),
            trusted: if trusted { vec![TrustedPeer { pair_id: pid, pub_key: ap.clone() }] } else { vec![] },
            file_recv_dir: None,
        })
        .unwrap();
        let pc = Session::start(Config {
            role: Role::Pc,
            local: pa,
            peer: pb,
            identity: ap,
            trusted: if trusted { vec![TrustedPeer { pair_id: pid, pub_key: bp }] } else { vec![] },
            file_recv_dir: None,
        })
        .unwrap();
        (pc, phone, a, b, pid)
    }

    fn sign(s: &Session, k: &SigningKey, d: &[u8]) {
        let sig: Signature = k.sign_prehash(d).unwrap();
        s.send(Command::Signature(sig.to_bytes().to_vec()));
    }

    fn connect(pc: &Session, ph: &Session, a: &SigningKey, b: &SigningKey, wrong: bool) -> Result<(PairId, PairId, bool), String> {
        let mut code = None;
        let mut need = false;
        let (mut r1, mut r2) = (None, None);
        let mut paired = false;
        let end = Instant::now() + Duration::from_secs(5);
        while Instant::now() < end {
            while let Some(e) = pc.try_recv() {
                match e {
                    Event::Sign(d) => sign(pc, a, &d),
                    Event::ShowCode(c) => code = Some(c),
                    Event::Paired { .. } => paired = true,
                    Event::Ready { pair_id, .. } => r1 = Some(pair_id),
                    Event::Closed(r) => return Err(r),
                    _ => {}
                }
            }
            while let Some(e) = ph.try_recv() {
                match e {
                    Event::Sign(d) => sign(ph, b, &d),
                    Event::NeedCode => need = true,
                    Event::Paired { .. } => paired = true,
                    Event::Ready { pair_id, .. } => r2 = Some(pair_id),
                    Event::Closed(r) => return Err(r),
                    _ => {}
                }
            }
            if need {
                if let Some(c) = code.take() {
                    need = false;
                    ph.send(Command::PairCode(if wrong { "x".into() } else { c }));
                }
            }
            if let (Some(p1), Some(p2)) = (r1, r2) {
                return Ok((p1, p2, paired));
            }
            std::thread::sleep(Duration::from_millis(2));
        }
        Err("timeout".into())
    }

    #[test]
    fn pairing_and_stream() {
        let (pc, ph, a, b, pid) = pair(29100, false);
        let (p1, p2, paired) = connect(&pc, &ph, &a, &b, false).unwrap();
        assert!(paired);
        assert_eq!(p1, pid);
        assert_eq!(p2, pid);
        let data: Vec<u8> = (0..200_000).map(|i| i as u8).collect();
        ph.send(Command::Video(Frame { data: data.clone(), key: true, width: 1368, height: 3192, sent_at: 0 }));
        pc.send(Command::Control(ctl::action(ctl::BACK)));
        let (mut got_v, mut got_c) = (false, false);
        let end = Instant::now() + Duration::from_secs(3);
        while Instant::now() < end && !(got_v && got_c) {
            if let Some(Event::Video(f)) = pc.recv(Duration::from_millis(5)) {
                assert_eq!(f.data, data);
                got_v = true;
            }
            while let Some(e) = ph.try_recv() {
                if let Event::Control(c) = e {
                    assert_eq!(c, ctl::action(ctl::BACK));
                    got_c = true;
                }
            }
        }
        assert!(got_v && got_c);
    }

    #[test]
    fn clipboard_and_options() {
        let (pc, ph, a, b, _) = pair(29130, true);
        connect(&pc, &ph, &a, &b, false).unwrap();
        let text = "剪贴板 clipboard ".repeat(500);
        pc.send(Command::Clipboard(text.clone()));
        pc.send(Command::Options(opt::CLIPBOARD));
        let (mut c, mut o) = (false, false);
        let end = Instant::now() + Duration::from_secs(3);
        while Instant::now() < end && !(c && o) {
            match ph.recv(Duration::from_millis(10)) {
                Some(Event::Clipboard(s)) => {
                    assert_eq!(s, text);
                    c = true;
                }
                Some(Event::Options(v)) => {
                    assert_eq!(v, opt::CLIPBOARD);
                    o = true;
                }
                _ => {}
            }
        }
        assert!(c && o);
    }

    #[test]
    fn trusted_reconnect() {
        let (pc, ph, a, b, pid) = pair(29110, true);
        let (p1, p2, paired) = connect(&pc, &ph, &a, &b, true).unwrap();
        assert!(!paired);
        assert_eq!(p1, pid);
        assert_eq!(p2, pid);
    }

    #[test]
    fn wrong_code() {
        let (pc, ph, a, b, _) = pair(29120, false);
        assert!(connect(&pc, &ph, &a, &b, true).is_err());
    }

    #[test]
    fn pair_id_symmetry_and_mismatch_forces_repair() {
        let (a, ap) = key(11);
        let (b, bp) = key(12);
        let pid = pair_id(&ap, &bp);
        assert_eq!(pid, pair_id(&ap, &bp));
        assert_ne!(pid, pair_id(&bp, &ap));

        let mut bad_pid = pid;
        bad_pid[0] ^= 0xff;
        let pa = "127.0.0.1:29140".parse().unwrap();
        let pb = "127.0.0.1:29141".parse().unwrap();
        let phone = Session::start(Config {
            role: Role::Phone,
            local: pb,
            peer: pa,
            identity: bp.clone(),
            trusted: vec![TrustedPeer { pair_id: bad_pid, pub_key: ap.clone() }],
            file_recv_dir: None,
        })
        .unwrap();
        let pc = Session::start(Config {
            role: Role::Pc,
            local: pa,
            peer: pb,
            identity: ap,
            trusted: vec![TrustedPeer { pair_id: pid, pub_key: bp }],
            file_recv_dir: None,
        })
        .unwrap();
        let (p1, p2, paired) = connect(&pc, &phone, &a, &b, false).unwrap();
        assert!(paired);
        assert_eq!(p1, pid);
        assert_eq!(p2, pid);
    }

    #[test]
    fn audio_stream_and_toggle() {
        let (pc, ph, a, b, _) = pair(29150, true);
        connect(&pc, &ph, &a, &b, false).unwrap();
        let mut pcm = Vec::with_capacity(audio::FRAME_BYTES);
        for i in 0..audio::FRAME_SAMPLES {
            let v = (((i as f32) * 0.1).sin() * 6000.0) as i16;
            pcm.extend_from_slice(&v.to_le_bytes());
            pcm.extend_from_slice(&v.to_le_bytes());
        }
        ph.send(Command::Audio(pcm.clone()));
        let mut got = false;
        let end = Instant::now() + Duration::from_secs(3);
        while Instant::now() < end && !got {
            if let Some(Event::Audio(c)) = pc.recv(Duration::from_millis(10)) {
                assert_eq!(c.pcm, pcm);
                assert!(!c.silence);
                got = true;
            }
        }
        assert!(got);
    }

    #[test]
    fn file_transfer_with_loss() {
        let base = std::env::temp_dir().join(format!("mcast_ft_test_{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&base);
        let send_dir = base.join("send");
        let pc_recv = base.join("pc_recv");
        let ph_recv = base.join("ph_recv");
        std::fs::create_dir_all(&send_dir).unwrap();

        let pc_payload: Vec<u8> = (0..180_000).map(|i| ((i * 73 + 17) & 0xff) as u8).collect();
        let ph_payload: Vec<u8> = (0..90_000).map(|i| ((i * 31 + 99) & 0xff) as u8).collect();
        let pc_src = send_dir.join("pc_to_phone.bin");
        let ph_src = send_dir.join("phone_to_pc.bin");
        std::fs::write(&pc_src, &pc_payload).unwrap();
        std::fs::write(&ph_src, &ph_payload).unwrap();

        let (a, ap) = key(21);
        let (b, bp) = key(22);
        let pid = pair_id(&ap, &bp);
        let pa = "127.0.0.1:29160".parse().unwrap();
        let pb = "127.0.0.1:29161".parse().unwrap();
        let phone = Session::start(Config {
            role: Role::Phone,
            local: pb,
            peer: pa,
            identity: bp.clone(),
            trusted: vec![TrustedPeer { pair_id: pid, pub_key: ap.clone() }],
            file_recv_dir: Some(ph_recv.clone()),
        })
        .unwrap();
        let pc = Session::start(Config {
            role: Role::Pc,
            local: pa,
            peer: pb,
            identity: ap,
            trusted: vec![TrustedPeer { pair_id: pid, pub_key: bp }],
            file_recv_dir: Some(pc_recv.clone()),
        })
        .unwrap();
        connect(&pc, &phone, &a, &b, false).unwrap();

        // Inject 5% packet loss on file data packets.
        pc.send(Command::Impair(50, 0));
        std::thread::sleep(Duration::from_millis(50));

        pc.send(Command::SendFile { path: pc_src, name: Some("pc_to_phone.bin".into()) });
        phone.send(Command::SendFile { path: ph_src, name: Some("phone_to_pc.bin".into()) });

        let (mut pc_out_done, mut ph_in_path) = (false, None);
        let (mut ph_out_done, mut pc_in_path) = (false, None);
        let end = Instant::now() + Duration::from_secs(12);
        while Instant::now() < end && !(pc_out_done && ph_in_path.is_some() && ph_out_done && pc_in_path.is_some()) {
            while let Some(e) = pc.try_recv() {
                if let Event::File(u) = e {
                    assert_ne!(u.status, FileStatus::Failed, "PC file error: {}", u.error);
                    if u.status == FileStatus::Done {
                        if u.incoming {
                            pc_in_path = Some(u.path);
                        } else {
                            pc_out_done = true;
                        }
                    }
                }
            }
            while let Some(e) = phone.try_recv() {
                if let Event::File(u) = e {
                    assert_ne!(u.status, FileStatus::Failed, "Phone file error: {}", u.error);
                    if u.status == FileStatus::Done {
                        if u.incoming {
                            ph_in_path = Some(u.path);
                        } else {
                            ph_out_done = true;
                        }
                    }
                }
            }
            std::thread::sleep(Duration::from_millis(5));
        }

        assert!(pc_out_done && ph_out_done, "sender done missing");
        let got_ph = std::fs::read(ph_in_path.expect("phone received file")).unwrap();
        let got_pc = std::fs::read(pc_in_path.expect("pc received file")).unwrap();
        assert_eq!(got_ph, pc_payload);
        assert_eq!(got_pc, ph_payload);
        drop(pc);
        drop(phone);
        let _ = std::fs::remove_dir_all(&base);
    }

    #[test]
    fn session_unspecified_bind_pairs_and_streams() {
        let (a, ap) = key(11);
        let (b, bp) = key(12);
        let pid = pair_id(&ap, &bp);
        let pc = Session::start(Config {
            role: Role::Pc,
            local: "0.0.0.0:29170".parse().unwrap(),
            peer: "127.0.0.1:29171".parse().unwrap(),
            identity: ap,
            trusted: vec![],
            file_recv_dir: None,
        })
        .unwrap();
        let phone = Session::start(Config {
            role: Role::Phone,
            local: "0.0.0.0:29171".parse().unwrap(),
            peer: "127.0.0.1:29170".parse().unwrap(),
            identity: bp,
            trusted: vec![],
            file_recv_dir: None,
        })
        .unwrap();
        let (p1, p2, paired) = connect(&pc, &phone, &a, &b, false).unwrap();
        assert!(paired);
        assert_eq!(p1, pid);
        assert_eq!(p2, pid);
        pc.send(Command::Control(ctl::action(ctl::HOME)));
        let end = Instant::now() + Duration::from_secs(2);
        let mut got = false;
        while Instant::now() < end && !got {
            if let Some(Event::Control(c)) = phone.recv(Duration::from_millis(20)) {
                if c == ctl::action(ctl::HOME) {
                    got = true;
                }
            }
        }
        assert!(got, "phone should receive control over 0.0.0.0-bound session");
    }
}
