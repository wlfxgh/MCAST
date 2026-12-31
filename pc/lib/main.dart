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

enum _WindowMode { normal, maximized, fullscreen }

class _ResizeSession {
  _ResizeSession({
    required this.edge,
    required this.startCursorX,
    required this.startCursorY,
    required this.startWinX,
    required this.startWinY,
    required this.startFrameW,
    required this.startFrameH,
    required this.scale,
    required this.workLeft,
    required this.workTop,
    required this.workRight,
    required this.workBottom,
    required this.toolbarExtra,
    required this.panelW,
    required this.panelH,
    required this.streaming,
    required this.aspect,
  });

  final PhoneResizeEdge edge;
  final double startCursorX;
  final double startCursorY;
  final double startWinX;
  final double startWinY;
  final double startFrameW;
  final double startFrameH;
  final double scale;
  final double workLeft;
  final double workTop;
  final double workRight;
  final double workBottom;
  final double toolbarExtra;
  final double panelW;
  final double panelH;
  final bool streaming;
  final double aspect;
}

class McastPcApp extends StatefulWidget {
  const McastPcApp({super.key});

  @override
  State<McastPcApp> createState() => _McastPcAppState();
}

class _McastPcAppState extends State<McastPcApp> with WidgetsBindingObserver {
  ThemeMode _themeMode = ThemeMode.system;
  int _themeStyle = McastThemeStyle.classic;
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

  void _setThemeStyle(int next) {
    final norm = McastThemeStyle.normalize(next);
    if (_themeStyle == norm) return;
    setState(() => _themeStyle = norm);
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
        theme: mcastTheme(style: _themeStyle).copyWith(scaffoldBackgroundColor: Colors.transparent),
        darkTheme: mcastDarkTheme(style: _themeStyle).copyWith(scaffoldBackgroundColor: Colors.transparent),
        themeMode: _themeMode,
        home: PcShellPage(
          onThemeModeChanged: _setThemeMode,
          onThemeStyleChanged: _setThemeStyle,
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
    this.onThemeStyleChanged,
    this.onLanguageChanged,
  });

  final ValueChanged<ThemeMode>? onThemeModeChanged;
  final ValueChanged<int>? onThemeStyleChanged;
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
  _WindowMode _windowMode = _WindowMode.normal;
  _WindowMode _preFullscreenMode = _WindowMode.normal;
  double _frameW = _idleFrameW;
  double _frameH = _idleFrameH;
  double _viewportW = _idleFrameW;
  double _viewportH = _idleFrameH;
  double _workW = 1920.0;
  double _workH = 1040.0;
  double? _sessionLiveLong;
  _ResizeSession? _resize;
  int _resizeToken = 0;
  bool _resizeBusy = false;
  bool _resizePending = false;
  bool _fsTopVisible = false;
  bool _fsRightVisible = false;
  Timer? _fsTopHideTimer;
  Timer? _fsRightHideTimer;
  McastUpdateResult? _pendingUpdate;
  int _lastVideoW = 0;
  int _lastVideoH = 0;
  int _quarterTurns = 0;
  int _layoutSeq = 0;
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
    HardwareKeyboard.instance.addHandler(_onGlobalKey);
    _winChannel.setMethodCallHandler(_onWinCall);
    _initNative();
  }

  bool _onGlobalKey(KeyEvent event) {
    if (event is! KeyDownEvent) return false;
    final key = event.logicalKey;
    final alt = HardwareKeyboard.instance.isAltPressed;
    if (key == LogicalKeyboardKey.f11 ||
        (alt &&
            (key == LogicalKeyboardKey.enter ||
                key == LogicalKeyboardKey.numpadEnter))) {
      _toggleFullscreen();
      return true;
    }
    if (key == LogicalKeyboardKey.escape && _windowMode == _WindowMode.fullscreen) {
      _exitFullscreen();
      return true;
    }
    return false;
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

  Future<String?> _getSystemProxy() async {
    try {
      return await _winChannel.invokeMethod<String>('getSystemProxy');
    } catch (_) {
      return null;
    }
  }

  Future<String?> _getUpdateDownloadDir() async {
    try {
      return await _winChannel.invokeMethod<String>('getUpdateDownloadDir');
    } catch (_) {
      return null;
    }
  }

  Future<bool> _launchInstaller(String path) async {
    try {
      final ok = await _winChannel.invokeMethod<bool>('launchInstaller', {'path': path});
      return ok ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<void> _revealFile(String path) async {
    try {
      await _winChannel.invokeMethod('revealFile', {'path': path});
    } catch (_) {}
  }

  Widget _buildUpdateOverlay(double width, double height) {
    final update = _pendingUpdate;
    if (update == null) return const SizedBox.shrink();
    return Positioned(
      left: 0,
      top: 0,
      width: width,
      height: height,
      child: ColoredBox(
        color: Colors.black.withValues(alpha: 0.45),
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 340),
              child: McastUpdateDialog(
                key: ValueKey('pc-update-${update.latestTag}'),
                result: update,
                isWindows: true,
                getDownloadDir: _getUpdateDownloadDir,
                getSystemProxy: _getSystemProxy,
                onInstall: _launchInstaller,
                onRevealFile: _revealFile,
                onOpenBrowser: _openUrl,
                onClose: () => setState(() => _pendingUpdate = null),
              ),
            ),
          ),
        ),
      ),
    );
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
      widget.onThemeStyleChanged?.call(_snap.themeStyle);
      widget.onLanguageChanged?.call(_snap.language);
      _applySavedIdleSize();
      _sub = bridge.stream.listen(_onSnapshot);
      bridge.start();
      await _applyPin(_snap.alwaysOnTop);
      await _applyCloseToTray(_snap.closeToTray);
    }

    await _syncWindowGeometry(center: true, orientation: 'idle');
  }

  ({double w, double h}) _resolvedIdleSize() {
    final maxW = math.max(380.0, math.min(1600.0, _workW - _toolbarGap - FloatingToolbar.width));
    final maxH = math.max(480.0, math.min(1400.0, _workH));
    if (_snap.rememberWindowSize && _snap.windowIdleW >= 380 && _snap.windowIdleH >= 480) {
      return (
        w: _snap.windowIdleW.toDouble().clamp(380.0, maxW),
        h: _snap.windowIdleH.toDouble().clamp(480.0, maxH),
      );
    }
    return (w: _idleFrameW.clamp(380.0, maxW), h: _idleFrameH.clamp(480.0, maxH));
  }

  void _applySavedIdleSize() {
    final sz = _resolvedIdleSize();
    _frameW = sz.w;
    _frameH = sz.h;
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
    final prevThemeStyle = _snap.themeStyle;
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
    if (next.themeStyle != prevThemeStyle) {
      widget.onThemeStyleChanged?.call(next.themeStyle);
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
      _layoutSeq++;
      _lastVideoW = 0;
      _lastVideoH = 0;
      _quarterTurns = 0;
      if (!_snap.rememberWindowSize) {
        _sessionLiveLong = null;
      }
      final idle = _resolvedIdleSize();
      setState(() {
        _frameW = idle.w;
        _frameH = idle.h;
      });
      if (_windowMode == _WindowMode.normal) {
        _syncWindowGeometry(center: false, orientation: 'idle');
      }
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

  ({double cw, double ch, bool isLandscape}) _calcLiveCanvasSize(
    int vw,
    int vh, {
    bool ignoreSaved = false,
  }) {
    final swapped = _quarterTurns.isOdd;
    final dispW = swapped ? vh : vw;
    final dispH = swapped ? vw : vh;
    final isLandscape = dispW > dispH;
    final chromeH = PhoneFrame.headerHeight + PhoneFrame.navBarHeight;
    final maxCanvasH = math.max(200.0, (_workH * 0.86) - chromeH);
    final maxCanvasW = math.max(240.0, (_workW * 0.80) - _toolbarGap - FloatingToolbar.width);

    double? customLong;
    if (!ignoreSaved) {
      if (_sessionLiveLong != null && _sessionLiveLong! >= 260) {
        customLong = _sessionLiveLong;
      } else if (_snap.rememberWindowSize && _snap.windowLiveLong >= 260) {
        customLong = _snap.windowLiveLong.toDouble();
      }
    }

    final double budgetW;
    final double budgetH;
    if (customLong != null) {
      budgetW = isLandscape ? math.min(maxCanvasW, customLong) : maxCanvasW;
      budgetH = isLandscape ? maxCanvasH : math.min(maxCanvasH, customLong);
    } else {
      // Keep physical phone display scale consistent across portrait and landscape
      // by capping landscape width to the portrait long-edge budget (maxCanvasH).
      budgetW = isLandscape ? math.min(maxCanvasW, maxCanvasH) : maxCanvasW;
      budgetH = maxCanvasH;
    }
    final scale = math.min(math.min(budgetW / dispW, budgetH / dispH), 2.5);
    final cw = (dispW * scale).roundToDouble().clamp(220.0, maxCanvasW);
    final ch = (dispH * scale).roundToDouble().clamp(180.0, maxCanvasH);
    return (cw: cw, ch: ch, isLandscape: isLandscape);
  }

  Future<void> _recalcLiveFrameSize(
    int vw,
    int vh, {
    bool center = false,
    bool ignoreSaved = false,
  }) async {
    final seq = ++_layoutSeq;
    if (_windowMode == _WindowMode.normal) {
      try {
        final size = await _winChannel.invokeMapMethod<Object?, Object?>('getWorkAreaSize');
        final w = (size?['w'] as num?)?.toDouble();
        final h = (size?['h'] as num?)?.toDouble();
        if (w != null && w > 400) _workW = w;
        if (h != null && h > 300) _workH = h;
      } catch (_) {}
      if (!mounted || seq != _layoutSeq) return;
    }

    final chromeH = PhoneFrame.headerHeight + PhoneFrame.navBarHeight;
    final c = _calcLiveCanvasSize(vw, vh, ignoreSaved: ignoreSaved);

    setState(() {
      _frameW = c.cw;
      _frameH = c.ch + chromeH;
    });
    if (_windowMode == _WindowMode.normal) {
      await _syncWindowGeometry(
        center: center,
        orientation: c.isLandscape ? 'landscape' : 'portrait',
      );
    }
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

  ({double totalW, double totalH, List<Map<String, double>> rects}) _normalGeometry() {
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
    return (totalW: totalW, totalH: totalH, rects: rects);
  }

  Future<void> _syncWindowGeometry({bool center = false, String? orientation}) async {
    if (_windowMode != _WindowMode.normal) return;
    final g = _normalGeometry();
    try {
      await _winChannel.invokeMethod('setBounds', {
        'w': g.totalW.ceil(),
        'h': g.totalH.ceil(),
        'frameW': _frameW.ceil(),
        'frameH': _frameH.ceil(),
        'center': center,
        if (orientation != null) 'orientation': orientation,
      });
      await _winChannel.invokeMethod('setRegions', {
        'rects': g.rects,
        'radius': 0.0,
      });
    } catch (_) {}
  }

  Future<void> _onResizeStart(PhoneResizeEdge edge) async {
    if (_windowMode != _WindowMode.normal) return;
    final token = ++_resizeToken;
    try {
      final ctx = await _winChannel.invokeMapMethod<Object?, Object?>('getResizeContext');
      if (!mounted || token != _resizeToken || ctx == null || _windowMode != _WindowMode.normal) {
        return;
      }
      final scale = ((ctx['scale'] as num?)?.toDouble() ?? 1.0).clamp(0.5, 4.0);
      final streaming = _snap.streaming && _lastVideoW > 0 && _lastVideoH > 0;
      final swapped = _quarterTurns.isOdd;
      final dispW = swapped ? _lastVideoH : _lastVideoW;
      final dispH = swapped ? _lastVideoW : _lastVideoH;
      final aspect = streaming ? (dispW / math.max(1, dispH)) : 1.0;
      final pw = _panel != _SidePanel.none ? _panelWidth() : 0.0;
      final ph = _panel != _SidePanel.none ? _panelHeight() : 0.0;
      final toolbarExtra = _toolbarGap + FloatingToolbar.width + (pw > 0 ? (_popoverGap + pw) : 0.0);

      _resize = _ResizeSession(
        edge: edge,
        startCursorX: (ctx['cursorX'] as num?)?.toDouble() ?? 0.0,
        startCursorY: (ctx['cursorY'] as num?)?.toDouble() ?? 0.0,
        startWinX: (ctx['winX'] as num?)?.toDouble() ?? 0.0,
        startWinY: (ctx['winY'] as num?)?.toDouble() ?? 0.0,
        startFrameW: _frameW,
        startFrameH: _frameH,
        scale: scale,
        workLeft: (ctx['workLeft'] as num?)?.toDouble() ?? 0.0,
        workTop: (ctx['workTop'] as num?)?.toDouble() ?? 0.0,
        workRight: (ctx['workRight'] as num?)?.toDouble() ?? 1920.0,
        workBottom: (ctx['workBottom'] as num?)?.toDouble() ?? 1040.0,
        toolbarExtra: toolbarExtra,
        panelW: pw,
        panelH: ph,
        streaming: streaming,
        aspect: aspect,
      );
      _resizeBusy = false;
      _resizePending = false;
    } catch (_) {}
  }

  void _onResizeUpdate() {
    if (_resize == null) return;
    if (_resizeBusy) {
      _resizePending = true;
      return;
    }
    _drainResizeUpdate();
  }

  Future<void> _drainResizeUpdate() async {
    final s = _resize;
    if (s == null || _windowMode != _WindowMode.normal) return;
    _resizeBusy = true;
    do {
      _resizePending = false;
      try {
        final pos = await _winChannel.invokeMapMethod<Object?, Object?>('getCursorPos');
        if (!mounted || _resize != s || pos == null || _windowMode != _WindowMode.normal) {
          break;
        }
        final cx = (pos['x'] as num?)?.toDouble() ?? s.startCursorX;
        final cy = (pos['y'] as num?)?.toDouble() ?? s.startCursorY;
        final dx = (cx - s.startCursorX) / s.scale;
        final dy = (cy - s.startCursorY) / s.scale;

        final workW = (s.workRight - s.workLeft) / s.scale;
        final workH = (s.workBottom - s.workTop) / s.scale;
        final chromeH = PhoneFrame.headerHeight + PhoneFrame.navBarHeight;

        double newFrameW = s.startFrameW;
        double newFrameH = s.startFrameH;

        final dragsLeft = s.edge == PhoneResizeEdge.left ||
            s.edge == PhoneResizeEdge.topLeft ||
            s.edge == PhoneResizeEdge.bottomLeft;
        final dragsRight = s.edge == PhoneResizeEdge.right ||
            s.edge == PhoneResizeEdge.bottomRight;
        final dragsTop = s.edge == PhoneResizeEdge.top ||
            s.edge == PhoneResizeEdge.topLeft;
        final dragsBottom = s.edge == PhoneResizeEdge.bottom ||
            s.edge == PhoneResizeEdge.bottomLeft ||
            s.edge == PhoneResizeEdge.bottomRight;

        if (s.streaming) {
          final maxCw = math.max(220.0, workW - s.toolbarExtra);
          final maxCh = math.max(180.0, workH - chromeH);
          double minCw = 220.0;
          double minCh = 180.0;
          if (minCw / s.aspect < minCh) {
            minCw = minCh * s.aspect;
          } else {
            minCh = minCw / s.aspect;
          }
          double capCw = maxCw;
          double capCh = maxCh;
          if (capCw / s.aspect > capCh) {
            capCw = capCh * s.aspect;
          } else {
            capCh = capCw / s.aspect;
          }
          capCw = math.max(minCw, capCw);
          capCh = math.max(minCh, capCh);

          final startCw = s.startFrameW;
          final startCh = s.startFrameH - chromeH;
          final rawW = dragsLeft ? startCw - dx : (dragsRight ? startCw + dx : startCw);
          final rawH = dragsTop ? startCh - dy : (dragsBottom ? startCh + dy : startCh);

          double cw;
          if (s.edge == PhoneResizeEdge.left || s.edge == PhoneResizeEdge.right) {
            cw = rawW;
          } else if (s.edge == PhoneResizeEdge.top || s.edge == PhoneResizeEdge.bottom) {
            cw = rawH * s.aspect;
          } else {
            final dw = (rawW - startCw).abs() / s.aspect;
            final dh = (rawH - startCh).abs();
            cw = dw >= dh ? rawW : rawH * s.aspect;
          }
          cw = cw.clamp(minCw, capCw).roundToDouble();
          final ch = (cw / s.aspect).clamp(minCh, capCh).roundToDouble();
          newFrameW = cw;
          newFrameH = ch + chromeH;
        } else {
          final maxW = math.min(1600.0, math.max(380.0, workW - s.toolbarExtra));
          final maxH = math.min(1400.0, math.max(480.0, workH));
          final rawW = dragsLeft
              ? s.startFrameW - dx
              : (dragsRight ? s.startFrameW + dx : s.startFrameW);
          final rawH = dragsTop
              ? s.startFrameH - dy
              : (dragsBottom ? s.startFrameH + dy : s.startFrameH);
          newFrameW = rawW.clamp(380.0, maxW).roundToDouble();
          newFrameH = rawH.clamp(480.0, maxH).roundToDouble();
        }

        if ((newFrameW - _frameW).abs() < 0.5 && (newFrameH - _frameH).abs() < 0.5) {
          continue;
        }

        final startTotalW = s.startFrameW + s.toolbarExtra;
        final newTotalW = newFrameW + s.toolbarExtra;
        final newTotalH = math.max(newFrameH, s.panelH);
        final anchorRight = s.startWinX + startTotalW * s.scale;
        final anchorBottom = s.startWinY + s.startFrameH * s.scale;
        final winX = dragsLeft ? (anchorRight - newTotalW * s.scale).round() : s.startWinX.round();
        final winY = dragsTop ? (anchorBottom - newFrameH * s.scale).round() : s.startWinY.round();

        final toolbarX = newFrameW + _toolbarGap;
        final rects = <Map<String, double>>[
          {'x': 0, 'y': 0, 'w': newFrameW, 'h': newFrameH},
          {'x': toolbarX, 'y': 0, 'w': FloatingToolbar.width, 'h': newFrameH},
          if (s.panelW > 0)
            {
              'x': toolbarX + FloatingToolbar.width + _popoverGap,
              'y': 0,
              'w': s.panelW,
              'h': s.panelH,
            },
        ];

        setState(() {
          _frameW = newFrameW;
          _frameH = newFrameH;
        });
        await _winChannel.invokeMethod('setExactFrame', {
          'x': winX,
          'y': winY,
          'w': newTotalW.ceil(),
          'h': newTotalH.ceil(),
          'frameW': newFrameW.ceil(),
          'frameH': newFrameH.ceil(),
          'rects': rects,
          'radius': 0.0,
        });
      } catch (_) {
        break;
      }
    } while (_resizePending && mounted && _resize == s);
    _resizeBusy = false;
  }

  void _onResizeEnd() {
    _resizeToken++;
    final had = _resize != null;
    _resize = null;
    _resizePending = false;
    if (!had || _windowMode != _WindowMode.normal) return;

    final chromeH = PhoneFrame.headerHeight + PhoneFrame.navBarHeight;
    if (_snap.streaming && _lastVideoW > 0 && _lastVideoH > 0) {
      final longEdge = math.max(_frameW, _frameH - chromeH).round();
      _sessionLiveLong = longEdge.toDouble();
      if (_snap.rememberWindowSize) {
        _bridge?.setWindowLiveLong(longEdge);
      }
    } else if (_snap.rememberWindowSize) {
      _bridge?.setWindowIdleSize(_frameW.round(), _frameH.round());
    }
  }

  String _currentOrientationTag() {
    if (!_snap.streaming || _lastVideoW <= 0 || _lastVideoH <= 0) return 'idle';
    final swapped = _quarterTurns.isOdd;
    final dispW = swapped ? _lastVideoH : _lastVideoW;
    final dispH = swapped ? _lastVideoW : _lastVideoH;
    return dispW > dispH ? 'landscape' : 'portrait';
  }

  Future<void> _enterWindowMode(_WindowMode mode) async {
    try {
      final modeName = mode == _WindowMode.fullscreen ? 'fullscreen' : 'maximized';
      final res = await _winChannel.invokeMapMethod<Object?, Object?>(
        'setWindowMode',
        {'mode': modeName},
      );
      if (!mounted) return;
      final w = (res?['w'] as num?)?.toDouble() ?? _workW;
      final h = (res?['h'] as num?)?.toDouble() ?? _workH;
      setState(() {
        _windowMode = mode;
        _viewportW = w;
        _viewportH = h;
        if (mode == _WindowMode.fullscreen) {
          _panel = _SidePanel.none;
          _fsTopVisible = !_snap.streaming;
          _fsRightVisible = false;
        }
      });
      if (mode == _WindowMode.fullscreen) {
        _showToast(McastStrings.of(context).toastFullscreenHint);
      }
    } catch (_) {}
  }

  Future<void> _exitToNormalMode() async {
    final g = _normalGeometry();
    try {
      await _winChannel.invokeMethod('setWindowMode', {
        'mode': 'normal',
        'w': g.totalW.ceil(),
        'h': g.totalH.ceil(),
        'frameW': _frameW.ceil(),
        'frameH': _frameH.ceil(),
        'orientation': _currentOrientationTag(),
        'rects': g.rects,
        'radius': 0.0,
      });
    } catch (_) {}
    if (!mounted) return;
    _fsTopHideTimer?.cancel();
    _fsRightHideTimer?.cancel();
    setState(() {
      _windowMode = _WindowMode.normal;
      _fsTopVisible = false;
      _fsRightVisible = false;
    });
  }

  Future<void> _toggleMaximize() async {
    if (_windowMode == _WindowMode.maximized) {
      await _exitToNormalMode();
    } else {
      await _enterWindowMode(_WindowMode.maximized);
    }
  }

  Future<void> _toggleFullscreen() async {
    if (_windowMode == _WindowMode.fullscreen) {
      await _exitFullscreen();
    } else {
      _preFullscreenMode = _windowMode;
      await _enterWindowMode(_WindowMode.fullscreen);
    }
  }

  Future<void> _exitFullscreen() async {
    if (_windowMode != _WindowMode.fullscreen) return;
    if (_preFullscreenMode == _WindowMode.maximized) {
      await _enterWindowMode(_WindowMode.maximized);
    } else {
      await _exitToNormalMode();
    }
  }

  Future<void> _resetWindowSize() async {
    _layoutSeq++;
    _sessionLiveLong = null;
    _bridge?.resetWindowSize();

    final chromeH = PhoneFrame.headerHeight + PhoneFrame.navBarHeight;
    final String orient;
    if (_snap.streaming && _lastVideoW > 0 && _lastVideoH > 0) {
      final c = _calcLiveCanvasSize(_lastVideoW, _lastVideoH, ignoreSaved: true);
      setState(() {
        _frameW = c.cw;
        _frameH = c.ch + chromeH;
      });
      orient = c.isLandscape ? 'landscape' : 'portrait';
    } else {
      setState(() {
        _frameW = _idleFrameW;
        _frameH = _idleFrameH;
      });
      orient = 'idle';
    }

    if (_windowMode != _WindowMode.normal) {
      await _exitToNormalMode();
    } else {
      await _syncWindowGeometry(center: false, orientation: orient);
    }
    if (mounted) {
      _showToast(McastStrings.of(context).toastWindowSizeReset, kind: 'ok');
    }
  }

  void _showFsTop() {
    _fsTopHideTimer?.cancel();
    if (!_fsTopVisible) {
      setState(() => _fsTopVisible = true);
    }
  }

  void _scheduleHideFsTop() {
    _fsTopHideTimer?.cancel();
    if (!_snap.streaming) return;
    _fsTopHideTimer = Timer(const Duration(milliseconds: 900), () {
      if (mounted && _windowMode == _WindowMode.fullscreen && _snap.streaming) {
        setState(() => _fsTopVisible = false);
      }
    });
  }

  void _showFsRight() {
    _fsRightHideTimer?.cancel();
    if (!_fsRightVisible) {
      setState(() => _fsRightVisible = true);
    }
  }

  void _scheduleHideFsRight() {
    _fsRightHideTimer?.cancel();
    if (_panel != _SidePanel.none) return;
    _fsRightHideTimer = Timer(const Duration(milliseconds: 900), () {
      if (mounted &&
          _windowMode == _WindowMode.fullscreen &&
          _panel == _SidePanel.none) {
        setState(() => _fsRightVisible = false);
      }
    });
  }

  void _setFileOnly(bool on) {
    final t = McastStrings.of(context);
    _bridge?.setFileOnly(on);
    _showToast(on ? t.toastModeFileOnly : t.toastModeCast);
  }

  void _togglePanel(_SidePanel target) {
    setState(() => _panel = _panel == target ? _SidePanel.none : target);
    if (_windowMode == _WindowMode.normal) {
      _syncWindowGeometry();
    } else if (_windowMode == _WindowMode.fullscreen && _panel == _SidePanel.none) {
      _scheduleHideFsRight();
    }
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onGlobalKey);
    _toastTimer?.cancel();
    _fsTopHideTimer?.cancel();
    _fsRightHideTimer?.cancel();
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
          onSetRememberWindowSize: (on) {
            _bridge?.setRememberWindowSize(on);
            if (on) {
              final chromeH = PhoneFrame.headerHeight + PhoneFrame.navBarHeight;
              if (_snap.streaming && _lastVideoW > 0 && _lastVideoH > 0) {
                if (_sessionLiveLong != null) {
                  _bridge?.setWindowLiveLong(_sessionLiveLong!.round());
                } else {
                  final longEdge = math.max(_frameW, _frameH - chromeH).round();
                  _bridge?.setWindowLiveLong(longEdge);
                }
              } else if ((_frameW - _idleFrameW).abs() > 1 ||
                  (_frameH - _idleFrameH).abs() > 1) {
                _bridge?.setWindowIdleSize(_frameW.round(), _frameH.round());
              }
            }
          },
          onSetThemeMode: (m) => _bridge?.setThemeMode(m),
          onSetThemeStyle: (s) => _bridge?.setThemeStyle(s),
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
          getSystemProxy: _getSystemProxy,
          onUpdateFound: (res) => setState(() => _pendingUpdate = res),
        );
      case _SidePanel.none:
        popoverChild = const SizedBox.shrink(key: ValueKey('none'));
    }

    final switcher = AnimatedSwitcher(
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
    );

    if (_windowMode == _WindowMode.fullscreen) {
      final t = McastStrings.of(context);
      final p = McastColors.of(context);
      final showTop = _fsTopVisible || !_snap.streaming;
      final showRight = _fsRightVisible || _panel != _SidePanel.none;
      return Scaffold(
        backgroundColor: Colors.black,
        body: Stack(
          children: [
            Positioned.fill(
              child: PhoneFrame(
                snapshot: _snap,
                textureId: _textureId,
                width: _viewportW,
                height: _viewportH,
                quarterTurns: _quarterTurns,
                isFullscreen: true,
                onStartDrag: () {},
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
            // Top hover trigger strip
            Positioned(
              left: 0,
              right: 0,
              top: 0,
              height: 12,
              child: MouseRegion(onEnter: (_) => _showFsTop()),
            ),
            if (showTop)
              Positioned(
                top: 12,
                left: 0,
                right: 0,
                child: Center(
                  child: MouseRegion(
                    onEnter: (_) => _showFsTop(),
                    onExit: (_) => _scheduleHideFsTop(),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                      decoration: BoxDecoration(
                        color: p.surface,
                        borderRadius: BorderRadius.circular(McastRadius.sm),
                        border: Border.all(color: p.borderStrong, width: 1),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const McastLogo(size: 16, variant: McastLogoVariant.pc),
                          const SizedBox(width: 6),
                          Text(
                            'MCAST',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 1.2,
                              color: p.ink,
                            ),
                          ),
                          if (_snap.streaming) ...[
                            const SizedBox(width: 10),
                            Text(
                              '${_snap.fps.round()} fps · ${_snap.rttMs.toStringAsFixed(0)} ms · ${_snap.mbps.toStringAsFixed(1)} Mbps',
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w600,
                                color: p.textSecondary,
                                fontFamily: 'monospace',
                              ),
                            ),
                            if (_snap.controlEnabled) ...[
                              const SizedBox(width: 10),
                              Container(width: 1, height: 14, color: p.border),
                              const SizedBox(width: 6),
                              _FsBarButton(
                                icon: _snap.swapNavKeys ? 'application-menu' : 'return',
                                tooltip: _snap.swapNavKeys ? t.recents : t.back,
                                onTap: () => _bridge?.sendControl(McastCtl.action(
                                  _snap.swapNavKeys ? McastCtl.recents : McastCtl.back,
                                )),
                              ),
                              _FsBarButton(
                                icon: 'home',
                                tooltip: t.home,
                                onTap: () => _bridge?.sendControl(McastCtl.action(McastCtl.home)),
                              ),
                              _FsBarButton(
                                icon: _snap.swapNavKeys ? 'return' : 'application-menu',
                                tooltip: _snap.swapNavKeys ? t.back : t.recents,
                                onTap: () => _bridge?.sendControl(McastCtl.action(
                                  _snap.swapNavKeys ? McastCtl.back : McastCtl.recents,
                                )),
                              ),
                            ],
                          ],
                          const SizedBox(width: 10),
                          MouseRegion(
                            cursor: SystemMouseCursors.click,
                            child: TactilePress(
                              scale: 0.94,
                              onTap: _exitFullscreen,
                              child: Container(
                                key: const ValueKey('pc-fs-exit-btn'),
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                decoration: BoxDecoration(
                                  color: p.deepOcean,
                                  borderRadius: BorderRadius.circular(McastRadius.sm),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    IconParkIcon('fullscreen-exit', size: 12, color: p.onAction),
                                    const SizedBox(width: 4),
                                    Text(
                                      t.exitFullscreen,
                                      style: TextStyle(
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.w700,
                                        color: p.onAction,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            // Right hover trigger strip
            Positioned(
              right: 0,
              top: 0,
              bottom: 0,
              width: 12,
              child: MouseRegion(onEnter: (_) => _showFsRight()),
            ),
            if (showRight)
              Positioned(
                right: 0,
                top: 0,
                child: MouseRegion(
                  onEnter: (_) => _showFsRight(),
                  onExit: (_) => _scheduleHideFsRight(),
                  child: FloatingToolbar(
                    snapshot: _snap,
                    height: _viewportH,
                    infoOpen: _panel == _SidePanel.info,
                    settingsOpen: _panel == _SidePanel.settings,
                    filesOpen: _panel == _SidePanel.files,
                    aboutOpen: _panel == _SidePanel.about,
                    isFullscreen: true,
                    docked: true,
                    onToggleAudio: () => _bridge?.toggleOption(McastOpt.audio),
                    onPullClipboard: _pullClipboardWithToast,
                    onToggleFiles: () => _togglePanel(_SidePanel.files),
                    onRotateLeft: () => _rotateBy(-1),
                    onRotateRight: () => _rotateBy(1),
                    onToggleFullscreen: _toggleFullscreen,
                    onResetWindowSize: _resetWindowSize,
                    onTogglePin: () {
                      final next = !_snap.alwaysOnTop;
                      _bridge?.setAlwaysOnTop(next);
                      _showToast(next ? t.toastPinned : t.toastUnpinned);
                    },
                    onToggleInfo: () => _togglePanel(_SidePanel.info),
                    onToggleSettings: () => _togglePanel(_SidePanel.settings),
                    onToggleAbout: () => _togglePanel(_SidePanel.about),
                    onDisconnect: () => _bridge?.disconnect(),
                  ),
                ),
              ),
            if (_panel != _SidePanel.none)
              Positioned(
                right: FloatingToolbar.width + 10,
                top: 16,
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxHeight: math.max(200.0, _viewportH - 32.0),
                  ),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.topRight,
                    child: switcher,
                  ),
                ),
              ),
            if (_pendingUpdate != null) _buildUpdateOverlay(_viewportW, _viewportH),
          ],
        ),
      );
    }

    if (_windowMode == _WindowMode.maximized) {
      final t = McastStrings.of(context);
      final frameW = math.max(200.0, _viewportW - FloatingToolbar.width);
      return Scaffold(
        backgroundColor: Colors.black,
        body: Stack(
          children: [
            Positioned(
              left: 0,
              top: 0,
              child: PhoneFrame(
                snapshot: _snap,
                textureId: _textureId,
                width: frameW,
                height: _viewportH,
                quarterTurns: _quarterTurns,
                isMaximized: true,
                onToggleMaximize: _toggleMaximize,
                onStartDrag: () {},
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
              right: 0,
              top: 0,
              child: FloatingToolbar(
                snapshot: _snap,
                height: _viewportH,
                infoOpen: _panel == _SidePanel.info,
                settingsOpen: _panel == _SidePanel.settings,
                filesOpen: _panel == _SidePanel.files,
                aboutOpen: _panel == _SidePanel.about,
                docked: true,
                onToggleAudio: () => _bridge?.toggleOption(McastOpt.audio),
                onPullClipboard: _pullClipboardWithToast,
                onToggleFiles: () => _togglePanel(_SidePanel.files),
                onRotateLeft: () => _rotateBy(-1),
                onRotateRight: () => _rotateBy(1),
                onToggleFullscreen: _toggleFullscreen,
                onResetWindowSize: _resetWindowSize,
                onTogglePin: () {
                  final next = !_snap.alwaysOnTop;
                  _bridge?.setAlwaysOnTop(next);
                  _showToast(next ? t.toastPinned : t.toastUnpinned);
                },
                onToggleInfo: () => _togglePanel(_SidePanel.info),
                onToggleSettings: () => _togglePanel(_SidePanel.settings),
                onToggleAbout: () => _togglePanel(_SidePanel.about),
                onDisconnect: () => _bridge?.disconnect(),
              ),
            ),
            if (_panel != _SidePanel.none)
              Positioned(
                right: FloatingToolbar.width + 8,
                top: PhoneFrame.headerHeight + 8,
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxHeight: math.max(200.0, _viewportH - PhoneFrame.headerHeight - 16.0),
                  ),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.topRight,
                    child: switcher,
                  ),
                ),
              ),
            if (_pendingUpdate != null) _buildUpdateOverlay(frameW, _viewportH),
          ],
        ),
      );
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
              onToggleMaximize: _toggleMaximize,
              onResizeStart: _onResizeStart,
              onResizeUpdate: _onResizeUpdate,
              onResizeEnd: _onResizeEnd,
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
              onToggleFullscreen: _toggleFullscreen,
              onResetWindowSize: _resetWindowSize,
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
            child: switcher,
          ),
          if (_pendingUpdate != null) _buildUpdateOverlay(_frameW, _frameH),
        ],
      ),
    );
  }
}

class _FsBarButton extends StatefulWidget {
  const _FsBarButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  final String icon;
  final String tooltip;
  final VoidCallback onTap;

  @override
  State<_FsBarButton> createState() => _FsBarButtonState();
}

class _FsBarButtonState extends State<_FsBarButton> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final p = McastColors.of(context);
    return Tooltip(
      message: widget.tooltip,
      child: MouseRegion(
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        cursor: SystemMouseCursors.click,
        child: TactilePress(
          scale: 0.9,
          onTap: widget.onTap,
          child: Container(
            width: 24,
            height: 22,
            margin: const EdgeInsets.symmetric(horizontal: 1),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: _hover ? p.surfaceHover : Colors.transparent,
              borderRadius: BorderRadius.circular(McastRadius.sm),
            ),
            child: IconParkIcon(widget.icon, size: 13, color: p.ink),
          ),
        ),
      ),
    );
  }
}
