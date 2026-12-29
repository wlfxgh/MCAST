import 'package:flutter/material.dart';
import 'package:mcast_shared/mcast_shared.dart';

/// Detached floating settings panel (hardware & connection stats moved to InfoPopover).
class SettingsPopover extends StatelessWidget {
  const SettingsPopover({
    super.key,
    required this.snapshot,
    required this.onClose,
    required this.onToggleOption,
    required this.onToggleSwapNavKeys,
    required this.onSetCloseToTray,
    required this.onSetThemeMode,
    required this.onSetResolution,
    required this.onSetTransportMode,
    required this.onPullClipboard,
    required this.onSwitchChannel,
    required this.onUnpairPeer,
  });

  static const double width = 264.0;
  static const double height = 620.0;

  static const List<({int value, String label})> _resolutions = [
    (value: 0, label: '原画'),
    (value: 1080, label: '1080p'),
    (value: 720, label: '720p'),
    (value: 540, label: '540p'),
  ];

  static const List<({int bit, String label})> _compactOptions = [
    (bit: McastOpt.control, label: '鼠标键盘操控'),
    (bit: McastOpt.clipboard, label: '剪贴板同步'),
    (bit: McastOpt.audio, label: '声音传输'),
    (bit: McastOpt.adaptive, label: '自适应码率'),
    (bit: McastOpt.fec, label: '前向纠错'),
    (bit: McastOpt.channel, label: '信道切换提示'),
    (bit: McastOpt.autoDbs, label: '冲突时自动切异频'),
    (bit: McastOpt.bluetooth, label: '蓝牙发现'),
  ];

  final McastSnapshot snapshot;
  final VoidCallback onClose;
  final ValueChanged<int> onToggleOption;
  final VoidCallback onToggleSwapNavKeys;
  final ValueChanged<bool> onSetCloseToTray;
  final ValueChanged<int> onSetThemeMode;
  final ValueChanged<int> onSetResolution;
  final ValueChanged<int> onSetTransportMode;
  final VoidCallback onPullClipboard;
  final ValueChanged<int> onSwitchChannel;
  final ValueChanged<String> onUnpairPeer;

  @override
  Widget build(BuildContext context) {
    final p = McastColors.of(context);
    final canSwitch = snapshot.transportMode == McastTransportMode.direct &&
        snapshot.channelEnabled &&
        snapshot.channelTarget != 0;
    final switchLabel = snapshot.channelTarget == McastCtl.pcOwner
        ? '切回默认'
        : snapshot.channelTarget == McastCtl.phoneOwner
            ? '切 2.4G'
            : snapshot.channelTarget == McastCtl.phoneOwner5g
                ? '切 5G'
                : '切换信道';

    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.zero,
        border: Border.all(color: p.borderStrong, width: 1),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const FacetAccentStrip(height: 4),
          Container(
            height: 38,
            padding: const EdgeInsets.only(left: 12, right: 6),
            decoration: BoxDecoration(
              color: p.surface,
              border: Border(bottom: BorderSide(color: p.border, width: 1)),
            ),
            child: Row(
              children: [
                Text(
                  '设置',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.6,
                    color: p.ink,
                  ),
                ),
                const Spacer(),
                _HeaderCloseButton(onTap: onClose),
              ],
            ),
          ),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(12, 6, 12, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (int i = 0; i < _compactOptions.length; i++) ...[
                    _OptionRow(
                      label: _compactOptions[i].label,
                      enabled: snapshot.isOptionEnabled(_compactOptions[i].bit),
                      onTap: () => onToggleOption(_compactOptions[i].bit),
                    ),
                    Container(height: 1, color: p.borderSubtle),
                  ],
                  _OptionRow(
                    label: '调换返回与多任务键',
                    enabled: snapshot.swapNavKeys,
                    onTap: onToggleSwapNavKeys,
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Container(width: 6, height: 3, color: p.deepOcean),
                      const SizedBox(width: 6),
                      Text(
                        '主题模式',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: p.textSecondary,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 7),
                  Row(
                    children: [
                      for (int i = 0; i < McastThemeMode.items.length; i++) ...[
                        if (i > 0) const SizedBox(width: 5),
                        Expanded(
                          child: _ResolutionChip(
                            key: ValueKey('pc-theme-${McastThemeMode.items[i].value}'),
                            label: McastThemeMode.items[i].label,
                            selected: snapshot.themeMode == McastThemeMode.items[i].value,
                            onTap: () => onSetThemeMode(McastThemeMode.items[i].value),
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Container(width: 6, height: 3, color: p.deepOcean),
                      const SizedBox(width: 6),
                      Text(
                        '连接方式',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: p.textSecondary,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 7),
                  Row(
                    children: [
                      for (int i = 0; i < McastTransportMode.items.length; i++) ...[
                        if (i > 0) const SizedBox(width: 5),
                        Expanded(
                          child: _ResolutionChip(
                            label: McastTransportMode.items[i].shortLabel,
                            selected: snapshot.transportMode == McastTransportMode.items[i].value,
                            onTap: () => onSetTransportMode(McastTransportMode.items[i].value),
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Container(width: 6, height: 3, color: p.deepOcean),
                      const SizedBox(width: 6),
                      Text(
                        '投屏分辨率',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: p.textSecondary,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 7),
                  Row(
                    children: [
                      for (int i = 0; i < _resolutions.length; i++) ...[
                        if (i > 0) const SizedBox(width: 5),
                        Expanded(
                          child: _ResolutionChip(
                            label: _resolutions[i].label,
                            selected: snapshot.resolution == _resolutions[i].value,
                            onTap: () => onSetResolution(_resolutions[i].value),
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Container(width: 6, height: 3, color: p.deepOcean),
                      const SizedBox(width: 6),
                      Text(
                        '关闭按钮行为',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: p.textSecondary,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 7),
                  Row(
                    children: [
                      Expanded(
                        child: _ResolutionChip(
                          key: const ValueKey('close-behavior-exit'),
                          label: '直接退出',
                          selected: !snapshot.closeToTray,
                          onTap: () => onSetCloseToTray(false),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: _ResolutionChip(
                          key: const ValueKey('close-behavior-tray'),
                          label: '收起到托盘',
                          selected: snapshot.closeToTray,
                          onTap: () => onSetCloseToTray(true),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        child: _ActionButton(
                          label: '读剪贴板',
                          enabled: snapshot.clipboardEnabled,
                          onTap: onPullClipboard,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _ActionButton(
                          label: switchLabel,
                          enabled: canSwitch,
                          onTap: () => onSwitchChannel(snapshot.channelTarget),
                        ),
                      ),
                    ],
                  ),
                  if (snapshot.pairedPeers.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    for (final pid in snapshot.pairedPeers)
                      Container(
                        margin: const EdgeInsets.only(bottom: 4),
                        padding: const EdgeInsets.fromLTRB(10, 6, 5, 6),
                        decoration: BoxDecoration(
                          color: p.bg,
                          borderRadius: BorderRadius.circular(McastRadius.sm),
                          border: Border.all(color: p.borderStrong, width: 1),
                        ),
                        child: Row(
                          children: [
                            Container(width: 3, height: 16, color: p.ok),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                pid,
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  color: p.ink,
                                  fontFamily: 'monospace',
                                ),
                              ),
                            ),
                            MouseRegion(
                              cursor: SystemMouseCursors.click,
                              child: TactilePress(
                                scale: 0.9,
                                onTap: () => onUnpairPeer(pid),
                                child: Container(
                                  width: 24,
                                  height: 24,
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    color: p.danger,
                                    borderRadius: BorderRadius.circular(3),
                                  ),
                                  child: const IconParkIcon('close', size: 11, color: Colors.white),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _HeaderCloseButton extends StatefulWidget {
  const _HeaderCloseButton({required this.onTap});

  final VoidCallback onTap;

  @override
  State<_HeaderCloseButton> createState() => _HeaderCloseButtonState();
}

class _HeaderCloseButtonState extends State<_HeaderCloseButton> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final p = McastColors.of(context);
    return MouseRegion(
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
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: _hover ? p.surfaceHover : p.surface,
            borderRadius: BorderRadius.circular(McastRadius.sm),
            border: Border.all(
              color: _hover ? p.borderStrong : p.surface,
              width: 1,
            ),
          ),
          child: IconParkIcon('close', size: 12, color: p.ink),
        ),
      ),
    );
  }
}

class _OptionRow extends StatefulWidget {
  const _OptionRow({required this.label, required this.enabled, required this.onTap});

  final String label;
  final bool enabled;
  final VoidCallback onTap;

  @override
  State<_OptionRow> createState() => _OptionRowState();
}

class _OptionRowState extends State<_OptionRow> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final p = McastColors.of(context);
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 110),
          height: 40,
          color: _hover ? p.bg : p.surface,
          padding: const EdgeInsets.symmetric(horizontal: 2),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  widget.label,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: p.ink,
                  ),
                ),
              ),
              AnimatedContainer(
                duration: const Duration(milliseconds: 150),
                curve: Curves.easeOutCubic,
                width: 36,
                height: 20,
                padding: const EdgeInsets.all(2),
                decoration: BoxDecoration(
                  color: widget.enabled ? p.deepOcean : p.surfaceSubtle,
                  borderRadius: BorderRadius.circular(McastRadius.sm),
                  border: Border.all(
                    color: widget.enabled ? p.buttonBorderStrong : p.switchTrackOffBorder,
                    width: 1,
                  ),
                ),
                child: AnimatedAlign(
                  duration: const Duration(milliseconds: 150),
                  curve: Curves.easeOutCubic,
                  alignment: widget.enabled ? Alignment.centerRight : Alignment.centerLeft,
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 150),
                    width: 14,
                    height: 14,
                    decoration: BoxDecoration(
                      color: widget.enabled ? Colors.white : p.switchKnobOff,
                      borderRadius: BorderRadius.circular(2),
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

class _ResolutionChip extends StatefulWidget {
  const _ResolutionChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  State<_ResolutionChip> createState() => _ResolutionChipState();
}

class _ResolutionChipState extends State<_ResolutionChip> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final p = McastColors.of(context);
    final bg = widget.selected
        ? p.deepOcean
        : (_hover ? p.surfaceHover : p.bg);
    final fg = widget.selected ? p.onAction : p.ink;
    final border = widget.selected ? p.buttonBorderStrong : p.borderStrong;

    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      cursor: SystemMouseCursors.click,
      child: TactilePress(
        scale: 0.94,
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          height: 30,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(McastRadius.sm),
            border: Border.all(color: border, width: 1),
          ),
          child: Text(
            widget.label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: fg,
            ),
          ),
        ),
      ),
    );
  }
}

class _ActionButton extends StatefulWidget {
  const _ActionButton({
    required this.label,
    required this.enabled,
    required this.onTap,
  });

  final String label;
  final bool enabled;
  final VoidCallback onTap;

  @override
  State<_ActionButton> createState() => _ActionButtonState();
}

class _ActionButtonState extends State<_ActionButton> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final p = McastColors.of(context);
    final fg = widget.enabled ? p.ink : p.textMuted;
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      cursor: widget.enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
      child: TactilePress(
        scale: 0.96,
        enabled: widget.enabled,
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 110),
          height: 36,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: _hover && widget.enabled ? p.surfaceHover : p.surface,
            borderRadius: BorderRadius.circular(McastRadius.sm),
            border: Border.all(
              color: widget.enabled ? p.borderStrong : p.border,
              width: 1,
            ),
          ),
          child: Text(
            widget.label,
            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: fg),
          ),
        ),
      ),
    );
  }
}
