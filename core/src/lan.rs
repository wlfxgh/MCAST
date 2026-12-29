//! Stateless UDP LAN discovery and connection-setup protocol (`MCL1`).

use crate::protocol::u16at;

pub const MAGIC: [u8; 4] = *b"MCL1";
pub const MAX_NAME_BYTES: usize = 64;

const T_DISCOVER_REQ: u8 = 0x01;
const T_DISCOVER_RESP: u8 = 0x02;
const T_CONNECT_REQ: u8 = 0x03;
const T_CONNECT_ACK: u8 = 0x04;
const T_PC_ANNOUNCE: u8 = 0x05;

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum LanPacket {
    DiscoverReq { mode: u8, hint: [u8; 6], name: String },
    DiscoverResp { mode: u8, nonce: [u8; 4], port: u16, name: String },
    ConnectReq { mode: u8, hint: [u8; 6], port: u16, name: String },
    ConnectAck { mode: u8, nonce: [u8; 4], port: u16 },
    PcAnnounce { mode: u8, port: u16, name: String },
}

fn truncate_utf8(s: &str, max_bytes: usize) -> &[u8] {
    if s.len() <= max_bytes {
        return s.as_bytes();
    }
    let mut end = max_bytes;
    while end > 0 && !s.is_char_boundary(end) {
        end -= 1;
    }
    &s.as_bytes()[..end]
}

fn push_name(out: &mut Vec<u8>, name: &str) {
    let bytes = truncate_utf8(name, MAX_NAME_BYTES);
    out.push(bytes.len() as u8);
    out.extend_from_slice(bytes);
}

fn read_name(b: &[u8], offset: usize) -> Option<String> {
    let len = *b.get(offset)? as usize;
    if len > MAX_NAME_BYTES || offset + 1 + len > b.len() {
        return None;
    }
    let s = std::str::from_utf8(&b[offset + 1..offset + 1 + len]).ok()?;
    Some(s.to_string())
}

impl LanPacket {
    pub fn encode(&self) -> Vec<u8> {
        let mut out = Vec::with_capacity(80);
        out.extend_from_slice(&MAGIC);
        match self {
            LanPacket::DiscoverReq { mode, hint, name } => {
                out.push(T_DISCOVER_REQ);
                out.push(*mode);
                out.extend_from_slice(hint);
                push_name(&mut out, name);
            }
            LanPacket::DiscoverResp { mode, nonce, port, name } => {
                out.push(T_DISCOVER_RESP);
                out.push(*mode);
                out.extend_from_slice(nonce);
                out.extend_from_slice(&port.to_be_bytes());
                push_name(&mut out, name);
            }
            LanPacket::ConnectReq { mode, hint, port, name } => {
                out.push(T_CONNECT_REQ);
                out.push(*mode);
                out.extend_from_slice(hint);
                out.extend_from_slice(&port.to_be_bytes());
                push_name(&mut out, name);
            }
            LanPacket::ConnectAck { mode, nonce, port } => {
                out.push(T_CONNECT_ACK);
                out.push(*mode);
                out.extend_from_slice(nonce);
                out.extend_from_slice(&port.to_be_bytes());
            }
            LanPacket::PcAnnounce { mode, port, name } => {
                out.push(T_PC_ANNOUNCE);
                out.push(*mode);
                out.extend_from_slice(&port.to_be_bytes());
                push_name(&mut out, name);
            }
        }
        out
    }

    pub fn decode(buf: &[u8]) -> Option<Self> {
        if buf.len() < 6 || buf[..4] != MAGIC {
            return None;
        }
        let kind = buf[4];
        let mode = buf[5];
        match kind {
            T_DISCOVER_REQ => {
                if buf.len() < 13 {
                    return None;
                }
                let hint: [u8; 6] = buf[6..12].try_into().ok()?;
                let name = read_name(buf, 12)?;
                Some(LanPacket::DiscoverReq { mode, hint, name })
            }
            T_DISCOVER_RESP => {
                if buf.len() < 13 {
                    return None;
                }
                let nonce: [u8; 4] = buf[6..10].try_into().ok()?;
                let port = u16at(buf, 10);
                let name = read_name(buf, 12)?;
                Some(LanPacket::DiscoverResp { mode, nonce, port, name })
            }
            T_CONNECT_REQ => {
                if buf.len() < 15 {
                    return None;
                }
                let hint: [u8; 6] = buf[6..12].try_into().ok()?;
                let port = u16at(buf, 12);
                let name = read_name(buf, 14)?;
                Some(LanPacket::ConnectReq { mode, hint, port, name })
            }
            T_CONNECT_ACK => {
                if buf.len() != 12 {
                    return None;
                }
                let nonce: [u8; 4] = buf[6..10].try_into().ok()?;
                let port = u16at(buf, 10);
                Some(LanPacket::ConnectAck { mode, nonce, port })
            }
            T_PC_ANNOUNCE => {
                if buf.len() < 9 {
                    return None;
                }
                let port = u16at(buf, 6);
                let name = read_name(buf, 8)?;
                Some(LanPacket::PcAnnounce { mode, port, name })
            }
            _ => None,
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::protocol::{PORT, mode};

    #[test]
    fn roundtrip_all_packet_kinds() {
        let samples = vec![
            LanPacket::DiscoverReq { mode: mode::LAN, hint: [1, 2, 3, 4, 5, 6], name: "Phone".into() },
            LanPacket::DiscoverResp { mode: mode::LAN, nonce: [1, 2, 3, 4], port: PORT, name: "Desktop-PC".into() },
            LanPacket::ConnectReq { mode: mode::HOTSPOT, hint: [9, 8, 7, 6, 5, 4], port: PORT, name: "魅族20".into() },
            LanPacket::ConnectAck { mode: mode::HOTSPOT, nonce: [9, 8, 7, 6], port: PORT },
            LanPacket::PcAnnounce { mode: mode::HOTSPOT, port: PORT, name: "工作电脑".into() },
        ];
        for p in samples {
            let enc = p.encode();
            assert_eq!(LanPacket::decode(&enc), Some(p));
        }
    }

    #[test]
    fn rejects_invalid_magic_and_truncated_packets() {
        assert!(LanPacket::decode(b"BAD!\x01\x01\x00\x00\x00\x00\x00\x00\x00").is_none());
        assert!(LanPacket::decode(&MAGIC).is_none());
        assert!(LanPacket::decode(&[b'M', b'C', b'L', b'1', T_DISCOVER_REQ, 1, 0, 0]).is_none());
        assert!(LanPacket::decode(&[b'M', b'C', b'L', b'1', T_CONNECT_ACK, 2, 1, 2, 3, 4, 0x6A]).is_none());
        assert!(LanPacket::decode(&[b'M', b'C', b'L', b'1', 0x7F, 1, 0, 0, 0, 0]).is_none());
    }

    #[test]
    fn truncates_multibyte_utf8_names_safely() {
        let long = "中".repeat(40); // 120 UTF-8 bytes
        let pkt = LanPacket::DiscoverResp { mode: mode::LAN, nonce: [0xAA; 4], port: PORT, name: long };
        let enc = pkt.encode();
        let dec = LanPacket::decode(&enc).expect("should decode truncated utf8");
        match dec {
            LanPacket::DiscoverResp { name, .. } => {
                assert!(name.len() <= MAX_NAME_BYTES);
                assert_eq!(name.len(), 63); // 21 * 3 bytes
                assert!(name.chars().all(|c| c == '中'));
            }
            _ => panic!("unexpected variant"),
        }
    }
}
