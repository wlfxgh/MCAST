//! Cross-platform MCAST core crate: protocol, pairing, discovery, FEC, video, audio and encrypted session.

pub mod protocol;

pub use protocol::{CLIP_MAX, PORT, ctl, opt, random_bytes};
