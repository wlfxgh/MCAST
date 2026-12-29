//! Zero-copy D3D11 hardware H.264 decoding into double-buffered DXGI shared BGRA textures.

use std::mem::ManuallyDrop;

use windows::Win32::Foundation::{HANDLE, HMODULE, RECT};
use windows::Win32::Graphics::Direct3D::*;
use windows::Win32::Graphics::Direct3D11::*;
use windows::Win32::Graphics::Dxgi::Common::*;
use windows::Win32::Graphics::Dxgi::*;
use windows::Win32::Media::MediaFoundation::*;
use windows::core::*;

/// Callback invoked on the render thread after a decoded frame is blitted and flushed to GPU memory.
/// A `shared_handle` of `0` signals that the video surface should be cleared.
pub type FrameCallback = extern "C" fn(shared_handle: usize, width: u32, height: u32, user_data: usize);

struct SharedTarget {
    tex: ID3D11Texture2D,
    handle: HANDLE,
    ov: ID3D11VideoProcessorOutputView,
}

struct Proc {
    key: (u32, u32),
    en: ID3D11VideoProcessorEnumerator,
    vp: ID3D11VideoProcessor,
    targets: [SharedTarget; 3],
    next: usize,
}

pub struct Gpu {
    pub dev: ID3D11Device,
    ctx: ID3D11DeviceContext,
    vdev: ID3D11VideoDevice,
    vctx: ID3D11VideoContext,
    proc: Option<Proc>,
    pub name: String,
}

/// Letterboxed rectangle of a video frame fitted inside an output viewport.
pub fn fit(vw: u32, vh: u32, ow: u32, oh: u32) -> (i32, i32, i32, i32) {
    if vw == 0 || vh == 0 || ow == 0 || oh == 0 {
        return (0, 0, ow as i32, oh as i32);
    }
    let s = (ow as f64 / vw as f64).min(oh as f64 / vh as f64);
    let w = (vw as f64 * s).round() as i32;
    let h = (vh as f64 * s).round() as i32;
    let x = (ow as i32 - w) / 2;
    let y = (oh as i32 - h) / 2;
    (x, y, w, h)
}

unsafe fn create_target(dev: &ID3D11Device, vdev: &ID3D11VideoDevice, en: &ID3D11VideoProcessorEnumerator, w: u32, h: u32) -> Result<SharedTarget> {
    unsafe {
        let desc = D3D11_TEXTURE2D_DESC {
            Width: w,
            Height: h,
            MipLevels: 1,
            ArraySize: 1,
            Format: DXGI_FORMAT_B8G8R8A8_UNORM,
            SampleDesc: DXGI_SAMPLE_DESC { Count: 1, Quality: 0 },
            Usage: D3D11_USAGE_DEFAULT,
            BindFlags: (D3D11_BIND_RENDER_TARGET.0 | D3D11_BIND_SHADER_RESOURCE.0) as u32,
            CPUAccessFlags: 0,
            MiscFlags: D3D11_RESOURCE_MISC_SHARED.0 as u32,
        };
        let mut tex = None;
        dev.CreateTexture2D(&desc, None, Some(&mut tex))?;
        let tex = tex.unwrap();
        let res: IDXGIResource = tex.cast()?;
        let handle = res.GetSharedHandle()?;
        let mut ov = None;
        vdev.CreateVideoProcessorOutputView(
            &tex,
            en,
            &D3D11_VIDEO_PROCESSOR_OUTPUT_VIEW_DESC {
                ViewDimension: D3D11_VPOV_DIMENSION_TEXTURE2D,
                Anonymous: D3D11_VIDEO_PROCESSOR_OUTPUT_VIEW_DESC_0 { Texture2D: D3D11_TEX2D_VPOV { MipSlice: 0 } },
            },
            Some(&mut ov),
        )?;
        Ok(SharedTarget { tex, handle, ov: ov.unwrap() })
    }
}

impl Gpu {
    pub fn new() -> Result<Gpu> {
        unsafe {
            let fac: IDXGIFactory6 = CreateDXGIFactory1()?;
            let ad: IDXGIAdapter1 = fac.EnumAdapterByGpuPreference(0, DXGI_GPU_PREFERENCE_HIGH_PERFORMANCE)?;
            let name = String::from_utf16_lossy(&ad.GetDesc1()?.Description).trim_end_matches('\0').to_string();
            let (mut dev, mut ctx) = (None, None);
            D3D11CreateDevice(
                &ad,
                D3D_DRIVER_TYPE_UNKNOWN,
                HMODULE::default(),
                D3D11_CREATE_DEVICE_VIDEO_SUPPORT | D3D11_CREATE_DEVICE_BGRA_SUPPORT,
                Some(&[D3D_FEATURE_LEVEL_11_1, D3D_FEATURE_LEVEL_11_0]),
                D3D11_SDK_VERSION,
                Some(&mut dev),
                None,
                Some(&mut ctx),
            )?;
            let (dev, ctx) = (dev.unwrap(), ctx.unwrap());
            let _ = ctx.cast::<ID3D11Multithread>()?.SetMultithreadProtected(true);
            let _ = dev.cast::<IDXGIDevice1>()?.SetMaximumFrameLatency(1);
            Ok(Gpu { vdev: dev.cast()?, vctx: ctx.cast()?, dev, ctx, proc: None, name })
        }
    }

    pub fn clear(&mut self) {
        self.proc = None;
    }

    /// Converts an NV12 GPU texture slice into a shared BGRA texture and returns its DXGI shared handle.
    pub fn convert(&mut self, src: &ID3D11Texture2D, slice: u32, vw: u32, vh: u32) -> Result<usize> {
        unsafe {
            let key = (vw, vh);
            if self.proc.as_ref().is_none_or(|p| p.key != key) {
                let rate = DXGI_RATIONAL { Numerator: 60, Denominator: 1 };
                let en = self.vdev.CreateVideoProcessorEnumerator(&D3D11_VIDEO_PROCESSOR_CONTENT_DESC {
                    InputFrameFormat: D3D11_VIDEO_FRAME_FORMAT_PROGRESSIVE,
                    InputFrameRate: rate,
                    InputWidth: vw,
                    InputHeight: vh,
                    OutputFrameRate: rate,
                    OutputWidth: vw,
                    OutputHeight: vh,
                    Usage: D3D11_VIDEO_USAGE_PLAYBACK_NORMAL,
                })?;
                let vp = self.vdev.CreateVideoProcessor(&en, 0)?;
                let rect = RECT { left: 0, top: 0, right: vw as i32, bottom: vh as i32 };
                self.vctx.VideoProcessorSetStreamSourceRect(&vp, 0, true, Some(&rect));
                self.vctx.VideoProcessorSetStreamDestRect(&vp, 0, true, Some(&rect));
                self.vctx.VideoProcessorSetOutputTargetRect(&vp, true, Some(&rect));
                self.vctx.VideoProcessorSetStreamAutoProcessingMode(&vp, 0, false);
                let t0 = create_target(&self.dev, &self.vdev, &en, vw, vh)?;
                let t1 = create_target(&self.dev, &self.vdev, &en, vw, vh)?;
                let t2 = create_target(&self.dev, &self.vdev, &en, vw, vh)?;
                self.proc = Some(Proc { key, en, vp, targets: [t0, t1, t2], next: 0 });
            }
            let p = self.proc.as_mut().unwrap();
            let slot = p.next;
            p.next = (slot + 1) % 3;
            let target = &p.targets[slot];
            let _ = &target.tex;
            let mut iv = None;
            self.vdev.CreateVideoProcessorInputView(
                src,
                &p.en,
                &D3D11_VIDEO_PROCESSOR_INPUT_VIEW_DESC {
                    FourCC: 0,
                    ViewDimension: D3D11_VPIV_DIMENSION_TEXTURE2D,
                    Anonymous: D3D11_VIDEO_PROCESSOR_INPUT_VIEW_DESC_0 {
                        Texture2D: D3D11_TEX2D_VPIV { MipSlice: 0, ArraySlice: slice },
                    },
                },
                Some(&mut iv),
            )?;
            let mut vs = [D3D11_VIDEO_PROCESSOR_STREAM {
                Enable: true.into(),
                pInputSurface: ManuallyDrop::new(iv),
                ..Default::default()
            }];
            let r = self.vctx.VideoProcessorBlt(&p.vp, &target.ov, 0, &vs);
            drop(ManuallyDrop::take(&mut vs[0].pInputSurface));
            r?;
            self.ctx.Flush();
            Ok(target.handle.0 as usize)
        }
    }
}

pub struct Decoder {
    mft: IMFTransform,
    _mgr: IMFDXGIDeviceManager,
    n: i64,
    pub w: u32,
    pub h: u32,
}

unsafe fn set_out(mft: &IMFTransform) -> Result<()> {
    unsafe {
        let mut i = 0;
        loop {
            let t = mft.GetOutputAvailableType(0, i)?;
            if t.GetGUID(&MF_MT_SUBTYPE)? == MFVideoFormat_NV12 {
                return mft.SetOutputType(0, &t, 0);
            }
            i += 1;
        }
    }
}

impl Decoder {
    pub fn new(gpu: &Gpu, w: u32, h: u32) -> Result<Decoder> {
        unsafe {
            let info = MFT_REGISTER_TYPE_INFO { guidMajorType: MFMediaType_Video, guidSubtype: MFVideoFormat_H264 };
            let mut list = std::ptr::null_mut();
            let mut n = 0;
            MFTEnumEx(MFT_CATEGORY_VIDEO_DECODER, MFT_ENUM_FLAG_SYNCMFT | MFT_ENUM_FLAG_SORTANDFILTER, Some(&info), None, &mut list, &mut n)?;
            if n == 0 {
                return Err(Error::new(MF_E_TOPO_CODEC_NOT_FOUND, "no H.264 decoder"));
            }
            let acts = std::slice::from_raw_parts_mut(list, n as usize);
            let act = acts[0].take().unwrap();
            for a in acts.iter_mut() {
                *a = None;
            }
            windows::Win32::System::Com::CoTaskMemFree(Some(list as _));
            let mft: IMFTransform = act.ActivateObject()?;
            let _ = mft.GetAttributes()?.SetUINT32(&MF_LOW_LATENCY, 1);
            let mut mgr = None;
            let mut tok = 0;
            MFCreateDXGIDeviceManager(&mut tok, &mut mgr)?;
            let mgr = mgr.unwrap();
            mgr.ResetDevice(&gpu.dev, tok)?;
            mft.ProcessMessage(MFT_MESSAGE_SET_D3D_MANAGER, mgr.as_raw() as usize)?;
            let it = MFCreateMediaType()?;
            it.SetGUID(&MF_MT_MAJOR_TYPE, &MFMediaType_Video)?;
            it.SetGUID(&MF_MT_SUBTYPE, &MFVideoFormat_H264)?;
            it.SetUINT64(&MF_MT_FRAME_SIZE, (w as u64) << 32 | h as u64)?;
            mft.SetInputType(0, &it, 0)?;
            set_out(&mft)?;
            mft.ProcessMessage(MFT_MESSAGE_NOTIFY_BEGIN_STREAMING, 0)?;
            mft.ProcessMessage(MFT_MESSAGE_NOTIFY_START_OF_STREAM, 0)?;
            Ok(Decoder { mft, _mgr: mgr, n: 0, w, h })
        }
    }

    /// Decodes one H.264 access unit and returns the latest shared GPU texture handle if produced.
    pub fn decode(&mut self, gpu: &mut Gpu, data: &[u8], emit: bool) -> Result<(u32, Option<usize>)> {
        unsafe {
            let buf = MFCreateMemoryBuffer(data.len() as u32)?;
            let mut p = std::ptr::null_mut();
            buf.Lock(&mut p, None, None)?;
            std::ptr::copy_nonoverlapping(data.as_ptr(), p, data.len());
            buf.Unlock()?;
            buf.SetCurrentLength(data.len() as u32)?;
            let s = MFCreateSample()?;
            s.AddBuffer(&buf)?;
            s.SetSampleTime(self.n * 166_667)?;
            self.n += 1;
            let mut count = 0;
            let mut last_handle = None;
            if let Err(e) = self.mft.ProcessInput(0, &s, 0) {
                if e.code() != MF_E_NOTACCEPTING {
                    return Err(e);
                }
                let (c, h) = self.drain(gpu, emit)?;
                count += c;
                if h.is_some() {
                    last_handle = h;
                }
                self.mft.ProcessInput(0, &s, 0)?;
            }
            let (c, h) = self.drain(gpu, emit)?;
            count += c;
            if h.is_some() {
                last_handle = h;
            }
            Ok((count, last_handle))
        }
    }

    unsafe fn drain(&mut self, gpu: &mut Gpu, emit: bool) -> Result<(u32, Option<usize>)> {
        let mut count = 0;
        let mut last_handle = None;
        unsafe {
            loop {
                let mut ob = [MFT_OUTPUT_DATA_BUFFER {
                    dwStreamID: 0,
                    pSample: ManuallyDrop::new(None),
                    dwStatus: 0,
                    pEvents: ManuallyDrop::new(None),
                }];
                let mut st = 0;
                let r = self.mft.ProcessOutput(0, &mut ob, &mut st);
                let sample = ManuallyDrop::take(&mut ob[0].pSample);
                drop(ManuallyDrop::take(&mut ob[0].pEvents));
                match r {
                    Err(e) if e.code() == MF_E_TRANSFORM_NEED_MORE_INPUT => break,
                    Err(e) if e.code() == MF_E_TRANSFORM_STREAM_CHANGE => {
                        set_out(&self.mft)?;
                        continue;
                    }
                    Err(e) => return Err(e),
                    Ok(()) => {}
                }
                let Some(sample) = sample else { break };
                count += 1;
                if !emit {
                    continue;
                }
                let dx: IMFDXGIBuffer = sample.GetBufferByIndex(0)?.cast()?;
                let mut raw = std::ptr::null_mut();
                dx.GetResource(&ID3D11Texture2D::IID, &mut raw)?;
                let src = ID3D11Texture2D::from_raw(raw);
                let handle = gpu.convert(&src, dx.GetSubresourceIndex()?, self.w, self.h)?;
                last_handle = Some(handle);
            }
        }
        Ok((count, last_handle))
    }
}
