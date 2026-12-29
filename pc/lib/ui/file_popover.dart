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
  });

  static const double width = 264.0;
  static const double height = 480.0;

  final McastSnapshot snapshot;
  final VoidCallback onClose;
  final VoidCallback onPickFiles;
  final VoidCallback onOpenFolder;
  final ValueChanged<int> onCancelFile;

  @override
  Widget build(BuildContext context) {
    final canSend = snapshot.isConnected || snapshot.streaming;
    final transfers = snapshot.transfers;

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
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const FacetAccentStrip(height: 4),
          Container(
            height: 38,
            padding: const EdgeInsets.only(left: 12, right: 6),
            decoration: const BoxDecoration(
              color: McastColors.surface,
              border: Border(bottom: BorderSide(color: McastColors.border, width: 1)),
            ),
            child: Row(
              children: [
                const Text(
                  '文件传输',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.6,
                    color: McastColors.ink,
                  ),
                ),
                const Spacer(),
                _HeaderCloseBtn(onTap: onClose),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
            child: Row(
              children: [
                Expanded(
                  child: _FileActionButton(
                    label: '选择文件',
                    primary: true,
                    enabled: canSend,
                    onTap: onPickFiles,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _FileActionButton(
                    label: '打开目录',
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
              color: McastColors.bg,
              borderRadius: BorderRadius.circular(McastRadius.sm),
              border: Border.all(color: McastColors.border, width: 1),
            ),
            child: const Text(
              '可直接拖入文件到投屏窗口发送',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 11,
                color: McastColors.textSecondary,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          const SizedBox(height: 10),
          Container(height: 1, color: McastColors.borderSubtle),
          Expanded(
            child: transfers.isEmpty
                ? const Center(
                    child: Text(
                      '暂无传输记录',
                      style: TextStyle(
                        fontSize: 12,
                        color: McastColors.textMuted,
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

  Color _accent() {
    if (item.status == 'done') return McastColors.ok;
    if (item.status == 'failed') return McastColors.danger;
    if (item.status == 'canceled') return McastColors.steelMid;
    return McastColors.deepOcean;
  }

  @override
  Widget build(BuildContext context) {
    final accent = _accent();
    return Container(
      padding: const EdgeInsets.fromLTRB(9, 8, 8, 8),
      decoration: BoxDecoration(
        color: McastColors.bg,
        borderRadius: BorderRadius.circular(McastRadius.sm),
        border: Border.all(color: McastColors.borderStrong, width: 1),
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
                  item.incoming ? '接收' : '发送',
                  style: const TextStyle(
                    fontSize: 9.5,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  item.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: McastColors.ink,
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
                        color: McastColors.danger,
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
              color: McastColors.surfaceSubtle,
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
                      ? item.error
                      : item.sizeText,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 10,
                    fontFamily: 'monospace',
                    color: item.status == 'failed'
                        ? McastColors.danger
                        : McastColors.textSecondary,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Text(
                item.statusLabel,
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
            color: _hover ? McastColors.surfaceHover : McastColors.surface,
            borderRadius: BorderRadius.circular(McastRadius.sm),
            border: Border.all(
              color: _hover ? McastColors.borderStrong : McastColors.surface,
              width: 1,
            ),
          ),
          child: const IconParkIcon('close', size: 12, color: McastColors.ink),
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
    Color bg;
    Color fg;
    Color border;
    if (!widget.enabled) {
      bg = McastColors.surfaceSubtle;
      fg = McastColors.textMuted;
      border = McastColors.border;
    } else if (widget.primary) {
      bg = _hover ? McastColors.signalBlue : McastColors.deepOcean;
      fg = Colors.white;
      border = McastColors.ink;
    } else {
      bg = _hover ? McastColors.surfaceHover : McastColors.surface;
      fg = McastColors.ink;
      border = McastColors.borderStrong;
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
            border: Border.all(color: border, width: 1),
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
