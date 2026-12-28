//! Cross-platform MCAST core crate: protocol, pairing, discovery, FEC, video, audio and encrypted session.

pub mod audio;
pub mod discovery;
mod fec;
pub mod pairing;
pub mod protocol;
pub mod video;

pub use audio::AudioChunk;
pub use pairing::{PairId, Role, TrustedPeer, pair_id, pair_id_short_hex};
pub use protocol::{CLIP_MAX, PORT, ctl, opt, random_bytes};
pub use video::Frame;