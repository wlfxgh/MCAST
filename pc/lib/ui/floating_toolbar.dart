import 'package:flutter/material.dart';
import 'package:mcast_shared/mcast_shared.dart';

/// Detached floating architectural side toolbar aligned to the main window height.
class FloatingToolbar extends StatelessWidget {
  const FloatingToolbar({
    super.key,
    required this.snapshot,
    required this.height,
    required this.infoOpen,
    required this.settingsOpen,
    required this.filesOpen,
    required this.aboutOpen,
    required this.onToggleAudio,
    required this.onPullClipboard,
    required this.onToggleFiles,
    required this.onRotateLeft,
    required this.onRotateRight,
    required this.onToggleFullscreen,
    required this.onResetWindowSize,
    required this.onTogglePin,
    required this.onToggleInfo,
    required this.onToggleSettings,
    required this.onToggleAbout,
    required this.onDisconnect,
    this.isFullscreen = false,
    this.docked = false,
  });

  static const double width = 52.0;

  final McastSnapshot snapshot;
  final double height;
  final bool infoOpen;
  final bool settingsOpen;
  final bool filesOpen;
  final bool aboutOpen;
  final bool isFullscreen;
  final bool docked;
  final VoidCallback onToggleAudio;
  final VoidCallback onPullClipboard;
  final VoidCallback onToggleFiles;
  final VoidCallback onRotateLeft;
  final VoidCallback onRotateRight;
  final VoidCallback onToggleFullscreen;
  final VoidCallback onResetWindowSize;
  final VoidCallback onTogglePin;
  final VoidCallback onToggleInfo;
  final VoidCallback onToggleSettings;
  final VoidCallback onToggleAbout;
  final VoidCallback onDisconnect;

  @override
  Widget build(BuildContext context) {
    final p = McastColors.of(context);
    final t = McastStrings.of(context);
    final bw = McastBorder.px(context);
    final audioOn = snapshot.audioEnabled;
    final pinned = snapshot.alwaysOnTop;

    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.zero,
      ),
      foregroundDecoration: BoxDecoration(
        borderRadius: BorderRadius.zero,
        border: docked
            ? Border(left: BorderSide(color: p.border, width: bw))
            : Border.all(color: p.borderStrong, width: bw),
      ),
      clipBehavior: Clip.hardEdge,
      child: Column(
        children: [
          const FacetAccentStrip(height: 4),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _ToolButton(
                    icon: audioOn ? 'volume-notice' : 'volume-mute',
                    tooltip: audioOn ? t.tbMute : t.tbAudio,
                    activeColor: audioOn ? p.deepOcean : null,
                    onTap: onToggleAudio,
                  ),
                  const SizedBox(height: 6),
                  _ToolButton(
                    icon: 'clipboard',
                    tooltip: t.tbClip,
                    enabled: snapshot.clipboardEnabled,
                    onTap: onPullClipboard,
                  ),
                  const SizedBox(height: 6),
                  _ToolButton(
                    icon: 'file-transfer',
                    tooltip: t.tbFiles,
                    activeColor: filesOpen
                        ? p.deepOcean
                        : (snapshot.hasActiveTransfer ? p.ok : null),
                    onTap: onToggleFiles,
                  ),
                  const SizedBox(height: 6),
                  _ToolButton(
                    icon: 'rotate-ccw',
                    tooltip: t.tbRotateLeft,
                    enabled: snapshot.streaming,
                    onTap: onRotateLeft,
                  ),
                  const SizedBox(height: 6),
                  _ToolButton(
                    icon: 'rotate-cw',
                    tooltip: t.tbRotateRight,
                    enabled: snapshot.streaming,
                    onTap: onRotateRight,
                  ),
                  const SizedBox(height: 6),
                  _ToolButton(
                    key: const ValueKey('pc-tb-fullscreen'),
                    icon: isFullscreen ? 'fullscreen-exit' : 'fullscreen',
                    tooltip: isFullscreen ? t.tbExitFullscreen : t.tbFullscreen,
                    activeColor: isFullscreen ? p.deepOcean : null,
                    onTap: onToggleFullscreen,
                  ),
                  const SizedBox(height: 6),
                  _ToolButton(
                    key: const ValueKey('pc-tb-reset-size'),
                    icon: 'reset-size',
                    tooltip: t.tbResetSize,
                    onTap: onResetWindowSize,
                  ),
                  const SizedBox(height: 6),
                  _ToolButton(
                    icon: 'pushpin',
                    tooltip: pinned ? t.tbUnpin : t.tbPin,
                    activeColor: pinned ? p.actionFill : null,
                    onTap: onTogglePin,
                  ),
                  const _ToolDivider(),
                  _ToolButton(
                    icon: 'info',
                    tooltip: t.tbInfo,
                    activeColor: infoOpen ? p.deepOcean : null,
                    onTap: onToggleInfo,
                  ),
                  const SizedBox(height: 6),
                  _ToolButton(
                    icon: 'setting-two',
                    tooltip: t.tbSetup,
                    activeColor: settingsOpen ? p.deepOcean : null,
                    onTap: onToggleSettings,
                  ),
                  const SizedBox(height: 6),
                  _ToolButton(
                    icon: 'about',
                    tooltip: t.tbAbout,
                    activeColor: aboutOpen ? p.deepOcean : null,
                    onTap: onToggleAbout,
                  ),
                ],
              ),
            ),
          ),
          Container(
            height: 42.0,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: p.border, width: bw)),
            ),
            child: _ToolButton(
              icon: 'power',
              tooltip: t.tbStop,
              dangerHover: true,
              btnHeight: 34,
              preferAbove: true,
              onTap: onDisconnect,
            ),
          ),
        ],
      ),
    );
  }
}

class _ToolDivider extends StatelessWidget {
  const _ToolDivider();

  @override
  Widget build(BuildContext context) {
    final p = McastColors.of(context);
    return Container(
      width: 24,
      height: McastBorder.px(context),
      margin: const EdgeInsets.symmetric(vertical: 8),
      color: p.border,
    );
  }
}

class _ToolButton extends StatefulWidget {
  const _ToolButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.activeColor,
    this.enabled = true,
    this.dangerHover = false,
    this.btnHeight = 38,
    this.preferAbove = false,
  });

  final String icon;
  final String tooltip;
  final VoidCallback onTap;
  final Color? activeColor;
  final bool enabled;
  final bool dangerHover;
  final double btnHeight;
  final bool preferAbove;

  @override
  State<_ToolButton> createState() => _ToolButtonState();
}

class _ToolButtonState extends State<_ToolButton> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final p = McastColors.of(context);
    Color bg = p.surface;
    Color borderColor = p.surface;
    Color iconColor = widget.enabled ? p.ink : p.textMuted;

    if (widget.activeColor != null) {
      bg = widget.activeColor!;
      borderColor = p.buttonBorderStrong;
      iconColor = widget.activeColor == p.ok ? Colors.white : p.onAction;
    } else if (_hover && widget.enabled) {
      if (widget.dangerHover) {
        bg = p.danger;
        borderColor = p.danger;
        iconColor = Colors.white;
      } else {
        bg = p.surfaceHover;
        borderColor = p.borderStrong;
        iconColor = p.ink;
      }
    }

    return Tooltip(
      message: widget.tooltip,
      preferBelow: !widget.preferAbove,
      verticalOffset: 20,
      margin: EdgeInsets.zero,
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 3),
      textStyle: TextStyle(
        color: p.tooltipFg,
        fontSize: 10.0,
        height: 1.2,
        fontWeight: FontWeight.w600,
      ),
      child: MouseRegion(
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        cursor: widget.enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
        child: TactilePress(
          scale: 0.92,
          enabled: widget.enabled,
          onTap: widget.onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 120),
            curve: Curves.easeOutCubic,
            width: 38,
            height: widget.btnHeight,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(McastRadius.sm),
              border: Border.all(color: borderColor, width: McastBorder.px(context)),
            ),
            child: IconParkIcon(widget.icon, size: 16.0, color: iconColor),
          ),
        ),
      ),
    );
  }
}
