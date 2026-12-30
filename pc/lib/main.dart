import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mcast_shared/mcast_shared.dart';

import 'native/pc_bridge.dart';
import 'ui/about_popover.dart';
import 'ui/file_popover.dart';
import 'ui/floating_toolbar.dart';
import 'ui/info_popover.dart';
import 'ui/phone_frame.dart';
import 'ui/settings_popover.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const McastPcApp());
}

enum _SidePanel { none, info, settings, files, about }

class McastPcApp extends StatefulWidget {
  const McastPcApp({super.key});

  @override
  State<McastPcApp> createState() => _McastPcAppState();
}

class _McastPcAppState extends State<McastPcApp> with WidgetsBindingObserver {
  ThemeMode _themeMode = ThemeMode.system;
  int _language = McastLanguage.system;
  bool? _lastTrayEn;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeLocales(List<Locale>? locales) {
    if (_language == McastLanguage.system) {
      setState(() {});
    }
  }

  void _setThemeMode(ThemeMode next) {
    if (_themeMode == next) return;
    setState(() => _themeMode = next);
  }

  void _setLanguage(int next) {
    final norm = McastLanguage.normalize(next);
    if (_language == norm) return;
    setState(() => _language = norm);
  }

  void _syncTrayLanguage(bool isEnglish) {
    if (_lastTrayEn == isEnglish) return;
    _lastTrayEn = isEnglish;
    const MethodChannel('mcast/pc_window')
        .invokeMethod('setLanguage', {'en': isEnglish}).catchError((_) {});
  }

  @override
  Widget build(BuildContext context) {
    final isEnglish = McastLanguage.resolveIsEnglish(
      _language,
      WidgetsBinding.instance.platformDispatcher.locale,
    );
    _syncTrayLanguage(isEnglish);
    return McastL10n(
      isEnglish: isEnglish,
      child: MaterialApp(
        title: 'MCAST',
        debugShowCheckedModeBanner: false,
        theme: mcastTheme().copyWith(scaffoldBackgroundColor: Colors.transparent),
        darkTheme: mcastDarkTheme().copyWith(scaffoldBackgroundColor: Colors.transparent),
        themeMode: _themeMode,
        home: PcShellPage(
          onThemeModeChanged: _setThemeMode,
          onLanguageChanged: _setLanguage,
        ),
      ),
    );
  }
}

class PcShellPage extends StatefulWidget {
  const PcShellPage({
    super.key,
    this.onThemeModeChanged,
    this.onLanguageChanged,
  });

  final ValueChanged<ThemeMode>? onThemeModeChanged;
  final ValueChanged<int>? onLanguageChanged;

  @override
  State<PcShellPage> createState() => _PcShellPageState();
}

class _PcShellPageState extends State<PcShellPage> {
  static const _winChannel = MethodChannel('mcast/pc_window');
  static const double _toolbarGap = 10.0;
  static const double _popoverGap = 8.0;
  static const double _idleFrameW = 440.0;
  static const double _idleFrameH = 620.0;

  PcBridge? _bridge;
  StreamSubscription<McastSnapshot>? _sub;
  McastSnapshot _snap = const McastSnapshot();
  int _textureId = -1;
  _SidePanel _panel = _SidePanel.none;
  double _frameW = _idleFrameW;
  double _frameH = _idleFrameH;
  double _workW = 1920.0;
  double _workH = 1040.0;
  int _lastVideoW = 0;
  int _lastVideoH = 0;
  int _quarterTurns = 0;
  bool _wasStreaming = false;
  bool _wasFileOnlyConnected = false;
  bool _hiddenInTray = false;
  ({int id, String text, String kind})? _toast;
  Timer? _toastTimer;
  int _toastId = 0;
  int _lastNativeToastSeq = 0;

  void _showToast(String text, {String kind = 'info'}) {
    if (!mounted || text.isEmpty) return;
    _toastTimer?.cancel();
    final id = ++_toastId;
    setState(() => _toast = (id: id, text: text, kind: kind));
    final dur = (kind == 'warn' || kind == 'error')
        ? const Duration(milliseconds: 4500)
        : const Duration(milliseconds: 3000);
    _toastTimer = Timer(dur, () {
      if (mounted && _toast?.id == id) {
        setState(() => _toast = null);
      }
    });
  }

  Future<void> _openSystemSettings(String page) async {
    try {
      await _winChannel.invokeMethod('openSystemSettings', {'page': page});
      if (mounted) _showToast(McastStrings.of(context).toastOpeningSettings);
    } catch (_) {}
  }

  void _pullClipboardWithToast() {
    final t = McastStrings.of(context);
    if (_snap.isConnected || _snap.streaming) {
      _bridge?.pullClipboard();
      _showToast(t.toastClipRequested);
    } else {
      _showToast(t.toastConnectFirstClip, kind: 'warn');
    }
  }

  @override
  void initState() {
    super.initState();
    _winChannel.setMethodCallHandler(_onWinCall);
    _initNative();
  }

  Future<dynamic> _onWinCall(MethodCall call) async {
    if (call.method == 'onTrayVisibilityChanged' && call.arguments is bool) {
      _hiddenInTray = call.arguments as bool;
      return null;
    }
    if (call.method == 'onFilesDropped' && call.arguments is List) {
      if (!(_snap.isConnected || _snap.streaming)) return null;
      final list = (call.arguments as List).whereType<String>().toList();
      for (final p in list) {
        _bridge?.sendFile(p);
      }
      if (list.isNotEmpty && mounted && _panel != _SidePanel.files) {
        setState(() => _panel = _SidePanel.files);
        await _syncWindowGeometry();
      }
    }
    return null;
  }

  Future<void> _pickAndSendFiles() async {
    if (!(_snap.isConnected || _snap.streaming)) {
      _showToast(McastStrings.of(context).toastConnectFirstFile, kind: 'warn');
      return;
    }
    try {
      final paths = await _winChannel.invokeListMethod<String>('pickFiles');
      if (paths == null || paths.isEmpty) return;
      for (final p in paths) {
        _bridge?.sendFile(p);
      }
    } catch (_) {}
  }

  Future<void> _openDownloadDir() async {
    if (_snap.downloadDir.isEmpty) return;
    try {
      await _winChannel.invokeMethod('openFolder', {'path': _snap.downloadDir});
    } catch (_) {}
  }

  Future<void> _openUrl(String url) async {
    try {
      await _winChannel.invokeMethod('openUrl', {'url': url});
    } catch (_) {}
  }

  Future<String?> _exportLogs() async {
    final t = McastStrings.of(context);
    final res = _bridge?.exportLogs();
    if (res == null || res.isEmpty || res.startsWith('ERROR:')) {
      _showToast(t.logsExportFailed, kind: 'error');
      return null;
    }
    try {
      await _winChannel.invokeMethod('revealFile', {'path': res});
    } catch (_) {}
    final sep = res.contains('\\') ? '\\' : '/';
    final name = res.split(sep).last;
    _showToast(t.logsExported(name), kind: 'ok');
    return name;
  }

  Future<void> _initNative() async {
    try {
      final size = await _winChannel.invokeMapMethod<Object?, Object?>('getWorkAreaSize');
      final w = (size?['w'] as num?)?.toDouble();
      final h = (size?['h'] as num?)?.toDouble();
      if (w != null && w > 400) _workW = w;
      if (h != null && h > 300) _workH = h;
    } catch (_) {}

    final bridge = PcBridge.tryOpen();
    if (bridge != null) {
      _bridge = bridge;
      try {
        final tid = await _winChannel.invokeMethod<int>(
          'attachFrameCallback',
          {'controllerPtr': bridge.pointerAddress},
        );
        if (tid != null) _textureId = tid;
      } catch (_) {}

      _snap = bridge.snapshot();
      widget.onThemeModeChanged?.call(McastThemeMode.toFlutterThemeMode(_snap.themeMode));
      widget.onLanguageChanged?.call(_snap.language);
      _sub = bridge.stream.listen(_onSnapshot);
      bridge.start();
      await _applyPin(_snap.alwaysOnTop);
      await _applyCloseToTray(_snap.closeToTray);
    }

    await _syncWindowGeometry(center: true);
  }

  void _rotateBy(int delta) {
    final t = McastStrings.of(context);
    if (!_snap.streaming || _lastVideoW <= 0 || _lastVideoH <= 0) {
      _showToast(t.toastRotateNeedCast, kind: 'warn');
      return;
    }
    setState(() {
      _quarterTurns = (_quarterTurns + delta + 4) % 4;
    });
    _recalcLiveFrameSize(_lastVideoW, _lastVideoH, center: false);
    _showToast(t.rotatedToast(_quarterTurns * 90));
  }

  void _onSnapshot(McastSnapshot next) {
    final prevPin = _snap.alwaysOnTop;
    final prevCloseToTray = _snap.closeToTray;
    final prevThemeMode = _snap.themeMode;
    final prevLanguage = _snap.language;
    final hasValidSize = next.videoW > 0 && next.videoH > 0;
    final orientationFlipped = _wasStreaming &&
        hasValidSize &&
        _lastVideoW > 0 &&
        _lastVideoH > 0 &&
        ((next.videoW > next.videoH) != (_lastVideoW > _lastVideoH));
    final aspectChanged = _wasStreaming &&
        hasValidSize &&
        _lastVideoW > 0 &&
        _lastVideoH > 0 &&
        ((next.videoW / next.videoH) - (_lastVideoW / _lastVideoH)).abs() > 0.02;
    final enteringLive = next.streaming && hasValidSize && (!_wasStreaming || aspectChanged);
    final leavingLive = _wasStreaming && !next.streaming;
    final firstEnterLive = next.streaming && hasValidSize && !_wasStreaming;
    final isFileOnly = next.phase == 'connected' &&
        !next.streaming &&
        (next.fileOnly || next.status.contains('文件传输'));
    final enteredFileOnly = isFileOnly && !_wasFileOnlyConnected;

    _wasStreaming = next.streaming;
    _wasFileOnlyConnected = isFileOnly;
    if (orientationFlipped && _quarterTurns != 0) {
      _quarterTurns = 0;
    }
    setState(() => _snap = next);

    if (next.alwaysOnTop != prevPin) {
      _applyPin(next.alwaysOnTop);
    }
    if (next.closeToTray != prevCloseToTray) {
      _applyCloseToTray(next.closeToTray);
    }
    if (next.themeMode != prevThemeMode) {
      widget.onThemeModeChanged?.call(McastThemeMode.toFlutterThemeMode(next.themeMode));
    }
    if (next.language != prevLanguage) {
      widget.onLanguageChanged?.call(next.language);
    }
    if (_hiddenInTray && (next.isPairing || next.streaming || next.phase == 'connected')) {
      _winChannel.invokeMethod('showFromTray');
    }
    if (next.toastSeq > _lastNativeToastSeq && next.toastText.isNotEmpty) {
      _lastNativeToastSeq = next.toastSeq;
      if (!_hiddenInTray) {
        final t = McastStrings.of(context);
        _showToast(t.localizeNativeText(next.toastText), kind: next.toastKind);
      }
    }
    if (enteredFileOnly && _panel != _SidePanel.files) {
      setState(() => _panel = _SidePanel.files);
      _syncWindowGeometry();
    }
    if (enteringLive) {
      _lastVideoW = next.videoW;
      _lastVideoH = next.videoH;
      _recalcLiveFrameSize(next.videoW, next.videoH, center: firstEnterLive);
    } else if (next.streaming && hasValidSize) {
      _lastVideoW = next.videoW;
      _lastVideoH = next.videoH;
    } else if (leavingLive) {
      _lastVideoW = 0;
      _lastVideoH = 0;
      _quarterTurns = 0;
      setState(() {
        _frameW = _idleFrameW;
        _frameH = _idleFrameH;
      });
      _syncWindowGeometry(center: false);
    }
  }

  Future<void> _applyPin(bool on) async {
    try {
      await _winChannel.invokeMethod('setAlwaysOnTop', {'on': on});
    } catch (_) {}
  }

  Future<void> _applyCloseToTray(bool on) async {
    try {
      await _winChannel.invokeMethod('setCloseToTray', {'on': on});
    } catch (_) {}
  }

  Future<void> _recalcLiveFrameSize(int vw, int vh, {bool center = false}) async {
    final swapped = _quarterTurns.isOdd;
    final dispW = swapped ? vh : vw;
    final dispH = swapped ? vw : vh;
    final chromeH = PhoneFrame.headerHeight + PhoneFrame.navBarHeight;
    final maxCanvasH = (_workH * 0.86) - chromeH;
    final maxCanvasW = (_workW * 0.80) - _toolbarGap - FloatingToolbar.width;
    final scale = math.min(math.min(maxCanvasW / dispW, maxCanvasH / dispH), 2.5);
    final cw = (dispW * scale).roundToDouble().clamp(300.0, maxCanvasW);
    final ch = (dispH * scale).roundToDouble().clamp(240.0, maxCanvasH);

    setState(() {
      _frameW = cw;
      _frameH = ch + chromeH;
    });
    await _syncWindowGeometry(center: center);
  }

  double _panelWidth() {
    switch (_panel) {
      case _SidePanel.info:
        return InfoPopover.width;
      case _SidePanel.settings:
        return SettingsPopover.width;
      case _SidePanel.files:
        return FilePopover.width;
      case _SidePanel.about:
        return AboutPopover.width;
      case _SidePanel.none:
        return 0.0;
    }
  }

  double _panelHeight() {
    switch (_panel) {
      case _SidePanel.info:
        return InfoPopover.height;
      case _SidePanel.settings:
        return SettingsPopover.height;
      case _SidePanel.files:
        return FilePopover.height;
      case _SidePanel.about:
        return AboutPopover.height;
      case _SidePanel.none:
        return 0.0;
    }
  }

  Future<void> _syncWindowGeometry({bool center = false}) async {
    final toolbarX = _frameW + _toolbarGap;
    double totalW = toolbarX + FloatingToolbar.width;
    double totalH = _frameH;

    final rects = <Map<String, double>>[
      {'x': 0, 'y': 0, 'w': _frameW, 'h': _frameH},
      {'x': toolbarX, 'y': 0, 'w': FloatingToolbar.width, 'h': _frameH},
    ];

    if (_panel != _SidePanel.none) {
      final pw = _panelWidth();
      final ph = _panelHeight();
      final popX = toolbarX + FloatingToolbar.width + _popoverGap;
      totalW = popX + pw;
      if (ph > totalH) totalH = ph;
      rects.add({'x': popX, 'y': 0, 'w': pw, 'h': ph});
    }

    try {
      await _winChannel.invokeMethod('setBounds', {
        'w': totalW.ceil(),
        'h': totalH.ceil(),
        'center': center,
      });
      await _winChannel.invokeMethod('setRegions', {
        'rects': rects,
        'radius': 0.0,
      });
    } catch (_) {}
  }

  void _setFileOnly(bool on) {
    final t = McastStrings.of(context);
    _bridge?.setFileOnly(on);
    _showToast(on ? t.toastModeFileOnly : t.toastModeCast);
  }

  void _togglePanel(_SidePanel target) {
    setState(() => _panel = _panel == target ? _SidePanel.none : target);
    _syncWindowGeometry();
  }

  @override
  void dispose() {
    _toastTimer?.cancel();
    _winChannel.setMethodCallHandler(null);
    _sub?.cancel();
    _bridge?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final toolbarX = _frameW + _toolbarGap;
    final popX = toolbarX + FloatingToolbar.width + _popoverGap;

    Widget popoverChild;
    switch (_panel) {
      case _SidePanel.info:
        popoverChild = InfoPopover(
          key: const ValueKey('info'),
          snapshot: _snap,
          onClose: () => _togglePanel(_SidePanel.info),
        );
      case _SidePanel.settings:
        popoverChild = SettingsPopover(
          key: const ValueKey('settings'),
          snapshot: _snap,
          onClose: () => _togglePanel(_SidePanel.settings),
          onToggleOption: (bit) => _bridge?.toggleOption(bit),
          onToggleSwapNavKeys: () => _bridge?.setSwapNavKeys(!_snap.swapNavKeys),
          onSetCloseToTray: (on) => _bridge?.setCloseToTray(on),
          onSetThemeMode: (m) => _bridge?.setThemeMode(m),
          onSetLanguage: (l) => _bridge?.setLanguage(l),
          onSetResolution: (r) => _bridge?.setResolution(r),
          onSetTransportMode: (m) => _bridge?.setTransportMode(m),
          onPullClipboard: _pullClipboardWithToast,
          onSwitchChannel: (m) => _bridge?.switchChannel(m),
          onUnpairPeer: (pid) {
            _bridge?.unpairPeer(pid);
            _showToast(McastStrings.of(context).toastPeerRemoved);
          },
        );
      case _SidePanel.files:
        popoverChild = FilePopover(
          key: const ValueKey('files'),
          snapshot: _snap,
          onClose: () => _togglePanel(_SidePanel.files),
          onPickFiles: _pickAndSendFiles,
          onOpenFolder: _openDownloadDir,
          onCancelFile: (id) => _bridge?.cancelFile(id),
          onSetFileOnly: _setFileOnly,
          onRequestStartCast: () => _bridge?.requestStartCast(),
        );
      case _SidePanel.about:
        popoverChild = AboutPopover(
          key: const ValueKey('about'),
          onClose: () => _togglePanel(_SidePanel.about),
          onOpenReleases: (url) => _openUrl(url),
          onExportLogs: _exportLogs,
        );
      case _SidePanel.none:
        popoverChild = const SizedBox.shrink(key: ValueKey('none'));
    }

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Stack(
        children: [
          Positioned(
            left: 0,
            top: 0,
            child: PhoneFrame(
              snapshot: _snap,
              textureId: _textureId,
              width: _frameW,
              height: _frameH,
              quarterTurns: _quarterTurns,
              onStartDrag: () => _winChannel.invokeMethod('startDrag'),
              onMinimize: () => _winChannel.invokeMethod('minimize'),
              onClose: () => _winChannel.invokeMethod(_snap.closeToTray ? 'hideToTray' : 'close'),
              onBack: () => _bridge?.sendControl(McastCtl.action(McastCtl.back)),
              onHome: () => _bridge?.sendControl(McastCtl.action(McastCtl.home)),
              onRecents: () => _bridge?.sendControl(McastCtl.action(McastCtl.recents)),
              onControl: (b) => _bridge?.sendControl(b),
              onMove: (b) => _bridge?.sendMove(b),
              onSyncClipboardOut: () => _bridge?.syncClipboardOut(),
              onSwitchChannel: (m) => _bridge?.switchChannel(m),
              onDismissNotice: () => _bridge?.dismissNotice(),
              onOpenSystemSettings: _openSystemSettings,
              onSetTransportMode: (m) => _bridge?.setTransportMode(m),
              onSetFileOnly: _setFileOnly,
              onRequestStartCast: () => _bridge?.requestStartCast(),
              onToggleHotspot: (on) => _bridge?.setHotspot(on),
              onOpenFiles: () => _togglePanel(_SidePanel.files),
              toast: _toast,
              onToast: _showToast,
            ),
          ),
          Positioned(
            left: toolbarX,
            top: 0,
            child: FloatingToolbar(
              snapshot: _snap,
              height: _frameH,
              infoOpen: _panel == _SidePanel.info,
              settingsOpen: _panel == _SidePanel.settings,
              filesOpen: _panel == _SidePanel.files,
              aboutOpen: _panel == _SidePanel.about,
              onToggleAudio: () => _bridge?.toggleOption(McastOpt.audio),
              onPullClipboard: _pullClipboardWithToast,
              onToggleFiles: () => _togglePanel(_SidePanel.files),
              onRotateLeft: () => _rotateBy(-1),
              onRotateRight: () => _rotateBy(1),
              onTogglePin: () {
                final next = !_snap.alwaysOnTop;
                _bridge?.setAlwaysOnTop(next);
                final t = McastStrings.of(context);
                _showToast(next ? t.toastPinned : t.toastUnpinned);
              },
              onToggleInfo: () => _togglePanel(_SidePanel.info),
              onToggleSettings: () => _togglePanel(_SidePanel.settings),
              onToggleAbout: () => _togglePanel(_SidePanel.about),
              onDisconnect: () => _bridge?.disconnect(),
            ),
          ),
          Positioned(
            left: popX,
            top: 0,
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 180),
              switchInCurve: Curves.easeOutCubic,
              switchOutCurve: Curves.easeInCubic,
              transitionBuilder: (child, anim) => FadeTransition(
                opacity: anim,
                child: SlideTransition(
                  position: Tween<Offset>(
                    begin: const Offset(-0.04, 0),
                    end: Offset.zero,
                  ).animate(anim),
                  child: child,
                ),
              ),
              child: popoverChild,
            ),
          ),
        ],
      ),
    );
  }
}
