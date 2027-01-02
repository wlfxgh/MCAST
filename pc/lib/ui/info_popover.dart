import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:mcast_shared/mcast_shared.dart';

/// Detached floating connection & hardware info panel holding all diagnostic telemetry.
class InfoPopover extends StatelessWidget {
  const InfoPopover({
    super.key,
    required this.snapshot,
    required this.onClose,
    this.maxHeight,
  });

  static const double width = 264.0;
  static const double height = 612.0;

  final McastSnapshot snapshot;
  final VoidCallback onClose;
  final double? maxHeight;

  @override
  Widget build(BuildContext context) {
    final p = McastColors.of(context);
    final t = McastStrings.of(context);
    final bw = McastBorder.px(context);
    final effH = maxHeight != null ? math.min(height, maxHeight!) : height;
    final s = snapshot;
    final chText = s.linkFreq > 0 ? '${t.channelLabel(s)} · ${s.linkFreq} MHz' : '—';
    final resText = (s.videoW > 0 && s.videoH > 0) ? '${s.videoW}×${s.videoH}' : '—';
    final fpsText = s.streaming ? '${s.fps.toStringAsFixed(1)} fps' : '—';
    final frameP95Text = s.streaming ? '${s.frameP95Ms.toStringAsFixed(1)} ms' : '—';
    final decodeText = s.streaming ? '${s.decodeMs.toStringAsFixed(1)} ms' : '—';
    final mbpsText = s.streaming ? '${s.mbps.toStringAsFixed(2)} Mbps' : '—';
    final rttText = (s.streaming || s.rttMs > 0) ? '${s.rttMs.toStringAsFixed(1)} ms' : '—';
    final latText = (s.streaming || s.lat50Ms > 0)
        ? '${s.lat50Ms.toStringAsFixed(1)} / ${s.lat95Ms.toStringAsFixed(1)} ms'
        : '—';
    final lossText = s.streaming ? '${s.loss.toStringAsFixed(1)}%' : '—';
    final gpuText = s.gpuName.isNotEmpty
        ? s.gpuName.replaceFirst('NVIDIA GeForce ', '').trim()
        : t.gpuInit;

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
                  t.infoTitle,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.6,
                    color: p.ink,
                  ),
                ),
                const Spacer(),
                _CloseBtn(onTap: onClose),
              ],
            ),
          ),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _GroupTitle(t.grpLink),
                  _InfoRow(label: t.lblPhase, value: t.phaseLabel(s.phase)),
                  _InfoRow(
                    label: t.lblMode,
                    value: t.transportModeLabel(s.transportMode),
                  ),
                  _InfoRow(
                    label: t.lblLocalIp,
                    value: s.hotspotActive && s.hotspotIp.isNotEmpty
                        ? s.hotspotIp
                        : (s.localIps.isNotEmpty ? s.localIps.first : '—'),
                    mono: s.hotspotIp.isNotEmpty || s.localIps.isNotEmpty,
                  ),
                  _InfoRow(
                    label: t.lblPeerIp,
                    value: s.peerIp.isNotEmpty ? s.peerIp : '—',
                    mono: s.peerIp.isNotEmpty,
                  ),
                  if (s.hotspotActive && s.hotspotSsid.isNotEmpty)
                    _InfoRow(label: t.hotspotName, value: s.hotspotSsid, mono: true),
                  _InfoRow(
                    label: t.lblPairId,
                    value: s.pairIdShort.isNotEmpty ? s.pairIdShort : t.unpaired,
                    mono: s.pairIdShort.isNotEmpty,
                  ),
                  _InfoRow(label: t.lblChannel, value: chText, mono: s.linkFreq > 0),
                  _InfoRow(label: t.lblPhoneWifi, value: t.phoneStaLabel(s), mono: s.phoneStaFreq > 0),
                  _InfoRow(label: t.lblTopology, value: t.linkTopologyLabel(s)),
                  _InfoRow(label: t.lblOwner, value: t.ownerLabel(s)),
                  const SizedBox(height: 12),
                  _GroupTitle(t.grpLive),
                  _InfoRow(label: t.lblRes, value: resText, mono: s.videoW > 0),
                  _InfoRow(label: t.lblFps, value: fpsText, mono: s.streaming),
                  _InfoRow(label: t.lblFrameP95, value: frameP95Text, mono: s.streaming),
                  _InfoRow(label: t.lblDecode, value: decodeText, mono: s.streaming),
                  _InfoRow(label: t.lblBandwidth, value: mbpsText, mono: s.streaming),
                  _InfoRow(label: t.lblRtt, value: rttText, mono: s.streaming || s.rttMs > 0),
                  _InfoRow(label: t.lblE2e, value: latText, mono: s.streaming || s.lat50Ms > 0),
                  _InfoRow(label: t.lblLoss, value: lossText, mono: s.streaming),
                  const SizedBox(height: 12),
                  _GroupTitle(t.grpFecAudio),
                  _InfoRow(
                    label: t.lblNackDropFec,
                    value: '${s.nacks} / ${s.dropped} / ${s.fecRecovered}',
                    mono: true,
                  ),
                  _InfoRow(
                    label: t.lblAudioStats,
                    value: '${s.audioLost} / ${s.audioRecovered}',
                    mono: true,
                  ),
                  const SizedBox(height: 12),
                  _GroupTitle(t.grpHw),
                  _InfoRow(label: t.lblGpu, value: gpuText, mono: true),
                  _InfoRow(label: t.lblPairedCount, value: t.pairedCountValue(s.pairedPeers.length)),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _GroupTitle extends StatelessWidget {
  const _GroupTitle(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final p = McastColors.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        children: [
          Container(width: 6, height: 3, color: p.deepOcean),
          const SizedBox(width: 6),
          Text(
            text,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.4,
              color: p.textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({
    required this.label,
    required this.value,
    this.mono = false,
  });

  final String label;
  final String value;
  final bool mono;

  @override
  Widget build(BuildContext context) {
    final p = McastColors.of(context);
    return Container(
      height: 28,
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: p.borderSubtle, width: McastBorder.px(context))),
      ),
      child: Row(
        children: [
          Text(
            label,
            style: TextStyle(fontSize: 11.5, color: p.textSecondary),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              value,
              textAlign: TextAlign.right,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: p.ink,
                fontFamily: mono ? 'monospace' : null,
              ),
            ),
          ),
        ],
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
