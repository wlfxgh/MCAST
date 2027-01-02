import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';

/// Static application metadata shared across PC and Android clients.
class McastMeta {
  McastMeta._();

  static const String appName = 'MCAST';
  static const String version = '0.3.7';
  static const String releasesUrl = 'https://github.com/wlfxgh/MCAST/releases';
}

/// UI language preference shared across PC and Android clients.
class McastLanguage {
  McastLanguage._();

  static const int system = 0;
  static const int zh = 1;
  static const int en = 2;

  static const List<({int value, String label})> items = [
    (value: zh, label: '中文'),
    (value: en, label: 'English'),
    (value: system, label: '跟随系统'),
  ];

  static int normalize(int v) => (v == zh || v == en) ? v : system;

  static bool resolveIsEnglish(int setting, Locale systemLocale) {
    if (setting == en) return true;
    if (setting == zh) return false;
    return !systemLocale.languageCode.toLowerCase().startsWith('zh');
  }
}

/// Visual theme style shared across PC and Android clients.
class McastThemeStyle {
  McastThemeStyle._();

  static const int classic = 0;
  static const int minimal = 1;

  static const List<({int value, String label})> items = [
    (value: classic, label: '经典'),
    (value: minimal, label: '简洁'),
  ];

  static int normalize(int v) => v == minimal ? minimal : classic;
}

/// Appearance theme mode shared across PC and Android clients.
class McastThemeMode {
  McastThemeMode._();

  static const int system = 0;
  static const int light = 1;
  static const int dark = 2;

  static const List<({int value, String label})> items = [
    (value: light, label: '浅色'),
    (value: dark, label: '深色'),
    (value: system, label: '跟随系统'),
  ];

  static ThemeMode toFlutterThemeMode(int mode) {
    switch (mode) {
      case light:
        return ThemeMode.light;
      case dark:
        return ThemeMode.dark;
      default:
        return ThemeMode.system;
    }
  }
}

/// Transport modes matching `core/src/protocol.rs::mode`.
class McastTransportMode {
  McastTransportMode._();

  static const int direct = 0;
  static const int lan = 1;
  static const int hotspot = 2;

  static const List<({int value, String shortLabel, String fullLabel})> items = [
    (value: direct, shortLabel: '直接连接', fullLabel: '直接连接'),
    (value: lan, shortLabel: '同网连接', fullLabel: '同网连接'),
    (value: hotspot, shortLabel: '热点连接', fullLabel: '热点连接'),
  ];

  static String shortLabel(int mode) {
    switch (mode) {
      case lan:
        return '同网连接';
      case hotspot:
        return '热点连接';
      default:
        return '直接连接';
    }
  }

  static String fullLabel(int mode) {
    switch (mode) {
      case lan:
        return '同网连接';
      case hotspot:
        return '热点连接';
      default:
        return '直接连接';
    }
  }
}

/// Feature option bitmasks matching `core/src/protocol.rs::opt`.
class McastOpt {
  McastOpt._();

  static const int clipboard = 1;
  static const int control = 2;
  static const int fec = 4;
  static const int adaptive = 8;
  static const int channel = 16;
  static const int bluetooth = 32;
  static const int audio = 64;
  static const int autoDbs = 128;
  static const int defaultAll =
      clipboard | control | fec | adaptive | channel | bluetooth | audio;

  static const List<McastOptionItem> items = [
    McastOptionItem(control, '鼠标键盘操控手机', '无障碍注入点击、滑动与输入'),
    McastOptionItem(clipboard, '剪贴板同步', '电脑与手机双向同步文本'),
    McastOptionItem(audio, '声音传输', '48 kHz 立体声低延迟传输'),
    McastOptionItem(adaptive, '自适应码率', '拥塞时动态调节码率与帧率'),
    McastOptionItem(fec, '前向纠错', '丢包明显时自动启用冗余纠错'),
    McastOptionItem(channel, '延迟较高时提示切换信道', '必要时引导切至 2.4 GHz 备用信道'),
    McastOptionItem(bluetooth, '蓝牙发现', '下次连接生效'),
  ];
}

class McastOptionItem {
  const McastOptionItem(this.bit, this.title, this.subtitle);

  final int bit;
  final String title;
  final String subtitle;
}

/// Control message builders matching `core/src/protocol.rs::ctl`.
class McastCtl {
  McastCtl._();

  static const int touchDownCode = 1;
  static const int touchUpCode = 2;
  static const int actionCode = 3;
  static const int scrollCode = 4;
  static const int textCode = 5;
  static const int keyCode = 6;
  static const int moveCode = 7;
  static const int editCode = 13;
  static const int clipPullCode = 14;
  static const int resolutionCode = 15;
  static const int startCastCode = 16;

  static const int phoneOwner = 1;
  static const int pcOwner = 2;
  static const int phoneOwner5g = 3;

  static const int back = 1;
  static const int home = 2;
  static const int recents = 3;

  static const int copy = 1;
  static const int cut = 2;
  static const int paste = 3;
  static const int selectAll = 4;

  static int _q(double v) => (v.clamp(0.0, 1.0) * 65535.0).round();

  static Uint8List touch(int kind, double x, double y) {
    final data = ByteData(5);
    data.setUint8(0, kind);
    data.setUint16(1, _q(x), Endian.big);
    data.setUint16(3, _q(y), Endian.big);
    return data.buffer.asUint8List();
  }

  static Uint8List touchDown(double x, double y) => touch(touchDownCode, x, y);
  static Uint8List touchUp(double x, double y) => touch(touchUpCode, x, y);
  static Uint8List move(double x, double y) => touch(moveCode, x, y);

  static Uint8List scroll(double x, double y, int dy) {
    final data = ByteData(7);
    data.setUint8(0, scrollCode);
    data.setUint16(1, _q(x), Endian.big);
    data.setUint16(3, _q(y), Endian.big);
    data.setInt16(5, dy.clamp(-32768, 32767), Endian.big);
    return data.buffer.asUint8List();
  }

  static Uint8List action(int code) => Uint8List.fromList([actionCode, code]);
  static Uint8List edit(int code) => Uint8List.fromList([editCode, code]);
  static Uint8List clipPull() => Uint8List.fromList([clipPullCode]);

  static Uint8List resolution(int maxShort) {
    final data = ByteData(3);
    data.setUint8(0, resolutionCode);
    data.setUint16(1, maxShort.clamp(0, 65535), Endian.big);
    return data.buffer.asUint8List();
  }

  static Uint8List key(int code) {
    final data = ByteData(3);
    data.setUint8(0, keyCode);
    data.setUint16(1, code, Endian.big);
    return data.buffer.asUint8List();
  }

  static Uint8List text(String value) {
    final bytes = utf8.encode(value);
    final out = Uint8List(1 + bytes.length);
    out[0] = textCode;
    out.setRange(1, out.length, bytes);
    return out;
  }
}

class McastNoticeAction {
  McastNoticeAction._();

  static const int openFirewall = 101;
  static const int openWifi = 102;
  static const int openBluetooth = 103;
}

class McastNotice {
  const McastNotice({required this.text, required this.target});

  final String text;
  final int target;

  factory McastNotice.fromJson(Map<String, dynamic> json) {
    return McastNotice(
      text: (json['text'] as String?) ?? '',
      target: (json['target'] as num?)?.toInt() ?? 0,
    );
  }
}

class McastFileTransfer {
  const McastFileTransfer({
    required this.id,
    required this.name,
    this.size = 0,
    this.done = 0,
    this.incoming = false,
    this.status = 'queued',
    this.path = '',
    this.error = '',
  });

  final int id;
  final String name;
  final int size;
  final int done;
  final bool incoming;
  final String status;
  final String path;
  final String error;

  bool get isActive => status == 'queued' || status == 'transferring';
  bool get isDone => status == 'done';
  double get progress => size <= 0 ? (isDone ? 1.0 : 0.0) : (done / size).clamp(0.0, 1.0);

  String get statusLabel {
    switch (status) {
      case 'queued':
        return '等待中';
      case 'transferring':
        return '${(progress * 100).round()}%';
      case 'done':
        return incoming ? '已接收' : '已发送';
      case 'canceled':
        return '已取消';
      default:
        return '失败';
    }
  }

  static String formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    if (bytes < 1024 * 1024 * 1024) return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
  }

  String get sizeText => isActive && size > 0
      ? '${formatBytes(done)} / ${formatBytes(size)}'
      : formatBytes(size);

  factory McastFileTransfer.fromJson(Map<String, dynamic> json) {
    return McastFileTransfer(
      id: (json['id'] as num?)?.toInt() ?? 0,
      name: (json['name'] as String?) ?? '',
      size: (json['size'] as num?)?.toInt() ?? 0,
      done: (json['done'] as num?)?.toInt() ?? 0,
      incoming: (json['incoming'] as bool?) ?? false,
      status: (json['status'] as String?) ?? 'queued',
      path: (json['path'] as String?) ?? '',
      error: (json['error'] as String?) ?? '',
    );
  }
}

class McastSnapshot {
  const McastSnapshot({
    this.phase = 'idle',
    this.status = '正在启动',
    this.pairingCode = '',
    this.gpuName = '',
    this.streaming = false,
    this.fileOnly = false,
    this.videoW = 0,
    this.videoH = 0,
    this.options = McastOpt.defaultAll,
    this.alwaysOnTop = false,
    this.swapNavKeys = false,
    this.closeToTray = false,
    this.rememberWindowSize = true,
    this.windowIdleW = 0,
    this.windowIdleH = 0,
    this.windowLiveLong = 0,
    this.themeMode = McastThemeMode.system,
    this.themeStyle = McastThemeStyle.classic,
    this.language = McastLanguage.system,
    this.resolution = 0,
    this.transportMode = McastTransportMode.direct,
    this.localIps = const [],
    this.peerIp = '',
    this.hotspotActive = false,
    this.hotspotBusy = false,
    this.hotspotSsid = '',
    this.hotspotPass = '',
    this.hotspotIp = '',
    this.hotspotError = '',
    this.linkFreq = 0,
    this.phoneStaFreq = 0,
    this.linkOwner = '',
    this.channelTarget = 0,
    this.notice,
    this.toastSeq = 0,
    this.toastText = '',
    this.toastKind = 'info',
    this.fps = 0,
    this.frameP95Ms = 0,
    this.decodeMs = 0,
    this.mbps = 0,
    this.rttMs = 0,
    this.lat50Ms = 0,
    this.lat95Ms = 0,
    this.loss = 0,
    this.nacks = 0,
    this.dropped = 0,
    this.fecRecovered = 0,
    this.audioLost = 0,
    this.audioRecovered = 0,
    this.pairIdShort = '',
    this.pairedPeers = const [],
    this.downloadDir = '',
    this.transfers = const [],
  });

  final String phase;
  final String status;
  final String pairingCode;
  final String gpuName;
  final bool streaming;
  final bool fileOnly;
  final int videoW;
  final int videoH;
  final int options;
  final bool alwaysOnTop;
  final bool swapNavKeys;
  final bool closeToTray;
  final bool rememberWindowSize;
  final int windowIdleW;
  final int windowIdleH;
  final int windowLiveLong;
  final int themeMode;
  final int themeStyle;
  final int language;
  final int resolution;
  final int transportMode;
  final List<String> localIps;
  final String peerIp;
  final bool hotspotActive;
  final bool hotspotBusy;
  final String hotspotSsid;
  final String hotspotPass;
  final String hotspotIp;
  final String hotspotError;
  final int linkFreq;
  final int phoneStaFreq;
  final String linkOwner;
  final int channelTarget;
  final McastNotice? notice;
  final int toastSeq;
  final String toastText;
  final String toastKind;
  final double fps;
  final double frameP95Ms;
  final double decodeMs;
  final double mbps;
  final double rttMs;
  final double lat50Ms;
  final double lat95Ms;
  final double loss;
  final int nacks;
  final int dropped;
  final int fecRecovered;
  final int audioLost;
  final int audioRecovered;
  final String pairIdShort;
  final List<String> pairedPeers;
  final String downloadDir;
  final List<McastFileTransfer> transfers;

  bool get hasActiveTransfer => transfers.any((t) => t.isActive);

  bool get isPairing => phase == 'pairing' && pairingCode.isNotEmpty;
  bool get isConnected => phase == 'connected' || phase == 'streaming';
  bool get audioEnabled => (options & McastOpt.audio) != 0;
  bool get controlEnabled => (options & McastOpt.control) != 0;
  bool get clipboardEnabled => (options & McastOpt.clipboard) != 0;
  bool get channelEnabled => (options & McastOpt.channel) != 0;

  static String _formatBandChannel(int freq) {
    final band = freq >= 5000 ? '5G' : (freq >= 2400 ? '2.4G' : '');
    final ch = freq >= 5000
        ? (freq - 5000) ~/ 5
        : (freq == 2484 ? 14 : (freq >= 2412 ? (freq - 2407) ~/ 5 : 0));
    return (band.isNotEmpty && ch > 0) ? '$band CH$ch' : '';
  }

  String get bandLabel =>
      linkFreq >= 5000 ? '5G' : (linkFreq >= 2400 ? '2.4G' : '');

  int get wifiChannel => linkFreq >= 5000
      ? (linkFreq - 5000) ~/ 5
      : (linkFreq == 2484 ? 14 : (linkFreq >= 2412 ? (linkFreq - 2407) ~/ 5 : 0));

  String get channelLabel {
    if (linkOwner == 'lan') {
      final band = phoneStaFreq >= 5000 ? '5G' : (phoneStaFreq >= 2400 ? '2.4G' : '');
      return band.isNotEmpty ? '同网 · $band' : '同网连接';
    }
    if (linkOwner == 'hotspot') {
      final band = phoneStaFreq >= 5000 ? '5G' : (phoneStaFreq >= 2400 ? '2.4G' : '');
      return band.isNotEmpty ? '热点 · $band' : '热点连接';
    }
    return _formatBandChannel(linkFreq);
  }

  String get phoneStaLabel {
    final s = _formatBandChannel(phoneStaFreq);
    return s.isNotEmpty ? s : '未连 Wi-Fi';
  }

  String get linkTopologyLabel {
    if (linkOwner == 'lan') return '同网连接';
    if (linkOwner == 'hotspot') return '热点连接';
    if (linkFreq == 0) return '—';
    if (phoneStaFreq == 0) return '直连';
    final p2p5g = linkFreq >= 5000;
    final sta5g = phoneStaFreq >= 5000;
    if (p2p5g != sta5g) return '异频并发 (DBS)';
    if (p2p5g && linkFreq == phoneStaFreq) return '同信道 5G';
    if (p2p5g) return '同频段 5G 冲突';
    return '双 2.4G 同频段';
  }

  String get ownerLabel {
    switch (linkOwner) {
      case 'lan':
        return '同网连接';
      case 'hotspot':
        return '热点连接';
      case 'phone':
        return '手机组主';
      case 'pc':
        return '电脑组主';
      default:
        return '—';
    }
  }

  String get resolutionLabel {
    switch (resolution) {
      case 1080:
        return '1080p';
      case 720:
        return '720p';
      case 540:
        return '540p';
      default:
        return '原画';
    }
  }

  bool isOptionEnabled(int bit) => (options & bit) != 0;

  factory McastSnapshot.fromJsonString(String raw) {
    final map = jsonDecode(raw) as Map<String, dynamic>;
    return McastSnapshot.fromJson(map);
  }

  factory McastSnapshot.fromJson(Map<String, dynamic> json) {
    final noticeRaw = json['notice'];
    final peersRaw = json['pairedPeers'];
    final localIpsRaw = json['localIps'];
    final transfersRaw = json['transfers'];
    return McastSnapshot(
      phase: (json['phase'] as String?) ?? 'idle',
      status: (json['status'] as String?) ?? '',
      pairingCode: (json['pairingCode'] as String?) ?? '',
      gpuName: (json['gpuName'] as String?) ?? '',
      streaming: (json['streaming'] as bool?) ?? false,
      fileOnly: (json['fileOnly'] as bool?) ?? false,
      videoW: (json['videoW'] as num?)?.toInt() ?? 0,
      videoH: (json['videoH'] as num?)?.toInt() ?? 0,
      options: (json['options'] as num?)?.toInt() ?? McastOpt.defaultAll,
      alwaysOnTop: (json['alwaysOnTop'] as bool?) ?? false,
      swapNavKeys: (json['swapNavKeys'] as bool?) ?? false,
      closeToTray: (json['closeToTray'] as bool?) ?? false,
      rememberWindowSize: (json['rememberWindowSize'] as bool?) ?? true,
      windowIdleW: (json['windowIdleW'] as num?)?.toInt() ?? 0,
      windowIdleH: (json['windowIdleH'] as num?)?.toInt() ?? 0,
      windowLiveLong: (json['windowLiveLong'] as num?)?.toInt() ?? 0,
      themeMode: (json['themeMode'] as num?)?.toInt() ?? McastThemeMode.system,
      themeStyle: McastThemeStyle.normalize((json['themeStyle'] as num?)?.toInt() ?? McastThemeStyle.classic),
      language: McastLanguage.normalize((json['language'] as num?)?.toInt() ?? McastLanguage.system),
      resolution: (json['resolution'] as num?)?.toInt() ?? 0,
      transportMode: (json['transportMode'] as num?)?.toInt() ?? McastTransportMode.direct,
      localIps: localIpsRaw is List
          ? localIpsRaw.map((e) => e.toString()).toList(growable: false)
          : const [],
      peerIp: (json['peerIp'] as String?) ?? '',
      hotspotActive: (json['hotspotActive'] as bool?) ?? false,
      hotspotBusy: (json['hotspotBusy'] as bool?) ?? false,
      hotspotSsid: (json['hotspotSsid'] as String?) ?? '',
      hotspotPass: (json['hotspotPass'] as String?) ?? '',
      hotspotIp: (json['hotspotIp'] as String?) ?? '',
      hotspotError: (json['hotspotError'] as String?) ?? '',
      linkFreq: (json['linkFreq'] as num?)?.toInt() ?? 0,
      phoneStaFreq: (json['phoneStaFreq'] as num?)?.toInt() ?? 0,
      linkOwner: (json['linkOwner'] as String?) ?? '',
      channelTarget: (json['channelTarget'] as num?)?.toInt() ?? 0,
      notice: noticeRaw is Map<String, dynamic> ? McastNotice.fromJson(noticeRaw) : null,
      toastSeq: (json['toastSeq'] as num?)?.toInt() ?? 0,
      toastText: (json['toastText'] as String?) ?? '',
      toastKind: (json['toastKind'] as String?) ?? 'info',
      fps: (json['fps'] as num?)?.toDouble() ?? 0,
      frameP95Ms: (json['frameP95Ms'] as num?)?.toDouble() ?? 0,
      decodeMs: (json['decodeMs'] as num?)?.toDouble() ?? 0,
      mbps: (json['mbps'] as num?)?.toDouble() ?? 0,
      rttMs: (json['rttMs'] as num?)?.toDouble() ?? 0,
      lat50Ms: (json['lat50Ms'] as num?)?.toDouble() ?? 0,
      lat95Ms: (json['lat95Ms'] as num?)?.toDouble() ?? 0,
      loss: (json['loss'] as num?)?.toDouble() ?? 0,
      nacks: (json['nacks'] as num?)?.toInt() ?? 0,
      dropped: (json['dropped'] as num?)?.toInt() ?? 0,
      fecRecovered: (json['fecRecovered'] as num?)?.toInt() ?? 0,
      audioLost: (json['audioLost'] as num?)?.toInt() ?? 0,
      audioRecovered: (json['audioRecovered'] as num?)?.toInt() ?? 0,
      pairIdShort: (json['pairIdShort'] as String?) ?? '',
      pairedPeers: peersRaw is List
          ? peersRaw.map((e) => e.toString()).toList(growable: false)
          : const [],
      downloadDir: (json['downloadDir'] as String?) ?? '',
      transfers: transfersRaw is List
          ? transfersRaw
              .whereType<Map<String, dynamic>>()
              .map(McastFileTransfer.fromJson)
              .toList(growable: false)
          : const [],
    );
  }
}
