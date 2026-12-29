//! Low-priority encrypted streaming file transfer with SHA-256 verification and SACK recovery.

use std::collections::{BTreeMap, VecDeque};
use std::fs::{self, File};
use std::io::{Read, Write};
use std::path::{Path, PathBuf};

use sha2::{Digest, Sha256};

use crate::protocol::{u16at, u32at, u64at};
use crate::video::{MS, Us};

pub const T_FILE_META: u8 = 30;
pub const T_FILE_DATA: u8 = 31;
pub const T_FILE_ACK: u8 = 32;
pub const T_FILE_DONE: u8 = 33;
pub const T_FILE_DONE_ACK: u8 = 34;
pub const T_FILE_CANCEL: u8 = 35;

pub const CHUNK: usize = 1024;
pub const WINDOW: usize = 64;
pub const MAX_FILE_SIZE: u64 = 2 * 1024 * 1024 * 1024;

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum FileStatus {
    Queued,
    Transferring,
    Done,
    Failed,
    Canceled,
}

impl FileStatus {
    pub fn as_str(&self) -> &'static str {
        match self {
            FileStatus::Queued => "queued",
            FileStatus::Transferring => "transferring",
            FileStatus::Done => "done",
            FileStatus::Failed => "failed",
            FileStatus::Canceled => "canceled",
        }
    }
}

#[derive(Clone, Debug)]
pub struct FileUpdate {
    pub id: u32,
    pub name: String,
    pub size: u64,
    pub done: u64,
    pub incoming: bool,
    pub status: FileStatus,
    pub path: String,
    pub error: String,
}

/// Strips directory separators, drive markers, Windows-reserved chars, and control bytes.
pub fn sanitize_filename(name: &str) -> String {
    let base = name.rsplit(['/', '\\']).next().unwrap_or("");
    let cleaned: String = base
        .chars()
        .filter(|&c| (c as u32) >= 0x20 && c != '\x7f')
        .filter(|&c| !matches!(c, ':' | '<' | '>' | '"' | '|' | '?' | '*'))
        .collect();
    let trimmed = cleaned.trim().trim_matches('.');
    if trimmed.is_empty() || trimmed == "." || trimmed == ".." {
        return "mcast_file".into();
    }
    let mut out = String::new();
    for ch in trimmed.chars() {
        if out.len() + ch.len_utf8() > 180 {
            break;
        }
        out.push(ch);
    }
    let final_s = out.trim().trim_matches('.');
    if final_s.is_empty() { "mcast_file".into() } else { final_s.to_string() }
}

/// Returns a non-colliding destination path under `dir` using `name (1).ext` suffixes.
pub fn unique_dest_path(dir: &Path, safe_name: &str) -> PathBuf {
    let first = dir.join(safe_name);
    if !first.exists() {
        return first;
    }
    let path = Path::new(safe_name);
    let stem = path.file_stem().and_then(|s| s.to_str()).unwrap_or(safe_name);
    let ext = path.extension().and_then(|e| e.to_str());
    for i in 1..10_000 {
        let candidate = match ext {
            Some(e) if !e.is_empty() => dir.join(format!("{stem} ({i}).{e}")),
            _ => dir.join(format!("{stem} ({i})")),
        };
        if !candidate.exists() {
            return candidate;
        }
    }
    dir.join(format!("{safe_name}.dup"))
}

enum OutStage {
    MetaWait { sent_at: Us },
    Sending,
    DoneWait { hash: [u8; 32], sent_at: Us },
}

struct OutChunk {
    pkt: Vec<u8>,
    len: usize,
    sent_at: Us,
}

struct OutTransfer {
    id: u32,
    name: String,
    path: PathBuf,
    file: File,
    size: u64,
    total_chunks: u32,
    next_read: u32,
    base_ack: u32,
    done_bytes: u64,
    eof_hash: Option<[u8; 32]>,
    hasher: Sha256,
    in_flight: BTreeMap<u32, OutChunk>,
    stage: OutStage,
    last_emit_bytes: u64,
    last_emit_at: Us,
    last_activity: Us,
    meta_pkt: Vec<u8>,
}

struct InTransfer {
    id: u32,
    name: String,
    tmp_path: PathBuf,
    dest_dir: PathBuf,
    file: Option<File>,
    size: u64,
    total_chunks: u32,
    base_idx: u32,
    written_bytes: u64,
    hasher: Sha256,
    reorder: BTreeMap<u32, Vec<u8>>,
    chunks_since_ack: u32,
    last_ack_at: Us,
    last_emit_bytes: u64,
    last_emit_at: Us,
}

impl Drop for InTransfer {
    fn drop(&mut self) {
        let _ = fs::remove_file(&self.tmp_path);
    }
}

pub struct Manager {
    recv_dir: Option<PathBuf>,
    next_id: u32,
    queue: VecDeque<(u32, PathBuf, String)>,
    out_active: Option<OutTransfer>,
    in_active: Option<InTransfer>,
    recent_done: VecDeque<(u32, bool)>,
    pub out_packets: Vec<Vec<u8>>,
    pub updates: Vec<FileUpdate>,
}

impl Manager {
    /// Creates a transfer manager; PC uses odd IDs (`1, 3, ...`) and Phone uses even IDs (`2, 4, ...`).
    pub fn new(recv_dir: Option<PathBuf>, is_pc: bool) -> Self {
        Manager {
            recv_dir,
            next_id: if is_pc { 1 } else { 2 },
            queue: VecDeque::new(),
            out_active: None,
            in_active: None,
            recent_done: VecDeque::new(),
            out_packets: Vec::new(),
            updates: Vec::new(),
        }
    }

    pub fn pending(&self) -> bool {
        self.out_active.is_some() || !self.queue.is_empty() || self.in_active.is_some()
    }

    pub fn enqueue(&mut self, path: PathBuf, display_name: Option<String>) -> u32 {
        let id = self.next_id;
        self.next_id = self.next_id.wrapping_add(2);
        let raw_name = display_name
            .filter(|s| !s.trim().is_empty())
            .or_else(|| path.file_name().map(|n| n.to_string_lossy().into_owned()))
            .unwrap_or_else(|| "mcast_file".into());
        let name = sanitize_filename(&raw_name);
        let size = fs::metadata(&path).map(|m| m.len()).unwrap_or(0);
        self.queue.push_back((id, path.clone(), name.clone()));
        self.updates.push(FileUpdate {
            id,
            name,
            size,
            done: 0,
            incoming: false,
            status: FileStatus::Queued,
            path: path.to_string_lossy().into_owned(),
            error: String::new(),
        });
        id
    }

    pub fn cancel(&mut self, id: u32, reason: &str) {
        if let Some(pos) = self.queue.iter().position(|(qid, _, _)| *qid == id) {
            let (_, path, name) = self.queue.remove(pos).unwrap();
            self.updates.push(FileUpdate {
                id,
                name,
                size: 0,
                done: 0,
                incoming: false,
                status: FileStatus::Canceled,
                path: path.to_string_lossy().into_owned(),
                error: reason.into(),
            });
            return;
        }
        if self.out_active.as_ref().is_some_and(|o| o.id == id) {
            let o = self.out_active.take().unwrap();
            self.out_packets.push(build_cancel(id, reason));
            self.updates.push(FileUpdate {
                id,
                name: o.name,
                size: o.size,
                done: o.done_bytes,
                incoming: false,
                status: FileStatus::Canceled,
                path: o.path.to_string_lossy().into_owned(),
                error: reason.into(),
            });
            return;
        }
        if self.in_active.as_ref().is_some_and(|i| i.id == id) {
            let i = self.in_active.take().unwrap();
            self.out_packets.push(build_cancel(id, reason));
            self.updates.push(FileUpdate {
                id,
                name: i.name.clone(),
                size: i.size,
                done: i.written_bytes,
                incoming: true,
                status: FileStatus::Canceled,
                path: String::new(),
                error: reason.into(),
            });
        }
    }

    pub fn on_packet(&mut self, now: Us, b: &[u8]) {
        if b.is_empty() {
            return;
        }
        match b[0] {
            T_FILE_META => self.on_meta(now, b),
            T_FILE_DATA => self.on_data(now, b),
            T_FILE_ACK => self.on_ack(now, b),
            T_FILE_DONE => self.on_done(b),
            T_FILE_DONE_ACK => self.on_done_ack(b),
            T_FILE_CANCEL => self.on_cancel(b),
            _ => {}
        }
    }

    fn on_meta(&mut self, now: Us, b: &[u8]) {
        if b.len() < 15 {
            return;
        }
        let id = u32at(b, 1);
        let size = u64at(b, 5);
        let name_len = u16at(b, 13) as usize;
        if b.len() < 15 + name_len {
            return;
        }
        if self.recent_done.iter().any(|(rid, _)| *rid == id) {
            self.out_packets.push(build_ack(id, 0, 0));
            return;
        }
        if let Some(cur) = &self.in_active {
            if cur.id == id {
                let mask = build_sack_mask(cur.base_idx, &cur.reorder);
                self.out_packets.push(build_ack(id, cur.base_idx, mask));
                return;
            }
            self.out_packets.push(build_cancel(id, "接收忙，请稍后重试"));
            return;
        }
        let raw_name = String::from_utf8_lossy(&b[15..15 + name_len]);
        let name = sanitize_filename(&raw_name);
        if size > MAX_FILE_SIZE {
            self.out_packets.push(build_cancel(id, "文件超过 2 GB 上限"));
            return;
        }
        let Some(dir) = self.recv_dir.clone() else {
            self.out_packets.push(build_cancel(id, "对端未启用文件接收目录"));
            return;
        };
        if let Err(e) = fs::create_dir_all(&dir) {
            self.out_packets.push(build_cancel(id, &format!("无法创建接收目录: {e}")));
            return;
        }
        let tmp_path = dir.join(format!(".mcast_part_{id}.tmp"));
        let file = match File::create(&tmp_path) {
            Ok(f) => f,
            Err(e) => {
                self.out_packets.push(build_cancel(id, &format!("无法写入文件: {e}")));
                return;
            }
        };
        let total_chunks = if size == 0 { 0 } else { size.div_ceil(CHUNK as u64) as u32 };
        self.in_active = Some(InTransfer {
            id,
            name: name.clone(),
            tmp_path,
            dest_dir: dir,
            file: Some(file),
            size,
            total_chunks,
            base_idx: 0,
            written_bytes: 0,
            hasher: Sha256::new(),
            reorder: BTreeMap::new(),
            chunks_since_ack: 0,
            last_ack_at: now,
            last_emit_bytes: 0,
            last_emit_at: now,
        });
        self.out_packets.push(build_ack(id, 0, 0));
        self.updates.push(FileUpdate {
            id,
            name,
            size,
            done: 0,
            incoming: true,
            status: FileStatus::Transferring,
            path: String::new(),
            error: String::new(),
        });
    }

    fn on_data(&mut self, now: Us, b: &[u8]) {
        if b.len() < 9 {
            return;
        }
        let id = u32at(b, 1);
        let idx = u32at(b, 5);
        let payload = &b[9..];
        let Some(tr) = self.in_active.as_mut().filter(|t| t.id == id) else { return };
        if idx >= tr.total_chunks || payload.len() > CHUNK {
            return;
        }
        let out_of_order = idx > tr.base_idx;
        if idx >= tr.base_idx && idx < tr.base_idx.saturating_add(WINDOW as u32) {
            tr.reorder.entry(idx).or_insert_with(|| payload.to_vec());
        }
        let mut write_err = None;
        while let Some(chunk) = tr.reorder.remove(&tr.base_idx) {
            let Some(f) = tr.file.as_mut() else {
                write_err = Some("文件句柄已关闭".into());
                break;
            };
            if let Err(e) = f.write_all(&chunk) {
                write_err = Some(format!("写入失败: {e}"));
                break;
            }
            tr.hasher.update(&chunk);
            tr.written_bytes += chunk.len() as u64;
            tr.base_idx = tr.base_idx.saturating_add(1);
        }
        if let Some(err) = write_err {
            let dead = self.in_active.take().unwrap();
            self.out_packets.push(build_cancel(id, &err));
            self.updates.push(FileUpdate {
                id,
                name: dead.name.clone(),
                size: dead.size,
                done: dead.written_bytes,
                incoming: true,
                status: FileStatus::Failed,
                path: String::new(),
                error: err,
            });
            return;
        }
        tr.chunks_since_ack += 1;
        if out_of_order || tr.chunks_since_ack >= 8 || tr.base_idx == tr.total_chunks || now.saturating_sub(tr.last_ack_at) >= 15 * MS {
            let mask = build_sack_mask(tr.base_idx, &tr.reorder);
            self.out_packets.push(build_ack(id, tr.base_idx, mask));
            tr.chunks_since_ack = 0;
            tr.last_ack_at = now;
        }
        if tr.written_bytes.saturating_sub(tr.last_emit_bytes) >= 128 * 1024 || now.saturating_sub(tr.last_emit_at) >= 150 * MS {
            tr.last_emit_bytes = tr.written_bytes;
            tr.last_emit_at = now;
            self.updates.push(FileUpdate {
                id: tr.id,
                name: tr.name.clone(),
                size: tr.size,
                done: tr.written_bytes,
                incoming: true,
                status: FileStatus::Transferring,
                path: String::new(),
                error: String::new(),
            });
        }
    }

    fn on_ack(&mut self, now: Us, b: &[u8]) {
        if b.len() < 17 {
            return;
        }
        let id = u32at(b, 1);
        let base_idx = u32at(b, 5);
        let mask = u64at(b, 9);
        let Some(o) = self.out_active.as_mut().filter(|t| t.id == id) else { return };
        o.last_activity = now;
        if matches!(o.stage, OutStage::MetaWait { .. }) {
            o.stage = OutStage::Sending;
        }
        if base_idx > o.base_ack {
            o.base_ack = base_idx;
        }
        let to_remove: Vec<u32> = o
            .in_flight
            .keys()
            .copied()
            .filter(|&k| {
                if k < base_idx {
                    return true;
                }
                let off = k - base_idx;
                off < 64 && (mask & (1u64 << off)) != 0
            })
            .collect();
        for k in to_remove {
            if let Some(c) = o.in_flight.remove(&k) {
                o.done_bytes += c.len as u64;
            }
        }
        if o.done_bytes.saturating_sub(o.last_emit_bytes) >= 128 * 1024 || now.saturating_sub(o.last_emit_at) >= 150 * MS {
            o.last_emit_bytes = o.done_bytes;
            o.last_emit_at = now;
            self.updates.push(FileUpdate {
                id: o.id,
                name: o.name.clone(),
                size: o.size,
                done: o.done_bytes,
                incoming: false,
                status: FileStatus::Transferring,
                path: o.path.to_string_lossy().into_owned(),
                error: String::new(),
            });
        }
    }

    fn on_done(&mut self, b: &[u8]) {
        if b.len() < 37 {
            return;
        }
        let id = u32at(b, 1);
        let want_hash = &b[5..37];
        if let Some((_, ok)) = self.recent_done.iter().find(|(rid, _)| *rid == id) {
            self.out_packets.push(build_done_ack(id, *ok));
            return;
        }
        let Some(tr) = self.in_active.as_ref().filter(|t| t.id == id) else { return };
        if tr.base_idx < tr.total_chunks {
            let mask = build_sack_mask(tr.base_idx, &tr.reorder);
            self.out_packets.push(build_ack(id, tr.base_idx, mask));
            return;
        }
        let mut tr = self.in_active.take().unwrap();
        if let Some(f) = tr.file.as_mut() {
            let _ = f.flush();
        }
        let got_hash = tr.hasher.clone().finalize();
        let ok = tr.written_bytes == tr.size && &got_hash[..] == want_hash;
        if ok {
            let dest = unique_dest_path(&tr.dest_dir, &tr.name);
            let tmp = tr.tmp_path.clone();
            drop(tr.file.take());
            match fs::rename(&tmp, &dest) {
                Ok(()) => {
                    self.record_done(id, true);
                    self.out_packets.push(build_done_ack(id, true));
                    self.updates.push(FileUpdate {
                        id,
                        name: tr.name.clone(),
                        size: tr.size,
                        done: tr.written_bytes,
                        incoming: true,
                        status: FileStatus::Done,
                        path: dest.to_string_lossy().into_owned(),
                        error: String::new(),
                    });
                }
                Err(e) => {
                    self.record_done(id, false);
                    self.out_packets.push(build_done_ack(id, false));
                    self.updates.push(FileUpdate {
                        id,
                        name: tr.name.clone(),
                        size: tr.size,
                        done: tr.written_bytes,
                        incoming: true,
                        status: FileStatus::Failed,
                        path: String::new(),
                        error: format!("保存失败: {e}"),
                    });
                }
            }
            return;
        }
        self.record_done(id, false);
        self.out_packets.push(build_done_ack(id, false));
        self.updates.push(FileUpdate {
            id,
            name: tr.name.clone(),
            size: tr.size,
            done: tr.written_bytes,
            incoming: true,
            status: FileStatus::Failed,
            path: String::new(),
            error: "SHA-256 校验失败".into(),
        });
    }

    fn on_done_ack(&mut self, b: &[u8]) {
        if b.len() < 6 {
            return;
        }
        let id = u32at(b, 1);
        let ok = b[5] == 1;
        if self.out_active.as_ref().is_some_and(|o| o.id == id) {
            let o = self.out_active.take().unwrap();
            self.updates.push(FileUpdate {
                id,
                name: o.name,
                size: o.size,
                done: if ok { o.size } else { o.done_bytes },
                incoming: false,
                status: if ok { FileStatus::Done } else { FileStatus::Failed },
                path: o.path.to_string_lossy().into_owned(),
                error: if ok { String::new() } else { "对端校验失败".into() },
            });
        }
    }

    fn on_cancel(&mut self, b: &[u8]) {
        if b.len() < 5 {
            return;
        }
        let id = u32at(b, 1);
        let reason = String::from_utf8_lossy(&b[5..]).into_owned();
        if self.out_active.as_ref().is_some_and(|o| o.id == id) {
            let o = self.out_active.take().unwrap();
            self.updates.push(FileUpdate {
                id,
                name: o.name,
                size: o.size,
                done: o.done_bytes,
                incoming: false,
                status: FileStatus::Canceled,
                path: o.path.to_string_lossy().into_owned(),
                error: reason,
            });
            return;
        }
        if self.in_active.as_ref().is_some_and(|i| i.id == id) {
            let i = self.in_active.take().unwrap();
            self.updates.push(FileUpdate {
                id,
                name: i.name.clone(),
                size: i.size,
                done: i.written_bytes,
                incoming: true,
                status: FileStatus::Canceled,
                path: String::new(),
                error: reason,
            });
        }
    }

    fn record_done(&mut self, id: u32, ok: bool) {
        self.recent_done.push_back((id, ok));
        while self.recent_done.len() > 16 {
            self.recent_done.pop_front();
        }
    }

    fn start_next(&mut self, now: Us) {
        while self.out_active.is_none() {
            let Some((id, path, name)) = self.queue.pop_front() else { break };
            let meta = match fs::metadata(&path) {
                Ok(m) if m.is_file() => m,
                _ => {
                    self.updates.push(FileUpdate {
                        id,
                        name,
                        size: 0,
                        done: 0,
                        incoming: false,
                        status: FileStatus::Failed,
                        path: path.to_string_lossy().into_owned(),
                        error: "文件不存在".into(),
                    });
                    continue;
                }
            };
            let size = meta.len();
            if size > MAX_FILE_SIZE {
                self.updates.push(FileUpdate {
                    id,
                    name,
                    size,
                    done: 0,
                    incoming: false,
                    status: FileStatus::Failed,
                    path: path.to_string_lossy().into_owned(),
                    error: "文件超过 2 GB 上限".into(),
                });
                continue;
            }
            let file = match File::open(&path) {
                Ok(f) => f,
                Err(e) => {
                    self.updates.push(FileUpdate {
                        id,
                        name,
                        size,
                        done: 0,
                        incoming: false,
                        status: FileStatus::Failed,
                        path: path.to_string_lossy().into_owned(),
                        error: format!("无法打开文件: {e}"),
                    });
                    continue;
                }
            };
            let name_bytes = name.as_bytes();
            let mut meta_pkt = Vec::with_capacity(15 + name_bytes.len());
            meta_pkt.push(T_FILE_META);
            meta_pkt.extend_from_slice(&id.to_be_bytes());
            meta_pkt.extend_from_slice(&size.to_be_bytes());
            meta_pkt.extend_from_slice(&(name_bytes.len() as u16).to_be_bytes());
            meta_pkt.extend_from_slice(name_bytes);
            self.out_packets.push(meta_pkt.clone());
            let total_chunks = if size == 0 { 0 } else { size.div_ceil(CHUNK as u64) as u32 };
            self.out_active = Some(OutTransfer {
                id,
                name: name.clone(),
                path: path.clone(),
                file,
                size,
                total_chunks,
                next_read: 0,
                base_ack: 0,
                done_bytes: 0,
                eof_hash: None,
                hasher: Sha256::new(),
                in_flight: BTreeMap::new(),
                stage: OutStage::MetaWait { sent_at: now },
                last_emit_bytes: 0,
                last_emit_at: now,
                last_activity: now,
                meta_pkt,
            });
            self.updates.push(FileUpdate {
                id,
                name,
                size,
                done: 0,
                incoming: false,
                status: FileStatus::Transferring,
                path: path.to_string_lossy().into_owned(),
                error: String::new(),
            });
        }
    }

    pub fn tick(&mut self, now: Us, rtt: Us, video_busy: bool) {
        if self.out_active.is_none() {
            self.start_next(now);
        }
        let rto = (rtt * 2 + 15 * MS).clamp(30 * MS, 400 * MS);
        let budget = if video_busy { 2usize } else { 16usize };

        let mut fail_out: Option<String> = None;
        if let Some(o) = self.out_active.as_mut() {
            match o.stage {
                OutStage::MetaWait { sent_at } => {
                    if now.saturating_sub(sent_at) >= rto {
                        self.out_packets.push(o.meta_pkt.clone());
                        o.stage = OutStage::MetaWait { sent_at: now };
                    }
                }
                OutStage::Sending => {
                    let mut sent = 0usize;
                    // Retransmit timed-out unacked chunks first.
                    for chunk in o.in_flight.values_mut() {
                        if sent >= budget {
                            break;
                        }
                        if now.saturating_sub(chunk.sent_at) >= rto {
                            chunk.sent_at = now;
                            self.out_packets.push(chunk.pkt.clone());
                            sent += 1;
                        }
                    }
                    // Fill window up to budget with newly read chunks.
                    while sent < budget && o.in_flight.len() < WINDOW && o.next_read < o.total_chunks {
                        let mut buf = vec![0u8; CHUNK];
                        match o.file.read(&mut buf) {
                            Ok(0) => {
                                o.total_chunks = o.next_read;
                                break;
                            }
                            Ok(n) => {
                                buf.truncate(n);
                                o.hasher.update(&buf);
                                let idx = o.next_read;
                                o.next_read += 1;
                                let mut pkt = Vec::with_capacity(9 + n);
                                pkt.push(T_FILE_DATA);
                                pkt.extend_from_slice(&o.id.to_be_bytes());
                                pkt.extend_from_slice(&idx.to_be_bytes());
                                pkt.extend_from_slice(&buf);
                                self.out_packets.push(pkt.clone());
                                o.in_flight.insert(idx, OutChunk { pkt, len: n, sent_at: now });
                                sent += 1;
                            }
                            Err(e) => {
                                fail_out = Some(format!("读取失败: {e}"));
                                break;
                            }
                        }
                    }
                    if fail_out.is_none() && o.next_read >= o.total_chunks && o.in_flight.is_empty() {
                        let hash: [u8; 32] = match o.eof_hash {
                            Some(h) => h,
                            None => {
                                let d = o.hasher.clone().finalize();
                                let mut arr = [0u8; 32];
                                arr.copy_from_slice(&d);
                                o.eof_hash = Some(arr);
                                arr
                            }
                        };
                        self.out_packets.push(build_done(o.id, &hash));
                        o.stage = OutStage::DoneWait { hash, sent_at: now };
                    }
                }
                OutStage::DoneWait { hash, sent_at } => {
                    if now.saturating_sub(sent_at) >= rto {
                        self.out_packets.push(build_done(o.id, &hash));
                        o.stage = OutStage::DoneWait { hash, sent_at: now };
                    }
                }
            }
        }
        if let Some(err) = fail_out {
            let dead = self.out_active.take().unwrap();
            self.out_packets.push(build_cancel(dead.id, &err));
            self.updates.push(FileUpdate {
                id: dead.id,
                name: dead.name,
                size: dead.size,
                done: dead.done_bytes,
                incoming: false,
                status: FileStatus::Failed,
                path: dead.path.to_string_lossy().into_owned(),
                error: err,
            });
        }
        // Periodic ACK reminder for receiver if waiting on missing out-of-order chunks.
        if let Some(tr) = self.in_active.as_mut() {
            if !tr.reorder.is_empty() && now.saturating_sub(tr.last_ack_at) >= rto {
                let mask = build_sack_mask(tr.base_idx, &tr.reorder);
                self.out_packets.push(build_ack(tr.id, tr.base_idx, mask));
                tr.last_ack_at = now;
            }
        }
    }
}

fn build_sack_mask(base_idx: u32, reorder: &BTreeMap<u32, Vec<u8>>) -> u64 {
    let mut mask = 0u64;
    for &idx in reorder.keys() {
        if idx >= base_idx {
            let off = idx - base_idx;
            if off < 64 {
                mask |= 1u64 << off;
            }
        }
    }
    mask
}

fn build_ack(id: u32, base_idx: u32, mask: u64) -> Vec<u8> {
    let mut v = Vec::with_capacity(17);
    v.push(T_FILE_ACK);
    v.extend_from_slice(&id.to_be_bytes());
    v.extend_from_slice(&base_idx.to_be_bytes());
    v.extend_from_slice(&mask.to_be_bytes());
    v
}

fn build_done(id: u32, hash: &[u8; 32]) -> Vec<u8> {
    let mut v = Vec::with_capacity(37);
    v.push(T_FILE_DONE);
    v.extend_from_slice(&id.to_be_bytes());
    v.extend_from_slice(hash);
    v
}

fn build_done_ack(id: u32, ok: bool) -> Vec<u8> {
    let mut v = Vec::with_capacity(6);
    v.push(T_FILE_DONE_ACK);
    v.extend_from_slice(&id.to_be_bytes());
    v.push(ok as u8);
    v
}

fn build_cancel(id: u32, reason: &str) -> Vec<u8> {
    let rb = reason.as_bytes();
    let take = rb.len().min(200);
    let mut v = Vec::with_capacity(5 + take);
    v.push(T_FILE_CANCEL);
    v.extend_from_slice(&id.to_be_bytes());
    v.extend_from_slice(&rb[..take]);
    v
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn sanitize_filename_blocks_traversal_and_preserves_unicode() {
        assert_eq!(sanitize_filename("../../evil.exe"), "evil.exe");
        assert_eq!(sanitize_filename(r"C:\a\b:c.txt"), "bc.txt");
        assert_eq!(sanitize_filename("测试报告.pdf"), "测试报告.pdf");
        assert_eq!(sanitize_filename("..."), "mcast_file");
        assert_eq!(sanitize_filename(""), "mcast_file");
    }

    #[test]
    fn unique_dest_path_deduplicates() {
        let dir = std::env::temp_dir().join(format!("mcast_unique_test_{}", std::process::id()));
        let _ = fs::remove_dir_all(&dir);
        fs::create_dir_all(&dir).unwrap();
        let p0 = unique_dest_path(&dir, "note.txt");
        assert_eq!(p0.file_name().unwrap(), "note.txt");
        fs::write(&p0, b"a").unwrap();
        let p1 = unique_dest_path(&dir, "note.txt");
        assert_eq!(p1.file_name().unwrap(), "note (1).txt");
        fs::write(&p1, b"b").unwrap();
        let p2 = unique_dest_path(&dir, "note.txt");
        assert_eq!(p2.file_name().unwrap(), "note (2).txt");
        let _ = fs::remove_dir_all(&dir);
    }
}
