import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mcast_shared/mcast_shared.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const McastMobileApp());
}

class McastMobileApp extends StatefulWidget {
  const McastMobileApp({super.key});

  @override
  State<McastMobileApp> createState() => _McastMobileAppState();
}

class _McastMobileAppState extends State<McastMobileApp> with WidgetsBindingObserver {
  ThemeMode _themeMode = ThemeMode.system;
  int _themeStyle = McastThemeStyle.classic;
  int _language = McastLanguage.system;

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

  @override
  Widget build(BuildContext context) {
    final isEnglish = McastLanguage.resolveIsEnglish(
      _language,
      WidgetsBinding.instance.platformDispatcher.locale,
    );
    return McastL10n(
      isEnglish: isEnglish,
      child: MaterialApp(
        title: 'MCAST',
        debugShowCheckedModeBanner: false,
        theme: mcastTheme(style: _themeStyle),
        darkTheme: mcastDarkTheme(style: _themeStyle),
        themeMode: _themeMode,
        home: MobileHomePage(
          onThemeModeChanged: _setThemeMode,
          onThemeStyleChanged: _setThemeStyle,
          onLanguageChanged: _setLanguage,
        ),
      ),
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
    this.fileOnly = false,
    this.transportMode = McastTransportMode.direct,
    this.manualIp = '',
    this.themeMode = McastThemeMode.system,
    this.themeStyle = McastThemeStyle.classic,
    this.language = McastLanguage.system,
    this.hotspotActive = false,
    this.hotspotSsid = '',
    this.hotspotPass = '',
    this.hotspotError = '',
  });

  final int state;
  final String status;
  final String stats;
  final bool controlEnabled;
  final bool audioGranted;
  final String pairIdShort;
  final String fileStatus;
  final bool fileOnly;
  final int transportMode;
  final String manualIp;
  final int themeMode;
  final int themeStyle;
  final int language;
  final bool hotspotActive;
  final String hotspotSsid;
  final String hotspotPass;
  final String hotspotError;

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
      fileOnly: (map['fileOnly'] as bool?) ?? false,
      transportMode: (map['transportMode'] as int?) ?? McastTransportMode.direct,
      manualIp: (map['manualIp'] as String?) ?? '',
      themeMode: (map['themeMode'] as int?) ?? McastThemeMode.system,
      themeStyle: McastThemeStyle.normalize((map['themeStyle'] as int?) ?? McastThemeStyle.classic),
      language: McastLanguage.normalize((map['language'] as int?) ?? McastLanguage.system),
      hotspotActive: (map['hotspotActive'] as bool?) ?? false,
      hotspotSsid: (map['hotspotSsid'] as String?) ?? '',
      hotspotPass: (map['hotspotPass'] as String?) ?? '',
      hotspotError: (map['hotspotError'] as String?) ?? '',
    );
  }

  _MobileState copyWith({
    int? themeMode,
    int? themeStyle,
    int? language,
  }) {
    return _MobileState(
      state: state,
      status: status,
      stats: stats,
      controlEnabled: controlEnabled,
      audioGranted: audioGranted,
      pairIdShort: pairIdShort,
      fileStatus: fileStatus,
      fileOnly: fileOnly,
      transportMode: transportMode,
      manualIp: manualIp,
      themeMode: themeMode ?? this.themeMode,
      themeStyle: themeStyle ?? this.themeStyle,
      language: language ?? this.language,
      hotspotActive: hotspotActive,
      hotspotSsid: hotspotSsid,
      hotspotPass: hotspotPass,
      hotspotError: hotspotError,
    );
  }
}

class MobileHomePage extends StatefulWidget {
  const MobileHomePage({
    super.key,
    this.onThemeModeChanged,
    this.onThemeStyleChanged,
    this.onLanguageChanged,
  });

  final ValueChanged<ThemeMode>? onThemeModeChanged;
  final ValueChanged<int>? onThemeStyleChanged;
  final ValueChanged<int>? onLanguageChanged;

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
    final prevTheme = _state.themeMode;
    final prevThemeStyle = _state.themeStyle;
    final prevLang = _state.language;
    setState(() {
      _state = next;
      if (!next.needsCode && _code.isNotEmpty) {
        _code = '';
      }
    });
    if (next.themeMode != prevTheme) {
      widget.onThemeModeChanged?.call(McastThemeMode.toFlutterThemeMode(next.themeMode));
    }
    if (next.themeStyle != prevThemeStyle) {
      widget.onThemeStyleChanged?.call(next.themeStyle);
    }
    if (next.language != prevLang) {
      widget.onLanguageChanged?.call(next.language);
    }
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
      await _method.invokeMethod('connect', {'fileOnly': false});
    } else if (_state.needsCode) {
      await _submitPairCode();
    } else if (_state.isReady && _state.fileOnly) {
      await _method.invokeMethod('pickAndSendFile');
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

  Future<void> _setTransportMode(int mode) async {
    if (!_state.isIdle || _state.transportMode == mode) return;
    HapticFeedback.selectionClick();
    await _method.invokeMethod('setTransportMode', {'mode': mode});
  }

  Future<void> _setThemeMode(int mode) async {
    HapticFeedback.selectionClick();
    setState(() {
      _state = _state.copyWith(themeMode: mode);
    });
    widget.onThemeModeChanged?.call(McastThemeMode.toFlutterThemeMode(mode));
    await _method.invokeMethod('setThemeMode', {'mode': mode});
  }

  Future<void> _setThemeStyle(int style) async {
    final norm = McastThemeStyle.normalize(style);
    HapticFeedback.selectionClick();
    setState(() {
      _state = _state.copyWith(themeStyle: norm);
    });
    widget.onThemeStyleChanged?.call(norm);
    await _method.invokeMethod('setThemeStyle', {'style': norm});
  }

  Future<void> _setLanguage(int lang) async {
    final norm = McastLanguage.normalize(lang);
    HapticFeedback.selectionClick();
    setState(() {
      _state = _state.copyWith(language: norm);
    });
    widget.onLanguageChanged?.call(norm);
    await _method.invokeMethod('setLanguage', {'lang': norm});
  }

  Future<void> _toggleHotspot() async {
    HapticFeedback.selectionClick();
    if (_state.hotspotActive) {
      await _method.invokeMethod('stopHotspot');
    } else {
      await _method.invokeMethod('startHotspot');
    }
  }

  bool _isValidIpv4(String raw) {
    final s = raw.trim();
    final parts = s.split('.');
    if (parts.length != 4) return false;
    final octets = <int>[];
    for (final p in parts) {
      if (p.isEmpty || p.length > 3 || !RegExp(r'^\d+$').hasMatch(p)) return false;
      final v = int.tryParse(p);
      if (v == null || v < 0 || v > 255) return false;
      octets.add(v);
    }
    if (octets.every((v) => v == 0) || octets.every((v) => v == 255)) return false;
    return true;
  }

  Future<void> _showManualIpDialog() async {
    var draft = _state.manualIp;
    var err = '';
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          void append(String ch) {
            if (draft.length >= 15) return;
            HapticFeedback.selectionClick();
            setModalState(() {
              draft += ch;
              err = '';
            });
          }

          void backspace() {
            if (draft.isEmpty) return;
            HapticFeedback.selectionClick();
            setModalState(() {
              draft = draft.substring(0, draft.length - 1);
              err = '';
            });
          }

          Widget keyBtn(
            String keyName, {
            String? label,
            IconData? icon,
            bool secondary = false,
            bool enabled = true,
            double? fontSize,
            required VoidCallback onTap,
            VoidCallback? onLongPress,
          }) {
            return Expanded(
              child: _KeypadButton(
                key: ValueKey(keyName),
                label: label,
                icon: icon,
                secondary: secondary,
                enabled: enabled,
                fontSize: fontSize,
                onTap: onTap,
                onLongPress: onLongPress,
              ),
            );
          }

          final validIp = draft.trim().isNotEmpty && _isValidIpv4(draft);
          final p = McastColors.of(ctx);
          final t = McastStrings.of(ctx);
          final bw = McastBorder.px(ctx);

          return Dialog(
            backgroundColor: Colors.transparent,
            insetPadding: const EdgeInsets.symmetric(horizontal: 22),
            child: Container(
              decoration: BoxDecoration(
                color: p.surface,
                borderRadius: BorderRadius.zero,
              ),
              foregroundDecoration: BoxDecoration(
                borderRadius: BorderRadius.zero,
                border: Border.all(color: p.borderStrong, width: bw),
              ),
              clipBehavior: Clip.hardEdge,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const FacetAccentStrip(height: 4),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Text(
                              t.mobileManualIpTitle,
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w800,
                                color: p.ink,
                              ),
                            ),
                            const Spacer(),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                              decoration: BoxDecoration(
                                color: validIp ? p.okSurface : p.bg,
                                borderRadius: BorderRadius.circular(2),
                                border: Border.all(
                                  color: validIp ? p.ok : p.border,
                                  width: bw,
                                ),
                              ),
                              child: Text(
                                validIp ? t.mobileValidIp : 'IPv4',
                                style: TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w700,
                                  color: validIp ? p.ok : p.textMuted,
                                  fontFamily: validIp ? null : 'monospace',
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Container(
                          height: 48,
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          alignment: Alignment.centerLeft,
                          decoration: BoxDecoration(
                            color: p.bg,
                            borderRadius: BorderRadius.circular(McastRadius.sm),
                            border: Border.all(
                              color: err.isNotEmpty ? p.danger : p.deepOcean,
                              width: McastBorder.px(ctx, 1.5),
                            ),
                          ),
                          child: Text(
                            draft.isEmpty ? t.mobileIpHint : draft,
                            key: const ValueKey('ip-draft-text'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: draft.isEmpty ? 14 : 20,
                              fontWeight: FontWeight.w800,
                              fontFamily: draft.isEmpty ? null : 'monospace',
                              color: draft.isEmpty ? p.textMuted : p.ink,
                            ),
                          ),
                        ),
                        if (err.isNotEmpty) ...[
                          const SizedBox(height: 5),
                          Text(
                            err,
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: p.danger,
                            ),
                          ),
                        ],
                        const SizedBox(height: 10),
                        Row(children: [
                          keyBtn('ip-key-1', label: '1', onTap: () => append('1')),
                          const SizedBox(width: 8),
                          keyBtn('ip-key-2', label: '2', onTap: () => append('2')),
                          const SizedBox(width: 8),
                          keyBtn('ip-key-3', label: '3', onTap: () => append('3')),
                        ]),
                        const SizedBox(height: 8),
                        Row(children: [
                          keyBtn('ip-key-4', label: '4', onTap: () => append('4')),
                          const SizedBox(width: 8),
                          keyBtn('ip-key-5', label: '5', onTap: () => append('5')),
                          const SizedBox(width: 8),
                          keyBtn('ip-key-6', label: '6', onTap: () => append('6')),
                        ]),
                        const SizedBox(height: 8),
                        Row(children: [
                          keyBtn('ip-key-7', label: '7', onTap: () => append('7')),
                          const SizedBox(width: 8),
                          keyBtn('ip-key-8', label: '8', onTap: () => append('8')),
                          const SizedBox(width: 8),
                          keyBtn('ip-key-9', label: '9', onTap: () => append('9')),
                        ]),
                        const SizedBox(height: 8),
                        Row(children: [
                          keyBtn('ip-key-dot', label: '.', fontSize: 28, onTap: () => append('.')),
                          const SizedBox(width: 8),
                          keyBtn('ip-key-0', label: '0', onTap: () => append('0')),
                          const SizedBox(width: 8),
                          keyBtn(
                            'ip-key-backspace',
                            icon: Icons.backspace_outlined,
                            secondary: true,
                            enabled: draft.isNotEmpty,
                            onTap: backspace,
                            onLongPress: () {
                              if (draft.isEmpty) return;
                              HapticFeedback.selectionClick();
                              setModalState(() {
                                draft = '';
                                err = '';
                              });
                            },
                          ),
                        ]),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Expanded(
                              child: TactilePress(
                                scale: 0.96,
                                onTap: () async {
                                  await _method.invokeMethod('setManualIp', {'ip': ''});
                                  if (ctx.mounted) Navigator.of(ctx).pop();
                                },
                                child: Container(
                                  key: const ValueKey('ip-clear-auto'),
                                  height: 44,
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    color: p.surface,
                                    borderRadius: BorderRadius.circular(McastRadius.sm),
                                    border: Border.all(color: p.borderStrong, width: bw),
                                  ),
                                  child: Text(
                                    t.mobileUseAuto,
                                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: p.ink),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: TactilePress(
                                scale: 0.96,
                                onTap: () async {
                                  final v = draft.trim();
                                  if (v.isNotEmpty && !_isValidIpv4(v)) {
                                    setModalState(() => err = t.mobileIpError);
                                    return;
                                  }
                                  await _method.invokeMethod('setManualIp', {'ip': v});
                                  if (ctx.mounted) Navigator.of(ctx).pop();
                                },
                                child: Container(
                                  key: const ValueKey('ip-confirm'),
                                  height: 44,
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    color: p.deepOcean,
                                    borderRadius: BorderRadius.circular(McastRadius.sm),
                                    border: Border.all(color: p.buttonBorderStrong, width: bw),
                                  ),
                                  child: Text(
                                    t.confirm,
                                    style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: p.onAction),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Future<void> _showUpdateDialog(McastUpdateResult result) async {
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dCtx) => Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.symmetric(horizontal: 24),
        child: McastUpdateDialog(
          key: ValueKey('mobile-update-${result.latestTag}'),
          result: result,
          isWindows: false,
          getDownloadDir: () => _method.invokeMethod<String>('getUpdateDownloadDir'),
          onInstall: (path) async {
            final res = await _method.invokeMethod<String>('installApk', {'path': path});
            return res == 'ok' || res == 'needs_permission';
          },
          onOpenBrowser: (url) => _method.invokeMethod('openUrl', {'url': url}),
          onClose: () => Navigator.of(dCtx).pop(),
        ),
      ),
    );
  }

  void _showAboutDialog() {
    bool checking = false;
    McastUpdateResult? updateResult;
    bool exporting = false;
    String? logName;
    bool logOk = false;

    showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          final p = McastColors.of(ctx);
          final t = McastStrings.of(ctx);
          final bw = McastBorder.px(ctx);
          final hasNew = updateResult?.status == McastUpdateStatus.hasUpdate &&
              (updateResult?.latestTag.isNotEmpty ?? false);
          final releaseUrl = hasNew ? updateResult!.releaseUrl : McastMeta.releasesUrl;
          final primaryLabel = hasNew ? t.downloadUpdate(updateResult!.latestTag) : t.releases;

          String? updateText;
          Color updateColor = p.textSecondary;
          if (updateResult != null) {
            switch (updateResult!.status) {
              case McastUpdateStatus.hasUpdate:
                updateText = t.updateAvailable(updateResult!.latestTag);
                updateColor = p.ok;
              case McastUpdateStatus.upToDate:
                updateText = t.upToDate(McastMeta.version);
                updateColor = p.textSecondary;
              case McastUpdateStatus.error:
                updateText = t.updateCheckFailed;
                updateColor = p.danger;
            }
          }

          return Dialog(
            backgroundColor: Colors.transparent,
            insetPadding: const EdgeInsets.symmetric(horizontal: 28),
            child: Container(
              decoration: BoxDecoration(
                color: p.surface,
                borderRadius: BorderRadius.zero,
              ),
              foregroundDecoration: BoxDecoration(
                borderRadius: BorderRadius.zero,
                border: Border.all(color: p.borderStrong, width: bw),
              ),
              clipBehavior: Clip.hardEdge,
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
                                Text(
                                  McastMeta.appName,
                                  style: TextStyle(
                                    fontSize: 20,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: 1.6,
                                    color: p.ink,
                                    height: 1.05,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                                  decoration: BoxDecoration(
                                    color: p.deepOcean,
                                    borderRadius: BorderRadius.circular(2),
                                  ),
                                  child: Text(
                                    'v${McastMeta.version}',
                                    style: TextStyle(
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w700,
                                      color: p.onAction,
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
                          onTap: () {
                            if (hasNew) {
                              _showUpdateDialog(updateResult!);
                            } else {
                              _method.invokeMethod('openUrl', {'url': releaseUrl});
                            }
                          },
                          child: ChamferPanel(
                            key: const ValueKey('mobile-open-releases'),
                            height: 46,
                            cut: 10,
                            fillColor: hasNew ? p.ok : p.deepOcean,
                            borderColor: hasNew ? p.ok : p.buttonBorderStrong,
                            borderWidth: 1.1,
                            spliceColor: hasNew ? p.deepOcean : p.signalBlue,
                            spliceWidth: 26,
                            child: Text(
                              primaryLabel,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 0.6,
                                color: hasNew ? Colors.white : p.onAction,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        TactilePress(
                          scale: 0.96,
                          enabled: !checking,
                          onTap: () async {
                            setModalState(() {
                              checking = true;
                              updateResult = null;
                            });
                            final res = await McastUpdateChecker.checkLatest();
                            if (!ctx.mounted) return;
                            setModalState(() {
                              checking = false;
                              updateResult = res;
                            });
                            if (res.status == McastUpdateStatus.hasUpdate && mounted) {
                              _showUpdateDialog(res);
                            }
                          },
                          child: Container(
                            key: const ValueKey('mobile-check-update-btn'),
                            height: 40,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: checking ? p.surfaceSubtle : p.bg,
                              borderRadius: BorderRadius.circular(McastRadius.sm),
                              border: Border.all(
                                color: checking ? p.border : p.borderStrong,
                                width: bw,
                              ),
                            ),
                            child: Text(
                              checking ? t.checkingUpdate : t.checkUpdate,
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                color: checking ? p.textMuted : p.ink,
                              ),
                            ),
                          ),
                        ),
                        if (updateText != null) ...[
                          const SizedBox(height: 5),
                          Text(
                            updateText,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: updateColor,
                            ),
                          ),
                        ],
                        const SizedBox(height: 10),
                        Container(height: bw, color: p.borderSubtle),
                        const SizedBox(height: 10),
                        TactilePress(
                          scale: 0.96,
                          enabled: !exporting,
                          onTap: () async {
                            setModalState(() {
                              exporting = true;
                              logName = null;
                            });
                            String? name;
                            try {
                              name = await _method.invokeMethod<String>('exportLogs');
                            } catch (_) {
                              name = null;
                            }
                            if (!ctx.mounted) return;
                            setModalState(() {
                              exporting = false;
                              logOk = name != null && name.isNotEmpty;
                              logName = name ?? '';
                            });
                          },
                          child: Container(
                            key: const ValueKey('mobile-export-logs-btn'),
                            height: 40,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: exporting ? p.surfaceSubtle : p.bg,
                              borderRadius: BorderRadius.circular(McastRadius.sm),
                              border: Border.all(
                                color: exporting ? p.border : p.borderStrong,
                                width: bw,
                              ),
                            ),
                            child: Text(
                              exporting ? t.exportingLogs : t.exportLogs,
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                color: exporting ? p.textMuted : p.ink,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 5),
                        Text(
                          logName != null
                              ? (logOk ? t.logsExported(logName!) : t.logsExportFailed)
                              : t.logsFeedbackHint,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w500,
                            color: logName != null
                                ? (logOk ? p.ok : p.danger)
                                : p.textSecondary,
                          ),
                        ),
                        const SizedBox(height: 10),
                        TactilePress(
                          scale: 0.96,
                          onTap: () => Navigator.of(ctx).pop(),
                          child: Container(
                            height: 40,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: p.surface,
                              borderRadius: BorderRadius.circular(McastRadius.sm),
                              border: Border.all(color: p.borderStrong, width: bw),
                            ),
                            child: Text(
                              t.close,
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                color: p.ink,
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
          );
        },
      ),
    );
  }

  String _primaryLabel(McastStrings t) {
    if (_state.isIdle) return t.mobileConnect;
    if (_state.needsCode) return t.mobileVerifyPair;
    if (_state.isReady && _state.fileOnly) return t.mobileSendFile;
    if (_state.isReady) return t.mobileStartCast;
    return t.mobileDisconnect;
  }

  Color _accentPigment(McastPalette p) {
    if (_state.isCasting || (_state.isReady && _state.fileOnly)) return p.ok;
    if (_state.needsCode) return p.warn;
    return p.deepOcean;
  }

  Color _stripeColor(McastPalette p) {
    if (_state.isCasting || (_state.isReady && _state.fileOnly)) return p.ok;
    if (_state.needsCode) return p.warn;
    if (_state.isReady || _state.isLinking) return p.deepOcean;
    return p.steelMid;
  }

  ({Color fill, Color splice, Color fg, String icon}) _actionStyle(McastPalette p) {
    if (_state.isIdle) {
      return (fill: p.actionFill, splice: p.signalBlue, fg: p.onAction, icon: 'cast-link');
    }
    if (_state.isReady && _state.fileOnly) {
      return (fill: p.deepOcean, splice: p.signalBlue, fg: p.onAction, icon: 'file-transfer');
    }
    if (_state.isReady || _state.needsCode) {
      return (
        fill: p.deepOcean,
        splice: p.signalBlue,
        fg: p.onAction,
        icon: _state.needsCode ? 'protect' : 'phone',
      );
    }
    return (fill: p.danger, splice: p.coverInk, fg: Colors.white, icon: 'power');
  }

  Widget _buildUpperStage(McastPalette p, McastStrings t, EdgeInsets pad, Color pigment, Color stripe) {
    final bw = McastBorder.px(context);
    final badge = (_state.isReady && _state.fileOnly)
        ? t.mobileBadgeFiles
        : t.mobileStatusBadge(_state.state);
    final hasIdleMessage = _state.isIdle && !t.isIdlePlaceholder(_state.status);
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
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const McastLogo(size: 28, variant: McastLogoVariant.mobile),
                  const SizedBox(width: 10),
                  Text(
                    'MCAST',
                    style: TextStyle(
                      fontSize: 30,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 2.0,
                      color: p.ink,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Container(
                decoration: BoxDecoration(
                  color: p.surface,
                  borderRadius: BorderRadius.circular(McastRadius.sm),
                ),
                foregroundDecoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(McastRadius.sm),
                  border: Border.all(color: p.borderStrong, width: bw),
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
                            badge,
                            key: ValueKey(badge),
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: p.ink,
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
        if (!_state.isIdle || hasIdleMessage || _state.stats.isNotEmpty)
          Positioned(
            left: 26,
            right: 20,
            bottom: 16,
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 200),
              child: Container(
                key: ValueKey('${_state.state}-${_state.status}'),
                decoration: BoxDecoration(
                  color: p.surface,
                  borderRadius: BorderRadius.circular(McastRadius.sm),
                ),
                foregroundDecoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(McastRadius.sm),
                  border: Border.all(color: p.borderStrong, width: bw),
                ),
                clipBehavior: Clip.antiAlias,
                child: IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (hasIdleMessage)
                        Container(width: 3.5, color: p.danger),
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (!_state.isIdle || hasIdleMessage)
                                Text(
                                  t.localizeNativeText(_state.status),
                                  style: TextStyle(
                                    fontSize: 14.5,
                                    fontWeight: FontWeight.w700,
                                    color: p.ink,
                                  ),
                                ),
                              if (_state.stats.isNotEmpty) ...[
                                if (!_state.isIdle || hasIdleMessage)
                                  const SizedBox(height: 5),
                                Text(
                                  _state.stats,
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                    color: p.textSecondary,
                                    fontFamily: 'monospace',
                                    height: 1.35,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildControlDeck(McastPalette p, McastStrings t, double width) {
    final bw = McastBorder.px(context);
    final action = _actionStyle(p);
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
              // Primary chamfered button band + transport mode switcher
              Container(
                color: p.surface,
                padding: const EdgeInsets.fromLTRB(18, 12, 18, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Container(
                      height: 36,
                      decoration: BoxDecoration(
                        color: p.bg,
                        borderRadius: BorderRadius.circular(McastRadius.sm),
                      ),
                      foregroundDecoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(McastRadius.sm),
                        border: Border.all(color: p.borderStrong, width: bw),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: Row(
                        children: [
                          for (int i = 0; i < McastTransportMode.items.length; i++) ...[
                            if (i > 0) Container(width: bw, color: p.border),
                            Expanded(
                              child: GestureDetector(
                                key: ValueKey('mobile-mode-${McastTransportMode.items[i].value}'),
                                behavior: HitTestBehavior.opaque,
                                onTap: _state.isIdle
                                    ? () => _setTransportMode(McastTransportMode.items[i].value)
                                    : null,
                                child: AnimatedContainer(
                                  duration: const Duration(milliseconds: 140),
                                  alignment: Alignment.center,
                                  color: _state.transportMode == McastTransportMode.items[i].value
                                      ? p.deepOcean
                                      : p.surface,
                                  child: Text(
                                    t.transportModeLabel(McastTransportMode.items[i].value),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w700,
                                      color: _state.transportMode == McastTransportMode.items[i].value
                                          ? p.onAction
                                          : (_state.isIdle ? p.ink : p.textMuted),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    TactilePress(
                      scale: 0.97,
                      onTap: _primaryAction,
                      child: ChamferPanel(
                        height: 68,
                        cut: 14,
                        fillColor: action.fill,
                        borderColor: p.buttonBorderStrong,
                        borderWidth: 1.2,
                        spliceColor: action.splice,
                        spliceWidth: 34,
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            IconParkIcon(action.icon, size: 22, color: action.fg),
                            const SizedBox(width: 10),
                            Text(
                              _primaryLabel(t),
                              style: TextStyle(
                                fontSize: 17.5,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 1.2,
                                color: action.fg,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    if (_state.isIdle) ...[
                      const SizedBox(height: 10),
                      TactilePress(
                        scale: 0.97,
                        onTap: () => _method.invokeMethod('connect', {'fileOnly': true}),
                        child: Container(
                          key: const ValueKey('mobile-file-only-btn'),
                          height: 48,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: p.bg,
                            borderRadius: BorderRadius.circular(McastRadius.sm),
                            border: Border.all(color: p.borderStrong, width: bw),
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              IconParkIcon('file-transfer', size: 17, color: p.ink),
                              const SizedBox(width: 8),
                              Text(
                                t.mobileFileOnlyConnect,
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                  color: p.ink,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ] else if (_state.isReady && _state.fileOnly) ...[
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: TactilePress(
                              scale: 0.97,
                              onTap: () => _method.invokeMethod('startCapture'),
                              child: Container(
                                key: const ValueKey('mobile-upgrade-cast-btn'),
                                height: 44,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  color: p.bg,
                                  borderRadius: BorderRadius.circular(McastRadius.sm),
                                  border: Border.all(color: p.borderStrong, width: bw),
                                ),
                                child: Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    IconParkIcon('phone', size: 16, color: p.ink),
                                    const SizedBox(width: 6),
                                    Text(
                                      t.mobileUpgradeCast,
                                      style: TextStyle(
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.w700,
                                        color: p.ink,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: TactilePress(
                              scale: 0.97,
                              onTap: () => _method.invokeMethod('disconnect'),
                              child: Container(
                                key: const ValueKey('mobile-file-disconnect-btn'),
                                height: 44,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  color: p.danger,
                                  borderRadius: BorderRadius.circular(McastRadius.sm),
                                  border: Border.all(color: p.danger, width: bw),
                                ),
                                child: Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    const IconParkIcon('power', size: 16, color: Colors.white),
                                    const SizedBox(width: 6),
                                    Text(
                                      t.mobileDisconnect,
                                      style: const TextStyle(
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.w700,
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
                    ] else if (_state.isReady) ...[
                      const SizedBox(height: 10),
                      TactilePress(
                        scale: 0.97,
                        onTap: () => _method.invokeMethod('disconnect'),
                        child: Container(
                          key: const ValueKey('mobile-ready-disconnect-btn'),
                          height: 44,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: p.danger,
                            borderRadius: BorderRadius.circular(McastRadius.sm),
                            border: Border.all(color: p.danger, width: bw),
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              const IconParkIcon('power', size: 16, color: Colors.white),
                              const SizedBox(width: 6),
                              Text(
                                t.mobileDisconnect,
                                style: const TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w700,
                                  color: Colors.white,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),

              Container(height: 1, color: p.border),

              // Open, directly visible device & permission controls docked to bottom edge
              Container(
                color: p.bg,
                padding: const EdgeInsets.fromLTRB(18, 14, 18, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Container(width: 8, height: 4, color: p.ink),
                        const SizedBox(width: 7),
                        Text(
                          t.mobileSectionDevices,
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.6,
                            color: p.textSecondary,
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
                              color: p.surface,
                              borderRadius: BorderRadius.circular(McastRadius.sm),
                              border: Border.all(color: p.borderStrong, width: bw),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                IconParkIcon('about', size: 13, color: p.ink),
                                const SizedBox(width: 5),
                                Text(
                                  t.about,
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w700,
                                    color: p.ink,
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
                        title: t.mobileAccessibility,
                        status: _state.controlEnabled ? t.mobileOn : t.mobileTapEnable,
                        ok: _state.controlEnabled,
                        onTap: () => _method.invokeMethod('openAccessibilitySettings'),
                      ),
                      const SizedBox(height: 10),
                      _SettingTile(
                        icon: 'volume-notice',
                        title: t.mobileAudio,
                        status: _state.audioGranted ? t.mobileGranted : t.mobileTapGrant,
                        ok: _state.audioGranted,
                        onTap: () => _method.invokeMethod('requestAudioPermission'),
                      ),
                    ] else
                      Row(
                        children: [
                          Expanded(
                            child: _SettingTile(
                              icon: 'setting-two',
                              title: t.mobileAccessibility,
                              status: _state.controlEnabled ? t.mobileOn : t.mobileTapEnable,
                              ok: _state.controlEnabled,
                              onTap: () => _method.invokeMethod('openAccessibilitySettings'),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: _SettingTile(
                              icon: 'volume-notice',
                              title: t.mobileAudio,
                              status: _state.audioGranted ? t.mobileGranted : t.mobileTapGrant,
                              ok: _state.audioGranted,
                              onTap: () => _method.invokeMethod('requestAudioPermission'),
                            ),
                          ),
                        ],
                      ),
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.fromLTRB(12, 9, 10, 9),
                      decoration: BoxDecoration(
                        color: p.surface,
                        borderRadius: BorderRadius.circular(McastRadius.sm),
                        border: Border.all(color: p.borderStrong, width: 1),
                      ),
                      child: Row(
                        children: [
                          Container(width: 4, height: 14, color: p.deepOcean),
                          const SizedBox(width: 8),
                          Text(
                            t.mobileThemeStyle,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: p.ink,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Container(
                              height: 32,
                              decoration: BoxDecoration(
                                color: p.bg,
                                borderRadius: BorderRadius.circular(McastRadius.sm),
                              ),
                              foregroundDecoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(McastRadius.sm),
                                border: Border.all(color: p.borderStrong, width: bw),
                              ),
                              clipBehavior: Clip.antiAlias,
                              child: Row(
                                children: [
                                  for (int i = 0; i < McastThemeStyle.items.length; i++) ...[
                                    if (i > 0) Container(width: bw, color: p.border),
                                    Expanded(
                                      child: GestureDetector(
                                        key: ValueKey('mobile-theme-style-${McastThemeStyle.items[i].value}'),
                                        behavior: HitTestBehavior.opaque,
                                        onTap: () => _setThemeStyle(McastThemeStyle.items[i].value),
                                        child: AnimatedContainer(
                                          duration: const Duration(milliseconds: 120),
                                          alignment: Alignment.center,
                                          color: _state.themeStyle == McastThemeStyle.items[i].value
                                              ? p.deepOcean
                                              : p.surface,
                                          child: Text(
                                            t.themeStyleLabel(McastThemeStyle.items[i].value),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: 11,
                                              fontWeight: FontWeight.w700,
                                              color: _state.themeStyle == McastThemeStyle.items[i].value
                                                  ? p.onAction
                                                  : p.ink,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.fromLTRB(12, 9, 10, 9),
                      decoration: BoxDecoration(
                        color: p.surface,
                        borderRadius: BorderRadius.circular(McastRadius.sm),
                        border: Border.all(color: p.borderStrong, width: 1),
                      ),
                      child: Row(
                        children: [
                          Container(width: 4, height: 14, color: p.deepOcean),
                          const SizedBox(width: 8),
                          Text(
                            t.mobileTheme,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: p.ink,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Container(
                              height: 32,
                              decoration: BoxDecoration(
                                color: p.bg,
                                borderRadius: BorderRadius.circular(McastRadius.sm),
                              ),
                              foregroundDecoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(McastRadius.sm),
                                border: Border.all(color: p.borderStrong, width: bw),
                              ),
                              clipBehavior: Clip.antiAlias,
                              child: Row(
                                children: [
                                  for (int i = 0; i < McastThemeMode.items.length; i++) ...[
                                    if (i > 0) Container(width: bw, color: p.border),
                                    Expanded(
                                      child: GestureDetector(
                                        key: ValueKey('mobile-theme-${McastThemeMode.items[i].value}'),
                                        behavior: HitTestBehavior.opaque,
                                        onTap: () => _setThemeMode(McastThemeMode.items[i].value),
                                        child: AnimatedContainer(
                                          duration: const Duration(milliseconds: 120),
                                          alignment: Alignment.center,
                                          color: _state.themeMode == McastThemeMode.items[i].value
                                              ? p.deepOcean
                                              : p.surface,
                                          child: Text(
                                            t.themeModeLabel(McastThemeMode.items[i].value),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: 11,
                                              fontWeight: FontWeight.w700,
                                              color: _state.themeMode == McastThemeMode.items[i].value
                                                  ? p.onAction
                                                  : p.ink,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.fromLTRB(12, 9, 10, 9),
                      decoration: BoxDecoration(
                        color: p.surface,
                        borderRadius: BorderRadius.circular(McastRadius.sm),
                        border: Border.all(color: p.borderStrong, width: 1),
                      ),
                      child: Row(
                        children: [
                          Container(width: 4, height: 14, color: p.deepOcean),
                          const SizedBox(width: 8),
                          Text(
                            t.mobileLanguage,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: p.ink,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Container(
                              height: 32,
                              decoration: BoxDecoration(
                                color: p.bg,
                                borderRadius: BorderRadius.circular(McastRadius.sm),
                              ),
                              foregroundDecoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(McastRadius.sm),
                                border: Border.all(color: p.borderStrong, width: bw),
                              ),
                              clipBehavior: Clip.antiAlias,
                              child: Row(
                                children: [
                                  for (int i = 0; i < McastLanguage.items.length; i++) ...[
                                    if (i > 0) Container(width: bw, color: p.border),
                                    Expanded(
                                      child: GestureDetector(
                                        key: ValueKey('mobile-lang-${McastLanguage.items[i].value}'),
                                        behavior: HitTestBehavior.opaque,
                                        onTap: () => _setLanguage(McastLanguage.items[i].value),
                                        child: AnimatedContainer(
                                          duration: const Duration(milliseconds: 120),
                                          alignment: Alignment.center,
                                          color: _state.language == McastLanguage.items[i].value
                                              ? p.deepOcean
                                              : p.surface,
                                          child: Text(
                                            t.languageLabel(McastLanguage.items[i].value),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: 11,
                                              fontWeight: FontWeight.w700,
                                              color: _state.language == McastLanguage.items[i].value
                                                  ? p.onAction
                                                  : p.ink,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),
                    if (_state.transportMode != McastTransportMode.direct && _state.isIdle) ...[
                      Container(
                        padding: const EdgeInsets.fromLTRB(12, 9, 10, 9),
                        decoration: BoxDecoration(
                          color: p.surface,
                          borderRadius: BorderRadius.circular(McastRadius.sm),
                          border: Border.all(color: p.borderStrong, width: 1),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    t.mobileTargetIp,
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w600,
                                      color: p.textMuted,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    _state.manualIp.isNotEmpty ? _state.manualIp : t.mobileAutoDiscover,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w700,
                                      color: p.ink,
                                      fontFamily: _state.manualIp.isNotEmpty ? 'monospace' : null,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            TactilePress(
                              scale: 0.94,
                              onTap: _showManualIpDialog,
                              child: Container(
                                key: const ValueKey('mobile-manual-ip-btn'),
                                height: 34,
                                padding: const EdgeInsets.symmetric(horizontal: 12),
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  color: p.bg,
                                  borderRadius: BorderRadius.circular(McastRadius.sm),
                                  border: Border.all(color: p.borderStrong, width: 1),
                                ),
                                child: Text(
                                  t.mobileManualIp,
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: p.ink,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 10),
                    ],
                    if (_state.transportMode == McastTransportMode.hotspot) ...[
                      _MobileHotspotCard(
                        active: _state.hotspotActive,
                        ssid: _state.hotspotSsid,
                        pass: _state.hotspotPass,
                        error: t.localizeNativeText(_state.hotspotError),
                        onToggle: _toggleHotspot,
                      ),
                      const SizedBox(height: 10),
                    ],
                    if (_state.isReady && _state.fileOnly) ...[
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                        decoration: BoxDecoration(
                          color: p.surface,
                          borderRadius: BorderRadius.circular(McastRadius.sm),
                          border: Border.all(color: p.borderStrong, width: 1),
                        ),
                        child: Row(
                          children: [
                            Container(width: 4, height: 18, color: p.ok),
                            const SizedBox(width: 9),
                            Expanded(
                              child: Text(
                                _state.fileStatus.isNotEmpty
                                    ? t.localizeNativeText(_state.fileStatus)
                                    : t.mobileRecvHint,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12,
                                  color: p.textSecondary,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 10),
                    ] else if (_state.isReady || _state.isCasting) ...[
                      TactilePress(
                        scale: 0.97,
                        onTap: () => _method.invokeMethod('pickAndSendFile'),
                        child: Container(
                          height: 60,
                          decoration: BoxDecoration(
                            color: p.surface,
                            borderRadius: BorderRadius.circular(McastRadius.sm),
                          ),
                          foregroundDecoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(McastRadius.sm),
                            border: Border.all(color: p.borderStrong, width: bw),
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: Row(
                            children: [
                              Container(width: 4, color: p.deepOcean),
                              const SizedBox(width: 12),
                              IconParkIcon('file-transfer', size: 20, color: p.ink),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      t.mobileSendFile,
                                      style: TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w700,
                                        color: p.ink,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      _state.fileStatus.isNotEmpty
                                          ? t.localizeNativeText(_state.fileStatus)
                                          : t.mobileRecvHint,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        color: p.textSecondary,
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
                        color: p.surface,
                        borderRadius: BorderRadius.circular(McastRadius.sm),
                      ),
                      foregroundDecoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(McastRadius.sm),
                        border: Border.all(color: p.borderStrong, width: bw),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: Row(
                        children: [
                          AnimatedContainer(
                            duration: const Duration(milliseconds: 180),
                            width: 4,
                            color: _state.pairIdShort.isNotEmpty ? p.ok : p.steelMid,
                          ),
                          Expanded(
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 12),
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    t.mobilePairedPc,
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: p.textMuted,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    _state.pairIdShort.isNotEmpty ? _state.pairIdShort : t.mobileUnpaired,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w700,
                                      color: _state.pairIdShort.isNotEmpty ? p.ink : p.textSecondary,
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
                                  color: canClearPair ? p.danger : p.surfaceSubtle,
                                  borderRadius: BorderRadius.circular(McastRadius.sm),
                                  border: Border.all(
                                    color: canClearPair ? p.danger : p.border,
                                    width: bw,
                                  ),
                                ),
                                child: Text(
                                  t.mobileClearPair,
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w700,
                                    color: canClearPair ? Colors.white : p.textMuted,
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

  Widget _buildPairingDeck(McastPalette p, McastStrings t, double width) {
    final bw = McastBorder.px(context);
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
            color: p.surface,
            padding: const EdgeInsets.fromLTRB(18, 14, 18, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Container(width: 8, height: 4, color: p.warn),
                    const SizedBox(width: 7),
                    Text(
                      t.mobileEnterCode,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.6,
                        color: p.textSecondary,
                      ),
                    ),
                    const Spacer(),
                    Text(
                      '${_code.length}/6',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        fontFamily: 'monospace',
                        color: ready ? p.deepOcean : p.textMuted,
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
                            color: i < _code.length ? p.bg : p.surface,
                            borderRadius: BorderRadius.circular(McastRadius.sm),
                            border: i == _code.length
                                ? Border.all(color: p.deepOcean, width: McastBorder.px(context, 1.5))
                                : Border.all(
                                    color: i < _code.length ? p.ink : p.border,
                                    width: bw,
                                  ),
                          ),
                          child: Stack(
                            alignment: Alignment.center,
                            children: [
                              Text(
                                i < _code.length ? _code[i] : '',
                                style: TextStyle(
                                  fontSize: 24,
                                  fontWeight: FontWeight.w800,
                                  color: p.ink,
                                  fontFamily: 'monospace',
                                ),
                              ),
                              if (i == _code.length)
                                Positioned(
                                  bottom: 8,
                                  child: Container(
                                    width: 16,
                                    height: 2.5,
                                    color: p.deepOcean,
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
                            label: t.mobileClear,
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
                          color: p.surface,
                          borderRadius: BorderRadius.circular(McastRadius.sm),
                          border: Border.all(color: p.borderStrong, width: bw),
                        ),
                        child: Text(
                          t.cancel,
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: p.ink,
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
                          fillColor: ready ? p.deepOcean : p.steelMid,
                          borderColor: ready ? p.buttonBorderStrong : p.borderStrong,
                          borderWidth: 1.2,
                          spliceColor: ready ? p.signalBlue : p.steelDark,
                          spliceWidth: 30,
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              IconParkIcon('protect', size: 20, color: ready ? p.onAction : Colors.white),
                              const SizedBox(width: 8),
                              Text(
                                t.mobileVerifyPair,
                                style: TextStyle(
                                  fontSize: 16.5,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: 1.0,
                                  color: ready ? p.onAction : Colors.white,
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
    final p = McastColors.of(context);
    final t = McastStrings.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final pigment = _accentPigment(p);
    final stripe = _stripeColor(p);
    final pad = MediaQuery.paddingOf(context);

    final overlay = SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: isDark ? Brightness.light : Brightness.dark,
      statusBarBrightness: isDark ? Brightness.dark : Brightness.light,
      systemNavigationBarColor: p.bg,
      systemNavigationBarIconBrightness: isDark ? Brightness.light : Brightness.dark,
    );

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: overlay,
      child: Scaffold(
        backgroundColor: p.bg,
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
                          child: _buildUpperStage(p, t, pad, pigment, stripe),
                        ),
                      ),
                      Container(height: McastBorder.px(context), color: p.minimal ? p.border : p.borderStrong),
                      if (_state.needsCode)
                        _buildPairingDeck(p, t, constraints.maxWidth)
                      else
                        _buildControlDeck(p, t, constraints.maxWidth),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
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
    this.fontSize,
    required this.onTap,
    this.onLongPress,
  });

  final String? label;
  final IconData? icon;
  final bool secondary;
  final bool enabled;
  final double? fontSize;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  @override
  State<_KeypadButton> createState() => _KeypadButtonState();
}

class _KeypadButtonState extends State<_KeypadButton> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final p = McastColors.of(context);
    final bw = McastBorder.px(context);
    final active = widget.enabled;
    final fg = widget.secondary ? (active ? p.ink : p.textMuted) : p.ink;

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
            color: widget.secondary ? p.surfaceSubtle : p.bg,
            borderRadius: BorderRadius.circular(McastRadius.sm),
            border: widget.secondary
                ? Border.all(
                    color: active ? p.borderStrong : p.border,
                    width: bw,
                  )
                : Border.all(color: p.borderStrong, width: bw),
          ),
          child: widget.icon != null
              ? Icon(widget.icon, size: 20, color: fg)
              : Text(
                  widget.label ?? '',
                  style: TextStyle(
                    fontSize: widget.fontSize ?? (widget.secondary ? 13.5 : 21),
                    height: 1.0,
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

class _MobileHotspotCard extends StatelessWidget {
  const _MobileHotspotCard({
    required this.active,
    required this.ssid,
    required this.pass,
    required this.error,
    required this.onToggle,
  });

  final bool active;
  final String ssid;
  final String pass;
  final String error;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final p = McastColors.of(context);
    final t = McastStrings.of(context);
    final bw = McastBorder.px(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(McastRadius.sm),
        border: Border.all(color: p.borderStrong, width: bw),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(width: 4, height: 14, color: active ? p.ok : p.deepOcean),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  t.mobileHotspotTitle,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: p.ink,
                  ),
                ),
              ),
              TactilePress(
                scale: 0.94,
                onTap: onToggle,
                child: Container(
                  key: ValueKey(active ? 'mobile-hotspot-stop' : 'mobile-hotspot-start'),
                  height: 34,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: active ? p.danger : p.actionFill,
                    borderRadius: BorderRadius.circular(McastRadius.sm),
                    border: Border.all(color: active ? p.danger : p.buttonBorderStrong, width: bw),
                  ),
                  child: Text(
                    active ? t.mobileHotspotStop : t.mobileHotspotStart,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: active ? Colors.white : p.onAction,
                    ),
                  ),
                ),
              ),
            ],
          ),
          if (active) ...[
            const SizedBox(height: 8),
            _MobileCopyLine(label: t.hotspotName, value: ssid),
            if (pass.isNotEmpty) ...[
              const SizedBox(height: 5),
              _MobileCopyLine(label: t.hotspotPassword, value: pass),
            ],
          ] else ...[
            const SizedBox(height: 6),
            Text(
              t.mobileHotspotOrPc,
              style: TextStyle(fontSize: 11.5, color: p.textSecondary, fontWeight: FontWeight.w500),
            ),
            if (error.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                error,
                style: TextStyle(fontSize: 11.5, color: p.danger, fontWeight: FontWeight.w600),
              ),
            ],
          ],
        ],
      ),
    );
  }
}

class _MobileCopyLine extends StatefulWidget {
  const _MobileCopyLine({required this.label, required this.value});

  final String label;
  final String value;

  @override
  State<_MobileCopyLine> createState() => _MobileCopyLineState();
}

class _MobileCopyLineState extends State<_MobileCopyLine> {
  bool _copied = false;

  void _copy() {
    Clipboard.setData(ClipboardData(text: widget.value));
    HapticFeedback.selectionClick();
    setState(() => _copied = true);
    Future.delayed(const Duration(milliseconds: 1200), () {
      if (mounted) setState(() => _copied = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = McastColors.of(context);
    return GestureDetector(
      onTap: _copy,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
        decoration: BoxDecoration(
          color: p.bg,
          borderRadius: BorderRadius.circular(McastRadius.sm),
          border: Border.all(
            color: _copied ? p.ok : p.border,
            width: McastBorder.px(context),
          ),
        ),
        child: Row(
          children: [
            Text(
              widget.label,
              style: TextStyle(fontSize: 11.5, color: p.textSecondary, fontWeight: FontWeight.w600),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                widget.value,
                textAlign: TextAlign.right,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: p.ink,
                  fontFamily: 'monospace',
                ),
              ),
            ),
            const SizedBox(width: 6),
            IconParkIcon(
              _copied ? 'check' : 'copy',
              size: 13,
              color: _copied ? p.ok : p.textMuted,
            ),
          ],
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
    final p = McastColors.of(context);
    return TactilePress(
      scale: 0.97,
      onTap: onTap,
      child: Container(
        height: 68,
        decoration: BoxDecoration(
          color: p.surface,
          borderRadius: BorderRadius.circular(McastRadius.sm),
        ),
        foregroundDecoration: BoxDecoration(
          borderRadius: BorderRadius.circular(McastRadius.sm),
          border: Border.all(color: p.borderStrong, width: McastBorder.px(context)),
        ),
        clipBehavior: Clip.antiAlias,
        child: Row(
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              width: 4,
              color: ok ? p.ok : p.warn,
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
                          color: ok ? p.ok : p.ink,
                        ),
                        const SizedBox(width: 7),
                        Expanded(
                          child: Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: p.ink,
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
                        color: ok ? p.ok : p.warn,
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
