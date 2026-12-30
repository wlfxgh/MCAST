//! Device identity role, PairID derivation, authentication digest and pairing confirmation MAC.

use hmac::{Hmac, Mac};
use sha2::{Digest, Sha256};

/// Endpoint role in an MCAST pairing and session.
#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum Role {
    Pc,
    Phone,
}

/// Deterministic 32-byte identifier shared by a paired PC and phone.
pub type PairId = [u8; 32];

/// Stored trust entry binding a PairID to the peer's uncompressed SEC1 P-256 public key.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct TrustedPeer {
    pub pair_id: PairId,
    pub pub_key: Vec<u8>,
}

/// Derives the PairID from the PC and phone uncompressed SEC1 P-256 public keys.
pub fn pair_id(pc_pub: &[u8], phone_pub: &[u8]) -> PairId {
    let mut h = Sha256::new();
    h.update(b"mcast-pair-id-v1");
    h.update((pc_pub.len() as u32).to_be_bytes());
    h.update(pc_pub);
    h.update((phone_pub.len() as u32).to_be_bytes());
    h.update(phone_pub);
    h.finalize().into()
}

/// Formats the first 6 bytes of a PairID as lowercase hex for logs and UI labels.
pub fn pair_id_short_hex(pid: &PairId) -> String {
    pid[..6].iter().map(|b| format!("{b:02x}")).collect()
}

/// Computes the SHA-256 digest each endpoint signs with its platform-keystore identity key.
pub fn auth_digest(role: Role, handshake_hash: &[u8]) -> Vec<u8> {
    let mut h = Sha256::new();
    h.update(b"mcast-auth-v1");
    h.update([if role == Role::Pc { 0 } else { 1 }]);
    h.update(handshake_hash);
    h.finalize().to_vec()
}

/// Computes the HMAC-SHA256 confirmation tag bound to the SPAKE2 key, PairID and handshake hash.
pub fn confirm_mac(key: &[u8], pid: &PairId, role: Role, handshake_hash: &[u8], pc_pub: &[u8], phone_pub: &[u8]) -> Vec<u8> {
    let mut m = <Hmac<Sha256> as Mac>::new_from_slice(key).unwrap();
    m.update(b"mcast-pair-v1");
    m.update(pid);
    m.update(&[if role == Role::Pc { 0 } else { 1 }]);
    m.update(handshake_hash);
    m.update(pc_pub);
    m.update(phone_pub);
    m.finalize().into_bytes().to_vec()
}
