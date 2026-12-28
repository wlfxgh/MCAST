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
  });

  final int state;
  final String status;
  final String stats;
  final bool controlEnabled;
  final bool audioGranted;
  final String pairIdShort;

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

  final _codeCtrl = TextEditingController();
  StreamSubscription<dynamic>? _sub;
  _MobileState _state = const _MobileState();

  @override
  void initState() {
    super.initState();
    _loadInitial();
    _sub = _events.receiveBroadcastStream().listen((event) {
      if (event is Map && mounted) {
        setState(() => _state = _MobileState.fromMap(event));
      }
    });
  }

  Future<void> _loadInitial() async {
    try {
      final res = await _method.invokeMapMethod<Object?, Object?>('getState');
      if (res != null && mounted) {
        setState(() => _state = _MobileState.fromMap(res));
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    _sub?.cancel();
    _codeCtrl.dispose();
    super.dispose();
  }

  Future<void> _primaryAction() async {
    if (_state.isIdle) {
      await _method.invokeMethod('connect');
    } else if (_state.needsCode) {
      final code = _codeCtrl.text.trim();
      if (code.length != 6) return;
      await _method.invokeMethod('submitPairCode', {'code': code});
      _codeCtrl.clear();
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
              // Primary chamfered button & pairing input band
              Container(
                color: McastColors.surface,
                padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    AnimatedSwitcher(
                      duration: const Duration(milliseconds: 200),
                      child: _state.needsCode
                          ? Padding(
                              key: const ValueKey('pair-input'),
                              padding: const EdgeInsets.only(bottom: 12),
                              child: TextField(
                                controller: _codeCtrl,
                                keyboardType: TextInputType.number,
                                maxLength: 6,
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  fontSize: 24,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: 10,
                                  color: McastColors.ink,
                                  fontFamily: 'monospace',
                                ),
                                decoration: InputDecoration(
                                  counterText: '',
                                  hintText: '6 位配对码',
                                  hintStyle: const TextStyle(
                                    fontSize: 14,
                                    letterSpacing: 1.5,
                                    color: McastColors.textMuted,
                                  ),
                                  filled: true,
                                  fillColor: McastColors.bg,
                                  contentPadding: const EdgeInsets.symmetric(vertical: 14),
                                  border: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(McastRadius.sm),
                                    borderSide: const BorderSide(color: McastColors.ink, width: 1.5),
                                  ),
                                  enabledBorder: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(McastRadius.sm),
                                    borderSide: const BorderSide(color: McastColors.ink, width: 1.5),
                                  ),
                                  focusedBorder: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(McastRadius.sm),
                                    borderSide: const BorderSide(
                                      color: McastColors.deepOcean,
                                      width: 2,
                                    ),
                                  ),
                                ),
                              ),
                            )
                          : const SizedBox.shrink(key: ValueKey('no-input')),
                    ),
                    TactilePress(
                      scale: 0.97,
                      onTap: _primaryAction,
                      child: ChamferPanel(
                        height: _state.needsCode ? 64 : 68,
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

  @override
  Widget build(BuildContext context) {
    final pigment = _accentPigment();
    final stripe = _stripeColor();
    final pad = MediaQuery.paddingOf(context);

    return Scaffold(
      backgroundColor: McastColors.bg,
      body: LayoutBuilder(
        builder: (context, constraints) {
          final isCompactHeight = constraints.maxHeight < 600;
          if (isCompactHeight) {
            return SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(height: 290, child: _buildUpperStage(pad, pigment, stripe)),
                  Container(height: 1, color: McastColors.borderStrong),
                  _buildControlDeck(constraints.maxWidth),
                ],
              ),
            );
          }

          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: _buildUpperStage(pad, pigment, stripe)),
              Container(height: 1, color: McastColors.borderStrong),
              _buildControlDeck(constraints.maxWidth),
            ],
          );
        },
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
