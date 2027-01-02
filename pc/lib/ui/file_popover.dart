import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:mcast_shared/mcast_shared.dart';

/// Detached floating file transfer panel supporting picker, drag-drop hint and progress list.
class FilePopover extends StatelessWidget {
  const FilePopover({
    super.key,
    required this.snapshot,
    required this.onClose,
    required this.onPickFiles,
    required this.onOpenFolder,
    required this.onCancelFile,
    required this.onSetFileOnly,
    required this.onRequestStartCast,
    this.maxHeight,
  });

  static const double width = 264.0;
  static const double height = 480.0;

  final McastSnapshot snapshot;
  final VoidCallback onClose;
  final VoidCallback onPickFiles;
  final VoidCallback onOpenFolder;
  final ValueChanged<int> onCancelFile;
  final ValueChanged<bool> onSetFileOnly;
  final VoidCallback onRequestStartCast;
  final double? maxHeight;

  @override
  Widget build(BuildContext context) {
    final p = McastColors.of(context);
    final t = McastStrings.of(context);
    final bw = McastBorder.px(context);
    final effH = maxHeight != null ? math.min(height, maxHeight!) : height;
    final canSend = snapshot.isConnected || snapshot.streaming;
    final transfers = snapshot.transfers;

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
                  t.filesTitle,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.6,
                    color: p.ink,
                  ),
                ),
                const Spacer(),
                _HeaderCloseBtn(onTap: onClose),
              ],
            ),
          ),
          if (!snapshot.streaming) ...[
            if (!snapshot.isConnected)
              _FileOnlyToggleCard(
                key: const ValueKey('pc-files-file-only-toggle'),
                label: t.fileOnlyToggleLabel,
                enabled: snapshot.fileOnly,
                onTap: () => onSetFileOnly(!snapshot.fileOnly),
              )
            else
              Container(
                margin: const EdgeInsets.fromLTRB(12, 10, 12, 0),
                padding: const EdgeInsets.fromLTRB(10, 6, 8, 6),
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
                        t.fileOnlyConnectedHint,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: p.ink,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    _MiniPrimaryBtn(
                      key: const ValueKey('pc-files-start-cast'),
                      label: t.startCastBtn,
                      onTap: onRequestStartCast,
                    ),
                  ],
                ),
              ),
          ],
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
            child: Row(
              children: [
                Expanded(
                  child: _FileActionButton(
                    label: t.pickFile,
                    primary: true,
                    enabled: canSend,
                    onTap: onPickFiles,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _FileActionButton(
                    label: t.openFolder,
                    primary: false,
                    enabled: snapshot.downloadDir.isNotEmpty,
                    onTap: onOpenFolder,
                  ),
                ),
              ],
            ),
          ),
          Container(
            margin: const EdgeInsets.symmetric(horizontal: 12),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            decoration: BoxDecoration(
              color: p.bg,
              borderRadius: BorderRadius.circular(McastRadius.sm),
              border: Border.all(color: p.border, width: bw),
            ),
            child: Text(
              t.dragDropHint,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 11,
                color: p.textSecondary,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          const SizedBox(height: 10),
          Container(height: bw, color: p.borderSubtle),
          Expanded(
            child: transfers.isEmpty
                ? Center(
                    child: Text(
                      t.noTransfers,
                      style: TextStyle(
                        fontSize: 12,
                        color: p.textMuted,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  )
                : ListView.separated(
                    padding: const EdgeInsets.all(12),
                    itemCount: transfers.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 8),
                    itemBuilder: (context, index) => _TransferItem(
                      item: transfers[index],
                      onCancel: () => onCancelFile(transfers[index].id),
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

class _TransferItem extends StatelessWidget {
  const _TransferItem({required this.item, required this.onCancel});

  final McastFileTransfer item;
  final VoidCallback onCancel;

  Color _accent(McastPalette p) {
    if (item.status == 'done') return p.ok;
    if (item.status == 'failed') return p.danger;
    if (item.status == 'canceled') return p.steelMid;
    return p.deepOcean;
  }

  @override
  Widget build(BuildContext context) {
    final p = McastColors.of(context);
    final t = McastStrings.of(context);
    final accent = _accent(p);
    return Container(
      padding: const EdgeInsets.fromLTRB(9, 8, 8, 8),
      decoration: BoxDecoration(
        color: p.bg,
        borderRadius: BorderRadius.circular(McastRadius.sm),
        border: Border.all(color: p.borderStrong, width: McastBorder.px(context)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
                decoration: BoxDecoration(
                  color: accent,
                  borderRadius: BorderRadius.circular(2),
                ),
                child: Text(
                  item.incoming ? t.badgeRecv : t.badgeSend,
                  style: TextStyle(
                    fontSize: 9.5,
                    fontWeight: FontWeight.w700,
                    color: (item.status == 'queued' || item.status == 'transferring')
                        ? p.onAction
                        : Colors.white,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  item.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: p.ink,
                  ),
                ),
              ),
              if (item.isActive) ...[
                const SizedBox(width: 4),
                MouseRegion(
                  cursor: SystemMouseCursors.click,
                  child: TactilePress(
                    scale: 0.9,
                    onTap: onCancel,
                    child: Container(
                      width: 20,
                      height: 20,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: p.danger,
                        borderRadius: BorderRadius.circular(2),
                      ),
                      child: const IconParkIcon('close', size: 9, color: Colors.white),
                    ),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 6),
          Container(
            height: 4,
            decoration: BoxDecoration(
              color: p.surfaceSubtle,
              borderRadius: BorderRadius.circular(1),
            ),
            alignment: Alignment.centerLeft,
            child: FractionallySizedBox(
              widthFactor: item.progress,
              child: Container(
                height: 4,
                color: accent,
              ),
            ),
          ),
          const SizedBox(height: 5),
          Row(
            children: [
              Expanded(
                child: Text(
                  item.error.isNotEmpty && item.status == 'failed'
                      ? t.localizeNativeText(item.error)
                      : item.sizeText,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 10,
                    fontFamily: 'monospace',
                    color: item.status == 'failed' ? p.danger : p.textSecondary,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Text(
                t.fileStatusLabel(item),
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                  color: accent,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _HeaderCloseBtn extends StatefulWidget {
  const _HeaderCloseBtn({required this.onTap});

  final VoidCallback onTap;

  @override
  State<_HeaderCloseBtn> createState() => _HeaderCloseBtnState();
}

class _HeaderCloseBtnState extends State<_HeaderCloseBtn> {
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

class _FileActionButton extends StatefulWidget {
  const _FileActionButton({
    required this.label,
    required this.primary,
    required this.enabled,
    required this.onTap,
  });

  final String label;
  final bool primary;
  final bool enabled;
  final VoidCallback onTap;

  @override
  State<_FileActionButton> createState() => _FileActionButtonState();
}

class _FileActionButtonState extends State<_FileActionButton> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final p = McastColors.of(context);
    Color bg;
    Color fg;
    Color border;
    if (!widget.enabled) {
      bg = p.surfaceSubtle;
      fg = p.textMuted;
      border = p.border;
    } else if (widget.primary) {
      bg = _hover ? p.signalBlue : p.deepOcean;
      fg = p.onAction;
      border = p.buttonBorderStrong;
    } else {
      bg = _hover ? p.surfaceHover : p.surface;
      fg = p.ink;
      border = p.borderStrong;
    }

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
          height: 34,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(McastRadius.sm),
            border: Border.all(color: border, width: McastBorder.px(context)),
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

class _FileOnlyToggleCard extends StatefulWidget {
  const _FileOnlyToggleCard({
    super.key,
    required this.label,
    required this.enabled,
    required this.onTap,
  });

  final String label;
  final bool enabled;
  final VoidCallback onTap;

  @override
  State<_FileOnlyToggleCard> createState() => _FileOnlyToggleCardState();
}

class _FileOnlyToggleCardState extends State<_FileOnlyToggleCard> {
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
          margin: const EdgeInsets.fromLTRB(12, 10, 12, 0),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            color: _hover ? p.surfaceHover : p.bg,
            borderRadius: BorderRadius.circular(McastRadius.sm),
            border: Border.all(color: p.borderStrong, width: McastBorder.px(context)),
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  widget.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: p.ink,
                  ),
                ),
              ),
              const SizedBox(width: 8),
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

class _MiniPrimaryBtn extends StatefulWidget {
  const _MiniPrimaryBtn({super.key, required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  State<_MiniPrimaryBtn> createState() => _MiniPrimaryBtnState();
}

class _MiniPrimaryBtnState extends State<_MiniPrimaryBtn> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final p = McastColors.of(context);
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      cursor: SystemMouseCursors.click,
      child: TactilePress(
        scale: 0.94,
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 110),
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
          decoration: BoxDecoration(
            color: _hover ? p.signalBlue : p.deepOcean,
            borderRadius: BorderRadius.circular(McastRadius.sm),
            border: Border.all(color: p.buttonBorderStrong, width: McastBorder.px(context)),
          ),
          child: Text(
            widget.label,
            style: TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w700,
              color: p.onAction,
            ),
          ),
        ),
      ),
    );
  }
}
