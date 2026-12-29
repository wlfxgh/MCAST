import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mcast_shared/mcast_shared.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.dark,
      systemNavigationBarColor: McastColors.bg,
      systemNavigationBarIconBrightness: Brightness.dark,
    ),
  );
  runApp(const McastMobileApp());
}

class McastMobileApp extends StatelessWidget {
  const McastMobileApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'MCAST',
      debugShowCheckedModeBanner: false,
      theme: mcastTheme(),
      home: const MobileHomePage(),
    );
  }
}

class _MobileState {
  const _MobileState({
    this.state = 0,
    this.status = '未连接',
    this.stats = '',
    this.controlEnabled = false,
    this.audioGranted = false,
    this.pairIdShort = '',
    this.fileStatus = '',
  });

  final int state;
  final String status;
  final String stats;
  final bool controlEnabled;
  final bool audioGranted;
  final String pairIdShort;
  final String fileStatus;

  bool get isIdle => state == 0;
  bool get isLinking => state == 1;
  bool get needsCode => state == 2;
  bool get isReady => state == 3;
  bool get isCasting => state == 4;

  factory _MobileState.fromMap(Map<Object?, Object?> map) {
    return _MobileState(
      state: (map['state'] as int?) ?? 0,
      status: (map['status'] as String?) ?? '未连接',
      stats: (map['stats'] as String?) ?? '',
      controlEnabled: (map['controlEnabled'] as bool?) ?? false,
      audioGranted: (map['audioGranted'] as bool?) ?? false,
      pairIdShort: (map['pairIdShort'] as String?) ?? '',
      fileStatus: (map['fileStatus'] as String?) ?? '',
    );
  }
}

class MobileHomePage extends StatefulWidget {
  const MobileHomePage({super.key});

  @override
  State<MobileHomePage> createState() => _MobileHomePageState();
}

class _MobileHomePageState extends State<MobileHomePage> {
  static const _method = MethodChannel('mcast/mobile');
  static const _events = EventChannel('mcast/mobile_events');

  String _code = '';
  StreamSubscription<dynamic>? _sub;
  _MobileState _state = const _MobileState();

  @override
  void initState() {
    super.initState();
    _loadInitial();
    _sub = _events.receiveBroadcastStream().listen((event) {
      if (event is Map) {
        _applyState(_MobileState.fromMap(event));
      }
    });
  }

  void _applyState(_MobileState next) {
    if (!mounted) return;
    setState(() {
      _state = next;
      if (!next.needsCode && _code.isNotEmpty) {
        _code = '';
      }
    });
  }

  Future<void> _loadInitial() async {
    try {
      final res = await _method.invokeMapMethod<Object?, Object?>('getState');
      if (res != null) {
        _applyState(_MobileState.fromMap(res));
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  void _appendDigit(String digit) {
    if (!_state.needsCode || _code.length >= 6) return;
    HapticFeedback.selectionClick();
    setState(() => _code += digit);
  }

  void _backspace() {
    if (_code.isEmpty) return;
    HapticFeedback.selectionClick();
    setState(() => _code = _code.substring(0, _code.length - 1));
  }

  void _clearCode() {
    if (_code.isEmpty) return;
    HapticFeedback.selectionClick();
    setState(() => _code = '');
  }

  Future<void> _submitPairCode() async {
    if (_code.length != 6) return;
    final code = _code;
    setState(() => _code = '');
    await _method.invokeMethod('submitPairCode', {'code': code});
  }

  Future<void> _cancelPairing() async {
    setState(() => _code = '');
    await _method.invokeMethod('disconnect');
  }

  Future<void> _primaryAction() async {
    if (_state.isIdle) {
      await _method.invokeMethod('connect');
    } else if (_state.needsCode) {
      await _submitPairCode();
    } else if (_state.isReady) {
      await _method.invokeMethod('startCapture');
    } else {
      await _method.invokeMethod('disconnect');
    }
  }

  Future<void> _forgetPeers() async {
    await _method.invokeMethod('forgetPeers');
    await _loadInitial();
  }

  void _showAboutDialog() {
    showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.symmetric(horizontal: 28),
        child: Container(
          decoration: BoxDecoration(
            color: McastColors.surface,
            borderRadius: BorderRadius.zero,
            border: Border.all(color: McastColors.borderStrong, width: 1.2),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const FacetAccentStrip(height: 4),
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        const McastLogo(size: 36, variant: McastLogoVariant.mobile),
                        const SizedBox(width: 12),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              McastMeta.appName,
                              style: TextStyle(
                                fontSize: 20,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 1.6,
                                color: McastColors.ink,
                                height: 1.05,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                              decoration: BoxDecoration(
                                color: McastColors.deepOcean,
                                borderRadius: BorderRadius.circular(2),
                              ),
                              child: const Text(
                                'v${McastMeta.version}',
                                style: TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w700,
                                  color: Colors.white,
                                  fontFamily: 'monospace',
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    TactilePress(
                      scale: 0.96,
                      onTap: () => _method.invokeMethod(
                        'openUrl',
                        {'url': McastMeta.releasesUrl},
                      ),
                      child: const ChamferPanel(
                        key: ValueKey('mobile-open-releases'),
                        height: 46,
                        cut: 10,
                        fillColor: McastColors.deepOcean,
                        borderColor: McastColors.ink,
                        borderWidth: 1.1,
                        spliceColor: McastColors.signalBlue,
                        spliceWidth: 26,
                        child: Text(
                          '前往发布页',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.8,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    TactilePress(
                      scale: 0.96,
                      onTap: () => Navigator.of(ctx).pop(),
                      child: Container(
                        height: 40,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: McastColors.surface,
                          borderRadius: BorderRadius.circular(McastRadius.sm),
                          border: Border.all(color: McastColors.borderStrong, width: 1),
                        ),
                        child: const Text(
                          '关闭',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: McastColors.ink,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _primaryLabel() {
    if (_state.isIdle) return '连接电脑';
    if (_state.needsCode) return '验证配对';
    if (_state.isReady) return '开始投屏';
    return '断开连接';
  }

  Color _accentPigment() {
    if (_state.isCasting) return McastColors.ok;
    if (_state.needsCode) return McastColors.warn;
    return McastColors.deepOcean;
  }

  Color _stripeColor() {
    if (_state.isCasting) return McastColors.ok;
    if (_state.needsCode) return McastColors.warn;
    if (_state.isReady || _state.isLinking) return McastColors.deepOcean;
    return McastColors.steelMid;
  }

  String _statusLabel() {
    if (_state.isCasting) return '投屏中';
    if (_state.isReady) return '待录屏';
    if (_state.needsCode) return '待配对';
    if (_state.isLinking) return '连接中';
    return '未连接';
  }

  ({Color fill, Color splice, String icon}) _actionStyle() {
    if (_state.isIdle) {
      return (fill: McastColors.ink, splice: McastColors.signalBlue, icon: 'cast-link');
    }
    if (_state.isReady || _state.needsCode) {
      return (
        fill: McastColors.deepOcean,
        splice: McastColors.signalBlue,
        icon: _state.needsCode ? 'protect' : 'phone',
      );
    }
    return (fill: McastColors.danger, splice: McastColors.ink, icon: 'power');
  }

  Widget _buildUpperStage(EdgeInsets pad, Color pigment, Color stripe) {
    return Stack(
      fit: StackFit.expand,
      children: [
        WhitepaperFacetCover(
          accentColor: pigment,
          compact: true,
          activeScan: true,
          pulseDuration: (_state.isLinking || _state.isCasting)
              ? const Duration(milliseconds: 1400)
              : const Duration(milliseconds: 3000),
          safePadding: pad,
        ),
        // Top-left masthead & live status badge
        Positioned(
          left: 26,
          top: pad.top + 20,
          right: 20,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  McastLogo(size: 28, variant: McastLogoVariant.mobile),
                  SizedBox(width: 10),
                  Text(
                    'MCAST',
                    style: TextStyle(
                      fontSize: 30,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 2.0,
                      color: McastColors.ink,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Container(
                decoration: BoxDecoration(
                  color: McastColors.surface,
                  borderRadius: BorderRadius.circular(McastRadius.sm),
                  border: Border.all(color: McastColors.borderStrong, width: 1),
                ),
                clipBehavior: Clip.antiAlias,
                child: IntrinsicHeight(
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 180),
                        width: 3.5,
                        color: stripe,
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 4.5),
                        child: AnimatedSwitcher(
                          duration: const Duration(milliseconds: 180),
                          child: Text(
                            _statusLabel(),
                            key: ValueKey(_statusLabel()),
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: McastColors.ink,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),

        // Bottom live status / telemetry overlay docked cleanly above the divider
        if (!_state.isIdle || _state.stats.isNotEmpty)
          Positioned(
            left: 26,
            right: 20,
            bottom: 16,
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 200),
              child: Container(
                key: ValueKey('${_state.state}-${_state.status}'),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                decoration: BoxDecoration(
                  color: McastColors.surface,
                  borderRadius: BorderRadius.circular(McastRadius.sm),
                  border: Border.all(color: McastColors.borderStrong, width: 1),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (!_state.isIdle)
                      Text(
                        _state.status,
                        style: const TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w700,
                          color: McastColors.ink,
                        ),
                      ),
                    if (_state.stats.isNotEmpty) ...[
                      if (!_state.isIdle) const SizedBox(height: 5),
                      Text(
                        _state.stats,
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: McastColors.textSecondary,
                          fontFamily: 'monospace',
                          height: 1.35,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildControlDeck(double width) {
    final action = _actionStyle();
    final canClearPair = _state.pairIdShort.isNotEmpty && _state.isIdle;
    final narrow = width < 340;

    return SafeArea(
      top: false,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 540),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Primary chamfered button band
              Container(
                color: McastColors.surface,
                padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TactilePress(
                      scale: 0.97,
                      onTap: _primaryAction,
                      child: ChamferPanel(
                        height: 68,
                        cut: 14,
                        fillColor: action.fill,
                        borderColor: McastColors.ink,
                        borderWidth: 1.2,
                        spliceColor: action.splice,
                        spliceWidth: 34,
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            IconParkIcon(action.icon, size: 22, color: Colors.white),
                            const SizedBox(width: 10),
                            Text(
                              _primaryLabel(),
                              style: const TextStyle(
                                fontSize: 17.5,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 1.2,
                                color: Colors.white,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              Container(height: 1, color: McastColors.border),

              // Open, directly visible device & permission controls docked to bottom edge
              Container(
                color: McastColors.bg,
                padding: const EdgeInsets.fromLTRB(18, 14, 18, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Container(width: 8, height: 4, color: McastColors.ink),
                        const SizedBox(width: 7),
                        const Text(
                          '设备与权限',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.6,
                            color: McastColors.textSecondary,
                          ),
                        ),
                        const Spacer(),
                        TactilePress(
                          scale: 0.94,
                          onTap: _showAboutDialog,
                          child: Container(
                            key: const ValueKey('mobile-about-btn'),
                            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                            decoration: BoxDecoration(
                              color: McastColors.surface,
                              borderRadius: BorderRadius.circular(McastRadius.sm),
                              border: Border.all(color: McastColors.borderStrong, width: 1),
                            ),
                            child: const Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                IconParkIcon('about', size: 13, color: McastColors.ink),
                                SizedBox(width: 5),
                                Text(
                                  '关于',
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w700,
                                    color: McastColors.ink,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 11),
                    if (narrow) ...[
                      _SettingTile(
                        icon: 'setting-two',
                        title: '无障碍操控',
                        status: _state.controlEnabled ? '已开启' : '点击开启',
                        ok: _state.controlEnabled,
                        onTap: () => _method.invokeMethod('openAccessibilitySettings'),
                      ),
                      const SizedBox(height: 10),
                      _SettingTile(
                        icon: 'volume-notice',
                        title: '系统声音',
                        status: _state.audioGranted ? '已授权' : '点击授权',
                        ok: _state.audioGranted,
                        onTap: () => _method.invokeMethod('requestAudioPermission'),
                      ),
                    ] else
                      Row(
                        children: [
                          Expanded(
                            child: _SettingTile(
                              icon: 'setting-two',
                              title: '无障碍操控',
                              status: _state.controlEnabled ? '已开启' : '点击开启',
                              ok: _state.controlEnabled,
                              onTap: () => _method.invokeMethod('openAccessibilitySettings'),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: _SettingTile(
                              icon: 'volume-notice',
                              title: '系统声音',
                              status: _state.audioGranted ? '已授权' : '点击授权',
                              ok: _state.audioGranted,
                              onTap: () => _method.invokeMethod('requestAudioPermission'),
                            ),
                          ),
                        ],
                      ),
                    const SizedBox(height: 10),
                    if (_state.isReady || _state.isCasting) ...[
                      TactilePress(
                        scale: 0.97,
                        onTap: () => _method.invokeMethod('pickAndSendFile'),
                        child: Container(
                          height: 60,
                          decoration: BoxDecoration(
                            color: McastColors.surface,
                            borderRadius: BorderRadius.circular(McastRadius.sm),
                            border: Border.all(color: McastColors.borderStrong, width: 1),
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: Row(
                            children: [
                              Container(width: 4, color: McastColors.deepOcean),
                              const SizedBox(width: 12),
                              const IconParkIcon('file-transfer', size: 20, color: McastColors.ink),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const Text(
                                      '发送文件到电脑',
                                      style: TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w700,
                                        color: McastColors.ink,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      _state.fileStatus.isNotEmpty
                                          ? _state.fileStatus
                                          : '接收文件自动保存至 Download/MCAST',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 11.5,
                                        color: McastColors.textSecondary,
                                        fontWeight: FontWeight.w500,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 10),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                    ],
                    Container(
                      height: 60,
                      decoration: BoxDecoration(
                        color: McastColors.surface,
                        borderRadius: BorderRadius.circular(McastRadius.sm),
                        border: Border.all(color: McastColors.borderStrong, width: 1),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: Row(
                        children: [
                          AnimatedContainer(
                            duration: const Duration(milliseconds: 180),
                            width: 4,
                            color: _state.pairIdShort.isNotEmpty
                                ? McastColors.ok
                                : McastColors.steelMid,
                          ),
                          Expanded(
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 12),
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text(
                                    '已配对电脑',
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: McastColors.textMuted,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    _state.pairIdShort.isNotEmpty ? _state.pairIdShort : '尚未配对',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w700,
                                      color: _state.pairIdShort.isNotEmpty
                                          ? McastColors.ink
                                          : McastColors.textSecondary,
                                      fontFamily: _state.pairIdShort.isNotEmpty ? 'monospace' : null,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.only(right: 10),
                            child: TactilePress(
                              scale: 0.94,
                              enabled: canClearPair,
                              onTap: _forgetPeers,
                              child: AnimatedContainer(
                                duration: const Duration(milliseconds: 140),
                                height: 38,
                                padding: const EdgeInsets.symmetric(horizontal: 14),
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  color: canClearPair
                                      ? McastColors.danger
                                      : McastColors.surfaceSubtle,
                                  borderRadius: BorderRadius.circular(McastRadius.sm),
                                  border: Border.all(
                                    color: canClearPair ? McastColors.danger : McastColors.border,
                                    width: 1,
                                  ),
                                ),
                                child: Text(
                                  '清除配对',
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w700,
                                    color: canClearPair ? Colors.white : McastColors.textMuted,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPairingDeck(double width) {
    final slotGap = width < 340 ? 6.0 : 8.0;
    final ready = _code.length == 6;

    Widget digitRow(List<String> digits) {
      return Row(
        children: [
          for (int i = 0; i < digits.length; i++) ...[
            if (i > 0) const SizedBox(width: 8),
            Expanded(
              child: _KeypadButton(
                key: ValueKey('keypad-${digits[i]}'),
                label: digits[i],
                onTap: () => _appendDigit(digits[i]),
              ),
            ),
          ],
        ],
      );
    }

    return SafeArea(
      top: false,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 540),
          child: Container(
            color: McastColors.surface,
            padding: const EdgeInsets.fromLTRB(18, 14, 18, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Container(width: 8, height: 4, color: McastColors.warn),
                    const SizedBox(width: 7),
                    const Text(
                      '输入 6 位配对码',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.6,
                        color: McastColors.textSecondary,
                      ),
                    ),
                    const Spacer(),
                    Text(
                      '${_code.length}/6',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        fontFamily: 'monospace',
                        color: ready ? McastColors.deepOcean : McastColors.textMuted,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    for (int i = 0; i < 6; i++) ...[
                      if (i > 0) SizedBox(width: slotGap),
                      Expanded(
                        child: AnimatedContainer(
                          key: ValueKey('pair-slot-$i'),
                          duration: const Duration(milliseconds: 120),
                          height: 52,
                          decoration: BoxDecoration(
                            color: i < _code.length ? McastColors.bg : McastColors.surface,
                            borderRadius: BorderRadius.circular(McastRadius.sm),
                            border: i == _code.length
                                ? Border.all(color: McastColors.deepOcean, width: 2)
                                : Border.all(
                                    color: i < _code.length ? McastColors.ink : McastColors.border,
                                    width: 1.2,
                                  ),
                          ),
                          child: Stack(
                            alignment: Alignment.center,
                            children: [
                              Text(
                                i < _code.length ? _code[i] : '',
                                style: const TextStyle(
                                  fontSize: 24,
                                  fontWeight: FontWeight.w800,
                                  color: McastColors.ink,
                                  fontFamily: 'monospace',
                                ),
                              ),
                              if (i == _code.length)
                                Positioned(
                                  bottom: 8,
                                  child: Container(
                                    width: 16,
                                    height: 2.5,
                                    color: McastColors.deepOcean,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 12),
                Column(
                  children: [
                    digitRow(const ['1', '2', '3']),
                    const SizedBox(height: 8),
                    digitRow(const ['4', '5', '6']),
                    const SizedBox(height: 8),
                    digitRow(const ['7', '8', '9']),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: _KeypadButton(
                            key: const ValueKey('keypad-clear'),
                            label: '清空',
                            secondary: true,
                            enabled: _code.isNotEmpty,
                            onTap: _clearCode,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _KeypadButton(
                            key: const ValueKey('keypad-0'),
                            label: '0',
                            onTap: () => _appendDigit('0'),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _KeypadButton(
                            key: const ValueKey('keypad-backspace'),
                            icon: Icons.backspace_outlined,
                            secondary: true,
                            enabled: _code.isNotEmpty,
                            onTap: _backspace,
                            onLongPress: _clearCode,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    TactilePress(
                      scale: 0.96,
                      onTap: _cancelPairing,
                      child: Container(
                        key: const ValueKey('pair-cancel'),
                        width: 88,
                        height: 54,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: McastColors.surface,
                          borderRadius: BorderRadius.circular(McastRadius.sm),
                          border: Border.all(color: McastColors.borderStrong, width: 1.2),
                        ),
                        child: const Text(
                          '取消',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: McastColors.ink,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TactilePress(
                        scale: 0.97,
                        enabled: ready,
                        onTap: _submitPairCode,
                        child: ChamferPanel(
                          key: const ValueKey('pair-submit'),
                          height: 54,
                          cut: 12,
                          fillColor: ready ? McastColors.deepOcean : McastColors.steelMid,
                          borderColor: ready ? McastColors.ink : McastColors.borderStrong,
                          borderWidth: 1.2,
                          spliceColor: ready ? McastColors.signalBlue : McastColors.steelDark,
                          spliceWidth: 30,
                          child: const Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              IconParkIcon('protect', size: 20, color: Colors.white),
                              SizedBox(width: 8),
                              Text(
                                '验证配对',
                                style: TextStyle(
                                  fontSize: 16.5,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: 1.0,
                                  color: Colors.white,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final pigment = _accentPigment();
    final stripe = _stripeColor();
    final pad = MediaQuery.paddingOf(context);

    return Scaffold(
      backgroundColor: McastColors.bg,
      body: LayoutBuilder(
        builder: (context, constraints) {
          final minStageHeight = (pad.top + 190.0).clamp(210.0, 260.0);
          return CustomScrollView(
            physics: const ClampingScrollPhysics(),
            slivers: [
              SliverFillRemaining(
                hasScrollBody: false,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      child: ConstrainedBox(
                        constraints: BoxConstraints(minHeight: minStageHeight),
                        child: _buildUpperStage(pad, pigment, stripe),
                      ),
                    ),
                    Container(height: 1, color: McastColors.borderStrong),
                    if (_state.needsCode)
                      _buildPairingDeck(constraints.maxWidth)
                    else
                      _buildControlDeck(constraints.maxWidth),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _KeypadButton extends StatefulWidget {
  const _KeypadButton({
    super.key,
    this.label,
    this.icon,
    this.secondary = false,
    this.enabled = true,
    required this.onTap,
    this.onLongPress,
  });

  final String? label;
  final IconData? icon;
  final bool secondary;
  final bool enabled;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  @override
  State<_KeypadButton> createState() => _KeypadButtonState();
}

class _KeypadButtonState extends State<_KeypadButton> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final active = widget.enabled;
    final fg = widget.secondary
        ? (active ? McastColors.ink : McastColors.textMuted)
        : McastColors.ink;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: active ? (_) => setState(() => _down = true) : null,
      onTapUp: active ? (_) => setState(() => _down = false) : null,
      onTapCancel: active ? () => setState(() => _down = false) : null,
      onTap: active ? widget.onTap : null,
      onLongPress: active ? widget.onLongPress : null,
      child: AnimatedScale(
        scale: _down ? 0.95 : 1.0,
        duration: const Duration(milliseconds: 90),
        curve: Curves.easeOutCubic,
        child: Container(
          height: 48,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: widget.secondary ? McastColors.surfaceSubtle : McastColors.bg,
            borderRadius: BorderRadius.circular(McastRadius.sm),
            border: widget.secondary
                ? Border.all(
                    color: active ? McastColors.borderStrong : McastColors.border,
                    width: 1,
                  )
                : Border.all(color: McastColors.borderStrong, width: 1.1),
          ),
          child: widget.icon != null
              ? Icon(widget.icon, size: 20, color: fg)
              : Text(
                  widget.label ?? '',
                  style: TextStyle(
                    fontSize: widget.secondary ? 13.5 : 21,
                    fontWeight: widget.secondary ? FontWeight.w700 : FontWeight.w800,
                    fontFamily: widget.secondary ? null : 'monospace',
                    color: fg,
                  ),
                ),
        ),
      ),
    );
  }
}

class _SettingTile extends StatelessWidget {
  const _SettingTile({
    required this.icon,
    required this.title,
    required this.status,
    required this.ok,
    required this.onTap,
  });

  final String icon;
  final String title;
  final String status;
  final bool ok;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return TactilePress(
      scale: 0.97,
      onTap: onTap,
      child: Container(
        height: 68,
        decoration: BoxDecoration(
          color: McastColors.surface,
          borderRadius: BorderRadius.circular(McastRadius.sm),
          border: Border.all(color: McastColors.borderStrong, width: 1),
        ),
        clipBehavior: Clip.antiAlias,
        child: Row(
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              width: 4,
              color: ok ? McastColors.ok : McastColors.warn,
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 11),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        IconParkIcon(
                          icon,
                          size: 18,
                          color: ok ? McastColors.ok : McastColors.ink,
                        ),
                        const SizedBox(width: 7),
                        Expanded(
                          child: Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: McastColors.ink,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 5),
                    Text(
                      status,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: ok ? McastColors.ok : McastColors.warn,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
