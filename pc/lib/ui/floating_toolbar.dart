import 'package:flutter/material.dart';
import 'package:mcast_shared/mcast_shared.dart';

/// Detached floating architectural side toolbar matching the main window height.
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
    required this.onTogglePin,
    required this.onToggleInfo,
    required this.onToggleSettings,
    required this.onToggleAbout,
    required this.onDisconnect,
  });

  static const double width = 52.0;

  final McastSnapshot snapshot;
  final double height;
  final bool infoOpen;
  final bool settingsOpen;
  final bool filesOpen;
  final bool aboutOpen;
  final VoidCallback onToggleAudio;
  final VoidCallback onPullClipboard;
  final VoidCallback onToggleFiles;
  final VoidCallback onTogglePin;
  final VoidCallback onToggleInfo;
  final VoidCallback onToggleSettings;
  final VoidCallback onToggleAbout;
  final VoidCallback onDisconnect;

  @override
  Widget build(BuildContext context) {
    final audioOn = snapshot.audioEnabled;
    final pinned = snapshot.alwaysOnTop;
    final topGroup = <Widget>[
      _ToolButton(
        icon: audioOn ? 'volume-notice' : 'volume-mute',
        tooltip: audioOn ? '静音' : '声音',
        activeColor: audioOn ? McastColors.deepOcean : null,
        onTap: onToggleAudio,
      ),
      const SizedBox(height: 6),
      _ToolButton(
        icon: 'clipboard',
        tooltip: '剪贴板',
        enabled: snapshot.clipboardEnabled,
        onTap: onPullClipboard,
      ),
      const SizedBox(height: 6),
      _ToolButton(
        icon: 'file-transfer',
        tooltip: '传文件',
        activeColor: filesOpen
            ? McastColors.deepOcean
            : (snapshot.hasActiveTransfer ? McastColors.ok : null),
        onTap: onToggleFiles,
      ),
      const SizedBox(height: 6),
      _ToolButton(
        icon: 'pushpin',
        tooltip: pinned ? '取消置顶' : '置顶',
        activeColor: pinned ? McastColors.ink : null,
        onTap: onTogglePin,
      ),
    ];
    final bottomGroup = <Widget>[
      _ToolButton(
        icon: 'info',
        tooltip: '连接信息',
        activeColor: infoOpen ? McastColors.deepOcean : null,
        onTap: onToggleInfo,
      ),
      const SizedBox(height: 6),
      _ToolButton(
        icon: 'setting-two',
        tooltip: '设置',
        activeColor: settingsOpen ? McastColors.deepOcean : null,
        onTap: onToggleSettings,
      ),
      const SizedBox(height: 6),
      _ToolButton(
        icon: 'about',
        tooltip: '关于',
        activeColor: aboutOpen ? McastColors.deepOcean : null,
        onTap: onToggleAbout,
      ),
      const SizedBox(height: 6),
      _ToolButton(
        icon: 'power',
        tooltip: '断开',
        dangerHover: true,
        onTap: onDisconnect,
      ),
    ];

    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: McastColors.surface,
        borderRadius: BorderRadius.zero,
        border: Border.all(color: McastColors.borderStrong, width: 1),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          const FacetAccentStrip(height: 4),
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                if (constraints.maxHeight >= 380) {
                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Column(
                      children: [
                        ...topGroup,
                        const Expanded(child: Center(child: _ToolDivider())),
                        ...bottomGroup,
                      ],
                    ),
                  );
                }
                return SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Column(
                    children: [
                      ...topGroup,
                      const SizedBox(height: 6),
                      const _ToolDivider(),
                      const SizedBox(height: 6),
                      ...bottomGroup,
                    ],
                  ),
                );
              },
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
    return Container(
      width: 26,
      height: 1,
      margin: const EdgeInsets.symmetric(vertical: 2),
      color: McastColors.border,
    );
  }
}

class _ToolButton extends StatefulWidget {
  const _ToolButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.activeColor,
    this.enabled = true,
    this.dangerHover = false,
  });

  final String icon;
  final String tooltip;
  final VoidCallback onTap;
  final Color? activeColor;
  final bool enabled;
  final bool dangerHover;

  @override
  State<_ToolButton> createState() => _ToolButtonState();
}

class _ToolButtonState extends State<_ToolButton> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    Color bg = McastColors.surface;
    Color borderColor = McastColors.surface;
    Color iconColor = widget.enabled ? McastColors.ink : McastColors.textMuted;

    if (widget.activeColor != null) {
      bg = widget.activeColor!;
      borderColor = McastColors.ink;
      iconColor = Colors.white;
    } else if (_hover && widget.enabled) {
      if (widget.dangerHover) {
        bg = McastColors.danger;
        borderColor = McastColors.danger;
        iconColor = Colors.white;
      } else {
        bg = McastColors.surfaceHover;
        borderColor = McastColors.borderStrong;
        iconColor = McastColors.ink;
      }
    }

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
            duration: const Duration(milliseconds: 120),
            curve: Curves.easeOutCubic,
            width: 38,
            height: 38,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(McastRadius.sm),
              border: Border.all(color: borderColor, width: 1),
            ),
            child: IconParkIcon(widget.icon, size: 19, color: iconColor),
          ),
        ),
      ),
    );
  }
}
