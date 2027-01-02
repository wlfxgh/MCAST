import 'dart:math' as math;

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
    required this.onSetRememberWindowSize,
    required this.onSetThemeMode,
    required this.onSetThemeStyle,
    required this.onSetLanguage,
    required this.onSetResolution,
    required this.onSetTransportMode,
    required this.onPullClipboard,
    required this.onSwitchChannel,
    required this.onUnpairPeer,
    this.maxHeight,
  });

  static const double width = 264.0;
  static const double height = 620.0;

  final double? maxHeight;

  static const List<int> _resValues = [0, 1080, 720, 540];

  static const List<int> _optionBits = [
    McastOpt.control,
    McastOpt.clipboard,
    McastOpt.audio,
    McastOpt.adaptive,
    McastOpt.fec,
    McastOpt.channel,
    McastOpt.autoDbs,
    McastOpt.bluetooth,
  ];

  final McastSnapshot snapshot;
  final VoidCallback onClose;
  final ValueChanged<int> onToggleOption;
  final VoidCallback onToggleSwapNavKeys;
  final ValueChanged<bool> onSetCloseToTray;
  final ValueChanged<bool> onSetRememberWindowSize;
  final ValueChanged<int> onSetThemeMode;
  final ValueChanged<int> onSetThemeStyle;
  final ValueChanged<int> onSetLanguage;
  final ValueChanged<int> onSetResolution;
  final ValueChanged<int> onSetTransportMode;
  final VoidCallback onPullClipboard;
  final ValueChanged<int> onSwitchChannel;
  final ValueChanged<String> onUnpairPeer;

  @override
  Widget build(BuildContext context) {
    final p = McastColors.of(context);
    final t = McastStrings.of(context);
    final bw = McastBorder.px(context);
    final effH = maxHeight != null ? math.min(height, maxHeight!) : height;
    final canSwitch = snapshot.transportMode == McastTransportMode.direct &&
        snapshot.channelEnabled &&
        snapshot.channelTarget != 0;
    final switchLabel = t.switchChannelBtn(snapshot.channelTarget);

    return Container(
      width: width,
      height: effH,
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
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const FacetAccentStrip(height: 4),
          Container(
            height: 38,
            padding: const EdgeInsets.only(left: 12, right: 6),
            decoration: BoxDecoration(
              color: p.surface,
              border: Border(bottom: BorderSide(color: p.border, width: bw)),
            ),
            child: Row(
              children: [
                Text(
                  t.settingsTitle,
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
                  for (int i = 0; i < _optionBits.length; i++) ...[
                    _OptionRow(
                      label: t.optionLabel(_optionBits[i]),
                      enabled: snapshot.isOptionEnabled(_optionBits[i]),
                      onTap: () => onToggleOption(_optionBits[i]),
                    ),
                    Container(height: bw, color: p.borderSubtle),
                  ],
                  _OptionRow(
                    label: t.optSwapNavKeys,
                    enabled: snapshot.swapNavKeys,
                    onTap: onToggleSwapNavKeys,
                  ),
                  Container(height: bw, color: p.borderSubtle),
                  _OptionRow(
                    key: const ValueKey('pc-remember-window-size'),
                    label: t.optRememberWindowSize,
                    enabled: snapshot.rememberWindowSize,
                    onTap: () => onSetRememberWindowSize(!snapshot.rememberWindowSize),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Container(width: 6, height: 3, color: p.deepOcean),
                      const SizedBox(width: 6),
                      Text(
                        t.sectionThemeStyle,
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
                      for (int i = 0; i < McastThemeStyle.items.length; i++) ...[
                        if (i > 0) const SizedBox(width: 5),
                        Expanded(
                          child: _ResolutionChip(
                            key: ValueKey('pc-theme-style-${McastThemeStyle.items[i].value}'),
                            label: t.themeStyleLabel(McastThemeStyle.items[i].value),
                            selected: snapshot.themeStyle == McastThemeStyle.items[i].value,
                            onTap: () => onSetThemeStyle(McastThemeStyle.items[i].value),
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
                        t.sectionTheme,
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
                            label: t.themeModeLabel(McastThemeMode.items[i].value),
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
                        t.sectionLanguage,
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
                      for (int i = 0; i < McastLanguage.items.length; i++) ...[
                        if (i > 0) const SizedBox(width: 5),
                        Expanded(
                          child: _ResolutionChip(
                            key: ValueKey('pc-lang-${McastLanguage.items[i].value}'),
                            label: t.languageLabel(McastLanguage.items[i].value),
                            selected: snapshot.language == McastLanguage.items[i].value,
                            onTap: () => onSetLanguage(McastLanguage.items[i].value),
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
                        t.sectionMode,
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
                            label: t.transportModeLabel(McastTransportMode.items[i].value),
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
                        t.sectionResolution,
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
                      for (int i = 0; i < _resValues.length; i++) ...[
                        if (i > 0) const SizedBox(width: 5),
                        Expanded(
                          child: _ResolutionChip(
                            label: t.resolutionLabel(_resValues[i]),
                            selected: snapshot.resolution == _resValues[i],
                            onTap: () => onSetResolution(_resValues[i]),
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
                        t.sectionCloseBehavior,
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
                          label: t.closeExit,
                          selected: !snapshot.closeToTray,
                          onTap: () => onSetCloseToTray(false),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: _ResolutionChip(
                          key: const ValueKey('close-behavior-tray'),
                          label: t.closeTray,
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
                          label: t.btnPullClipboard,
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
                          border: Border.all(color: p.borderStrong, width: bw),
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
              width: McastBorder.px(context),
            ),
          ),
          child: IconParkIcon('close', size: 12, color: p.ink),
        ),
      ),
    );
  }
}

class _OptionRow extends StatefulWidget {
  const _OptionRow({super.key, required this.label, required this.enabled, required this.onTap});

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
          color: _hover ? p.surfaceSubtle : p.surface,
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
                    width: McastBorder.px(context),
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
                      color: widget.enabled ? p.onAction : p.switchKnobOff,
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
            border: Border.all(color: border, width: McastBorder.px(context)),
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
              width: McastBorder.px(context),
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
