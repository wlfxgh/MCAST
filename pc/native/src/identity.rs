//! Windows CNG device identity key and MCP1 trusted peer storage.

use std::path::PathBuf;

use mcast_core::{PairId, TrustedPeer, pair_id, pair_id_short_hex};
use windows::Win32::Security::Cryptography::*;
use windows::core::*;

const KEY_NAME: PCWSTR = w!("MCAST-identity");
const MAGIC: &[u8; 4] = b"MCP1";
const RECORD_LEN: usize = 32 + 65;

/// Formal per-user data directory (`%LOCALAPPDATA%\MCAST\`).
pub fn data_dir() -> PathBuf {
    let base = std::env::var_os("LOCALAPPDATA")
        .map(PathBuf::from)
        .unwrap_or_else(|| std::env::current_exe().unwrap().parent().unwrap().to_path_buf());
    let dir = base.join("MCAST");
    let _ = std::fs::create_dir_all(&dir);
    dir
}

pub struct Identity {
    key: NCRYPT_KEY_HANDLE,
    pub public: Vec<u8>,
}

fn provider() -> Result<NCRYPT_PROV_HANDLE> {
    let mut p = NCRYPT_PROV_HANDLE::default();
    unsafe { NCryptOpenStorageProvider(&mut p, MS_KEY_STORAGE_PROVIDER, 0)? };
    Ok(p)
}

impl Identity {
    /// Opens or creates the persistent ECDSA P-256 identity key in Windows CNG.
    pub fn load() -> Result<Identity> {
        unsafe {
            let p = provider()?;
            let mut key = NCRYPT_KEY_HANDLE::default();
            if NCryptOpenKey(p, &mut key, KEY_NAME, CERT_KEY_SPEC(0), NCRYPT_FLAGS(0)).is_err() {
                NCryptCreatePersistedKey(p, &mut key, NCRYPT_ECDSA_P256_ALGORITHM, KEY_NAME, CERT_KEY_SPEC(0), NCRYPT_FLAGS(0))?;
                NCryptFinalizeKey(key, NCRYPT_FLAGS(0))?;
            }
            let _ = NCryptFreeObject(p.into());
            let mut blob = [0u8; 72];
            let mut n = 0;
            NCryptExportKey(key, None, BCRYPT_ECCPUBLIC_BLOB, None, Some(&mut blob), &mut n, NCRYPT_FLAGS(0))?;
            let mut public = vec![4u8];
            public.extend_from_slice(&blob[8..72]);
            Ok(Identity { key, public })
        }
    }

    pub fn sign(&self, digest: &[u8]) -> Result<Vec<u8>> {
        let mut sig = vec![0u8; 64];
        let mut n = 0;
        unsafe { NCryptSignHash(self.key, None, digest, Some(&mut sig), &mut n, NCRYPT_FLAGS(0))? };
        sig.truncate(n as usize);
        Ok(sig)
    }

    /// Removes the CNG identity key and trusted peer store (called on reset or uninstall).
    pub fn delete() -> Result<()> {
        unsafe {
            let p = provider()?;
            let mut key = NCRYPT_KEY_HANDLE::default();
            if NCryptOpenKey(p, &mut key, KEY_NAME, CERT_KEY_SPEC(0), NCRYPT_FLAGS(0)).is_ok() {
                NCryptDeleteKey(key, 0)?;
            }
            let _ = NCryptFreeObject(p.into());
        }
        let _ = std::fs::remove_file(peers_path());
        Ok(())
    }
}

pub fn hex_short(pid: &PairId) -> String {
    pair_id_short_hex(pid)
}

fn peers_path() -> PathBuf {
    data_dir().join("peers.bin")
}

pub fn encode_peers(list: &[TrustedPeer]) -> Vec<u8> {
    let mut out = Vec::with_capacity(MAGIC.len() + list.len() * RECORD_LEN);
    out.extend_from_slice(MAGIC);
    for p in list {
        if p.pub_key.len() == 65 {
            out.extend_from_slice(&p.pair_id);
            out.extend_from_slice(&p.pub_key);
        }
    }
    out
}

pub fn decode_peers(raw: &[u8], self_pub: &[u8]) -> Vec<TrustedPeer> {
    if let Some(body) = raw.strip_prefix(MAGIC) {
        return body
            .chunks_exact(RECORD_LEN)
            .filter_map(|c| {
                let pid = PairId::try_from(&c[..32]).ok()?;
                Some(TrustedPeer { pair_id: pid, pub_key: c[32..].to_vec() })
            })
            .collect();
    }
    if !raw.is_empty() && raw.len() % 65 == 0 {
        return raw
            .chunks_exact(65)
            .map(|pk| TrustedPeer { pair_id: pair_id(self_pub, pk), pub_key: pk.to_vec() })
            .collect();
    }
    Vec::new()
}

pub fn peers(self_pub: &[u8]) -> Vec<TrustedPeer> {
    let raw = std::fs::read(peers_path()).unwrap_or_default();
    decode_peers(&raw, self_pub)
}

pub fn add_peer(self_pub: &[u8], pid: PairId, pub_key: &[u8]) {
    if pub_key.len() != 65 {
        return;
    }
    let mut all = peers(self_pub);
    all.retain(|p| p.pair_id != pid);
    all.insert(0, TrustedPeer { pair_id: pid, pub_key: pub_key.to_vec() });
    let _ = std::fs::write(peers_path(), encode_peers(&all));
}

pub fn remove_peer(self_pub: &[u8], pid: &PairId) {
    let mut all = peers(self_pub);
    all.retain(|p| &p.pair_id != pid);
    let _ = std::fs::write(peers_path(), encode_peers(&all));
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn mcp1_roundtrip_and_legacy_migration() {
        let self_pub = vec![4u8; 65];
        let mut peer_pub = vec![4u8; 65];
        peer_pub[1] = 42;
        let pid = pair_id(&self_pub, &peer_pub);
        let entry = TrustedPeer { pair_id: pid, pub_key: peer_pub.clone() };
        let encoded = encode_peers(std::slice::from_ref(&entry));
        assert_eq!(&encoded[..4], b"MCP1");
        assert_eq!(encoded.len(), 4 + 97);
        assert_eq!(decode_peers(&encoded, &self_pub), vec![entry.clone()]);

        // Legacy 65-byte raw key migrates deterministically.
        assert_eq!(decode_peers(&peer_pub, &self_pub), vec![entry]);
    }
}
