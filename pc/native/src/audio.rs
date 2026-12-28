//! Windows WASAPI shared-mode audio output with adaptive jitter prebuffer and fade-out.

use std::collections::VecDeque;
use std::sync::mpsc::{Receiver, RecvTimeoutError};
use std::time::{Duration, Instant};

use mcast_core::AudioChunk;
use windows::Win32::Media::Audio::*;
use windows::Win32::System::Com::*;

const SAMPLE_RATE: u32 = 48_000;
const CHANNELS: u16 = 2;
const MIN_PREBUF_MS: f64 = 30.0;
const MAX_PREBUF_MS: f64 = 60.0;
const MAX_QUEUE_SAMPLES: usize = 5760 * 2; // 120 ms cap
const TRIM_TO_SAMPLES: usize = 2400 * 2; // 50 ms after trim

pub enum AudioMsg {
    Chunk(AudioChunk),
    Enable(bool),
    Clear,
    Quit,
}

struct RenderOut {
    client: IAudioClient,
    render: IAudioRenderClient,
    buf_frames: u32,
}

impl Drop for RenderOut {
    fn drop(&mut self) {
        unsafe {
            let _ = self.client.Stop();
        }
    }
}

fn open_render() -> windows::core::Result<RenderOut> {
    unsafe {
        let enumerator: IMMDeviceEnumerator = CoCreateInstance(&MMDeviceEnumerator, None, CLSCTX_ALL)?;
        let device = enumerator.GetDefaultAudioEndpoint(eRender, eConsole)?;
        let client: IAudioClient = device.Activate(CLSCTX_ALL, None)?;
        let wfx = WAVEFORMATEX {
            wFormatTag: WAVE_FORMAT_PCM as u16,
            nChannels: CHANNELS,
            nSamplesPerSec: SAMPLE_RATE,
            nAvgBytesPerSec: SAMPLE_RATE * CHANNELS as u32 * 2,
            nBlockAlign: CHANNELS * 2,
            wBitsPerSample: 16,
            cbSize: 0,
        };
        let flags = AUDCLNT_STREAMFLAGS_AUTOCONVERTPCM | AUDCLNT_STREAMFLAGS_SRC_DEFAULT_QUALITY;
        client.Initialize(AUDCLNT_SHAREMODE_SHARED, flags, 80 * 10_000, 0, &wfx, None)?;
        let buf_frames = client.GetBufferSize()?;
        let render: IAudioRenderClient = client.GetService()?;
        client.Start()?;
        Ok(RenderOut { client, render, buf_frames })
    }
}

fn ms_to_frames(ms: f64) -> usize {
    ((ms * SAMPLE_RATE as f64) / 1000.0).round() as usize
}

pub fn thread(rx: Receiver<AudioMsg>, mut enabled: bool) {
    unsafe {
        let _ = CoInitializeEx(None, COINIT_MULTITHREADED);
    }
    let mut out = open_render().ok();
    let mut retry_at = Instant::now() + Duration::from_secs(2);
    let mut queue: VecDeque<i16> = VecDeque::with_capacity(MAX_QUEUE_SAMPLES + 1024);
    let mut playing = false;
    let mut last_l: i16 = 0;
    let mut last_r: i16 = 0;
    let mut prebuf_ms: f64 = 40.0;
    let mut lat_win: Vec<f64> = Vec::with_capacity(256);
    let mut adapt_at = Instant::now();

    loop {
        let first = rx.recv_timeout(Duration::from_millis(4));
        let mut msgs = Vec::new();
        match first {
            Ok(m) => msgs.push(m),
            Err(RecvTimeoutError::Timeout) => {}
            Err(RecvTimeoutError::Disconnected) => break,
        }
        msgs.extend(rx.try_iter());

        let mut quit = false;
        for m in msgs {
            match m {
                AudioMsg::Quit => {
                    quit = true;
                    break;
                }
                AudioMsg::Clear => {
                    queue.clear();
                    playing = false;
                    lat_win.clear();
                }
                AudioMsg::Enable(on) => {
                    enabled = on;
                    if !on {
                        queue.clear();
                        playing = false;
                    }
                }
                AudioMsg::Chunk(c) => {
                    if !enabled {
                        continue;
                    }
                    if c.latency_ms > 0.0 && lat_win.len() < 400 {
                        lat_win.push(c.latency_ms);
                    }
                    if c.silence {
                        playing = false;
                        continue;
                    }
                    for pair in c.pcm.chunks_exact(2) {
                        queue.push_back(i16::from_le_bytes([pair[0], pair[1]]));
                    }
                    if queue.len() > MAX_QUEUE_SAMPLES {
                        let drop_n = (queue.len() - TRIM_TO_SAMPLES) & !1;
                        queue.drain(..drop_n);
                    }
                }
            }
        }
        if quit {
            break;
        }

        if adapt_at.elapsed() >= Duration::from_secs(2) {
            adapt_at = Instant::now();
            if lat_win.len() >= 20 {
                lat_win.sort_by(|a, b| a.total_cmp(b));
                let p95 = lat_win[((lat_win.len() - 1) as f64 * 0.95) as usize];
                let want = (p95 + 15.0).clamp(MIN_PREBUF_MS, MAX_PREBUF_MS);
                prebuf_ms = prebuf_ms * 0.6 + want * 0.4;
                lat_win.clear();
            }
        }

        if out.is_none() && Instant::now() >= retry_at {
            out = open_render().ok();
            retry_at = Instant::now() + Duration::from_secs(2);
        }

        if let Some(ro) = out.as_ref() {
            let prebuf_frames = ms_to_frames(prebuf_ms);
            let target_padding = ms_to_frames(prebuf_ms.min(45.0)) as u32;
            if !playing && queue.len() >= prebuf_frames * 2 {
                playing = true;
            }
            let res: windows::core::Result<()> = (|| unsafe {
                let padding = ro.client.GetCurrentPadding()?;
                let avail = ro.buf_frames.saturating_sub(padding);
                let target_fill = target_padding.min(ro.buf_frames).saturating_sub(padding);
                let to_fill = avail.min(target_fill);
                if playing && to_fill > 0 {
                    let ready_frames = (queue.len() / 2) as u32;
                    if ready_frames > 0 {
                        let n = to_fill.min(ready_frames);
                        let ptr = ro.render.GetBuffer(n)? as *mut i16;
                        for i in 0..(n as usize) {
                            let l = queue.pop_front().unwrap_or(0);
                            let r = queue.pop_front().unwrap_or(0);
                            *ptr.add(i * 2) = l;
                            *ptr.add(i * 2 + 1) = r;
                            last_l = l;
                            last_r = r;
                        }
                        ro.render.ReleaseBuffer(n, 0)?;
                    } else {
                        let fade = avail.min(128);
                        if fade > 0 {
                            let ptr = ro.render.GetBuffer(fade)? as *mut i16;
                            for i in 0..(fade as usize) {
                                let k = 1.0 - (i + 1) as f32 / fade as f32;
                                *ptr.add(i * 2) = (last_l as f32 * k) as i16;
                                *ptr.add(i * 2 + 1) = (last_r as f32 * k) as i16;
                            }
                            ro.render.ReleaseBuffer(fade, 0)?;
                        }
                        last_l = 0;
                        last_r = 0;
                        playing = false;
                    }
                }
                Ok(())
            })();
            if let Err(e) = res {
                let _ = e.code() == AUDCLNT_E_DEVICE_INVALIDATED;
                out = None;
                playing = false;
                retry_at = Instant::now() + Duration::from_millis(500);
            }
        }
    }
    drop(out);
}
