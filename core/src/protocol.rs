//! Shared protocol constants, feature option bits, control message builders and byte helpers.

pub const PORT: u16 = 27300;
pub const DISCOVERY_PORT: u16 = 27301;
pub const CLIP_MAX: usize = 64 * 1024;

/// Transport modes shared across PC and Android clients.
pub mod mode {
    pub const DIRECT: u8 = 0;
    pub const LAN: u8 = 1;
    pub const HOTSPOT: u8 = 2;
}

/// Feature switches controlled from the PC and mirrored to the phone.
pub mod opt {
    pub const CLIPBOARD: u32 = 1;
    pub const CONTROL: u32 = 2;
    pub const FEC: u32 = 4;
    pub const ADAPTIVE: u32 = 8;
    pub const CHANNEL: u32 = 16;
    pub const BLUETOOTH: u32 = 32;
    pub const AUDIO: u32 = 64;
    pub const AUTO_DBS: u32 = 128;
    pub const DEFAULT: u32 = CLIPBOARD | CONTROL | FEC | ADAPTIVE | CHANNEL | BLUETOOTH | AUDIO;
}

/// Application control messages carried over the reliable control channel.
pub mod ctl {
    pub const TOUCH_DOWN: u8 = 1;
    pub const TOUCH_UP: u8 = 2;
    pub const ACTION: u8 = 3;
    pub const SCROLL: u8 = 4;
    pub const TEXT: u8 = 5;
    pub const KEY: u8 = 6;
    pub const MOVE: u8 = 7;
    pub const STATUS: u8 = 8;
    /// Phone to PC: `[group owner flag][p2p frequency u16 BE][optional phone sta frequency u16 BE]`.
    pub const LINK: u8 = 9;
    /// PC to phone: link accepted; media capture may stream.
    pub const GO: u8 = 10;
    /// PC to phone: rebuild the direct link with the given group-owner role.
    pub const SWITCH: u8 = 11;
    /// Phone to PC: switch request received.
    pub const SWITCH_ACK: u8 = 12;
    pub const EDIT: u8 = 13;
    /// PC to phone: pull the current phone clipboard text.
    pub const CLIP_PULL: u8 = 14;
    /// PC to phone: `[max_short_side u16 BE]` (`0` = native resolution).
    pub const RESOLUTION: u8 = 15;

    pub const PHONE_OWNER: u8 = 1;
    pub const PC_OWNER: u8 = 2;
    pub const PHONE_OWNER_5G: u8 = 3;

    pub const LINK_PC_P2P: u8 = 0;
    pub const LINK_PHONE_P2P: u8 = 1;
    pub const LINK_LAN: u8 = 2;
    pub const LINK_HOTSPOT: u8 = 3;

    pub const COPY: u8 = 1;
    pub const CUT: u8 = 2;
    pub const PASTE: u8 = 3;
    pub const SELECT_ALL: u8 = 4;

    pub const BACK: u8 = 1;
    pub const HOME: u8 = 2;
    pub const RECENTS: u8 = 3;

    pub fn touch(kind: u8, x: f32, y: f32) -> Vec<u8> {
        let q = |v: f32| (v.clamp(0.0, 1.0) * 65535.0).round() as u16;
        let mut m = Vec::with_capacity(5);
        m.push(kind);
        m.extend_from_slice(&q(x).to_be_bytes());
        m.extend_from_slice(&q(y).to_be_bytes());
        m
    }

    pub fn scroll(x: f32, y: f32, dy: i16) -> Vec<u8> {
        let mut m = touch(SCROLL, x, y);
        m.extend_from_slice(&dy.to_be_bytes());
        m
    }

    pub fn action(a: u8) -> Vec<u8> {
        vec![ACTION, a]
    }

    pub fn text(s: &str) -> Vec<u8> {
        let mut m = Vec::with_capacity(1 + s.len());
        m.push(TEXT);
        m.extend_from_slice(s.as_bytes());
        m
    }

    pub fn key(code: u16) -> Vec<u8> {
        let mut m = Vec::with_capacity(3);
        m.push(KEY);
        m.extend_from_slice(&code.to_be_bytes());
        m
    }

    pub fn edit(a: u8) -> Vec<u8> {
        vec![EDIT, a]
    }

    pub fn resolution(max_short: u16) -> Vec<u8> {
        let mut m = Vec::with_capacity(3);
        m.push(RESOLUTION);
        m.extend_from_slice(&max_short.to_be_bytes());
        m
    }
}

pub(crate) fn u16at(b: &[u8], i: usize) -> u16 {
    u16::from_be_bytes([b[i], b[i + 1]])
}

pub(crate) fn u32at(b: &[u8], i: usize) -> u32 {
    u32::from_be_bytes(b[i..i + 4].try_into().unwrap())
}

pub(crate) fn u64at(b: &[u8], i: usize) -> u64 {
    u64::from_be_bytes(b[i..i + 8].try_into().unwrap())
}

pub fn random_bytes<const N: usize>() -> [u8; N] {
    let mut b = [0u8; N];
    getrandom::getrandom(&mut b).expect("random");
    b
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn control_builders_and_clamping() {
        let down = ctl::touch(ctl::TOUCH_DOWN, -0.5, 1.5);
        assert_eq!(down.len(), 5);
        assert_eq!(down[0], ctl::TOUCH_DOWN);
        assert_eq!(u16at(&down, 1), 0);
        assert_eq!(u16at(&down, 3), 65535);

        let sc = ctl::scroll(0.5, 0.5, -120);
        assert_eq!(sc.len(), 7);
        assert_eq!(sc[0], ctl::SCROLL);
        assert_eq!(u16at(&sc, 5) as i16, -120);

        assert_eq!(ctl::action(ctl::BACK), vec![ctl::ACTION, ctl::BACK]);
        assert_eq!(ctl::edit(ctl::PASTE), vec![ctl::EDIT, ctl::PASTE]);
        assert_eq!(ctl::key(66), vec![ctl::KEY, 0, 66]);
        assert_eq!(ctl::text("hi"), vec![ctl::TEXT, b'h', b'i']);
        assert_eq!(ctl::resolution(720), vec![ctl::RESOLUTION, 0x02, 0xD0]);
    }

    #[test]
    fn byte_readers_big_endian() {
        let buf = [0x01, 0x02, 0x03, 0x04, 0x05, 0x06, 0x07, 0x08];
        assert_eq!(u16at(&buf, 0), 0x0102);
        assert_eq!(u32at(&buf, 0), 0x0102_0304);
        assert_eq!(u64at(&buf, 0), 0x0102_0304_0506_0708);
    }

    #[test]
    fn default_options_include_all_switches() {
        assert_eq!(opt::DEFAULT, 127);
        assert_ne!(opt::DEFAULT & opt::AUDIO, 0);
        assert_ne!(opt::DEFAULT & opt::CLIPBOARD, 0);
    }
}
