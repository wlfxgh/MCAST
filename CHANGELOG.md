# 更新日志

本文件记录 MCAST 的重要版本变更，格式参考 [Keep a Changelog](https://keepachangelog.com/zh-CN/1.1.0/)。

## [0.1.1] - 2026-12-29

### 修复

- **Android 端（`mobile/`）**
  - 修复部分系统与第三方输入法（如 FlymeOS + 微信输入法）下点击配对码输入框无法弹出软键盘导致无法输入 6 位配对码的问题：移除对系统输入法的依赖，内置冷峻白皮书风格 6 位配对码格与 3×4 触控数字键盘（支持触感反馈、退格、点击/长按清空、取消配对与输满 6 位启用「验证配对」）。
  - 统一移动端主页面根布局为 `CustomScrollView` + `SliverFillRemaining`，避免视口高度变化时切换组件树并卸载输入状态。

## [0.1.0] - 2026-12-29

### 新增

- **核心引擎（`core/`）**
  - 实现自定义低延迟 UDP 协议、可靠控制通道、Noise 加密传输（`Noise_NN_25519_ChaChaPoly_SHA256`）。
  - 实现基于一次性 6 位配对码的 SPAKE2 配对、`PairID` 对称绑定与 P-256 身份签名验证。
  - 实现轮换隐私 BLE `PairHint` 与多设备候选排序/冷却选择。
  - 实现视频分片 NACK 重传、GF(2⁸) 系统 Reed-Solomon 前向纠错与自适应码率/帧率控制。
  - 实现 48 kHz 立体声 5 ms PCM16 音频分包、静音抑制、乱序缓冲与单包 NACK。
- **Windows 端（`pc/`）**
  - 实现 CNG 身份密钥库（`MCAST-identity`）、`MCP1` 信任记录与 `%LOCALAPPDATA%\MCAST\settings.ini` 持久化。
  - 实现 BLE 扫描、被动回退取消监听与 Wi-Fi Direct 组主直连。
  - 实现 D3D11 + Media Foundation 低延迟 H.264 硬解与双缓冲 DXGI 共享 GPU 纹理零拷贝渲染。
  - 实现 WASAPI 共享模式自适应预缓冲音频播放与独立线程剪贴板双向监听。
  - 实现无边框锐利直角主画面框、独立外挂悬浮工具栏、底栏三大金刚键（支持持久化调换返回与多任务键位置）、顶栏实时信道/带宽/帧率延迟显示、独立连接信息面板与设置面板。
  - 支持未连接默认 `440×620` 合理窗口比例，投屏时按手机原始分辨率在工作区内等比缩放。
- **Android 端（`mobile/`）**
  - 包名 `com.mine.mcast`（`minSdk 33` / `targetSdk 35` / `compileSdk 36`，`arm64-v8a`）。
  - 实现 `MediaProjection` + `MediaCodec` 硬件 H.264 低延迟采集与 `AudioPlaybackCapture` 声音采集。
  - 实现 Wi-Fi Direct 直连、2.4 GHz 备用信道自主建组与拒绝/超时回退、BLE 发现/取消广播、无障碍鼠键操控与剪贴板同步。
  - 实现两段式冷峻白皮书移动端界面（上部全出血手机广播动效封面、底部贴边主控按钮与全外显权限/配对设置）。
- **视觉与安装包（`shared/`、`installer/`）**
  - 设计冷峻科技纸感白皮书主题，拆分 PC 独立显示器图标与移动端独立竖屏手机图标，统一清晰化 IconPark 描边图标。
  - 提供 Inno Setup 单文件 Windows 安装向导（`MCAST-0.1.0-windows-x64-setup.exe`）与便携压缩包（`MCAST-0.1.0-windows-x64.zip`），并保留 `install.ps1` / `uninstall.ps1` 脚本；升级保留身份密钥，卸载主动删除 CNG 身份密钥及用户数据。

### 说明

- `0.1.0` 为首个公开预览版本；Android 发布包当前使用调试签名打包，后续正式分发版将切换至独立发布签名密钥。
