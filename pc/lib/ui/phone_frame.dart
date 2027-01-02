import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:mcast_shared/mcast_shared.dart';

enum PhoneResizeEdge { left, right, top, bottom, topLeft, bottomLeft, bottomRight }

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
    required this.onOpenSystemSettings,
    required this.onSetTransportMode,
    required this.onSetFileOnly,
    required this.onRequestStartCast,
    required this.onToggleHotspot,
    required this.onOpenFiles,
    this.quarterTurns = 0,
    this.isMaximized = false,
    this.isFullscreen = false,
    this.onToggleMaximize,
    this.onResizeStart,
    this.onResizeUpdate,
    this.onResizeEnd,
    this.toast,
    this.onToast,
  });

  final McastSnapshot snapshot;
  final int textureId;
  final double width;
  final double height;
  final int quarterTurns;
  final bool isMaximized;
  final bool isFullscreen;
  final VoidCallback? onToggleMaximize;
  final ValueChanged<PhoneResizeEdge>? onResizeStart;
  final VoidCallback? onResizeUpdate;
  final VoidCallback? onResizeEnd;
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
  final ValueChanged<String> onOpenSystemSettings;
  final ValueChanged<int> onSetTransportMode;
  final ValueChanged<bool> onSetFileOnly;
  final VoidCallback onRequestStartCast;
  final ValueChanged<bool> onToggleHotspot;
  final VoidCallback onOpenFiles;
  final ({int id, String text, String kind})? toast;
  final void Function(String text, {String kind})? onToast;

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
    final u = (local.dx / box.width.clamp(1.0, double.infinity)).clamp(0.0, 1.0);
    final v = (local.dy / box.height.clamp(1.0, double.infinity)).clamp(0.0, 1.0);
    return switch (widget.quarterTurns % 4) {
      1 => Offset(v, 1.0 - u),
      2 => Offset(1.0 - u, 1.0 - v),
      3 => Offset(1.0 - v, u),
      _ => Offset(u, v),
    };
  }

  Color _stateColor(McastPalette p) {
    if (widget.snapshot.streaming || widget.snapshot.phase == 'connected') return p.ok;
    if (widget.snapshot.isPairing || widget.snapshot.phase == 'switching') return p.warn;
    if (widget.snapshot.phase == 'error') return p.danger;
    if (widget.snapshot.phase == 'scanning' || widget.snapshot.phase == 'idle') {
      return p.steelMid;
    }
    return p.deepOcean;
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
    final p = McastColors.of(context);
    final t = McastStrings.of(context);
    final s = widget.snapshot;
    final stateColor = _stateColor(p);
    final bw = McastBorder.px(context);
    final showChips = s.isConnected || s.streaming;
    final showChrome = !widget.isFullscreen;
    final canResize =
        !widget.isMaximized && !widget.isFullscreen && widget.onResizeStart != null;
    final swapped = widget.quarterTurns.isOdd;
    final dispW = swapped ? s.videoH : s.videoW;
    final dispH = swapped ? s.videoW : s.videoH;
    final videoAspect = (dispW > 0 && dispH > 0) ? (dispW / dispH) : null;

    Widget frameContent = Container(
      width: widget.width,
      height: widget.height,
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.zero,
      ),
      foregroundDecoration: widget.isFullscreen
          ? null
          : BoxDecoration(
              borderRadius: BorderRadius.zero,
              border: widget.isMaximized
                  ? Border(right: BorderSide(color: p.border, width: bw))
                  : Border.all(color: p.borderStrong, width: bw),
            ),
      clipBehavior: Clip.hardEdge,
      child: Column(
        children: [
          if (showChrome)
            // Slim top bar with real-time link telemetry (channel, bandwidth, fps/rtt)
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onPanStart: widget.isMaximized ? null : (_) => widget.onStartDrag(),
              onDoubleTap: widget.onToggleMaximize,
              child: Container(
                height: PhoneFrame.headerHeight,
                padding: const EdgeInsets.only(left: 11, right: 5),
                decoration: BoxDecoration(
                  color: p.surface,
                  border: Border(bottom: BorderSide(color: p.border, width: bw)),
                ),
                child: Row(
                  children: [
                    const McastLogo(size: 20, variant: McastLogoVariant.pc),
                    const SizedBox(width: 7),
                    Text(
                      'MCAST',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1.4,
                        color: p.ink,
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
                                if (t.channelLabel(s).isNotEmpty) _TopChip(t.channelLabel(s)),
                                if (s.streaming) ...[
                                  _TopChip('${s.mbps.toStringAsFixed(1)} Mbps'),
                                  _TopChip('${s.fps.round()} fps · ${s.rttMs.toStringAsFixed(0)} ms'),
                                ],
                              ],
                            )
                          : const SizedBox.shrink(),
                    ),
                    _CaptionButton(
                      tooltip: t.minimize,
                      hoverBg: p.surfaceHover,
                      hoverBorder: p.borderStrong,
                      onTap: widget.onMinimize,
                      child: Container(width: 10, height: 1.5, color: p.ink),
                    ),
                    _CaptionButton(
                      key: const ValueKey('pc-maximize-btn'),
                      tooltip: widget.isMaximized ? t.restoreWindow : t.maximize,
                      hoverBg: p.surfaceHover,
                      hoverBorder: p.borderStrong,
                      onTap: widget.onToggleMaximize ?? () {},
                      child: IconParkIcon(
                        widget.isMaximized ? 'restore' : 'maximize',
                        size: 12,
                        color: p.ink,
                      ),
                    ),
                    _CaptionButton(
                      tooltip: s.closeToTray ? t.hideToTray : t.exitApp,
                      hoverBg: p.danger,
                      hoverBorder: p.danger,
                      onTap: widget.onClose,
                      hoverIconColor: Colors.white,
                    ),
                  ],
                ),
              ),
            ),

          // Idle-mode notice sits in layout flow so it never covers the mode bar.
          if (!s.streaming && s.notice != null)
            _NoticeStrip(
              notice: s.notice!,
              onAccept: () => widget.onSwitchChannel(s.notice!.target),
              onOpenSystemSettings: widget.onOpenSystemSettings,
              onDismiss: widget.onDismissNotice,
            ),

          // Video canvas or animated cool-tech whitepaper idle cover (streaming notice floats on top)
          Expanded(
            child: Stack(
              fit: StackFit.expand,
              children: [
                Focus(
                  focusNode: _focusNode,
                  onKeyEvent: _handleKey,
                  child: Builder(
                    builder: (context) {
                      if (s.streaming && widget.textureId >= 0) {
                        Widget videoBox = LayoutBuilder(
                          builder: (context, constraints) {
                            final box = Size(constraints.maxWidth, constraints.maxHeight);
                            return Listener(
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
                                  final rawDy = (-signal.scrollDelta.dy * 2.0).round();
                                  final dy = (widget.quarterTurns % 4 == 2) ? -rawDy : rawDy;
                                  if (dy != 0) {
                                    widget.onControl(McastCtl.scroll(n.dx, n.dy, dy));
                                  }
                                }
                              },
                              child: RotatedBox(
                                quarterTurns: widget.quarterTurns % 4,
                                child: Texture(textureId: widget.textureId),
                              ),
                            );
                          },
                        );
                        if (videoAspect != null) {
                          videoBox = AspectRatio(aspectRatio: videoAspect, child: videoBox);
                        }
                        return GestureDetector(
                          behavior: HitTestBehavior.translucent,
                          onTapDown: (_) => _focusNode.requestFocus(),
                          child: ColoredBox(
                            color: Colors.black,
                            child: Center(child: videoBox),
                          ),
                        );
                      }
                      return _IdleOverlay(
                        snapshot: s,
                        onSetTransportMode: widget.onSetTransportMode,
                        onSetFileOnly: widget.onSetFileOnly,
                        onRequestStartCast: widget.onRequestStartCast,
                        onToggleHotspot: widget.onToggleHotspot,
                        onOpenFiles: widget.onOpenFiles,
                        onCopied: (label) => widget.onToast?.call(label, kind: 'ok'),
                      );
                    },
                  ),
                ),
                if (s.streaming && s.notice != null)
                  Positioned(
                    left: 0,
                    right: 0,
                    top: widget.isFullscreen ? 54 : 0,
                    child: _NoticeStrip(
                      notice: s.notice!,
                      onAccept: () => widget.onSwitchChannel(s.notice!.target),
                      onOpenSystemSettings: widget.onOpenSystemSettings,
                      onDismiss: widget.onDismissNotice,
                    ),
                  ),
                Positioned(
                  left: 14,
                  right: 14,
                  top: s.streaming ? null : (widget.isFullscreen ? 58 : 72),
                  bottom: s.streaming ? 14 : null,
                  child: IgnorePointer(
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 180),
                      switchInCurve: Curves.easeOutCubic,
                      switchOutCurve: Curves.easeInCubic,
                      transitionBuilder: (child, anim) => FadeTransition(
                        opacity: anim,
                        child: SlideTransition(
                          position: Tween<Offset>(
                            begin: Offset(0, s.streaming ? 0.25 : -0.25),
                            end: Offset.zero,
                          ).animate(anim),
                          child: child,
                        ),
                      ),
                      child: widget.toast != null
                          ? _PcToastBanner(
                              key: ValueKey('toast-${widget.toast!.id}'),
                              text: t.localizeNativeText(widget.toast!.text),
                              kind: widget.toast!.kind,
                              alignTop: !s.streaming,
                            )
                          : const SizedBox.shrink(key: ValueKey('toast-empty')),
                    ),
                  ),
                ),
              ],
            ),
          ),

          if (showChrome)
            // Bottom Android navigation bar (三大金刚键)
            Container(
              height: PhoneFrame.navBarHeight,
              decoration: BoxDecoration(
                color: p.surface,
                border: Border(top: BorderSide(color: p.border, width: bw)),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: _NavKeyButton(
                      icon: s.swapNavKeys ? 'application-menu' : 'return',
                      tooltip: s.swapNavKeys ? t.recents : t.back,
                      enabled: s.controlEnabled,
                      onTap: s.swapNavKeys ? widget.onRecents : widget.onBack,
                    ),
                  ),
                  Container(width: bw, height: 22, color: p.borderSubtle),
                  Expanded(
                    child: _NavKeyButton(
                      icon: 'home',
                      tooltip: t.home,
                      enabled: s.controlEnabled,
                      onTap: widget.onHome,
                    ),
                  ),
                  Container(width: bw, height: 22, color: p.borderSubtle),
                  Expanded(
                    child: _NavKeyButton(
                      icon: s.swapNavKeys ? 'return' : 'application-menu',
                      tooltip: s.swapNavKeys ? t.back : t.recents,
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

    if (!canResize) {
      return frameContent;
    }

    return SizedBox(
      width: widget.width,
      height: widget.height,
      child: Stack(
        children: [
          frameContent,
          Positioned(
            left: 0,
            top: 10,
            bottom: 10,
            width: 6,
            child: _ResizeHandle(
              cursor: SystemMouseCursors.resizeLeftRight,
              onStart: () => widget.onResizeStart!(PhoneResizeEdge.left),
              onUpdate: () => widget.onResizeUpdate?.call(),
              onEnd: () => widget.onResizeEnd?.call(),
            ),
          ),
          Positioned(
            right: 0,
            top: PhoneFrame.headerHeight,
            bottom: 10,
            width: 6,
            child: _ResizeHandle(
              cursor: SystemMouseCursors.resizeLeftRight,
              onStart: () => widget.onResizeStart!(PhoneResizeEdge.right),
              onUpdate: () => widget.onResizeUpdate?.call(),
              onEnd: () => widget.onResizeEnd?.call(),
            ),
          ),
          Positioned(
            left: 10,
            right: 96,
            top: 0,
            height: 5,
            child: _ResizeHandle(
              cursor: SystemMouseCursors.resizeUpDown,
              onStart: () => widget.onResizeStart!(PhoneResizeEdge.top),
              onUpdate: () => widget.onResizeUpdate?.call(),
              onEnd: () => widget.onResizeEnd?.call(),
            ),
          ),
          Positioned(
            left: 10,
            right: 10,
            bottom: 0,
            height: 6,
            child: _ResizeHandle(
              cursor: SystemMouseCursors.resizeUpDown,
              onStart: () => widget.onResizeStart!(PhoneResizeEdge.bottom),
              onUpdate: () => widget.onResizeUpdate?.call(),
              onEnd: () => widget.onResizeEnd?.call(),
            ),
          ),
          Positioned(
            left: 0,
            top: 0,
            width: 10,
            height: 10,
            child: _ResizeHandle(
              cursor: SystemMouseCursors.resizeUpLeftDownRight,
              onStart: () => widget.onResizeStart!(PhoneResizeEdge.topLeft),
              onUpdate: () => widget.onResizeUpdate?.call(),
              onEnd: () => widget.onResizeEnd?.call(),
            ),
          ),
          Positioned(
            left: 0,
            bottom: 0,
            width: 10,
            height: 10,
            child: _ResizeHandle(
              cursor: SystemMouseCursors.resizeUpRightDownLeft,
              onStart: () => widget.onResizeStart!(PhoneResizeEdge.bottomLeft),
              onUpdate: () => widget.onResizeUpdate?.call(),
              onEnd: () => widget.onResizeEnd?.call(),
            ),
          ),
          Positioned(
            right: 0,
            bottom: 0,
            width: 10,
            height: 10,
            child: _ResizeHandle(
              cursor: SystemMouseCursors.resizeUpLeftDownRight,
              onStart: () => widget.onResizeStart!(PhoneResizeEdge.bottomRight),
              onUpdate: () => widget.onResizeUpdate?.call(),
              onEnd: () => widget.onResizeEnd?.call(),
            ),
          ),
        ],
      ),
    );
  }
}

class _ResizeHandle extends StatelessWidget {
  const _ResizeHandle({
    required this.cursor,
    required this.onStart,
    required this.onUpdate,
    required this.onEnd,
  });

  final MouseCursor cursor;
  final VoidCallback onStart;
  final VoidCallback onUpdate;
  final VoidCallback onEnd;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: cursor,
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onPanStart: (_) => onStart(),
        onPanUpdate: (_) => onUpdate(),
        onPanEnd: (_) => onEnd(),
        onPanCancel: onEnd,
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
    final p = McastColors.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: p.bg,
        borderRadius: BorderRadius.circular(McastRadius.sm),
        border: Border.all(color: p.border, width: McastBorder.px(context)),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w600,
          color: p.ink,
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
    final p = McastColors.of(context);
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
            color: (_hover && widget.enabled) ? p.surfaceHover : p.surface,
            alignment: Alignment.center,
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 160),
              child: IconParkIcon(
                widget.icon,
                key: ValueKey(widget.icon),
                size: 16.0,
                color: widget.enabled ? p.ink : p.textMuted,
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
    super.key,
    required this.tooltip,
    required this.onTap,
    required this.hoverBg,
    required this.hoverBorder,
    this.child,
    this.hoverIconColor,
  });

  final String tooltip;
  final VoidCallback onTap;
  final Color hoverBg;
  final Color hoverBorder;
  final Widget? child;
  final Color? hoverIconColor;

  @override
  State<_CaptionButton> createState() => _CaptionButtonState();
}

class _CaptionButtonState extends State<_CaptionButton> {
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
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 110),
            width: 26,
            height: 24,
            margin: const EdgeInsets.only(left: 2),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: _hover ? widget.hoverBg : p.surface,
              borderRadius: BorderRadius.circular(McastRadius.sm),
              border: Border.all(
                color: _hover ? widget.hoverBorder : p.surface,
                width: McastBorder.px(context),
              ),
            ),
            child: widget.child ??
                IconParkIcon(
                  'close',
                  size: 12,
                  color: _hover ? (widget.hoverIconColor ?? p.ink) : p.ink,
                ),
          ),
        ),
      ),
    );
  }
}

class _PcToastBanner extends StatelessWidget {
  const _PcToastBanner({
    super.key,
    required this.text,
    required this.kind,
    this.alignTop = false,
  });

  final String text;
  final String kind;
  final bool alignTop;

  @override
  Widget build(BuildContext context) {
    final p = McastColors.of(context);
    final stripe = switch (kind) {
      'ok' => p.ok,
      'warn' => p.warn,
      'error' => p.danger,
      _ => p.deepOcean,
    };

    return Align(
      alignment: alignTop ? Alignment.topCenter : Alignment.bottomCenter,
      child: Container(
        constraints: const BoxConstraints(maxWidth: 360),
        decoration: BoxDecoration(
          color: p.surface,
          borderRadius: BorderRadius.circular(McastRadius.sm),
        ),
        foregroundDecoration: BoxDecoration(
          borderRadius: BorderRadius.circular(McastRadius.sm),
          border: Border.all(color: p.borderStrong, width: McastBorder.px(context)),
        ),
        clipBehavior: Clip.antiAlias,
        child: IntrinsicHeight(
          child: Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(width: 3.5, color: stripe),
              Flexible(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
                  child: Text(
                    text,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: p.ink,
                      height: 1.3,
                    ),
                  ),
                ),
              ),
            ],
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
    required this.onOpenSystemSettings,
    required this.onDismiss,
  });

  final McastNotice notice;
  final VoidCallback onAccept;
  final ValueChanged<String> onOpenSystemSettings;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final p = McastColors.of(context);
    final t = McastStrings.of(context);
    final isPhoneTarget =
        notice.target == McastCtl.phoneOwner || notice.target == McastCtl.phoneOwner5g;
    final (String? settingsPage, String? settingsLabel) = switch (notice.target) {
      McastNoticeAction.openFirewall => ('firewall', t.noticeOpenFirewall),
      McastNoticeAction.openWifi => ('wifi', t.noticeOpenWifi),
      McastNoticeAction.openBluetooth => ('bluetooth', t.noticeOpenBluetooth),
      _ => (null, null),
    };
    final acceptLabel = settingsLabel ??
        (isPhoneTarget
            ? t.noticeSwitch
            : notice.target == McastCtl.pcOwner
                ? t.noticeSwitchBack
                : null);
    final dismissLabel = isPhoneTarget
        ? t.noticeIgnore
        : notice.target == McastCtl.pcOwner
            ? t.noticeKeep
            : t.noticeGotIt;

    return Container(
      padding: const EdgeInsets.fromLTRB(10, 7, 10, 7),
      decoration: BoxDecoration(
        color: p.warnSurface,
        border: Border(
          left: BorderSide(color: p.warn, width: 3),
          bottom: BorderSide(color: p.borderStrong, width: McastBorder.px(context)),
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              t.localizeNativeText(notice.text).replaceAll('\n', ' '),
              style: TextStyle(fontSize: 11, color: p.ink, height: 1.3),
            ),
          ),
          const SizedBox(width: 6),
          if (acceptLabel != null) ...[
            _MiniActionButton(
              label: acceptLabel,
              primary: true,
              onTap: settingsPage != null ? () => onOpenSystemSettings(settingsPage) : onAccept,
            ),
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
    final p = McastColors.of(context);
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: TactilePress(
        scale: 0.94,
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
          decoration: BoxDecoration(
            color: primary ? p.actionFill : p.surface,
            borderRadius: BorderRadius.circular(McastRadius.sm),
            border: Border.all(
              color: primary ? p.buttonBorderStrong : p.borderStrong,
              width: McastBorder.px(context),
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w600,
              color: primary ? p.onAction : p.ink,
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
    required this.onSetFileOnly,
    required this.onRequestStartCast,
    required this.onToggleHotspot,
    required this.onOpenFiles,
    this.onCopied,
  });

  final McastSnapshot snapshot;
  final ValueChanged<int> onSetTransportMode;
  final ValueChanged<bool> onSetFileOnly;
  final VoidCallback onRequestStartCast;
  final ValueChanged<bool> onToggleHotspot;
  final VoidCallback onOpenFiles;
  final ValueChanged<String>? onCopied;

  Color _accentPigment(McastPalette p) {
    if (snapshot.isPairing || snapshot.phase == 'switching') return p.warn;
    if (snapshot.phase == 'error') return p.danger;
    if (snapshot.phase == 'connected' || snapshot.streaming) return p.ok;
    return p.deepOcean;
  }

  bool _isScanningPhase() {
    final p = snapshot.phase;
    return p == 'scanning' || p == 'linking' || p == 'probing' || p == 'switching';
  }

  @override
  Widget build(BuildContext context) {
    final p = McastColors.of(context);
    final t = McastStrings.of(context);
    final bw = McastBorder.px(context);
    final pigment = _accentPigment(p);
    final headline = t.frameHeadline(snapshot);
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
              SizedBox(
                height: 14,
                child: Row(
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
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 1.2,
                        color: p.ink,
                        fontFamily: 'monospace',
                        height: 1.0,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(
                    flex: 3,
                    child: _TransportModeBar(
                      selected: snapshot.transportMode,
                      enabled: canSwitchMode,
                      onSelect: onSetTransportMode,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    flex: 2,
                    child: _SessionPurposeBar(
                      fileOnly: snapshot.fileOnly,
                      enabled: canSwitchMode,
                      onSelect: onSetFileOnly,
                    ),
                  ),
                ],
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
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Container(width: 4.5, color: pigment),
                        Flexible(
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(16, 13, 16, 13),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  headline,
                                  style: TextStyle(
                                    fontSize: 26,
                                    fontWeight: FontWeight.w800,
                                    height: 1.0,
                                    letterSpacing: 0.4,
                                    color: p.ink,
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
                                          color: p.bg,
                                          borderRadius: BorderRadius.circular(McastRadius.sm),
                                          border: Border.all(color: p.ink, width: McastBorder.px(context, 1.5)),
                                        ),
                                        child: Text(
                                          d,
                                          style: TextStyle(
                                            fontSize: 21,
                                            fontWeight: FontWeight.w800,
                                            color: p.ink,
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
                                      t.localizeNativeText(snapshot.status).replaceAll('\n', ' '),
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: p.danger,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                ] else if (snapshot.phase == 'connected' && !snapshot.streaming) ...[
                                  if (snapshot.status.isNotEmpty) ...[
                                    const SizedBox(height: 6),
                                    ConstrainedBox(
                                      constraints: const BoxConstraints(maxWidth: 280),
                                      child: Text(
                                        t.localizeNativeText(snapshot.status).replaceAll('\n', ' '),
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 11.5,
                                          color: p.textSecondary,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                  ],
                                  const SizedBox(height: 10),
                                  Wrap(
                                    spacing: 8,
                                    runSpacing: 6,
                                    children: [
                                      _HotspotActionButton(
                                        key: const ValueKey('pc-connected-open-files'),
                                        label: t.openFilesBtn,
                                        danger: false,
                                        enabled: true,
                                        onTap: onOpenFiles,
                                      ),
                                      _HotspotActionButton(
                                        key: const ValueKey('pc-connected-start-cast'),
                                        label: t.startCastBtn,
                                        danger: false,
                                        enabled: true,
                                        onTap: onRequestStartCast,
                                      ),
                                    ],
                                  ),
                                ],
                                if (showLan) ...[
                                  const SizedBox(height: 10),
                                  _LanAddressStrip(ips: snapshot.localIps, onCopied: onCopied),
                                ] else if (showHotspot) ...[
                                  const SizedBox(height: 10),
                                  _HotspotPanel(
                                    snapshot: snapshot,
                                    onToggle: onToggleHotspot,
                                    onCopied: onCopied,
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
    final p = McastColors.of(context);
    final t = McastStrings.of(context);
    final bw = McastBorder.px(context);
    return Container(
      height: 28,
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
          for (int i = 0; i < McastTransportMode.items.length; i++) ...[
            if (i > 0) Container(width: bw, color: p.border),
            Expanded(
              child: _ModeSegment(
                key: ValueKey('pc-mode-${McastTransportMode.items[i].value}'),
                label: t.transportModeLabel(McastTransportMode.items[i].value),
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

class _SessionPurposeBar extends StatelessWidget {
  const _SessionPurposeBar({
    required this.fileOnly,
    required this.enabled,
    required this.onSelect,
  });

  final bool fileOnly;
  final bool enabled;
  final ValueChanged<bool> onSelect;

  @override
  Widget build(BuildContext context) {
    final p = McastColors.of(context);
    final t = McastStrings.of(context);
    final bw = McastBorder.px(context);
    return Container(
      height: 28,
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
          Expanded(
            child: _ModeSegment(
              key: const ValueKey('pc-purpose-cast'),
              label: t.modeCast,
              selected: !fileOnly,
              enabled: enabled,
              onTap: () => onSelect(false),
            ),
          ),
          Container(width: bw, color: p.border),
          Expanded(
            child: _ModeSegment(
              key: const ValueKey('pc-purpose-file-only'),
              label: t.modeFileOnly,
              selected: fileOnly,
              enabled: enabled,
              selectedBg: p.ok,
              onTap: () => onSelect(true),
            ),
          ),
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
    this.selectedBg,
  });

  final String label;
  final bool selected;
  final bool enabled;
  final VoidCallback onTap;
  final Color? selectedBg;

  @override
  State<_ModeSegment> createState() => _ModeSegmentState();
}

class _ModeSegmentState extends State<_ModeSegment> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final p = McastColors.of(context);
    final bg = widget.selected
        ? (widget.selectedBg ?? p.deepOcean)
        : (_hover && widget.enabled ? p.surfaceHover : p.surface);
    final fg = widget.selected
        ? (widget.selectedBg != null ? Colors.white : p.onAction)
        : (widget.enabled ? p.ink : p.textMuted);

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
              fontSize: 11.0,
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
  const _LanAddressStrip({required this.ips, this.onCopied});

  final List<String> ips;
  final ValueChanged<String>? onCopied;

  @override
  Widget build(BuildContext context) {
    final p = McastColors.of(context);
    final t = McastStrings.of(context);
    if (ips.isEmpty) {
      return Text(
        t.noLanIp,
        style: TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w600,
          color: p.textSecondary,
        ),
      );
    }
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 300),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            t.localIpCopyHint,
            style: TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w600,
              color: p.textMuted,
            ),
          ),
          const SizedBox(height: 5),
          Wrap(
            spacing: 6,
            runSpacing: 5,
            children: ips
                .take(3)
                .map((ip) => _CopyChip(
                      text: ip,
                      onCopied: () => onCopied?.call(t.copiedLocalIp(ip)),
                    ))
                .toList(),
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
    this.onCopied,
  });

  final McastSnapshot snapshot;
  final ValueChanged<bool> onToggle;
  final ValueChanged<String>? onCopied;

  @override
  Widget build(BuildContext context) {
    final p = McastColors.of(context);
    final t = McastStrings.of(context);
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
              _CopyRow(
                label: t.hotspotName,
                value: snapshot.hotspotSsid,
                onCopied: () => onCopied?.call(t.copiedLabel(t.hotspotName)),
              ),
            if (snapshot.hotspotPass.isNotEmpty) ...[
              const SizedBox(height: 4),
              _CopyRow(
                label: t.hotspotPassword,
                value: snapshot.hotspotPass,
                onCopied: () => onCopied?.call(t.copiedLabel(t.hotspotPassword)),
              ),
            ],
            if (snapshot.hotspotIp.isNotEmpty) ...[
              const SizedBox(height: 4),
              _CopyRow(
                label: t.hotspotIp,
                value: snapshot.hotspotIp,
                onCopied: () => onCopied?.call(t.copiedLabel(t.hotspotIp)),
              ),
            ],
            const SizedBox(height: 8),
            _HotspotActionButton(
              key: const ValueKey('pc-hotspot-stop'),
              label: busy ? t.hotspotStopping : t.hotspotStop,
              danger: true,
              enabled: !busy,
              onTap: () => onToggle(false),
            ),
          ] else ...[
            _HotspotActionButton(
              key: const ValueKey('pc-hotspot-start'),
              label: busy ? t.hotspotStarting : t.hotspotStart,
              danger: false,
              enabled: !busy,
              onTap: () => onToggle(true),
            ),
            const SizedBox(height: 6),
            Text(
              t.hotspotJoinPhoneHint,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w500,
                color: p.textSecondary,
              ),
            ),
            if (snapshot.localIps.isNotEmpty) ...[
              const SizedBox(height: 4),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: snapshot.localIps
                    .take(2)
                    .map((ip) => _CopyChip(
                          text: ip,
                          onCopied: () => onCopied?.call(t.copiedLocalIp(ip)),
                        ))
                    .toList(),
              ),
            ],
            if (snapshot.hotspotError.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                t.localizeNativeText(snapshot.hotspotError),
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w600,
                  color: p.danger,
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
    final p = McastColors.of(context);
    final bg = !widget.enabled
        ? p.surfaceSubtle
        : widget.danger
            ? (_hover ? const Color(0xFF991B1B) : p.danger)
            : (_hover ? p.signalBlue : p.actionFill);
    final fg = !widget.enabled
        ? p.textMuted
        : (widget.danger ? Colors.white : p.onAction);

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
              color: widget.enabled ? p.buttonBorderStrong : p.border,
              width: McastBorder.px(context),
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
  const _CopyChip({required this.text, this.onCopied});

  final String text;
  final VoidCallback? onCopied;

  @override
  State<_CopyChip> createState() => _CopyChipState();
}

class _CopyChipState extends State<_CopyChip> {
  bool _copied = false;

  void _copy() {
    Clipboard.setData(ClipboardData(text: widget.text));
    widget.onCopied?.call();
    setState(() => _copied = true);
    Future.delayed(const Duration(milliseconds: 1200), () {
      if (mounted) setState(() => _copied = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = McastColors.of(context);
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: TactilePress(
        scale: 0.95,
        onTap: _copy,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          decoration: BoxDecoration(
            color: p.bg,
            borderRadius: BorderRadius.circular(McastRadius.sm),
            border: Border.all(
              color: _copied ? p.ok : p.borderStrong,
              width: McastBorder.px(context),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                widget.text,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: p.ink,
                  fontFamily: 'monospace',
                ),
              ),
              const SizedBox(width: 5),
              IconParkIcon(
                _copied ? 'check' : 'copy',
                size: 11,
                color: _copied ? p.ok : p.textMuted,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CopyRow extends StatefulWidget {
  const _CopyRow({required this.label, required this.value, this.onCopied});

  final String label;
  final String value;
  final VoidCallback? onCopied;

  @override
  State<_CopyRow> createState() => _CopyRowState();
}

class _CopyRowState extends State<_CopyRow> {
  bool _copied = false;

  void _copy() {
    Clipboard.setData(ClipboardData(text: widget.value));
    widget.onCopied?.call();
    setState(() => _copied = true);
    Future.delayed(const Duration(milliseconds: 1200), () {
      if (mounted) setState(() => _copied = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = McastColors.of(context);
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: _copy,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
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
                style: TextStyle(
                  fontSize: 10.5,
                  color: p.textSecondary,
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
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: p.ink,
                    fontFamily: 'monospace',
                  ),
                ),
              ),
              const SizedBox(width: 5),
              IconParkIcon(
                _copied ? 'check' : 'copy',
                size: 11,
                color: _copied ? p.ok : p.textMuted,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
