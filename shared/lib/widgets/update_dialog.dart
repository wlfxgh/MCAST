import 'package:flutter/material.dart';

import '../l10n/mcast_strings.dart';
import '../models/mcast_state.dart';
import '../services/update_checker.dart';
import '../theme/mcast_theme.dart';
import 'editorial_cover.dart';

enum _UpdatePhase { prompt, downloading, ready, failed }

/// Shared update confirmation, progress download, and guided install modal for PC and Android.
class McastUpdateDialog extends StatefulWidget {
  const McastUpdateDialog({
    super.key,
    required this.result,
    required this.isWindows,
    required this.getDownloadDir,
    this.getSystemProxy,
    required this.onInstall,
    this.onRevealFile,
    required this.onOpenBrowser,
    required this.onClose,
  });

  final McastUpdateResult result;
  final bool isWindows;
  final Future<String?> Function() getDownloadDir;
  final Future<String?> Function()? getSystemProxy;
  final Future<bool> Function(String path) onInstall;
  final Future<void> Function(String path)? onRevealFile;
  final ValueChanged<String> onOpenBrowser;
  final VoidCallback onClose;

  @override
  State<McastUpdateDialog> createState() => _McastUpdateDialogState();
}

class _McastUpdateDialogState extends State<McastUpdateDialog> {
  _UpdatePhase _phase = _UpdatePhase.prompt;
  McastDownloadToken? _token;
  int _received = 0;
  int _total = 0;
  String _savedPath = '';
  bool _wasCanceled = false;
  bool _installFailed = false;
  bool _installing = false;

  String get _assetUrl => widget.result.assetUrlFor(isWindows: widget.isWindows);
  String get _assetName => widget.result.assetNameFor(isWindows: widget.isWindows);
  int get _assetSize => widget.result.assetSizeFor(isWindows: widget.isWindows);

  String _cleanNotes(String raw) {
    final lines = raw.replaceAll('\r\n', '\n').split('\n');
    final out = <String>[];
    for (final line in lines) {
      var s = line.trimRight();
      if (s.trim().isEmpty) {
        if (out.isNotEmpty && out.last.isNotEmpty) out.add('');
        continue;
      }
      s = s.replaceFirst(RegExp(r'^#{1,6}\s*'), '');
      s = s.replaceAll('**', '').replaceAll('`', '');
      out.add(s);
    }
    return out.join('\n').trim();
  }

  Future<void> _startDownload() async {
    if (_phase == _UpdatePhase.downloading) return;
    if (_assetUrl.isEmpty || _assetName.isEmpty) {
      setState(() => _phase = _UpdatePhase.failed);
      return;
    }

    final token = McastDownloadToken();
    _token = token;
    setState(() {
      _phase = _UpdatePhase.downloading;
      _received = 0;
      _total = _assetSize;
      _wasCanceled = false;
      _installFailed = false;
    });

    try {
      final dir = await widget.getDownloadDir();
      if (!mounted || token.isCanceled) {
        if (mounted) {
          setState(() {
            _phase = _UpdatePhase.prompt;
            _wasCanceled = token.isCanceled;
          });
        }
        return;
      }
      if (dir == null || dir.isEmpty) {
        throw StateError('Download directory unavailable');
      }
      final proxy = await widget.getSystemProxy?.call();
      if (!mounted || token.isCanceled) {
        if (mounted) {
          setState(() {
            _phase = _UpdatePhase.prompt;
            _wasCanceled = token.isCanceled;
          });
        }
        return;
      }

      final path = await McastUpdateDownloader.downloadToFile(
        url: _assetUrl,
        destDir: dir,
        fileName: _assetName,
        expectedSize: _assetSize,
        systemProxy: proxy,
        token: token,
        onProgress: (prog) {
          if (!mounted || token.isCanceled) return;
          setState(() {
            _received = prog.received;
            _total = prog.total;
          });
        },
      );
      if (!mounted) return;
      _token = null;
      setState(() {
        _savedPath = path;
        _phase = _UpdatePhase.ready;
      });
      await _runInstall();
    } on McastDownloadCanceledException {
      if (!mounted) return;
      _token = null;
      setState(() {
        _phase = _UpdatePhase.prompt;
        _wasCanceled = true;
      });
    } catch (_) {
      if (!mounted) return;
      _token = null;
      setState(() => _phase = _UpdatePhase.failed);
    }
  }

  void _cancelDownload() {
    _token?.cancel();
  }

  Future<void> _runInstall() async {
    if (_savedPath.isEmpty || _installing) return;
    setState(() {
      _installing = true;
      _installFailed = false;
    });
    bool ok = false;
    try {
      ok = await widget.onInstall(_savedPath);
    } catch (_) {
      ok = false;
    }
    if (!mounted) return;
    setState(() {
      _installing = false;
      _installFailed = !ok;
    });
  }

  @override
  void dispose() {
    _token?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = McastColors.of(context);
    final t = McastStrings.of(context);
    final bw = McastBorder.px(context);

    return Container(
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
                    Container(
                      width: 6,
                      height: 14,
                      color: _phase == _UpdatePhase.failed ? p.danger : p.ok,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        t.updateDialogTitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          color: p.ink,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: p.bg,
                        borderRadius: BorderRadius.circular(2),
                        border: Border.all(color: p.borderStrong, width: bw),
                      ),
                      child: Text(
                        'v${McastMeta.version} → ${widget.result.latestTag}',
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          color: p.ink,
                          fontFamily: 'monospace',
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                if (_phase == _UpdatePhase.prompt) _buildPrompt(p, t),
                if (_phase == _UpdatePhase.downloading) _buildDownloading(p, t),
                if (_phase == _UpdatePhase.ready) _buildReady(p, t),
                if (_phase == _UpdatePhase.failed) _buildFailed(p, t),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPrompt(McastPalette p, McastStrings t) {
    final bw = McastBorder.px(context);
    final cleanedNotes = _cleanNotes(widget.result.releaseNotes);
    final sizeText = _assetSize > 0 ? McastFileTransfer.formatBytes(_assetSize) : '';

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_assetName.isNotEmpty)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: p.bg,
              borderRadius: BorderRadius.circular(McastRadius.sm),
              border: Border.all(color: p.border, width: bw),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    _assetName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: p.ink,
                      fontFamily: 'monospace',
                    ),
                  ),
                ),
                if (sizeText.isNotEmpty) ...[
                  const SizedBox(width: 8),
                  Text(
                    sizeText,
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                      color: p.textSecondary,
                      fontFamily: 'monospace',
                    ),
                  ),
                ],
              ],
            ),
          ),
        const SizedBox(height: 8),
        if (cleanedNotes.isNotEmpty)
          Container(
            constraints: const BoxConstraints(maxHeight: 140),
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: p.bg,
              borderRadius: BorderRadius.circular(McastRadius.sm),
              border: Border.all(color: p.borderSubtle, width: bw),
            ),
            child: SingleChildScrollView(
              child: Text(
                cleanedNotes,
                style: TextStyle(
                  fontSize: 11.5,
                  color: p.textSecondary,
                  height: 1.4,
                ),
              ),
            ),
          )
        else
          Text(
            t.updatePromptBody(widget.result.latestTag),
            style: TextStyle(
              fontSize: 12.5,
              color: p.textSecondary,
              height: 1.4,
            ),
          ),
        if (_wasCanceled) ...[
          const SizedBox(height: 6),
          Text(
            t.updateCanceled,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: p.warn,
            ),
          ),
        ],
        const SizedBox(height: 12),
        TactilePress(
          scale: 0.96,
          onTap: _startDownload,
          child: ChamferPanel(
            key: const ValueKey('update-download-btn'),
            height: 40,
            cut: 9,
            fillColor: p.ok,
            borderColor: p.ok,
            borderWidth: 1.1,
            spliceColor: p.deepOcean,
            spliceWidth: 22,
            child: Text(
              t.updateDownloadNow,
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.4,
                color: Colors.white,
              ),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: _DialogOutlineButton(
                label: t.updateLater,
                onTap: widget.onClose,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _DialogOutlineButton(
                label: t.releases,
                onTap: () => widget.onOpenBrowser(widget.result.releaseUrl),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildDownloading(McastPalette p, McastStrings t) {
    final frac = _total > 0 ? (_received / _total).clamp(0.0, 1.0) : null;
    final pct = frac != null ? '${(frac * 100).round()}%' : '';
    final bytesText = _total > 0
        ? '${McastFileTransfer.formatBytes(_received)} / ${McastFileTransfer.formatBytes(_total)}'
        : McastFileTransfer.formatBytes(_received);

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          t.updateDownloading,
          style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: p.ink),
        ),
        const SizedBox(height: 4),
        Text(
          _assetName,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 11,
            fontFamily: 'monospace',
            color: p.textSecondary,
          ),
        ),
        const SizedBox(height: 12),
        if (frac != null)
          Container(
            height: 6,
            decoration: BoxDecoration(
              color: p.surfaceSubtle,
              borderRadius: BorderRadius.circular(2),
            ),
            alignment: Alignment.centerLeft,
            child: FractionallySizedBox(
              widthFactor: frac,
              child: Container(
                height: 6,
                decoration: BoxDecoration(
                  color: p.ok,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
          )
        else
          ClipRRect(
            borderRadius: BorderRadius.circular(2),
            child: LinearProgressIndicator(
              minHeight: 6,
              backgroundColor: p.surfaceSubtle,
              valueColor: AlwaysStoppedAnimation<Color>(p.ok),
            ),
          ),
        const SizedBox(height: 6),
        Row(
          children: [
            Expanded(
              child: Text(
                bytesText,
                style: TextStyle(
                  fontSize: 11,
                  fontFamily: 'monospace',
                  color: p.textSecondary,
                ),
              ),
            ),
            if (pct.isNotEmpty)
              Text(
                pct,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  fontFamily: 'monospace',
                  color: p.ok,
                ),
              ),
          ],
        ),
        const SizedBox(height: 12),
        _DialogOutlineButton(
          key: const ValueKey('update-cancel-btn'),
          label: t.updateCancelDownload,
          onTap: _cancelDownload,
        ),
      ],
    );
  }

  Widget _buildReady(McastPalette p, McastStrings t) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          t.updateDownloadDone,
          style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: p.ok),
        ),
        const SizedBox(height: 4),
        Text(
          _assetName,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 11,
            fontFamily: 'monospace',
            color: p.textSecondary,
          ),
        ),
        if (_installFailed) ...[
          const SizedBox(height: 6),
          Text(
            t.updateInstallFailed,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: p.danger,
              height: 1.3,
            ),
          ),
        ],
        const SizedBox(height: 12),
        TactilePress(
          scale: 0.96,
          enabled: !_installing,
          onTap: _runInstall,
          child: ChamferPanel(
            key: const ValueKey('update-install-btn'),
            height: 40,
            cut: 9,
            fillColor: p.ok,
            borderColor: p.ok,
            borderWidth: 1.1,
            spliceColor: p.deepOcean,
            spliceWidth: 22,
            child: Text(
              t.updateInstallNow,
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.4,
                color: Colors.white,
              ),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            if (widget.onRevealFile != null) ...[
              Expanded(
                child: _DialogOutlineButton(
                  label: t.updateShowInFolder,
                  onTap: () => widget.onRevealFile!(_savedPath),
                ),
              ),
              const SizedBox(width: 8),
            ],
            Expanded(
              child: _DialogOutlineButton(
                label: t.close,
                onTap: widget.onClose,
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildFailed(McastPalette p, McastStrings t) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          t.updateDownloadFailed,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: p.danger,
            height: 1.35,
          ),
        ),
        const SizedBox(height: 12),
        TactilePress(
          scale: 0.96,
          onTap: () => widget.onOpenBrowser(widget.result.releaseUrl),
          child: ChamferPanel(
            height: 40,
            cut: 9,
            fillColor: p.deepOcean,
            borderColor: p.buttonBorderStrong,
            borderWidth: 1.1,
            spliceColor: p.signalBlue,
            spliceWidth: 22,
            child: Text(
              t.updateOpenBrowser,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.4,
                color: p.onAction,
              ),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: _DialogOutlineButton(
                label: t.updateRetry,
                onTap: _startDownload,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _DialogOutlineButton(
                label: t.close,
                onTap: widget.onClose,
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _DialogOutlineButton extends StatefulWidget {
  const _DialogOutlineButton({
    super.key,
    required this.label,
    required this.onTap,
  });

  final String label;
  final VoidCallback onTap;

  @override
  State<_DialogOutlineButton> createState() => _DialogOutlineButtonState();
}

class _DialogOutlineButtonState extends State<_DialogOutlineButton> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final p = McastColors.of(context);
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      cursor: SystemMouseCursors.click,
      child: TactilePress(
        scale: 0.96,
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 110),
          height: 36,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: _hover ? p.surfaceHover : p.bg,
            borderRadius: BorderRadius.circular(McastRadius.sm),
            border: Border.all(color: p.borderStrong, width: McastBorder.px(context)),
          ),
          child: Text(
            widget.label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: p.ink,
            ),
          ),
        ),
      ),
    );
  }
}
