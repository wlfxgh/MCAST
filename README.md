# MCAST

简体中文 | [English](README_EN.md)

Windows 电脑与 Android 手机之间的近距离无线投屏与操控工具。通过 **Wi-Fi Direct** 直连传输音视频与控制指令，使用 **BLE** 低功耗广播辅助发现，无需路由器或数据线，同时保留双方原有的 Wi-Fi 上网连接。

## 主要特性

- **低延迟硬件编解码与零拷贝显示**：Android 端 `MediaProjection` + 硬件 H.264 编码，PC 端 D3D11 + Media Foundation 硬解，通过三缓冲 DXGI 共享 GPU 纹理直出至 Flutter 画面框，并支持原画 / 1080p / 720p / 540p 实时切换。
- **弱网抗丢包与自适应码率**：自定义 UDP 传输协议，支持 NACK 重传、Reed-Solomon（GF(2⁸)）前向纠错、拥塞时动态调节码率与帧率。
- **鼠键操控、剪贴板与加密文件互传**：PC 端鼠标点击、滑动、滚轮与键盘输入经 Android 无障碍服务执行，支持双向文本剪贴板同步与低优先级流式加密文件互传（拖放/选文件、SACK 重传、SHA-256 校验，视频优先不抢带宽）；底栏内置三大金刚键并支持调换返回与多任务键位置。
- **低延迟声音同步**：48 kHz 立体声 PCM16（5 ms 分包），支持静音抑制、单包 NACK 与 WASAPI 共享模式自适应预缓冲播放。
- **端到端加密与隐私配对**：Noise_NN_25519_ChaChaPoly_SHA256 + SPAKE2 一次性 6 位配对码 + P-256 身份签名 + `PairID` 绑定信任；BLE 广播仅含轮换隐私提示，支持多设备优选与冷却退避。
- **三种独立连接方式**：支持 **直接连接**（Wi-Fi Direct + BLE）、**同网连接**（同局域网自动发现 + 内置 IPv4 触控键盘手动 IP 兜底）与 **热点连接**（一键开启 Windows 移动热点 / Android 本地热点自建局域网），三种模式均完整复用端到端加密与音视频操控能力。
- **智能双频异频切换**：直接连接默认 PC 组主，自动感知双端 Wi-Fi 频段并识别同频段冲突，延迟/帧率劣化时可提示或按设置自动切换至异频并发信道，拒绝/超时时自动回退恢复。
- **界面设计、多语言与系统托盘**：冷峻科技白皮书（浅色）与蓝图黑曜石（深色）双套几何主题，双端支持「浅色 / 深色 / 跟随系统」主题切换以及「中文 / English / 跟随系统」界面语言切换与持久化；PC 端与移动端独立配套图标与动态封面，统一采用 Lucide 矢量图标体系；PC 端悬浮工具栏与主窗口等高对齐，顶栏自动滚动实时展示无线信道、带宽与帧率延迟，支持关闭按钮收起到系统托盘后台运行。

## 目录结构

| 目录 | 说明 |
| --- | --- |
| `core/` | Rust 核心协议、配对、发现、FEC、视频/音频与加密会话引擎 |
| `shared/` | 双端共用 Flutter 主题、状态模型、白皮书封面与 Lucide 矢量图标资源 |
| `pc/` | Windows 端 Flutter 桌面应用、`pc/native/` Rust 原生库与 D3D11 共享纹理插件 |
| `mobile/` | Android 端 Flutter 应用、`mobile/native/` JNI 桥接与 Kotlin 原生服务 |
| `installer/` | Windows 按用户安装与卸载脚本（升级保留身份密钥，卸载主动删除 CNG 密钥） |

## 环境要求

- **Windows**：Windows 10 1809（build 17763）或 Windows 11（64 位，具备支持 D3D11 / Media Foundation 的显卡，不含缺少媒体组件的 Windows N 版）。
- **Android**：Android 13（API 33）及以上，`arm64-v8a` 设备。

## 安装与使用

1. **Windows 端**：
   - **安装版（推荐）**：双击运行 `MCAST-<版本>-windows-x64-setup.exe` 按向导完成按用户安装（自动创建快捷方式，升级保留身份密钥，卸载自动删除 CNG 身份密钥与本地数据，首次启动请在 Windows 防火墙弹窗点击“允许”）。
   - **便携版**：解压 `MCAST-<版本>-windows-x64.zip` 直接运行 `mcast_pc.exe`（压缩包内亦附带 `install.ps1` / `uninstall.ps1`）。
2. **Android 端**：安装 `MCAST-<版本>-android-arm64.apk`，按界面提示开启「无障碍操控」与「系统声音」权限。
3. **首次配对**：先启动电脑端，再在手机端点击「连接电脑」，输入电脑窗口显示的 6 位配对码并允许录屏即可开始投屏；后续重连自动免码认证。
4. **卸载与数据清理**：Windows 端通过系统“应用和功能”或运行 `uninstall.ps1` 可卸载并主动删除 CNG 身份密钥（`MCAST-identity`）及 `%LOCALAPPDATA%\MCAST\` 数据；Android 端卸载应用后 Android Keystore 密钥自动清除。

## 许可证

本项目基于 [MIT License](LICENSE) 开源。
