import 'package:flutter/material.dart';
import 'package:mcast_shared/mcast_shared.dart';

/// Detached floating About panel displaying only the version and Releases button.
class AboutPopover extends StatelessWidget {
  const AboutPopover({
    super.key,
    required this.onClose,
    required this.onOpenReleases,
  });

  static const double width = 264.0;
  static const double height = 228.0;

  final VoidCallback onClose;
  final VoidCallback onOpenReleases;

  @override
  Widget build(BuildContext context) {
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
                  '关于',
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
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 16, 14, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: McastColors.bg,
                      borderRadius: BorderRadius.circular(McastRadius.sm),
                      border: Border.all(color: McastColors.borderStrong, width: 1),
                    ),
                    child: Row(
                      children: [
                        const McastLogo(size: 36, variant: McastLogoVariant.pc),
                        const SizedBox(width: 12),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              McastMeta.appName,
                              style: TextStyle(
                                fontSize: 20,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 1.6,
                                color: McastColors.ink,
                                height: 1.05,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                              decoration: BoxDecoration(
                                color: McastColors.deepOcean,
                                borderRadius: BorderRadius.circular(2),
                              ),
                              child: const Text(
                                'v${McastMeta.version}',
                                style: TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w700,
                                  color: Colors.white,
                                  fontFamily: 'monospace',
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const Spacer(),
                  TactilePress(
                    scale: 0.96,
                    onTap: onOpenReleases,
                    child: const ChamferPanel(
                      height: 42,
                      cut: 9,
                      fillColor: McastColors.deepOcean,
                      borderColor: McastColors.ink,
                      borderWidth: 1.1,
                      spliceColor: McastColors.signalBlue,
                      spliceWidth: 22,
                      child: Text(
                        '前往发布页',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.6,
                          color: Colors.white,
                        ),
                      ),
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
