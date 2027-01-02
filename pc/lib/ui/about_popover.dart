import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:mcast_shared/mcast_shared.dart';

/// Detached floating About panel with version, Releases, update check, and log export.
class AboutPopover extends StatefulWidget {
  const AboutPopover({
    super.key,
    required this.onClose,
    required this.onOpenReleases,
    required this.onExportLogs,
    this.getSystemProxy,
    this.onUpdateFound,
    this.maxHeight,
  });

  static const double width = 264.0;
  static const double height = 348.0;

  final VoidCallback onClose;
  final ValueChanged<String> onOpenReleases;
  final Future<String?> Function() onExportLogs;
  final Future<String?> Function()? getSystemProxy;
  final ValueChanged<McastUpdateResult>? onUpdateFound;
  final double? maxHeight;

  @override
  State<AboutPopover> createState() => _AboutPopoverState();
}

class _AboutPopoverState extends State<AboutPopover> {
  bool _checking = false;
  McastUpdateResult? _update;
  bool _exporting = false;
  String? _logText;
  bool _logOk = false;

  Future<void> _checkUpdate() async {
    if (_checking) return;
    setState(() {
      _checking = true;
      _update = null;
    });
    final proxy = await widget.getSystemProxy?.call();
    final res = await McastUpdateChecker.checkLatest(systemProxy: proxy);
    if (!mounted) return;
    setState(() {
      _checking = false;
      _update = res;
    });
    if (res.status == McastUpdateStatus.hasUpdate) {
      widget.onUpdateFound?.call(res);
    }
  }

  Future<void> _exportLogs() async {
    if (_exporting) return;
    setState(() {
      _exporting = true;
      _logText = null;
    });
    final name = await widget.onExportLogs();
    if (!mounted) return;
    setState(() {
      _exporting = false;
      _logOk = name != null && name.isNotEmpty;
      _logText = name;
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = McastColors.of(context);
    final t = McastStrings.of(context);
    final bw = McastBorder.px(context);
    final effH = widget.maxHeight != null
        ? math.min(AboutPopover.height, widget.maxHeight!)
        : AboutPopover.height;
    final hasNew = _update?.status == McastUpdateStatus.hasUpdate &&
        (_update?.latestTag.isNotEmpty ?? false);
    final releaseUrl = hasNew ? _update!.releaseUrl : McastMeta.releasesUrl;
    final primaryLabel = hasNew ? t.downloadUpdate(_update!.latestTag) : t.releases;

    String? updateStatusText;
    Color updateStatusColor = p.textSecondary;
    if (_update != null) {
      switch (_update!.status) {
        case McastUpdateStatus.hasUpdate:
          updateStatusText = t.updateAvailable(_update!.latestTag);
          updateStatusColor = p.ok;
        case McastUpdateStatus.upToDate:
          updateStatusText = t.upToDate(McastMeta.version);
          updateStatusColor = p.textSecondary;
        case McastUpdateStatus.error:
          updateStatusText = t.updateCheckFailed;
          updateStatusColor = p.danger;
      }
    }

    return Container(
      width: AboutPopover.width,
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
                  t.about,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.6,
                    color: p.ink,
                  ),
                ),
                const Spacer(),
                _CloseBtn(onTap: widget.onClose),
              ],
            ),
          ),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: p.bg,
                      borderRadius: BorderRadius.circular(McastRadius.sm),
                      border: Border.all(color: p.borderStrong, width: bw),
                    ),
                    child: Row(
                      children: [
                        const McastLogo(size: 34, variant: McastLogoVariant.pc),
                        const SizedBox(width: 12),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              McastMeta.appName,
                              style: TextStyle(
                                fontSize: 19,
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
                  ),
                  const SizedBox(height: 12),
                  TactilePress(
                    scale: 0.96,
                    onTap: () {
                      if (hasNew && widget.onUpdateFound != null) {
                        widget.onUpdateFound!(_update!);
                      } else {
                        widget.onOpenReleases(releaseUrl);
                      }
                    },
                    child: ChamferPanel(
                      height: 40,
                      cut: 9,
                      fillColor: hasNew ? p.ok : p.deepOcean,
                      borderColor: hasNew ? p.ok : p.buttonBorderStrong,
                      borderWidth: 1.1,
                      spliceColor: hasNew ? p.deepOcean : p.signalBlue,
                      spliceWidth: 22,
                      child: Text(
                        primaryLabel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.4,
                          color: hasNew ? Colors.white : p.onAction,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  _AboutOutlineBtn(
                    key: const ValueKey('pc-check-update-btn'),
                    label: _checking ? t.checkingUpdate : t.checkUpdate,
                    enabled: !_checking,
                    onTap: _checkUpdate,
                  ),
                  if (updateStatusText != null) ...[
                    const SizedBox(height: 5),
                    Text(
                      updateStatusText,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w600,
                        color: updateStatusColor,
                        height: 1.25,
                      ),
                    ),
                  ],
                  const SizedBox(height: 10),
                  Container(height: bw, color: p.borderSubtle),
                  const SizedBox(height: 10),
                  _AboutOutlineBtn(
                    key: const ValueKey('pc-export-logs-btn'),
                    label: _exporting ? t.exportingLogs : t.exportLogs,
                    enabled: !_exporting,
                    onTap: _exportLogs,
                  ),
                  const SizedBox(height: 5),
                  Text(
                    _logText != null
                        ? (_logOk ? t.logsExported(_logText!) : t.logsExportFailed)
                        : t.logsFeedbackHint,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w500,
                      color: _logText != null
                          ? (_logOk ? p.ok : p.danger)
                          : p.textSecondary,
                      height: 1.25,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _AboutOutlineBtn extends StatefulWidget {
  const _AboutOutlineBtn({
    super.key,
    required this.label,
    required this.enabled,
    required this.onTap,
  });

  final String label;
  final bool enabled;
  final VoidCallback onTap;

  @override
  State<_AboutOutlineBtn> createState() => _AboutOutlineBtnState();
}

class _AboutOutlineBtnState extends State<_AboutOutlineBtn> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final p = McastColors.of(context);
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
            color: !widget.enabled
                ? p.surfaceSubtle
                : (_hover ? p.surfaceHover : p.bg),
            borderRadius: BorderRadius.circular(McastRadius.sm),
            border: Border.all(
              color: widget.enabled ? p.borderStrong : p.border,
              width: McastBorder.px(context),
            ),
          ),
          child: Text(
            widget.label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: widget.enabled ? p.ink : p.textMuted,
            ),
          ),
        ),
      ),
    );
  }
}

class _CloseBtn extends StatefulWidget {
  const _CloseBtn({required this.onTap});

  final VoidCallback onTap;

  @override
  State<_CloseBtn> createState() => _CloseBtnState();
}

class _CloseBtnState extends State<_CloseBtn> {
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
