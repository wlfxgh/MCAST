import 'package:flutter/material.dart';

import '../models/mcast_state.dart';

/// Inherited localization provider wrapping `MaterialApp` so dialogs and tooltips update live.
class McastL10n extends InheritedWidget {
  const McastL10n({
    super.key,
    required this.isEnglish,
    required super.child,
  });

  final bool isEnglish;

  @override
  bool updateShouldNotify(McastL10n oldWidget) => isEnglish != oldWidget.isEnglish;
}

/// Zero-dependency bilingual (Simplified Chinese / English) string catalog for PC and Android.
class McastStrings {
  const McastStrings(this.en);

  final bool en;

  static const McastStrings zh = McastStrings(false);
  static const McastStrings english = McastStrings(true);

  static McastStrings of(BuildContext context) {
    final l10n = context.dependOnInheritedWidgetOfExactType<McastL10n>();
    return (l10n?.isEnglish ?? false) ? english : zh;
  }

  // ---- Selectors ----
  String languageLabel(int mode) => switch (mode) {
        McastLanguage.zh => '中文',
        McastLanguage.en => 'English',
        _ => en ? 'Auto' : '跟随系统',
      };

  String themeStyleLabel(int style) => switch (style) {
        McastThemeStyle.minimal => en ? 'Minimal' : '简洁',
        _ => en ? 'Classic' : '经典',
      };

  String themeModeLabel(int mode) => switch (mode) {
        McastThemeMode.light => en ? 'Light' : '浅色',
        McastThemeMode.dark => en ? 'Dark' : '深色',
        _ => en ? 'Auto' : '跟随系统',
      };

  String transportModeLabel(int mode) => switch (mode) {
        McastTransportMode.lan => en ? 'LAN' : '同网连接',
        McastTransportMode.hotspot => en ? 'Hotspot' : '热点连接',
        _ => en ? 'Direct' : '直接连接',
      };

  String resolutionLabel(int r) => switch (r) {
        1080 => '1080p',
        720 => '720p',
        540 => '540p',
        _ => en ? 'Native' : '原画',
      };

  // ---- Common / About ----
  String get about => en ? 'About' : '关于';
  String get close => en ? 'Close' : '关闭';
  String get cancel => en ? 'Cancel' : '取消';
  String get confirm => en ? 'Confirm' : '确认';
  String get releases => en ? 'Releases' : '前往发布页';
  String get checkUpdate => en ? 'Check for Updates' : '检查更新';
  String get checkingUpdate => en ? 'Checking...' : '正在检查...';
  String upToDate(String ver) => en ? 'Up to date (v$ver)' : '已是最新版本 (v$ver)';
  String updateAvailable(String tag) =>
      en ? 'Update available: $tag' : '发现新版本 $tag';
  String downloadUpdate(String tag) => en ? 'Download $tag' : '前往下载 $tag';
  String get updateCheckFailed =>
      en ? 'Update check failed. Check network.' : '检查更新失败，请检查网络后重试';
  String get updateDialogTitle => en ? 'Update Available' : '发现新版本';
  String updatePromptBody(String tag) => en
      ? 'A new version ($tag) is available. Download and install now?'
      : '检测到新版本 $tag，是否立即下载并安装？';
  String get updateDownloadNow => en ? 'Download Now' : '立即下载';
  String get updateLater => en ? 'Later' : '暂不更新';
  String get updateOpenBrowser => en ? 'Open in Browser' : '改用浏览器下载';
  String get updateDownloading => en ? 'Downloading update...' : '正在下载新版本...';
  String get updateCancelDownload => en ? 'Cancel Download' : '取消下载';
  String get updateCanceled => en ? 'Download canceled' : '已取消下载';
  String get updateDownloadDone =>
      en ? 'Download complete. Ready to install.' : '下载完成，可立即安装';
  String get updateInstallNow => en ? 'Install Now' : '立即安装';
  String get updateShowInFolder => en ? 'Show in Folder' : '打开目录';
  String get updateDownloadFailed => en
      ? 'Download failed. Check your network or download in browser.'
      : '下载失败，请检查网络或改用浏览器下载';
  String get updateRetry => en ? 'Retry' : '重试';
  String get updateInstallFailed => en
      ? 'Could not launch installer. Open folder or browser instead.'
      : '无法启动安装程序，请打开目录手动安装';
  String get exportLogs => en ? 'Export Recent Logs' : '打包最近日志';
  String get exportingLogs => en ? 'Exporting logs...' : '正在打包日志...';
  String logsExported(String name) => en ? 'Exported: $name' : '已打包：$name';
  String get logsExportFailed => en ? 'Failed to export logs' : '打包日志失败';
  String get logsFeedbackHint =>
      en ? 'Attach the log zip when reporting issues' : '打包后可在发布页反馈并附上日志包';
  String get minimize => en ? 'Minimize' : '最小化';
  String get maximize => en ? 'Maximize' : '最大化';
  String get restoreWindow => en ? 'Restore' : '还原窗口';
  String get exitFullscreen => en ? 'Exit Fullscreen' : '退出全屏';
  String get hideToTray => en ? 'Minimize to Tray' : '收起到托盘';
  String get exitApp => en ? 'Exit' : '退出';
  String get back => en ? 'Back' : '返回';
  String get home => en ? 'Home' : '主页';
  String get recents => en ? 'Recents' : '多任务';

  // ---- PC Toolbar (compact labels for 52px narrow floating window) ----
  String get tbMute => en ? 'Mute' : '静音';
  String get tbAudio => en ? 'Audio' : '声音';
  String get tbClip => en ? 'Clip' : '剪贴板';
  String get tbFiles => en ? 'Files' : '传文件';
  String get tbRotateLeft => en ? 'Left' : '左转';
  String get tbRotateRight => en ? 'Right' : '右转';
  String get tbFullscreen => en ? 'Full' : '全屏';
  String get tbExitFullscreen => en ? 'Exit' : '退全屏';
  String get tbResetSize => en ? 'Reset' : '重置大小';
  String get tbUnpin => en ? 'Unpin' : '解顶';
  String get tbPin => en ? 'Pin' : '置顶';
  String get tbInfo => en ? 'Info' : '信息';
  String get tbSetup => en ? 'Setup' : '设置';
  String get tbAbout => en ? 'About' : '关于';
  String get tbStop => en ? 'Stop' : '断开';

  // ---- PC Frame & Notice Strip ----
  String frameHeadline(McastSnapshot s) {
    if (s.isPairing) return en ? 'Pair Code' : '配对码';
    switch (s.phase) {
      case 'switching':
        return en ? 'Switching Band' : '切换信道';
      case 'probing':
        return en ? 'Probing Link' : '检测链路';
      case 'handshaking':
        return en ? 'Handshaking' : '加密握手';
      case 'linking':
        return en ? 'Connecting' : '正在连接';
      case 'connected':
        return en ? 'Connected' : '已连接';
      case 'error':
        return en ? 'Error' : '连接异常';
      default:
        return en ? 'Waiting' : '等待连接';
    }
  }

  String phaseLabel(String phase) {
    switch (phase) {
      case 'streaming':
        return en ? 'Streaming' : '正在投屏';
      case 'connected':
        return en ? 'Connected' : '已连接';
      case 'probing':
        return en ? 'Probing' : '检测链路';
      case 'pairing':
        return en ? 'Pairing' : '等待配对';
      case 'handshaking':
        return en ? 'Handshaking' : '加密握手';
      case 'linking':
        return en ? 'Connecting' : '正在直连';
      case 'switching':
        return en ? 'Switching' : '切换信道';
      case 'scanning':
        return en ? 'Waiting' : '等待连接';
      case 'error':
        return en ? 'Error' : '连接异常';
      default:
        return en ? 'Ready' : '就绪';
    }
  }

  String get noticeSwitch => en ? 'Switch' : '切换';
  String get noticeSwitchBack => en ? 'Revert' : '切回';
  String get noticeIgnore => en ? 'Ignore' : '忽略';
  String get noticeKeep => en ? 'Keep' : '保持';
  String get noticeGotIt => en ? 'Got it' : '知道了';
  String get noticeOpenFirewall => en ? 'Firewall' : '防火墙设置';
  String get noticeOpenWifi => en ? 'Network' : '网络设置';
  String get noticeOpenBluetooth => en ? 'Bluetooth' : '蓝牙设置';

  // ---- PC LAN & Hotspot ----
  String get noLanIp => en ? 'No LAN IP detected' : '未检测到局域网 IP';
  String get localIpCopyHint => en ? 'Local IP (click to copy)' : '本机地址（点击复制）';
  String get hotspotName => en ? 'SSID' : '热点名称';
  String get hotspotPassword => en ? 'Password' : '热点密码';
  String get hotspotIp => en ? 'Hotspot IP' : '热点 IP';
  String get hotspotStop => en ? 'Stop Hotspot' : '关闭热点';
  String get hotspotStopping => en ? 'Stopping...' : '正在关闭...';
  String get hotspotStart => en ? 'Start Hotspot' : '开启电脑热点';
  String get hotspotStarting => en ? 'Starting...' : '正在开启...';
  String get hotspotJoinPhoneHint =>
      en ? 'Or connect PC to phone hotspot' : '也可让电脑连接手机热点';

  // ---- PC Toasts ----
  String copiedLocalIp(String ip) => en ? 'Copied local IP $ip' : '已复制本机地址 $ip';
  String copiedLabel(String label) => en ? 'Copied $label' : '已复制$label';
  String get toastOpeningSettings =>
      en ? 'Opening Windows Settings' : '正在打开 Windows 系统设置';
  String get toastClipRequested =>
      en ? 'Requested phone clipboard sync' : '已请求同步手机剪贴板';
  String get toastConnectFirstClip =>
      en ? 'Connect phone first to sync clipboard' : '请先连接手机后再同步剪贴板';
  String get toastConnectFirstFile =>
      en ? 'Connect phone first to send files' : '请先连接手机后再发送文件';
  String get toastPinned => en ? 'Window pinned on top' : '窗口已置顶';
  String get toastUnpinned => en ? 'Window unpinned' : '已取消窗口置顶';
  String get toastFullscreenHint =>
      en ? 'Fullscreen — press F11 or Esc to exit' : '已进入全屏，按 F11 或 Esc 退出';
  String get toastWindowSizeReset =>
      en ? 'Window size reset to default' : '窗口大小已重置';
  String get toastPeerRemoved => en ? 'Removed paired device' : '已移除配对设备';
  String rotatedToast(int degrees) => degrees == 0
      ? (en ? 'Restored upright (0°)' : '已恢复正常方向 (0°)')
      : (en ? 'Rotated display to $degrees°' : '画面已旋转至 $degrees°');
  String get toastRotateNeedCast =>
      en ? 'Rotation is available while casting' : '开始投屏后可旋转画面';
  String get openFilesBtn => en ? 'File Transfer' : '文件传输';
  String get modeCast => en ? 'Cast' : '投屏模式';
  String get modeFileOnly => en ? 'File Only' : '仅传文件';
  String get fileOnlyToggleLabel =>
      en ? 'File only (no capture)' : '仅传文件（不弹录屏）';
  String get fileOnlyConnectedHint =>
      en ? 'Connected · File mode' : '当前仅传文件';
  String get startCastBtn => en ? 'Start Casting' : '开启投屏';
  String get toastModeFileOnly => en
      ? 'File Transfer Only — phone will not prompt capture'
      : '已切换为仅传文件模式，连接时不弹录屏';
  String get toastModeCast =>
      en ? 'Screen Cast mode enabled' : '已切换为投屏模式';

  // ---- PC Settings Popover ----
  String get settingsTitle => en ? 'Settings' : '设置';
  String optionLabel(int bit) => switch (bit) {
        McastOpt.control => en ? 'Mouse & Keyboard' : '鼠标键盘操控',
        McastOpt.clipboard => en ? 'Clipboard Sync' : '剪贴板同步',
        McastOpt.audio => en ? 'Audio Streaming' : '声音传输',
        McastOpt.adaptive => en ? 'Adaptive Bitrate' : '自适应码率',
        McastOpt.fec => en ? 'Forward Error Corr.' : '前向纠错',
        McastOpt.channel => en ? 'Channel Prompts' : '信道切换提示',
        McastOpt.autoDbs => en ? 'Auto Switch Band' : '冲突时自动切异频',
        McastOpt.bluetooth => en ? 'BLE Discovery' : '蓝牙发现',
        _ => '',
      };
  String get optSwapNavKeys => en ? 'Swap Back & Recents' : '调换返回与多任务键';
  String get optRememberWindowSize => en ? 'Remember Window Size' : '记忆窗口大小';
  String get sectionThemeStyle => en ? 'Theme Style' : '界面主题';
  String get sectionTheme => en ? 'Appearance' : '深浅模式';
  String get sectionLanguage => en ? 'Language' : '界面语言';
  String get sectionMode => en ? 'Connection Mode' : '连接方式';
  String get sectionResolution => en ? 'Resolution' : '投屏分辨率';
  String get sectionCloseBehavior => en ? 'Close Button' : '关闭按钮行为';
  String get closeExit => en ? 'Exit App' : '直接退出';
  String get closeTray => en ? 'To Tray' : '收起到托盘';
  String get btnPullClipboard => en ? 'Pull Clip' : '读剪贴板';
  String switchChannelBtn(int target) => switch (target) {
        McastCtl.pcOwner => en ? 'Default' : '切回默认',
        McastCtl.phoneOwner => en ? 'To 2.4G' : '切 2.4G',
        McastCtl.phoneOwner5g => en ? 'To 5G' : '切 5G',
        _ => en ? 'Band' : '切换信道',
      };

  // ---- PC Info Popover ----
  String get infoTitle => en ? 'Link Info' : '连接信息';
  String get grpLink => en ? 'Link Status' : '链路状态';
  String get lblPhase => en ? 'Status' : '当前状态';
  String get lblMode => en ? 'Mode' : '连接方式';
  String get lblLocalIp => en ? 'Local IP' : '本机地址';
  String get lblPeerIp => en ? 'Phone IP' : '手机地址';
  String get lblPairId => en ? 'Pair ID' : '配对 ID';
  String get unpaired => en ? 'Unpaired' : '未配对';
  String get lblChannel => en ? 'Channel' : '无线信道';
  String get lblPhoneWifi => en ? 'Phone Wi-Fi' : '手机 Wi-Fi';
  String get lblTopology => en ? 'Topology' : '并发模式';
  String get lblOwner => en ? 'Owner' : '组主角色';
  String get grpLive => en ? 'Live Stream' : '实时传输';
  String get lblRes => en ? 'Resolution' : '分辨率';
  String get lblFps => en ? 'Frame Rate' : '帧率';
  String get lblFrameP95 => en ? 'Frame P95' : '帧间隔 P95';
  String get lblDecode => en ? 'Decode Time' : '硬解耗时';
  String get lblBandwidth => en ? 'Bandwidth' : '实时带宽';
  String get lblRtt => en ? 'RTT' : '往返延迟';
  String get lblE2e => en ? 'E2E P50/P95' : '端到端 P50/P95';
  String get lblLoss => en ? 'Packet Loss' : '丢包率';
  String get grpFecAudio => en ? 'FEC & Audio' : '纠错与音频';
  String get lblNackDropFec => 'NACK / Drop / FEC';
  String get lblAudioStats => en ? 'Audio Lost / Rec' : '音频丢包 / 恢复';
  String get grpHw => en ? 'Hardware' : '设备与硬件';
  String get lblGpu => en ? 'GPU Decoder' : '硬解显卡';
  String get gpuInit => en ? 'Initializing' : '初始化中';
  String get lblPairedCount => en ? 'Paired Devices' : '已配对设备';
  String pairedCountValue(int n) => en ? '$n' : '$n 台';

  String channelLabel(McastSnapshot s) {
    if (s.linkOwner == 'lan') {
      final band = s.phoneStaFreq >= 5000 ? '5G' : (s.phoneStaFreq >= 2400 ? '2.4G' : '');
      return en
          ? (band.isNotEmpty ? 'LAN · $band' : 'LAN')
          : (band.isNotEmpty ? '同网 · $band' : '同网连接');
    }
    if (s.linkOwner == 'hotspot') {
      final band = s.phoneStaFreq >= 5000 ? '5G' : (s.phoneStaFreq >= 2400 ? '2.4G' : '');
      return en
          ? (band.isNotEmpty ? 'Hotspot · $band' : 'Hotspot')
          : (band.isNotEmpty ? '热点 · $band' : '热点连接');
    }
    return s.channelLabel;
  }

  String phoneStaLabel(McastSnapshot s) {
    if (s.phoneStaFreq == 0) return en ? 'No Wi-Fi' : '未连 Wi-Fi';
    return s.phoneStaLabel;
  }

  String linkTopologyLabel(McastSnapshot s) {
    if (s.linkOwner == 'lan') return en ? 'LAN' : '同网连接';
    if (s.linkOwner == 'hotspot') return en ? 'Hotspot' : '热点连接';
    if (s.linkFreq == 0) return '—';
    if (s.phoneStaFreq == 0) return en ? 'Direct' : '直连';
    final p2p5g = s.linkFreq >= 5000;
    final sta5g = s.phoneStaFreq >= 5000;
    if (p2p5g != sta5g) return en ? 'DBS' : '异频并发 (DBS)';
    if (p2p5g && s.linkFreq == s.phoneStaFreq) return en ? 'Same 5G CH' : '同信道 5G';
    if (p2p5g) return en ? '5G Conflict' : '同频段 5G 冲突';
    return en ? 'Dual 2.4G' : '双 2.4G 同频段';
  }

  String ownerLabel(McastSnapshot s) {
    switch (s.linkOwner) {
      case 'lan':
        return en ? 'LAN' : '同网连接';
      case 'hotspot':
        return en ? 'Hotspot' : '热点连接';
      case 'phone':
        return en ? 'Phone GO' : '手机组主';
      case 'pc':
        return en ? 'PC GO' : '电脑组主';
      default:
        return '—';
    }
  }

  // ---- PC File Popover ----
  String get filesTitle => en ? 'File Transfer' : '文件传输';
  String get pickFile => en ? 'Send File' : '选择文件';
  String get openFolder => en ? 'Open Folder' : '打开目录';
  String get dragDropHint =>
      en ? 'Drag & drop files onto the main window' : '可直接拖入文件到主窗口发送';
  String get noTransfers => en ? 'No transfers yet' : '暂无传输记录';
  String get badgeRecv => en ? 'IN' : '接收';
  String get badgeSend => en ? 'OUT' : '发送';

  String fileStatusLabel(McastFileTransfer item) {
    switch (item.status) {
      case 'queued':
        return en ? 'Queued' : '等待中';
      case 'transferring':
        return '${(item.progress * 100).round()}%';
      case 'done':
        return item.incoming ? (en ? 'Saved' : '已接收') : (en ? 'Sent' : '已发送');
      case 'canceled':
        return en ? 'Canceled' : '已取消';
      default:
        return en ? 'Failed' : '失败';
    }
  }

  // ---- Mobile Strings ----
  String get mobileConnect => en ? 'Connect & Cast' : '连接并投屏';
  String get mobileFileOnlyConnect => en ? 'File Transfer Only' : '仅传文件（不投屏）';
  String get mobileUpgradeCast => en ? 'Start Casting' : '开启投屏';
  String get mobileVerifyPair => en ? 'Verify Code' : '验证配对';
  String get mobileStartCast => en ? 'Start Casting' : '开始投屏';
  String get mobileDisconnect => en ? 'Disconnect' : '断开连接';
  String get mobileBadgeFiles => en ? 'Files' : '文件传输';
  String mobileStatusBadge(int state) => switch (state) {
        4 => en ? 'Casting' : '投屏中',
        3 => en ? 'Ready' : '待录屏',
        2 => en ? 'Pairing' : '待配对',
        1 => en ? 'Linking' : '连接中',
        _ => en ? 'Idle' : '未连接',
      };
  String get mobileSectionDevices => en ? 'Device & Permissions' : '设备与权限';
  String get mobileAccessibility => en ? 'Accessibility' : '无障碍操控';
  String get mobileOn => en ? 'Enabled' : '已开启';
  String get mobileTapEnable => en ? 'Tap to enable' : '点击开启';
  String get mobileAudio => en ? 'System Audio' : '系统声音';
  String get mobileGranted => en ? 'Granted' : '已授权';
  String get mobileTapGrant => en ? 'Tap to grant' : '点击授权';
  String get mobileThemeStyle => en ? 'Theme' : '界面主题';
  String get mobileTheme => en ? 'Mode' : '深浅模式';
  String get mobileLanguage => en ? 'Language' : '界面语言';
  String get mobileTargetIp => en ? 'Target PC IP' : '目标电脑 IP';
  String get mobileAutoDiscover => en ? 'Auto discover' : '自动发现';
  String get mobileManualIp => en ? 'Manual IP' : '手动 IP';
  String get mobileManualIpTitle => en ? 'Enter PC IP Address' : '手动输入电脑 IP';
  String get mobileValidIp => en ? 'Valid' : '格式有效';
  String get mobileIpHint => en ? 'e.g. 192.168.0.103' : '例如 192.168.0.103';
  String get mobileIpError => en ? 'Enter a valid IPv4 address' : '请输入有效的 IPv4 地址';
  String get mobileUseAuto => en ? 'Auto' : '恢复自动';
  String get mobileHotspotTitle => en ? 'Local Hotspot' : '手机本地热点';
  String get mobileHotspotStart => en ? 'Start Hotspot' : '开启本地热点';
  String get mobileHotspotStop => en ? 'Stop Hotspot' : '关闭热点';
  String get mobileHotspotOrPc =>
      en ? 'Or join the hotspot started on your PC' : '也可直接连接电脑开启的热点';
  String get mobileSendFile => en ? 'Send File to PC' : '发送文件到电脑';
  String get mobileRecvHint =>
      en ? 'Received files save to Download/MCAST' : '接收文件自动保存至 Download/MCAST';
  String get mobilePairedPc => en ? 'Paired PC' : '已配对电脑';
  String get mobileUnpaired => en ? 'Not paired' : '尚未配对';
  String get mobileClearPair => en ? 'Unpair' : '清除配对';
  String get mobileEnterCode => en ? 'Enter 6-Digit Code' : '输入 6 位配对码';
  String get mobileClear => en ? 'Clear' : '清空';

  bool isIdlePlaceholder(String raw) {
    final s = raw.trim();
    return s.isEmpty || s == '未连接' || s == '已断开' || s == 'Not connected' || s == 'Disconnected';
  }

  /// Translates dynamic Chinese messages emitted by Rust core/PC backend when English UI is active.
  String localizeNativeText(String raw) {
    if (!en || raw.isEmpty) return raw;
    final trimmed = raw.trim();
    const exact = <String, String>{
      '未连接': 'Not connected',
      '已断开': 'Disconnected',
      '对方已断开': 'Peer disconnected',
      '已取消': 'Canceled',
      '握手超时': 'Handshake timed out',
      '握手失败': 'Handshake failed',
      '连接超时': 'Connection timed out',
      '配对码错误': 'Incorrect pairing code',
      '配对码已过期': 'Pairing code expired',
      '配对失败': 'Pairing failed',
      '身份验证失败': 'Identity verification failed',
      '身份数据无效': 'Invalid identity payload',
      '身份公钥无效': 'Invalid identity public key',
      '身份签名无效': 'Invalid identity signature',
      '无法打开网络端口': 'Failed to open network port',
      '没有找到电脑': 'No PC found',
      '切换信道失败': 'Channel switch failed',
      '正在查找电脑': 'Searching for PC',
      '正在同网查找电脑': 'Searching for PC on LAN',
      '正在通过热点查找电脑': 'Searching for PC on hotspot',
      '正在建立加密连接': 'Establishing encrypted link',
      '正在检测连接质量': 'Probing link quality',
      '正在验证配对码': 'Verifying pairing code',
      '请输入电脑上显示的配对码': 'Enter the code shown on PC',
      '已连接，请允许录屏': 'Connected — allow screen capture',
      '已连接，可互传文件': 'Connected — ready for file transfer',
      '已连接（文件传输模式）': 'Connected (File Transfer)',
      '已连接\n等待手机画面': 'Connected\nWaiting for phone display',
      '已请求投屏\n请在手机上允许录屏': 'Casting requested\nAllow screen capture on phone',
      '已向手机发送投屏请求，请在手机上允许录屏':
          'Cast request sent — allow screen capture on phone',
      '已连接\n未允许录屏，仍可互传文件': 'Connected\nCapture declined — file transfer ready',
      '电脑请求开启投屏，请允许录屏': 'PC requested casting — allow screen capture',
      '电脑当前为「仅传文件」模式，已跳过录屏':
          'PC is in File Transfer Only mode — screen capture skipped',
      '已取消录屏授权，仍保持文件传输连接':
          'Capture canceled — staying in file transfer mode',
      '已连接\n手机尚未开启操控权限': 'Connected\nAccessibility control not enabled',
      '已连接\n请在手机上允许录屏': 'Connected\nAllow screen capture on phone',
      '正在投屏': 'Casting',
      '投屏已结束': 'Casting ended',
      '正在切换信道': 'Switching channel',
      '未能切换，正在恢复默认信道': 'Switch failed, restoring default band',
      '电脑 Wi-Fi 未开启，无法使用直接连接。':
          'PC Wi-Fi is off. Turn on Wi-Fi to use Direct mode.',
      '电脑 Wi-Fi 未开启，请先开启无线网络':
          'PC Wi-Fi is off. Please enable Wi-Fi first.',
      '未检测到无线网卡，直接连接不可用，请改用同网连接。':
          'No Wi-Fi adapter found. Use LAN mode instead.',
      '未检测到无线网卡，请改用同网连接':
          'No Wi-Fi adapter found. Use LAN mode.',
      'Windows 防火墙尚未放行 MCAST（专用/公用网络），可能导致连接或握手超时。':
          'Windows Firewall is not allowing MCAST (Private/Public). Connections may time out.',
      'Windows 防火墙尚未放行 MCAST，请点击上方按钮检查':
          'Windows Firewall is blocking MCAST. Check settings above.',
      'Windows 防火墙尚未放行 MCAST 公用网络，直连与热点可能握手超时。':
          'Windows Firewall is not allowing MCAST on Public networks. Direct/Hotspot may time out.',
      'Windows 防火墙尚未放行 MCAST 公用网络':
          'Windows Firewall is not allowing MCAST (Public)',
      'Windows 防火墙尚未放行 MCAST 专用网络，同网连接可能被拦截。':
          'Windows Firewall is not allowing MCAST on Private networks. LAN mode may be blocked.',
      'Windows 防火墙尚未放行 MCAST 专用网络，当前网络可能拦截同网连接。':
          'Windows Firewall is not allowing MCAST on Private networks. LAN mode may be blocked.',
      'Windows 防火墙尚未放行 MCAST 公用网络，当前网络可能拦截同网连接。':
          'Windows Firewall is not allowing MCAST on Public networks. LAN mode may be blocked.',
      'Windows 防火墙尚未放行 MCAST，当前网络可能拦截连接。':
          'Windows Firewall is not allowing MCAST on the active network profile.',
      'Windows 防火墙尚未放行 MCAST 专用网络':
          'Windows Firewall is not allowing MCAST (Private)',
      '未检测到可用局域网地址，请确认电脑已接入 Wi-Fi 或网线。':
          'No LAN address found. Connect PC to Wi-Fi or Ethernet.',
      '未检测到可用局域网地址，请检查网络连接':
          'No LAN address found. Check network connection.',
      'Windows 防火墙已放行 MCAST': 'Windows Firewall now allows MCAST',
      '电脑网络环境已就绪': 'PC network is ready',
      '电脑蓝牙未开启，直连将使用较慢的回退发现':
          'PC Bluetooth is off. Direct mode will use slower fallback discovery.',
      '电脑热点已开启': 'PC hotspot started',
      '设备配对成功': 'Device paired successfully',
      '加密握手超时，请在 Windows 防火墙中允许 MCAST 访问专用和公用网络。':
          'Handshake timed out. Allow MCAST on Private and Public networks in Windows Firewall.',
      '加密握手超时，请检查 Windows 防火墙公用网络放行':
          'Handshake timed out. Check Windows Firewall (Public).',
      '配对码错误，请重新连接并核对 6 位配对码':
          'Incorrect pairing code. Reconnect and verify the 6 digits.',
      '配对码已过期，请重新连接': 'Pairing code expired. Please reconnect.',
      '手机连接已超时断开': 'Phone connection timed out',
      '设备身份验证失败，可清除配对后重试':
          'Identity verification failed. Unpair and retry.',
      '未能切换到异频信道，已恢复默认信道。':
          'Could not switch band. Restored default channel.',
      '检测到同频段 5G 信道冲突。\n建议切换到 2.4 GHz 异频信道，需在手机上确认。':
          'Same-band 5 GHz conflict detected.\nSwitch to 2.4 GHz (confirm on phone).',
      '检测到双端均在 2.4 GHz。\n建议切换到 5 GHz 异频信道，需在手机上确认。':
          'Both links on 2.4 GHz.\nSwitch to 5 GHz (confirm on phone).',
      '启动移动热点超时': 'Starting Mobile Hotspot timed out',
      '配对超时': 'Pairing timed out',
      '系统配对被拒/失败': 'System pairing rejected or failed',
      '系统配对失败': 'System pairing failed',
      '未获取到直连 IP': 'Failed to obtain Direct IP',
      '需要附近设备权限才能开启本地热点':
          'Nearby Devices permission required for local hotspot',
      '需要附近设备权限才能连接电脑':
          'Nearby Devices permission required to connect',
      '请先开启手机 Wi-Fi 后再直连': 'Turn on Wi-Fi first for Direct mode',
      '未检测到局域网，请先连接 Wi-Fi 或开启热点':
          'No LAN found. Connect to Wi-Fi or enable hotspot',
      '电脑 IP 格式无效': 'Invalid PC IPv4 address',
    };
    final hit = exact[trimmed];
    if (hit != null) return hit;

    // Pattern-based dynamic messages
    final directFailNotice =
        RegExp(r'^直连建链失败（(.+?)），正在重试；也可改用同网或热点连接。$').firstMatch(trimmed);
    if (directFailNotice != null) {
      final err = localizeNativeText(directFailNotice.group(1)!);
      return 'Direct link failed ($err). Retrying — or switch to LAN/Hotspot.';
    }
    final directFailToast = RegExp(r'^直连建链失败（(.+?)），正在重试$').firstMatch(trimmed);
    if (directFailToast != null) {
      final err = localizeNativeText(directFailToast.group(1)!);
      return 'Direct link failed ($err). Retrying...';
    }
    final phoneFoundFail =
        RegExp(r'^已发现 (.+?)，但直连配对失败（(.+?)）$').firstMatch(trimmed);
    if (phoneFoundFail != null) {
      final name = phoneFoundFail.group(1)!;
      final err = localizeNativeText(phoneFoundFail.group(2)!);
      return 'Found $name, but Direct pairing failed ($err)';
    }
    final mobileConnecting = RegExp(r'^正在连接 (.+)$').firstMatch(trimmed);
    if (mobileConnecting != null) {
      return 'Connecting to ${mobileConnecting.group(1)!}';
    }
    final fpsNotice =
        RegExp(r'^运行中帧率波动较大（帧间隔 P95 (.+?) ms），可切至 (.+?) 异频信道。$').firstMatch(trimmed);
    if (fpsNotice != null) {
      return 'Frame pacing jitter (P95 ${fpsNotice.group(1)!} ms). Switch to ${fpsNotice.group(2)!} band.';
    }
    final highLat = RegExp(r'^当前连接延迟较高（(.+?)）。\n可切换到 (.+?) 异频信道，需在手机上确认。$').firstMatch(trimmed);
    if (highLat != null) {
      final rtt = highLat.group(1)!.replaceFirst('往返 ', 'RTT ').replaceFirst('连接无响应', 'No response');
      return 'High latency ($rtt).\nSwitch to ${highLat.group(2)!} band (confirm on phone).';
    }
    final altWorse = RegExp(r'^异频信道延迟更高（(.+?)）。\n可切回默认信道。$').firstMatch(trimmed);
    if (altWorse != null) {
      final rtt = altWorse.group(1)!.replaceFirst('往返 ', 'RTT ').replaceFirst('连接无响应', 'No response');
      return 'Alternate band is slower ($rtt).\nRevert to default channel.';
    }
    if (trimmed.startsWith('Wi-Fi Direct 启动失败')) {
      return trimmed.replaceFirst('Wi-Fi Direct 启动失败', 'Wi-Fi Direct failed to start');
    }
    if (trimmed.startsWith('局域网发现端口被占用')) {
      return trimmed.replaceFirst('局域网发现端口被占用', 'LAN discovery port in use');
    }
    if (trimmed.startsWith('无法开启热点：')) {
      return trimmed
          .replaceFirst('无法开启热点：', 'Failed to start hotspot: ')
          .replaceFirst('；备用方式失败：', '; fallback failed: ');
    }
    if (trimmed.startsWith('网络错误:')) {
      return trimmed.replaceFirst('网络错误:', 'Network error:');
    }
    if (trimmed.startsWith('正在发送 ')) return trimmed.replaceFirst('正在发送 ', 'Sending ');
    if (trimmed.startsWith('正在接收 ')) return trimmed.replaceFirst('正在接收 ', 'Receiving ');
    if (trimmed.startsWith('等待发送 ')) return trimmed.replaceFirst('等待发送 ', 'Queued ');
    if (trimmed.startsWith('等待接收 ')) return trimmed.replaceFirst('等待接收 ', 'Incoming ');
    if (trimmed.startsWith('已发送 ')) return trimmed.replaceFirst('已发送 ', 'Sent ');
    if (trimmed.startsWith('已接收 ')) return trimmed.replaceFirst('已接收 ', 'Saved ');
    if (trimmed.startsWith('已取消 ')) return trimmed.replaceFirst('已取消 ', 'Canceled ');
    if (trimmed.startsWith('传输失败: ')) return trimmed.replaceFirst('传输失败: ', 'Transfer failed: ');
    if (trimmed.startsWith('保存失败: ')) return trimmed.replaceFirst('保存失败: ', 'Save failed: ');
    if (trimmed.startsWith('准备发送 ')) return trimmed.replaceFirst('准备发送 ', 'Preparing ');
    if (trimmed == '无法读取所选文件') return 'Cannot read selected file';
    if (trimmed == '读取文件失败') return 'Failed to read file';
    return raw;
  }
}
