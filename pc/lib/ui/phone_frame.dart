import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:mcast_shared/mcast_shared.dart';

/// Main PC frame with live top-bar telemetry, whitepaper idle cover, and bottom Android nav keys.
class PhoneFrame extends StatefulWidget {
  const PhoneFrame({
    super.key,
    required this.snapshot,
    required this.textureId,
    required this.width,
    required this.height,
    required this.onStartDrag,
    required this.onMinimize,
    required this.onClose,
    required this.onBack,
    required this.onHome,
    required this.onRecents,
    required this.onControl,
    required this.onMove,
    required this.onSyncClipboardOut,
    required this.onSwitchChannel,
    required this.onDismissNotice,
    required this.onSetTransportMode,
    required this.onToggleHotspot,
  });

  final McastSnapshot snapshot;
  final int textureId;
  final double width;
  final double height;
  final VoidCallback onStartDrag;
  final VoidCallback onMinimize;
  final VoidCallback onClose;
  final VoidCallback onBack;
  final VoidCallback onHome;
  final VoidCallback onRecents;
  final ValueChanged<Uint8List> onControl;
  final ValueChanged<Uint8List> onMove;
  final VoidCallback onSyncClipboardOut;
  final ValueChanged<int> onSwitchChannel;
  final VoidCallback onDismissNotice;
  final ValueChanged<int> onSetTransportMode;
  final ValueChanged<bool> onToggleHotspot;

  static const double headerHeight = 36.0;
  static const double navBarHeight = 42.0;

  @override
  State<PhoneFrame> createState() => _PhoneFrameState();
}

class _PhoneFrameState extends State<PhoneFrame> {
  final _focusNode = FocusNode();
  bool _dragging = false;
  Offset _lastNorm = Offset.zero;

  @override
  void dispose() {
    _focusNode.dispose();
    super.dispose();
  }

  Offset _norm(Offset local, Size box) {
    final nx = (local.dx / box.width.clamp(1.0, double.infinity)).clamp(0.0, 1.0);
    final ny = (local.dy / box.height.clamp(1.0, double.infinity)).clamp(0.0, 1.0);
    return Offset(nx, ny);
  }

  Color _stateColor() {
    if (widget.snapshot.streaming || widget.snapshot.phase == 'connected') return McastColors.ok;
    if (widget.snapshot.isPairing || widget.snapshot.phase == 'switching') return McastColors.warn;
    if (widget.snapshot.phase == 'error') return McastColors.danger;
    if (widget.snapshot.phase == 'scanning' || widget.snapshot.phase == 'idle') {
      return McastColors.steelMid;
    }
    return McastColors.deepOcean;
  }

  int? _androidKeyCode(LogicalKeyboardKey key) {
    if (key == LogicalKeyboardKey.backspace) return 67;
    if (key == LogicalKeyboardKey.enter || key == LogicalKeyboardKey.numpadEnter) return 66;
    if (key == LogicalKeyboardKey.delete) return 112;
    if (key == LogicalKeyboardKey.arrowLeft) return 21;
    if (key == LogicalKeyboardKey.arrowRight) return 22;
    if (key == LogicalKeyboardKey.arrowUp) return 19;
    if (key == LogicalKeyboardKey.arrowDown) return 20;
    if (key == LogicalKeyboardKey.tab) return 61;
    if (key == LogicalKeyboardKey.home) return 122;
    if (key == LogicalKeyboardKey.end) return 123;
    return null;
  }

  KeyEventResult _handleKey(FocusNode _, KeyEvent event) {
    if (!widget.snapshot.streaming || !widget.snapshot.controlEnabled) {
      return KeyEventResult.ignored;
    }
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final ctrl = HardwareKeyboard.instance.isControlPressed;
    final key = event.logicalKey;

    if (ctrl) {
      if (key == LogicalKeyboardKey.keyC) {
        widget.onControl(McastCtl.edit(McastCtl.copy));
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.keyX) {
        widget.onControl(McastCtl.edit(McastCtl.cut));
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.keyV) {
        widget.onSyncClipboardOut();
        widget.onControl(McastCtl.edit(McastCtl.paste));
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.keyA) {
        widget.onControl(McastCtl.edit(McastCtl.selectAll));
        return KeyEventResult.handled;
      }
    }

    if (key == LogicalKeyboardKey.escape) {
      widget.onControl(McastCtl.action(McastCtl.back));
      return KeyEventResult.handled;
    }

    final code = _androidKeyCode(key);
    if (code != null) {
      widget.onControl(McastCtl.key(code));
      return KeyEventResult.handled;
    }

    final ch = event.character;
    if (ch != null && ch.isNotEmpty && ch.codeUnitAt(0) >= 0x20) {
      widget.onControl(McastCtl.text(ch));
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.snapshot;
    final stateColor = _stateColor();
    final showChips = s.isConnected || s.streaming;

    return Container(
      width: widget.width,
      height: widget.height,
      decoration: BoxDecoration(
        color: McastColors.surface,
        borderRadius: BorderRadius.zero,
        border: Border.all(color: McastColors.borderStrong, width: 1),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          // Slim top bar with real-time link telemetry (channel, bandwidth, fps/rtt)
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onPanStart: (_) => widget.onStartDrag(),
            child: Container(
              height: PhoneFrame.headerHeight,
              padding: const EdgeInsets.only(left: 11, right: 5),
              decoration: const BoxDecoration(
                color: McastColors.surface,
                border: Border(bottom: BorderSide(color: McastColors.border, width: 1)),
              ),
              child: Row(
                children: [
                  const McastLogo(size: 20, variant: McastLogoVariant.pc),
                  const SizedBox(width: 7),
                  const Text(
                    'MCAST',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1.4,
                      color: McastColors.ink,
                    ),
                  ),
                  const SizedBox(width: 7),
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 220),
                    width: 6,
                    height: 6,
                    decoration: BoxDecoration(
                      color: stateColor,
                      borderRadius: BorderRadius.circular(1),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: showChips
                        ? _TelemetryTicker(
                            chips: [
                              if (s.channelLabel.isNotEmpty) _TopChip(s.channelLabel),
                              if (s.streaming) ...[
                                _TopChip('${s.mbps.toStringAsFixed(1)} Mbps'),
                                _TopChip('${s.fps.round()} fps · ${s.rttMs.toStringAsFixed(0)} ms'),
                              ],
                            ],
                          )
                        : const SizedBox.shrink(),
                  ),
                  _CaptionButton(
                    tooltip: '最小化',
                    hoverBg: McastColors.surfaceHover,
                    hoverBorder: McastColors.borderStrong,
                    onTap: widget.onMinimize,
                    child: Container(width: 10, height: 1.5, color: McastColors.ink),
                  ),
                  _CaptionButton(
                    tooltip: s.closeToTray ? '收起到托盘' : '退出',
                    hoverBg: McastColors.danger,
                    hoverBorder: McastColors.danger,
                    onTap: widget.onClose,
                    hoverIconColor: Colors.white,
                  ),
                ],
              ),
            ),
          ),

          // Video canvas or animated cool-tech whitepaper idle cover (notice floats on top)
          Expanded(
            child: Stack(
              fit: StackFit.expand,
              children: [
                Focus(
                  focusNode: _focusNode,
                  onKeyEvent: _handleKey,
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final box = Size(constraints.maxWidth, constraints.maxHeight);
                      if (s.streaming && widget.textureId >= 0) {
                        return ColoredBox(
                          color: Colors.black,
                          child: Listener(
                            behavior: HitTestBehavior.opaque,
                            onPointerDown: (e) {
                              _focusNode.requestFocus();
                              if (e.buttons == kSecondaryMouseButton) {
                                widget.onControl(McastCtl.action(McastCtl.back));
                                return;
                              }
                              if (e.buttons == kMiddleMouseButton) {
                                widget.onControl(McastCtl.action(McastCtl.home));
                                return;
                              }
                              if (e.buttons == kPrimaryMouseButton && s.controlEnabled) {
                                _dragging = true;
                                _lastNorm = _norm(e.localPosition, box);
                                widget.onControl(McastCtl.touchDown(_lastNorm.dx, _lastNorm.dy));
                              }
                            },
                            onPointerMove: (e) {
                              if (_dragging && s.controlEnabled) {
                                _lastNorm = _norm(e.localPosition, box);
                                widget.onMove(McastCtl.move(_lastNorm.dx, _lastNorm.dy));
                              }
                            },
                            onPointerUp: (e) {
                              if (_dragging) {
                                _dragging = false;
                                final n = _norm(e.localPosition, box);
                                widget.onControl(McastCtl.touchUp(n.dx, n.dy));
                              }
                            },
                            onPointerCancel: (_) {
                              if (_dragging) {
                                _dragging = false;
                                widget.onControl(McastCtl.touchUp(_lastNorm.dx, _lastNorm.dy));
                              }
                            },
                            onPointerSignal: (signal) {
                              if (signal is PointerScrollEvent && s.controlEnabled) {
                                final n = _norm(signal.localPosition, box);
                                final dy = (-signal.scrollDelta.dy * 2.0).round();
                                if (dy != 0) {
                                  widget.onControl(McastCtl.scroll(n.dx, n.dy, dy));
                                }
                              }
                            },
                            child: Texture(textureId: widget.textureId),
                          ),
                        );
                      }
                      return _IdleOverlay(
                        snapshot: s,
                        onSetTransportMode: widget.onSetTransportMode,
                        onToggleHotspot: widget.onToggleHotspot,
                      );
                    },
                  ),
                ),
                if (s.notice != null)
                  Positioned(
                    left: 0,
                    right: 0,
                    top: 0,
                    child: _NoticeStrip(
                      notice: s.notice!,
                      onAccept: () => widget.onSwitchChannel(s.notice!.target),
                      onDismiss: widget.onDismissNotice,
                    ),
                  ),
              ],
            ),
          ),

          // Bottom Android navigation bar (三大金刚键)
          Container(
            height: PhoneFrame.navBarHeight,
            decoration: const BoxDecoration(
              color: McastColors.surface,
              border: Border(top: BorderSide(color: McastColors.border, width: 1)),
            ),
            child: Row(
              children: [
                Expanded(
                  child: _NavKeyButton(
                    icon: s.swapNavKeys ? 'application-menu' : 'return',
                    tooltip: s.swapNavKeys ? '多任务' : '返回',
                    enabled: s.controlEnabled,
                    onTap: s.swapNavKeys ? widget.onRecents : widget.onBack,
                  ),
                ),
                Container(width: 1, height: 22, color: McastColors.borderSubtle),
                Expanded(
                  child: _NavKeyButton(
                    icon: 'home',
                    tooltip: '主页',
                    enabled: s.controlEnabled,
                    onTap: widget.onHome,
                  ),
                ),
                Container(width: 1, height: 22, color: McastColors.borderSubtle),
                Expanded(
                  child: _NavKeyButton(
                    icon: s.swapNavKeys ? 'return' : 'application-menu',
                    tooltip: s.swapNavKeys ? '返回' : '多任务',
                    enabled: s.controlEnabled,
                    onTap: s.swapNavKeys ? widget.onBack : widget.onRecents,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _TelemetryTicker extends StatefulWidget {
  const _TelemetryTicker({required this.chips});

  final List<Widget> chips;

  @override
  State<_TelemetryTicker> createState() => _TelemetryTickerState();
}

class _TelemetryTickerState extends State<_TelemetryTicker>
    with SingleTickerProviderStateMixin {
  static const double _speedPxPerSec = 28.0;
  static const double _dwellSec = 1.4;

  final ScrollController _scroll = ScrollController();
  late final Ticker _ticker;
  Duration? _lastElapsed;
  bool _hovered = false;
  bool _forward = true;
  double _dwellLeft = _dwellSec;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_onTick)..start();
  }

  void _onTick(Duration elapsed) {
    final prev = _lastElapsed;
    _lastElapsed = elapsed;
    if (prev == null || _hovered || !_scroll.hasClients) return;

    final maxExt = _scroll.position.maxScrollExtent;
    if (maxExt <= 1.0) {
      if (_scroll.offset != 0.0) _scroll.jumpTo(0.0);
      _forward = true;
      _dwellLeft = _dwellSec;
      return;
    }

    final dt = ((elapsed - prev).inMicroseconds / 1e6).clamp(0.0, 0.1);
    if (_dwellLeft > 0) {
      _dwellLeft -= dt;
      return;
    }

    final delta = _speedPxPerSec * dt * (_forward ? 1.0 : -1.0);
    final next = (_scroll.offset + delta).clamp(0.0, maxExt);
    _scroll.jumpTo(next);
    if (_forward && next >= maxExt - 0.1) {
      _forward = false;
      _dwellLeft = _dwellSec;
    } else if (!_forward && next <= 0.1) {
      _forward = true;
      _dwellLeft = _dwellSec;
    }
  }

  void _onWheel(PointerSignalEvent event) {
    if (event is! PointerScrollEvent || !_scroll.hasClients) return;
    final maxExt = _scroll.position.maxScrollExtent;
    if (maxExt <= 0) return;
    final delta = event.scrollDelta.dx.abs() > event.scrollDelta.dy.abs()
        ? event.scrollDelta.dx
        : event.scrollDelta.dy;
    _scroll.jumpTo((_scroll.offset + delta).clamp(0.0, maxExt));
    _dwellLeft = _dwellSec;
  }

  @override
  void dispose() {
    _ticker.dispose();
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.chips.isEmpty) return const SizedBox.shrink();
    return ClipRect(
      child: Padding(
        padding: const EdgeInsets.only(right: 4),
        child: MouseRegion(
          onEnter: (_) => _hovered = true,
          onExit: (_) => _hovered = false,
          child: Listener(
            onPointerSignal: _onWheel,
            child: SingleChildScrollView(
              controller: _scroll,
              scrollDirection: Axis.horizontal,
              physics: const ClampingScrollPhysics(),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (int i = 0; i < widget.chips.length; i++) ...[
                    if (i > 0) const SizedBox(width: 5),
                    widget.chips[i],
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _TopChip extends StatelessWidget {
  const _TopChip(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: McastColors.bg,
        borderRadius: BorderRadius.circular(McastRadius.sm),
        border: Border.all(color: McastColors.border, width: 1),
      ),
      child: Text(
        text,
        style: const TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w600,
          color: McastColors.ink,
          fontFamily: 'monospace',
        ),
      ),
    );
  }
}

class _NavKeyButton extends StatefulWidget {
  const _NavKeyButton({
    required this.icon,
    required this.tooltip,
    required this.enabled,
    required this.onTap,
  });

  final String icon;
  final String tooltip;
  final bool enabled;
  final VoidCallback onTap;

  @override
  State<_NavKeyButton> createState() => _NavKeyButtonState();
}

class _NavKeyButtonState extends State<_NavKeyButton> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: widget.tooltip,
      child: MouseRegion(
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        cursor: widget.enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
        child: TactilePress(
          scale: 0.92,
          enabled: widget.enabled,
          onTap: widget.onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 110),
            color: (_hover && widget.enabled) ? McastColors.surfaceHover : McastColors.surface,
            alignment: Alignment.center,
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 160),
              child: IconParkIcon(
                widget.icon,
                key: ValueKey(widget.icon),
                size: 16.0,
                color: widget.enabled ? McastColors.ink : McastColors.textMuted,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CaptionButton extends StatefulWidget {
  const _CaptionButton({
    required this.tooltip,
    required this.onTap,
    required this.hoverBg,
    required this.hoverBorder,
    this.child,
    this.hoverIconColor = McastColors.ink,
  });

  final String tooltip;
  final VoidCallback onTap;
  final Color hoverBg;
  final Color hoverBorder;
  final Widget? child;
  final Color hoverIconColor;

  @override
  State<_CaptionButton> createState() => _CaptionButtonState();
}

class _CaptionButtonState extends State<_CaptionButton> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: widget.tooltip,
      child: MouseRegion(
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        cursor: SystemMouseCursors.click,
        child: TactilePress(
          scale: 0.9,
          onTap: widget.onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 110),
            width: 26,
            height: 24,
            margin: const EdgeInsets.only(left: 2),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: _hover ? widget.hoverBg : McastColors.surface,
              borderRadius: BorderRadius.circular(McastRadius.sm),
              border: Border.all(
                color: _hover ? widget.hoverBorder : McastColors.surface,
                width: 1,
              ),
            ),
            child: widget.child ??
                IconParkIcon(
                  'close',
                  size: 12,
                  color: _hover ? widget.hoverIconColor : McastColors.ink,
                ),
          ),
        ),
      ),
    );
  }
}

class _NoticeStrip extends StatelessWidget {
  const _NoticeStrip({
    required this.notice,
    required this.onAccept,
    required this.onDismiss,
  });

  final McastNotice notice;
  final VoidCallback onAccept;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final isPhoneTarget =
        notice.target == McastCtl.phoneOwner || notice.target == McastCtl.phoneOwner5g;
    final acceptLabel = isPhoneTarget
        ? '切换'
        : notice.target == McastCtl.pcOwner
            ? '切回'
            : null;
    final dismissLabel = isPhoneTarget
        ? '忽略'
        : notice.target == McastCtl.pcOwner
            ? '保持'
            : '知道了';

    return Container(
      padding: const EdgeInsets.fromLTRB(10, 7, 10, 7),
      decoration: const BoxDecoration(
        color: McastColors.warnSurface,
        border: Border(
          left: BorderSide(color: McastColors.warn, width: 3),
          bottom: BorderSide(color: McastColors.borderStrong, width: 1),
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              notice.text.replaceAll('\n', ' '),
              style: const TextStyle(fontSize: 11, color: McastColors.ink, height: 1.3),
            ),
          ),
          const SizedBox(width: 6),
          if (acceptLabel != null) ...[
            _MiniActionButton(label: acceptLabel, primary: true, onTap: onAccept),
            const SizedBox(width: 5),
          ],
          _MiniActionButton(label: dismissLabel, primary: false, onTap: onDismiss),
        ],
      ),
    );
  }
}

class _MiniActionButton extends StatelessWidget {
  const _MiniActionButton({required this.label, required this.primary, required this.onTap});

  final String label;
  final bool primary;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: TactilePress(
        scale: 0.94,
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
          decoration: BoxDecoration(
            color: primary ? McastColors.ink : McastColors.surface,
            borderRadius: BorderRadius.circular(McastRadius.sm),
            border: Border.all(color: McastColors.ink, width: 1),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w600,
              color: primary ? Colors.white : McastColors.ink,
            ),
          ),
        ),
      ),
    );
  }
}

class _IdleOverlay extends StatelessWidget {
  const _IdleOverlay({
    required this.snapshot,
    required this.onSetTransportMode,
    required this.onToggleHotspot,
  });

  final McastSnapshot snapshot;
  final ValueChanged<int> onSetTransportMode;
  final ValueChanged<bool> onToggleHotspot;

  Color _accentPigment() {
    if (snapshot.isPairing || snapshot.phase == 'switching') return McastColors.warn;
    if (snapshot.phase == 'error') return McastColors.danger;
    if (snapshot.phase == 'connected' || snapshot.streaming) return McastColors.ok;
    return McastColors.deepOcean;
  }

  bool _isScanningPhase() {
    final p = snapshot.phase;
    return p == 'scanning' || p == 'linking' || p == 'probing' || p == 'switching';
  }

  String _headline() {
    if (snapshot.isPairing) return '配对码';
    if (snapshot.phase == 'switching') return '切换信道';
    if (snapshot.phase == 'probing') return '检测链路';
    if (snapshot.phase == 'handshaking') return '加密握手';
    if (snapshot.phase == 'linking') return '正在连接';
    if (snapshot.phase == 'connected') return '已连接';
    if (snapshot.phase == 'error') return '连接异常';
    return '等待连接';
  }

  @override
  Widget build(BuildContext context) {
    final pigment = _accentPigment();
    final headline = _headline();
    final canSwitchMode = !snapshot.isPairing && !snapshot.streaming && !snapshot.isConnected;
    final showLan = snapshot.transportMode == McastTransportMode.lan && !snapshot.isPairing;
    final showHotspot = snapshot.transportMode == McastTransportMode.hotspot && !snapshot.isPairing;

    return Stack(
      fit: StackFit.expand,
      children: [
        WhitepaperFacetCover(
          accentColor: pigment,
          compact: false,
          activeScan: _isScanningPhase(),
        ),
        Padding(
          padding: const EdgeInsets.only(left: 26, right: 24, top: 14, bottom: 22),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 220),
                    width: 10,
                    height: 4,
                    color: pigment,
                  ),
                  const SizedBox(width: 7),
                  Text(
                    'PC DISPLAY · ${snapshot.phase.toUpperCase()}',
                    style: const TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 1.2,
                      color: McastColors.ink,
                      fontFamily: 'monospace',
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              _TransportModeBar(
                selected: snapshot.transportMode,
                enabled: canSwitchMode,
                onSelect: onSetTransportMode,
              ),
              const Spacer(),
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 220),
                switchInCurve: Curves.easeOutCubic,
                transitionBuilder: (child, anim) {
                  return FadeTransition(
                    opacity: anim,
                    child: SlideTransition(
                      position: Tween<Offset>(
                        begin: const Offset(0, 0.12),
                        end: Offset.zero,
                      ).animate(anim),
                      child: child,
                    ),
                  );
                },
                child: Container(
                  key: ValueKey('${snapshot.phase}-${snapshot.pairingCode}-${snapshot.transportMode}'),
                  decoration: BoxDecoration(
                    color: McastColors.surface,
                    borderRadius: BorderRadius.circular(McastRadius.sm),
                    border: Border.all(color: McastColors.borderStrong, width: 1.2),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: IntrinsicHeight(
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Container(width: 4.5, color: pigment),
                        Flexible(
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  headline,
                                  style: const TextStyle(
                                    fontSize: 26,
                                    fontWeight: FontWeight.w800,
                                    height: 1.1,
                                    letterSpacing: 0.4,
                                    color: McastColors.ink,
                                  ),
                                ),
                                if (snapshot.isPairing) ...[
                                  const SizedBox(height: 12),
                                  Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: snapshot.pairingCode.split('').map((d) {
                                      return Container(
                                        width: 34,
                                        height: 42,
                                        margin: const EdgeInsets.only(right: 5),
                                        alignment: Alignment.center,
                                        decoration: BoxDecoration(
                                          color: McastColors.bg,
                                          borderRadius: BorderRadius.circular(McastRadius.sm),
                                          border: Border.all(color: McastColors.ink, width: 1.5),
                                        ),
                                        child: Text(
                                          d,
                                          style: const TextStyle(
                                            fontSize: 21,
                                            fontWeight: FontWeight.w800,
                                            color: McastColors.ink,
                                            fontFamily: 'monospace',
                                          ),
                                        ),
                                      );
                                    }).toList(),
                                  ),
                                ] else if (snapshot.phase == 'error' && snapshot.status.isNotEmpty) ...[
                                  const SizedBox(height: 6),
                                  ConstrainedBox(
                                    constraints: const BoxConstraints(maxWidth: 300),
                                    child: Text(
                                      snapshot.status.replaceAll('\n', ' '),
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 12,
                                        color: McastColors.danger,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                ],
                                if (showLan) ...[
                                  const SizedBox(height: 10),
                                  _LanAddressStrip(ips: snapshot.localIps),
                                ] else if (showHotspot) ...[
                                  const SizedBox(height: 10),
                                  _HotspotPanel(
                                    snapshot: snapshot,
                                    onToggle: onToggleHotspot,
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
            ],
          ),
        ),
      ],
    );
  }
}

class _TransportModeBar extends StatelessWidget {
  const _TransportModeBar({
    required this.selected,
    required this.enabled,
    required this.onSelect,
  });

  final int selected;
  final bool enabled;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 234,
      height: 28,
      decoration: BoxDecoration(
        color: McastColors.surface,
        borderRadius: BorderRadius.circular(McastRadius.sm),
        border: Border.all(color: McastColors.borderStrong, width: 1),
      ),
      clipBehavior: Clip.antiAlias,
      child: Row(
        children: [
          for (int i = 0; i < McastTransportMode.items.length; i++) ...[
            if (i > 0) Container(width: 1, color: McastColors.border),
            Expanded(
              child: _ModeSegment(
                key: ValueKey('pc-mode-${McastTransportMode.items[i].value}'),
                label: McastTransportMode.items[i].shortLabel,
                selected: selected == McastTransportMode.items[i].value,
                enabled: enabled,
                onTap: () => onSelect(McastTransportMode.items[i].value),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _ModeSegment extends StatefulWidget {
  const _ModeSegment({
    super.key,
    required this.label,
    required this.selected,
    required this.enabled,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final bool enabled;
  final VoidCallback onTap;

  @override
  State<_ModeSegment> createState() => _ModeSegmentState();
}

class _ModeSegmentState extends State<_ModeSegment> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final bg = widget.selected
        ? McastColors.deepOcean
        : (_hover && widget.enabled ? McastColors.surfaceHover : McastColors.surface);
    final fg = widget.selected
        ? Colors.white
        : (widget.enabled ? McastColors.ink : McastColors.textMuted);

    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      cursor: widget.enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.enabled ? widget.onTap : null,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          alignment: Alignment.center,
          color: bg,
          child: Text(
            widget.label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              color: fg,
            ),
          ),
        ),
      ),
    );
  }
}

class _LanAddressStrip extends StatelessWidget {
  const _LanAddressStrip({required this.ips});

  final List<String> ips;

  @override
  Widget build(BuildContext context) {
    if (ips.isEmpty) {
      return const Text(
        '未检测到局域网 IP',
        style: TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w600,
          color: McastColors.textSecondary,
        ),
      );
    }
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 300),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text(
            '本机地址（点击复制）',
            style: TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w600,
              color: McastColors.textMuted,
            ),
          ),
          const SizedBox(height: 5),
          Wrap(
            spacing: 6,
            runSpacing: 5,
            children: ips.take(3).map((ip) => _CopyChip(text: ip)).toList(),
          ),
        ],
      ),
    );
  }
}

class _HotspotPanel extends StatelessWidget {
  const _HotspotPanel({
    required this.snapshot,
    required this.onToggle,
  });

  final McastSnapshot snapshot;
  final ValueChanged<bool> onToggle;

  @override
  Widget build(BuildContext context) {
    final active = snapshot.hotspotActive;
    final busy = snapshot.hotspotBusy;

    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 290),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (active) ...[
            if (snapshot.hotspotSsid.isNotEmpty)
              _CopyRow(label: '热点名称', value: snapshot.hotspotSsid),
            if (snapshot.hotspotPass.isNotEmpty) ...[
              const SizedBox(height: 4),
              _CopyRow(label: '热点密码', value: snapshot.hotspotPass),
            ],
            if (snapshot.hotspotIp.isNotEmpty) ...[
              const SizedBox(height: 4),
              _CopyRow(label: '热点 IP', value: snapshot.hotspotIp),
            ],
            const SizedBox(height: 8),
            _HotspotActionButton(
              key: const ValueKey('pc-hotspot-stop'),
              label: busy ? '正在关闭...' : '关闭热点',
              danger: true,
              enabled: !busy,
              onTap: () => onToggle(false),
            ),
          ] else ...[
            _HotspotActionButton(
              key: const ValueKey('pc-hotspot-start'),
              label: busy ? '正在开启...' : '开启电脑热点',
              danger: false,
              enabled: !busy,
              onTap: () => onToggle(true),
            ),
            const SizedBox(height: 6),
            const Text(
              '也可让电脑连接手机热点',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w500,
                color: McastColors.textSecondary,
              ),
            ),
            if (snapshot.localIps.isNotEmpty) ...[
              const SizedBox(height: 4),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: snapshot.localIps.take(2).map((ip) => _CopyChip(text: ip)).toList(),
              ),
            ],
            if (snapshot.hotspotError.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                snapshot.hotspotError,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w600,
                  color: McastColors.danger,
                  height: 1.3,
                ),
              ),
            ],
          ],
        ],
      ),
    );
  }
}

class _HotspotActionButton extends StatefulWidget {
  const _HotspotActionButton({
    super.key,
    required this.label,
    required this.danger,
    required this.enabled,
    required this.onTap,
  });

  final String label;
  final bool danger;
  final bool enabled;
  final VoidCallback onTap;

  @override
  State<_HotspotActionButton> createState() => _HotspotActionButtonState();
}

class _HotspotActionButtonState extends State<_HotspotActionButton> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final bg = !widget.enabled
        ? McastColors.surfaceSubtle
        : widget.danger
            ? (_hover ? const Color(0xFFB91C1C) : McastColors.danger)
            : (_hover ? McastColors.deepOcean : McastColors.ink);
    final fg = widget.enabled ? Colors.white : McastColors.textMuted;

    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      cursor: widget.enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
      child: TactilePress(
        scale: 0.97,
        enabled: widget.enabled,
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          height: 32,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(McastRadius.sm),
            border: Border.all(
              color: widget.enabled ? McastColors.ink : McastColors.border,
              width: 1,
            ),
          ),
          child: Text(
            widget.label,
            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: fg),
          ),
        ),
      ),
    );
  }
}

class _CopyChip extends StatefulWidget {
  const _CopyChip({required this.text});

  final String text;

  @override
  State<_CopyChip> createState() => _CopyChipState();
}

class _CopyChipState extends State<_CopyChip> {
  bool _copied = false;

  void _copy() {
    Clipboard.setData(ClipboardData(text: widget.text));
    setState(() => _copied = true);
    Future.delayed(const Duration(milliseconds: 1200), () {
      if (mounted) setState(() => _copied = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: TactilePress(
        scale: 0.95,
        onTap: _copy,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          decoration: BoxDecoration(
            color: McastColors.bg,
            borderRadius: BorderRadius.circular(McastRadius.sm),
            border: Border.all(
              color: _copied ? McastColors.ok : McastColors.borderStrong,
              width: 1,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                widget.text,
                style: const TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: McastColors.ink,
                  fontFamily: 'monospace',
                ),
              ),
              const SizedBox(width: 5),
              IconParkIcon(
                _copied ? 'check' : 'copy',
                size: 11,
                color: _copied ? McastColors.ok : McastColors.textMuted,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CopyRow extends StatefulWidget {
  const _CopyRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  State<_CopyRow> createState() => _CopyRowState();
}

class _CopyRowState extends State<_CopyRow> {
  bool _copied = false;

  void _copy() {
    Clipboard.setData(ClipboardData(text: widget.value));
    setState(() => _copied = true);
    Future.delayed(const Duration(milliseconds: 1200), () {
      if (mounted) setState(() => _copied = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: _copy,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          decoration: BoxDecoration(
            color: McastColors.bg,
            borderRadius: BorderRadius.circular(McastRadius.sm),
            border: Border.all(
              color: _copied ? McastColors.ok : McastColors.border,
              width: 1,
            ),
          ),
          child: Row(
            children: [
              Text(
                widget.label,
                style: const TextStyle(
                  fontSize: 10.5,
                  color: McastColors.textSecondary,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  widget.value,
                  textAlign: TextAlign.right,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: McastColors.ink,
                    fontFamily: 'monospace',
                  ),
                ),
              ),
              const SizedBox(width: 5),
              IconParkIcon(
                _copied ? 'check' : 'copy',
                size: 11,
                color: _copied ? McastColors.ok : McastColors.textMuted,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
