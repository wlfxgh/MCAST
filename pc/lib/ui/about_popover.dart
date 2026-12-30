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
    final p = McastColors.of(context);
    final t = McastStrings.of(context);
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
                  t.about,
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
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 16, 14, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: p.bg,
                      borderRadius: BorderRadius.circular(McastRadius.sm),
                      border: Border.all(color: p.borderStrong, width: 1),
                    ),
                    child: Row(
                      children: [
                        const McastLogo(size: 36, variant: McastLogoVariant.pc),
                        const SizedBox(width: 12),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              McastMeta.appName,
                              style: TextStyle(
                                fontSize: 20,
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
                  const Spacer(),
                  TactilePress(
                    scale: 0.96,
                    onTap: onOpenReleases,
                    child: ChamferPanel(
                      height: 42,
                      cut: 9,
                      fillColor: p.deepOcean,
                      borderColor: p.buttonBorderStrong,
                      borderWidth: 1.1,
                      spliceColor: p.signalBlue,
                      spliceWidth: 22,
                      child: Text(
                        t.releases,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.6,
                          color: p.onAction,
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
