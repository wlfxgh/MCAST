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

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn pair_id_is_deterministic_and_role_ordered() {
        let pc = [4u8; 65];
        let mut phone = [4u8; 65];
        phone[1] = 9;
        let a = pair_id(&pc, &phone);
        let b = pair_id(&pc, &phone);
        let swapped = pair_id(&phone, &pc);
        assert_eq!(a, b);
        assert_ne!(a, swapped);
        assert_eq!(pair_id_short_hex(&a).len(), 12);
    }

    #[test]
    fn digest_and_mac_bind_role_and_pair_id() {
        let hash = [0xAA; 32];
        assert_ne!(auth_digest(Role::Pc, &hash), auth_digest(Role::Phone, &hash));

        let key = [0x11; 32];
        let pc = [0x04; 65];
        let ph = [0x05; 65];
        let pid = pair_id(&pc, &ph);
        let mut other_pid = pid;
        other_pid[0] ^= 1;

        let t_pc = confirm_mac(&key, &pid, Role::Pc, &hash, &pc, &ph);
        let t_ph = confirm_mac(&key, &pid, Role::Phone, &hash, &pc, &ph);
        let t_other = confirm_mac(&key, &other_pid, Role::Pc, &hash, &pc, &ph);
        assert_ne!(t_pc, t_ph);
        assert_ne!(t_pc, t_other);
    }
}
