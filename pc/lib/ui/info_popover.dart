import 'package:flutter/material.dart';
import 'package:mcast_shared/mcast_shared.dart';

/// Detached floating connection & hardware info panel holding all diagnostic telemetry.
class InfoPopover extends StatelessWidget {
  const InfoPopover({
    super.key,
    required this.snapshot,
    required this.onClose,
  });

  static const double width = 264.0;
  static const double height = 612.0;

  final McastSnapshot snapshot;
  final VoidCallback onClose;

  String _phaseLabel(String phase) {
    switch (phase) {
      case 'streaming':
        return '正在投屏';
      case 'connected':
        return '已连接';
      case 'probing':
        return '检测链路';
      case 'pairing':
        return '等待配对';
      case 'handshaking':
        return '加密握手';
      case 'linking':
        return '正在直连';
      case 'switching':
        return '切换信道';
      case 'scanning':
        return '等待连接';
      case 'error':
        return '连接异常';
      default:
        return '就绪';
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = snapshot;
    final chText = s.linkFreq > 0
        ? '${s.channelLabel} · ${s.linkFreq} MHz'
        : '—';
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
        : '初始化中';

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
                  '连接信息',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.6,
                    color: McastColors.ink,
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
                  const _GroupTitle('链路状态'),
                  _InfoRow(label: '当前状态', value: _phaseLabel(s.phase)),
                  _InfoRow(
                    label: '连接方式',
                    value: McastTransportMode.fullLabel(s.transportMode),
                  ),
                  _InfoRow(
                    label: '本机地址',
                    value: s.hotspotActive && s.hotspotIp.isNotEmpty
                        ? s.hotspotIp
                        : (s.localIps.isNotEmpty ? s.localIps.first : '—'),
                    mono: s.hotspotIp.isNotEmpty || s.localIps.isNotEmpty,
                  ),
                  _InfoRow(
                    label: '手机地址',
                    value: s.peerIp.isNotEmpty ? s.peerIp : '—',
                    mono: s.peerIp.isNotEmpty,
                  ),
                  if (s.hotspotActive && s.hotspotSsid.isNotEmpty)
                    _InfoRow(label: '热点名称', value: s.hotspotSsid, mono: true),
                  _InfoRow(
                    label: '配对 ID',
                    value: s.pairIdShort.isNotEmpty ? s.pairIdShort : '未配对',
                    mono: s.pairIdShort.isNotEmpty,
                  ),
                  _InfoRow(label: '无线信道', value: chText, mono: s.linkFreq > 0),
                  _InfoRow(label: '手机 Wi-Fi', value: s.phoneStaLabel, mono: s.phoneStaFreq > 0),
                  _InfoRow(label: '并发模式', value: s.linkTopologyLabel),
                  _InfoRow(label: '组主角色', value: s.ownerLabel),
                  const SizedBox(height: 12),
                  const _GroupTitle('实时传输'),
                  _InfoRow(label: '分辨率', value: resText, mono: s.videoW > 0),
                  _InfoRow(label: '帧率', value: fpsText, mono: s.streaming),
                  _InfoRow(label: '帧间隔 P95', value: frameP95Text, mono: s.streaming),
                  _InfoRow(label: '硬解耗时', value: decodeText, mono: s.streaming),
                  _InfoRow(label: '实时带宽', value: mbpsText, mono: s.streaming),
                  _InfoRow(label: '往返延迟', value: rttText, mono: s.streaming || s.rttMs > 0),
                  _InfoRow(label: '端到端 P50/P95', value: latText, mono: s.streaming || s.lat50Ms > 0),
                  _InfoRow(label: '丢包率', value: lossText, mono: s.streaming),
                  const SizedBox(height: 12),
                  const _GroupTitle('纠错与音频'),
                  _InfoRow(
                    label: 'NACK / 丢帧 / FEC',
                    value: '${s.nacks} / ${s.dropped} / ${s.fecRecovered}',
                    mono: true,
                  ),
                  _InfoRow(
                    label: '音频丢包 / 恢复',
                    value: '${s.audioLost} / ${s.audioRecovered}',
                    mono: true,
                  ),
                  const SizedBox(height: 12),
                  const _GroupTitle('设备与硬件'),
                  _InfoRow(label: '硬解显卡', value: gpuText, mono: true),
                  _InfoRow(label: '已配对设备', value: '${s.pairedPeers.length} 台'),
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
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        children: [
          Container(width: 6, height: 3, color: McastColors.deepOcean),
          const SizedBox(width: 6),
          Text(
            text,
            style: const TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.4,
              color: McastColors.textSecondary,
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
    return Container(
      height: 28,
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: McastColors.borderSubtle, width: 1)),
      ),
      child: Row(
        children: [
          Text(
            label,
            style: const TextStyle(fontSize: 11.5, color: McastColors.textSecondary),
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
                color: McastColors.ink,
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
