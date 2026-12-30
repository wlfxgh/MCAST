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
