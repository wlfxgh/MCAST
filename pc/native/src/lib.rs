//! Windows native backend for MCAST PC client.

pub mod applog;
pub mod audio;
pub mod ble;
pub mod clip;
pub mod controller;
pub mod env_check;
pub mod ffi;
pub mod hotspot;
pub mod identity;
pub mod lan;
pub mod link;
pub mod render;
pub mod settings;

pub use controller::{Notice, PcController, PcSnapshot, StateCallback};
pub use render::FrameCallback;