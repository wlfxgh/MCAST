import 'package:flutter/material.dart';

import '../theme/mcast_theme.dart';

/// Slanted 3-segment architectural color strip for detached toolbar and panel headers.
class FacetAccentStrip extends StatelessWidget {
  const FacetAccentStrip({super.key, this.height = 4.0});

  final double height;

  @override
  Widget build(BuildContext context) {
    final palette = McastColors.of(context);
    if (palette.minimal) {
      return const SizedBox.shrink();
    }
    return SizedBox(
      height: height,
      width: double.infinity,
      child: CustomPaint(painter: _FacetAccentPainter(palette: palette)),
    );
  }
}

class _FacetAccentPainter extends CustomPainter {
  _FacetAccentPainter({required this.palette});

  final McastPalette palette;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final skew = h;

    final p1 = Path()
      ..moveTo(0, 0)
      ..lineTo(w * 0.44 + skew, 0)
      ..lineTo(w * 0.44, h)
      ..lineTo(0, h)
      ..close();
    canvas.drawPath(p1, Paint()..color = palette.coverInk);

    final p2 = Path()
      ..moveTo(w * 0.44 + skew, 0)
      ..lineTo(w * 0.78 + skew, 0)
      ..lineTo(w * 0.78, h)
      ..lineTo(w * 0.44, h)
      ..close();
    canvas.drawPath(p2, Paint()..color = palette.deepOcean);

    final p3 = Path()
      ..moveTo(w * 0.78 + skew, 0)
      ..lineTo(w, 0)
      ..lineTo(w, h)
      ..lineTo(w * 0.78, h)
      ..close();
    canvas.drawPath(p3, Paint()..color = palette.steelMid);
  }

  @override
  bool shouldRepaint(covariant _FacetAccentPainter oldDelegate) =>
      oldDelegate.palette != palette;
}

/// Hardcover whitepaper animated hero covers split by platform:
/// - PC (`compact: false`): Hero wide Desktop Monitor receiving incoming wireless beams over a rich stage deck.
/// - Mobile (`compact: true`): Hero vertical Phone radiating outward broadcast fan planes.
class WhitepaperFacetCover extends StatefulWidget {
  const WhitepaperFacetCover({
    super.key,
    required this.accentColor,
    this.compact = false,
    this.activeScan = false,
    this.pulseDuration = const Duration(milliseconds: 2200),
    this.safePadding = EdgeInsets.zero,
  });

  final Color accentColor;
  final bool compact;
  final bool activeScan;
  final Duration pulseDuration;
  final EdgeInsets safePadding;

  @override
  State<WhitepaperFacetCover> createState() => _WhitepaperFacetCoverState();
}

class _WhitepaperFacetCoverState extends State<WhitepaperFacetCover>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulseCtrl;

  @override
  void initState() {
    super.initState();
    _pulseCtrl = AnimationController(
      vsync: this,
      duration: widget.pulseDuration,
    );
  }

  void _syncAnimation(bool minimal) {
    if (widget.activeScan && !minimal) {
      if (!_pulseCtrl.isAnimating) {
        _pulseCtrl.repeat();
      }
    } else if (_pulseCtrl.isAnimating) {
      _pulseCtrl.stop();
      _pulseCtrl.value = 0.0;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncAnimation(McastColors.of(context).minimal);
  }

  @override
  void didUpdateWidget(covariant WhitepaperFacetCover oldWidget) {
    super.didUpdateWidget(oldWidget);
    final durChanged = widget.pulseDuration != oldWidget.pulseDuration;
    if (durChanged) {
      _pulseCtrl.duration = widget.pulseDuration;
    }
    final minimal = McastColors.of(context).minimal;
    if (widget.activeScan && !minimal && (!_pulseCtrl.isAnimating || durChanged)) {
      _pulseCtrl.repeat();
    } else if ((!widget.activeScan || minimal) && _pulseCtrl.isAnimating) {
      _pulseCtrl.stop();
      _pulseCtrl.value = 0.0;
    }
  }

  @override
  void dispose() {
    _pulseCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = McastColors.of(context);
    if (palette.minimal) {
      return ColoredBox(color: palette.bg);
    }
    return TweenAnimationBuilder<Color?>(
      tween: ColorTween(end: widget.accentColor),
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeOutCubic,
      builder: (context, animatedAccent, _) {
        return AnimatedBuilder(
          animation: _pulseCtrl,
          builder: (context, _) {
            return CustomPaint(
              painter: _WhitepaperHeroPainter(
                palette: palette,
                accentColor: animatedAccent ?? widget.accentColor,
                compact: widget.compact,
                pulseProgress: widget.activeScan ? _pulseCtrl.value : -1.0,
                safePadding: widget.safePadding,
              ),
              child: const SizedBox.expand(),
            );
          },
        );
      },
    );
  }
}

class _WhitepaperHeroPainter extends CustomPainter {
  _WhitepaperHeroPainter({
    required this.palette,
    required this.accentColor,
    required this.compact,
    required this.pulseProgress,
    required this.safePadding,
  });

  final McastPalette palette;
  final Color accentColor;
  final bool compact;
  final double pulseProgress;
  final EdgeInsets safePadding;

  void _fillAndRule(Canvas canvas, Path path, Color fill, Paint stroke) {
    canvas.drawPath(path, Paint()..color = fill);
    canvas.drawPath(path, stroke);
  }

  void _drawDashedLine(Canvas canvas, Offset a, Offset b, Paint paint, double dash, double gap) {
    final total = (b - a).distance;
    if (total <= 0) return;
    final dir = (b - a) / total;
    double d = 0;
    while (d < total) {
      final end = (d + dash).clamp(0.0, total);
      canvas.drawLine(a + dir * d, a + dir * end, paint);
      d += dash + gap;
    }
  }

  void _drawViewfinderBrackets(Canvas canvas, Rect area, Paint paint, double len) {
    canvas.drawLine(area.topLeft, area.topLeft + Offset(len, 0), paint);
    canvas.drawLine(area.topLeft, area.topLeft + Offset(0, len), paint);
    canvas.drawLine(area.topRight, area.topRight + Offset(-len, 0), paint);
    canvas.drawLine(area.topRight, area.topRight + Offset(0, len), paint);
    canvas.drawLine(area.bottomLeft, area.bottomLeft + Offset(len, 0), paint);
    canvas.drawLine(area.bottomLeft, area.bottomLeft + Offset(0, -len), paint);
    canvas.drawLine(area.bottomRight, area.bottomRight + Offset(-len, 0), paint);
    canvas.drawLine(area.bottomRight, area.bottomRight + Offset(0, -len), paint);
  }

  void _drawScreenMotif(Canvas canvas, Rect screen, Color accent, {bool scanSweep = false}) {
    final p = palette;
    canvas.drawRect(screen, Paint()..color = p.coverScreenBg);
    canvas.save();
    canvas.clipRect(screen);

    final sx = screen.left;
    final sy = screen.top;
    final sw = screen.width;
    final sh = screen.height;

    final f1 = Path()
      ..moveTo(sx, sy)
      ..lineTo(sx + sw * 0.62, sy)
      ..lineTo(sx + sw * 0.24, sy + sh * 0.70)
      ..lineTo(sx, sy + sh * 0.42)
      ..close();
    canvas.drawPath(f1, Paint()..color = p.steelLight);

    final f2 = Path()
      ..moveTo(sx + sw * 0.34, sy + sh)
      ..lineTo(sx + sw * 0.76, sy)
      ..lineTo(sx + sw, sy)
      ..lineTo(sx + sw, sy + sh * 0.46)
      ..lineTo(sx + sw * 0.62, sy + sh)
      ..close();
    canvas.drawPath(f2, Paint()..color = accent);

    final f3 = Path()
      ..moveTo(sx + sw * 0.68, sy + sh)
      ..lineTo(sx + sw, sy + sh * 0.56)
      ..lineTo(sx + sw, sy + sh)
      ..close();
    canvas.drawPath(f3, Paint()..color = p.coverInk);

    final barPaint = Paint()..color = p.steelMid;
    canvas.drawRect(Rect.fromLTWH(sx + sw * 0.08, sy + sh * 0.14, sw * 0.32, sh * 0.06), barPaint);
    canvas.drawRect(Rect.fromLTWH(sx + sw * 0.08, sy + sh * 0.25, sw * 0.20, sh * 0.045), barPaint);
    canvas.drawRect(Rect.fromLTWH(sx + sw * 0.08, sy + sh * 0.34, sw * 0.12, sh * 0.04), Paint()..color = p.steelLight);

    // Crisp horizontal frame-sync scan line inside screen when actively scanning/streaming
    if (scanSweep && pulseProgress >= 0) {
      final scanY = sy + pulseProgress * sh;
      canvas.drawRect(Rect.fromLTWH(sx, scanY - 1.5, sw, 3.0), Paint()..color = Colors.white);
      canvas.drawRect(Rect.fromLTWH(sx, scanY - 0.5, sw * 0.45, 1.0), Paint()..color = p.coverInk);
    }

    canvas.restore();
    canvas.drawRect(
      screen,
      Paint()
        ..color = p.borderStrong
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.1,
    );
  }

  void _paintPcHero(Canvas canvas, Size size, Color beamHighlight, Paint gridPaint, Paint inkStroke) {
    final p = palette;
    final w = size.width;
    final h = size.height;

    // 1. Rich full-bleed upper-left architectural backdrop planes (anchored flush to x=0)
    final upperStep = Path()
      ..moveTo(0, 0)
      ..lineTo(w * 0.72, 0)
      ..lineTo(w * 0.42, h * 0.36)
      ..lineTo(0, h * 0.26)
      ..close();
    _fillAndRule(canvas, upperStep, p.surfaceSubtle, Paint()..color = p.border..style = PaintingStyle.stroke..strokeWidth = 1.0);

    final upperAccent = Path()
      ..moveTo(w * 0.58, 0)
      ..lineTo(w, 0)
      ..lineTo(w, h * 0.24)
      ..lineTo(w * 0.70, h * 0.16)
      ..close();
    _fillAndRule(canvas, upperAccent, p.steelLight, inkStroke);

    // 2. Incoming wireless signal planes entering from left edge (x=0) into Hero PC Monitor
    final monRect = Rect.fromLTWH(w * 0.18, h * 0.145, w * 0.74, h * 0.44);
    final inBeamTop = Path()
      ..moveTo(0, h * 0.26)
      ..lineTo(monRect.left, monRect.top + monRect.height * 0.16)
      ..lineTo(monRect.left, monRect.top + monRect.height * 0.58)
      ..lineTo(0, h * 0.48)
      ..close();
    _fillAndRule(canvas, inBeamTop, p.steelLight, inkStroke);

    final inBeamCore = Path()
      ..moveTo(0, h * 0.34)
      ..lineTo(monRect.left, monRect.top + monRect.height * 0.34)
      ..lineTo(monRect.left, monRect.top + monRect.height * 0.58)
      ..lineTo(0, h * 0.48)
      ..close();
    canvas.drawPath(inBeamCore, Paint()..color = accentColor);

    // Right side architectural counter-fold anchoring monitor edge
    final rightFold = Path()
      ..moveTo(monRect.right, monRect.top + monRect.height * 0.22)
      ..lineTo(w, monRect.top + monRect.height * 0.08)
      ..lineTo(w, h * 0.66)
      ..lineTo(monRect.right, h * 0.62)
      ..close();
    _fillAndRule(canvas, rightFold, p.steelDark, inkStroke);

    // 3. Full-width lower slanted receiving stage deck (flush x=0..w)
    final deckTopL = h * 0.68;
    final deckTopR = h * 0.60;
    final deckDark = Path()
      ..moveTo(0, deckTopL)
      ..lineTo(w, deckTopR)
      ..lineTo(w, h)
      ..lineTo(0, h)
      ..close();
    _fillAndRule(canvas, deckDark, p.coverInk, inkStroke);

    final deckAccent = Path()
      ..moveTo(w * 0.52, deckTopL - 0.52 * (deckTopL - deckTopR))
      ..lineTo(w, deckTopR)
      ..lineTo(w, h)
      ..lineTo(w * 0.72, h)
      ..close();
    _fillAndRule(canvas, deckAccent, accentColor, inkStroke);

    final deckStripe = Path()
      ..moveTo(w * 0.76, deckTopR + (h - deckTopR) * 0.30)
      ..lineTo(w, deckTopR + (h - deckTopR) * 0.08)
      ..lineTo(w, deckTopR + (h - deckTopR) * 0.54)
      ..lineTo(w * 0.84, h)
      ..close();
    canvas.drawPath(deckStripe, Paint()..color = beamHighlight);

    // Crisp incoming dashed guide rays from left edge
    final rayPaint = Paint()..color = p.steelMid..strokeWidth = 1.0;
    _drawDashedLine(canvas, Offset(0, h * 0.26), Offset(monRect.left, monRect.top + monRect.height * 0.16), rayPaint, 6, 4);
    _drawDashedLine(canvas, Offset(0, h * 0.48), Offset(monRect.left, monRect.top + monRect.height * 0.58), rayPaint, 6, 4);

    // Animated incoming sync bars traveling x=0 -> Hero PC Monitor
    if (pulseProgress >= 0) {
      for (int i = 0; i < 2; i++) {
        final t = (pulseProgress + i * 0.5) % 1.0;
        final xL = t * monRect.left;
        final yTop = (h * 0.26) + t * ((monRect.top + monRect.height * 0.16) - (h * 0.26));
        final yBot = (h * 0.48) + t * ((monRect.top + monRect.height * 0.58) - (h * 0.48));
        canvas.drawLine(
          Offset(xL, yTop + 4),
          Offset(xL, yBot - 4),
          Paint()
            ..color = i == 0 ? beamHighlight : Colors.white
            ..strokeWidth = 3.0,
        );
      }
    }

    // 4. HERO Desktop Monitor Frame & Pedestal anchored onto lower stage deck
    _fillAndRule(canvas, Path()..addRect(monRect), p.coverInk, inkStroke);
    const barH = 16.0;
    canvas.drawRect(Rect.fromLTWH(monRect.left + 1, monRect.top + 1, monRect.width - 2, barH), Paint()..color = p.deepOcean);
    canvas.drawRect(Rect.fromLTWH(monRect.left + 9, monRect.top + 7, 26, 3.5), Paint()..color = Colors.white);
    canvas.drawRect(Rect.fromLTWH(monRect.right - 14, monRect.top + 6.5, 4.5, 4.5), Paint()..color = Colors.white);
    canvas.drawRect(Rect.fromLTWH(monRect.right - 22, monRect.top + 6.5, 4.5, 4.5), Paint()..color = p.steelLight);

    final screen = Rect.fromLTRB(monRect.left + 7, monRect.top + barH + 2, monRect.right - 7, monRect.bottom - 7);
    _drawScreenMotif(canvas, screen, beamHighlight, scanSweep: true);

    final cx = monRect.center.dx;
    final neckTop = monRect.bottom;
    final neckBot = h * 0.648;
    canvas.drawRect(Rect.fromLTRB(cx - 18, neckTop, cx + 18, neckBot), Paint()..color = p.steelDark);
    canvas.drawRect(Rect.fromLTRB(cx - 56, neckBot, cx + 56, neckBot + 8), Paint()..color = p.coverInk);
    canvas.drawRect(Rect.fromLTRB(cx - 56, neckBot, cx + 56, neckBot + 2), Paint()..color = p.steelLight);

    // 5. Fine vertical guide & symmetric viewfinder crop marks
    canvas.drawLine(Offset(monRect.left, 0), Offset(monRect.left, deckTopL), gridPaint);
    _drawViewfinderBrackets(
      canvas,
      Rect.fromLTRB(12, 12, w - 12, h - 12),
      Paint()..color = p.steelMid..strokeWidth = 1.4,
      12.0,
    );
  }

  void _paintMobileHero(Canvas canvas, Size size, Color beamHighlight, Paint gridPaint, Paint inkStroke) {
    final p = palette;
    final w = size.width;
    final h = size.height;
    final topSafe = safePadding.top;

    // 1. Hero vertical Phone positioned prominently right-of-center spanning most of stage height
    final phH = ((h - topSafe) * 0.72).clamp(150.0, 290.0);
    final phW = (phH * 0.50).clamp(78.0, 142.0);
    final phTop = topSafe + ((h - topSafe - phH) * 0.56);
    final phLeft = (w * 0.52).clamp(w * 0.44, w - phW - 28);
    final phRect = Rect.fromLTWH(phLeft, phTop, phW, phH);

    // 2. Full-bleed outward Constructivist broadcast fan planes radiating from Phone toward right edge
    final fanLight = Path()
      ..moveTo(phRect.right, phRect.top)
      ..lineTo(w, (topSafe - 8).clamp(0.0, h))
      ..lineTo(w, h)
      ..lineTo(phRect.right, phRect.bottom)
      ..close();
    _fillAndRule(canvas, fanLight, p.steelLight, Paint()..color = p.border..style = PaintingStyle.stroke..strokeWidth = 1.0);

    final fanCore = Path()
      ..moveTo(phRect.right, phRect.top + phH * 0.14)
      ..lineTo(w, phRect.top - phH * 0.08)
      ..lineTo(w, phRect.top + phH * 0.62)
      ..lineTo(phRect.right, phRect.top + phH * 0.72)
      ..close();
    _fillAndRule(canvas, fanCore, accentColor, inkStroke);

    final fanDark = Path()
      ..moveTo(phRect.right, phRect.top + phH * 0.58)
      ..lineTo(w, phRect.top + phH * 0.48)
      ..lineTo(w, h)
      ..lineTo(phRect.right - phW * 0.25, h)
      ..close();
    _fillAndRule(canvas, fanDark, p.steelDark, inkStroke);

    // 3. Lower-left architectural counter-facets anchored flush to x=0 (ZERO left white strip)
    final leftBandTop = (topSafe + 124.0).clamp(h * 0.34, h * 0.54);
    final leftStep = Path()
      ..moveTo(0, leftBandTop)
      ..lineTo(phRect.left, leftBandTop + 26)
      ..lineTo(phRect.left, h)
      ..lineTo(0, h)
      ..close();
    _fillAndRule(canvas, leftStep, p.surfaceSubtle, Paint()..color = p.border..style = PaintingStyle.stroke..strokeWidth = 1.0);

    final leftWedge = Path()
      ..moveTo(0, h - (h - leftBandTop) * 0.64)
      ..lineTo(phRect.left, h - (h - leftBandTop) * 0.28)
      ..lineTo(phRect.left, h)
      ..lineTo(0, h)
      ..close();
    _fillAndRule(canvas, leftWedge, p.coverInk, inkStroke);

    final leftCobalt = Path()
      ..moveTo(0, h - (h - leftBandTop) * 0.38)
      ..lineTo(phRect.left * 0.76, h)
      ..lineTo(0, h)
      ..close();
    canvas.drawPath(leftCobalt, Paint()..color = beamHighlight);

    // Outward dashed broadcast emission rays
    final rayPaint = Paint()..color = p.steelMid..strokeWidth = 1.0;
    _drawDashedLine(canvas, phRect.topRight, Offset(w, (phRect.top - 24).clamp(0.0, h)), rayPaint, 6, 4);
    _drawDashedLine(canvas, phRect.bottomRight, Offset(w, (phRect.bottom - 8).clamp(0.0, h)), rayPaint, 6, 4);

    // Animated outward broadcast pulse bars shooting from Phone -> right edge
    if (pulseProgress >= 0) {
      for (int i = 0; i < 2; i++) {
        final t = (pulseProgress + i * 0.5) % 1.0;
        final x = phRect.right + t * (w - phRect.right);
        final yTop = phRect.top + t * ((phRect.top - 24).clamp(0.0, h) - phRect.top);
        final yBot = phRect.bottom + t * ((phRect.bottom - 8).clamp(0.0, h) - phRect.bottom);
        canvas.drawLine(
          Offset(x, yTop + 6),
          Offset(x, yBot - 6),
          Paint()
            ..color = i == 0 ? beamHighlight : Colors.white
            ..strokeWidth = 3.0,
        );
      }
    }

    // 4. HERO Vertical Phone Slab
    _fillAndRule(canvas, Path()..addRect(phRect), p.coverInk, inkStroke);
    const topPad = 14.0;
    const botPad = 12.0;
    canvas.drawRect(
      Rect.fromCenter(center: Offset(phRect.center.dx, phRect.top + topPad / 2), width: phW * 0.32, height: 3.0),
      Paint()..color = p.steelMid,
    );
    canvas.drawRect(
      Rect.fromCenter(center: Offset(phRect.center.dx, phRect.bottom - botPad / 2), width: phW * 0.36, height: 3.0),
      Paint()..color = p.steelLight,
    );
    final screen = Rect.fromLTRB(phRect.left + 6, phRect.top + topPad, phRect.right - 6, phRect.bottom - botPad);
    _drawScreenMotif(canvas, screen, beamHighlight, scanSweep: true);

    // Crisp hairline guide & symmetric viewfinder crop marks
    canvas.drawLine(Offset(phRect.left, 0), Offset(phRect.left, h), gridPaint);
    _drawViewfinderBrackets(
      canvas,
      Rect.fromLTRB(12, topSafe + 10, w - 12, h - 12),
      Paint()..color = p.steelMid..strokeWidth = 1.4,
      12.0,
    );
  }

  @override
  void paint(Canvas canvas, Size size) {
    final p = palette;
    final w = size.width;
    final h = size.height;
    if (w <= 0 || h <= 0) return;

    canvas.drawRect(Offset.zero & size, Paint()..color = p.bg);

    // Subtle deterministic paper grain strictly on matte base
    final grain = Paint()..color = p.grain;
    const step = 15.0;
    for (double y = 8; y < h; y += step) {
      final shift = (((y / step).floor()) % 2) * (step / 2);
      for (double x = 8 + shift; x < w; x += step) {
        canvas.drawRect(Rect.fromLTWH(x, y, 1, 1), grain);
      }
    }

    final gridPaint = Paint()
      ..color = p.border
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0;
    final inkStroke = Paint()
      ..color = p.borderStrong
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.15
      ..strokeJoin = StrokeJoin.miter;
    final Color beamHighlight =
        accentColor == p.deepOcean ? p.signalBlue : accentColor;

    if (compact) {
      _paintMobileHero(canvas, size, beamHighlight, gridPaint, inkStroke);
    } else {
      _paintPcHero(canvas, size, beamHighlight, gridPaint, inkStroke);
    }
  }

  @override
  bool shouldRepaint(covariant _WhitepaperHeroPainter oldDelegate) {
    return oldDelegate.palette != palette ||
        oldDelegate.accentColor != accentColor ||
        oldDelegate.compact != compact ||
        oldDelegate.pulseProgress != pulseProgress ||
        oldDelegate.safePadding != safePadding;
  }
}

/// Crisp 45-degree chamfered polygon panel/button with optional slanted left color splice.
class ChamferPanel extends StatelessWidget {
  const ChamferPanel({
    super.key,
    required this.child,
    this.fillColor = McastColors.ink,
    this.borderColor = McastColors.ink,
    this.borderWidth = 1.2,
    this.cut = 11.0,
    this.spliceColor,
    this.spliceWidth = 22.0,
    this.height,
    this.padding = EdgeInsets.zero,
  });

  final Widget child;
  final Color fillColor;
  final Color borderColor;
  final double borderWidth;
  final double cut;
  final Color? spliceColor;
  final double spliceWidth;
  final double? height;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final p = McastColors.of(context);
    final bw = McastBorder.px(context, borderWidth);
    if (p.minimal) {
      return Container(
        height: height,
        padding: padding,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: fillColor,
          borderRadius: BorderRadius.circular(McastRadius.sm),
        ),
        foregroundDecoration: BoxDecoration(
          borderRadius: BorderRadius.circular(McastRadius.sm),
          border: Border.all(color: borderColor, width: bw),
        ),
        clipBehavior: Clip.antiAlias,
        child: child,
      );
    }
    return CustomPaint(
      painter: _ChamferPainter(
        fillColor: fillColor,
        borderColor: borderColor,
        borderWidth: bw,
        cut: cut,
        spliceColor: spliceColor,
        spliceWidth: spliceWidth,
      ),
      child: ClipPath(
        clipper: _ChamferClipper(cut: cut),
        child: Container(
          height: height,
          padding: padding,
          alignment: Alignment.center,
          child: child,
        ),
      ),
    );
  }
}

Path _chamferPath(Size size, double cut) {
  final c = cut.clamp(0.0, size.shortestSide / 2);
  return Path()
    ..moveTo(0, 0)
    ..lineTo(size.width - c, 0)
    ..lineTo(size.width, c)
    ..lineTo(size.width, size.height)
    ..lineTo(c, size.height)
    ..lineTo(0, size.height - c)
    ..close();
}

class _ChamferClipper extends CustomClipper<Path> {
  _ChamferClipper({required this.cut});

  final double cut;

  @override
  Path getClip(Size size) => _chamferPath(size, cut);

  @override
  bool shouldReclip(covariant _ChamferClipper oldClipper) => oldClipper.cut != cut;
}

Path _chamferPathInset(Size size, double cut, double inset) {
  final i = inset.clamp(0.0, size.shortestSide / 4);
  final w = size.width;
  final h = size.height;
  final c = cut.clamp(0.0, size.shortestSide / 2);
  // 45° diagonal edge shifts inward by i * sqrt(2) along horizontal/vertical intercepts.
  final d = i * 1.41421356;
  return Path()
    ..moveTo(i, i)
    ..lineTo((w - c) - d + i, i)
    ..lineTo(w - i, c + d - i)
    ..lineTo(w - i, h - i)
    ..lineTo(c + d - i, h - i)
    ..lineTo(i, (h - c) - d + i)
    ..close();
}

class _ChamferPainter extends CustomPainter {
  _ChamferPainter({
    required this.fillColor,
    required this.borderColor,
    required this.borderWidth,
    required this.cut,
    required this.spliceColor,
    required this.spliceWidth,
  });

  final Color fillColor;
  final Color borderColor;
  final double borderWidth;
  final double cut;
  final Color? spliceColor;
  final double spliceWidth;

  @override
  void paint(Canvas canvas, Size size) {
    final path = _chamferPath(size, cut);
    canvas.drawPath(path, Paint()..color = fillColor);

    if (spliceColor != null) {
      canvas.save();
      canvas.clipPath(path);
      final sw = spliceWidth;
      final slant = Path()
        ..moveTo(0, 0)
        ..lineTo(sw + cut, 0)
        ..lineTo(sw - cut * 0.4, size.height)
        ..lineTo(0, size.height)
        ..close();
      canvas.drawPath(slant, Paint()..color = spliceColor!);
      canvas.restore();
    }

    canvas.drawPath(
      _chamferPathInset(size, cut, borderWidth / 2),
      Paint()
        ..color = borderColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = borderWidth
        ..strokeJoin = StrokeJoin.miter,
    );
  }

  @override
  bool shouldRepaint(covariant _ChamferPainter oldDelegate) {
    return oldDelegate.fillColor != fillColor ||
        oldDelegate.borderColor != borderColor ||
        oldDelegate.borderWidth != borderWidth ||
        oldDelegate.cut != cut ||
        oldDelegate.spliceColor != spliceColor ||
        oldDelegate.spliceWidth != spliceWidth;
  }
}

/// Tactile pressable wrapper adding a crisp scale micro-interaction.
class TactilePress extends StatefulWidget {
  const TactilePress({
    super.key,
    required this.onTap,
    required this.child,
    this.scale = 0.96,
    this.enabled = true,
  });

  final VoidCallback? onTap;
  final Widget child;
  final double scale;
  final bool enabled;

  @override
  State<TactilePress> createState() => _TactilePressState();
}

class _TactilePressState extends State<TactilePress> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final active = widget.enabled && widget.onTap != null;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: active ? (_) => setState(() => _down = true) : null,
      onTapUp: active ? (_) => setState(() => _down = false) : null,
      onTapCancel: active ? () => setState(() => _down = false) : null,
      onTap: active ? widget.onTap : null,
      child: AnimatedScale(
        scale: _down ? widget.scale : 1.0,
        duration: const Duration(milliseconds: 90),
        curve: Curves.easeOutCubic,
        child: widget.child,
      ),
    );
  }
}

enum McastLogoVariant { pc, mobile }

/// Pure-vector sibling MCAST marks: centered PC monitor or centered mobile phone.
class McastLogo extends StatelessWidget {
  const McastLogo({
    super.key,
    this.size = 20,
    this.variant = McastLogoVariant.pc,
  });

  final double size;
  final McastLogoVariant variant;

  @override
  Widget build(BuildContext context) {
    final palette = McastColors.of(context);
    final bw = McastBorder.px(context);
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _McastLogoPainter(
          variant: variant,
          palette: palette,
          borderWidth: bw,
        ),
      ),
    );
  }
}

class _McastLogoPainter extends CustomPainter {
  _McastLogoPainter({
    required this.variant,
    required this.palette,
    required this.borderWidth,
  });

  final McastLogoVariant variant;
  final McastPalette palette;
  final double borderWidth;

  @override
  void paint(Canvas canvas, Size size) {
    final pSet = palette;
    final n = size.shortestSide;
    final u = n / 16.0;
    Offset p(double x, double y) => Offset(x * u, y * u);

    canvas.drawRect(Offset.zero & Size(n, n), Paint()..color = pSet.surface);

    if (variant == McastLogoVariant.pc) {
      canvas.drawRect(
        Rect.fromPoints(p(2.0, 2.4), p(14.0, 11.2)),
        Paint()..color = pSet.deepOcean,
      );
      canvas.drawRect(
        Rect.fromPoints(p(7.0, 11.2), p(9.0, 12.6)),
        Paint()..color = pSet.deepOcean,
      );
      canvas.drawRect(
        Rect.fromPoints(p(5.0, 12.6), p(11.0, 13.8)),
        Paint()..color = pSet.deepOcean,
      );
      canvas.drawRect(
        Rect.fromPoints(p(3.3, 3.7), p(12.7, 9.9)),
        Paint()..color = pSet.coverScreenBg,
      );
      final light = Path()
        ..addPolygon([p(3.3, 3.7), p(7.8, 3.7), p(3.3, 8.2)], true);
      canvas.drawPath(light, Paint()..color = pSet.steelLight);
      final cobalt = Path()
        ..addPolygon([p(8.8, 3.7), p(12.7, 3.7), p(12.7, 9.9), p(5.4, 9.9)], true);
      canvas.drawPath(cobalt, Paint()..color = const Color(0xFF2E6BFF));
    } else {
      canvas.drawRect(
        Rect.fromPoints(p(4.4, 1.8), p(11.6, 14.2)),
        Paint()..color = pSet.ink,
      );
      canvas.drawRect(
        Rect.fromPoints(p(5.6, 3.2), p(10.4, 12.6)),
        Paint()..color = pSet.coverScreenBg,
      );
      final light = Path()
        ..addPolygon([p(5.6, 3.2), p(8.8, 3.2), p(5.6, 6.4)], true);
      canvas.drawPath(light, Paint()..color = pSet.steelLight);
      final cobalt = Path()
        ..addPolygon([p(8.2, 3.2), p(10.4, 3.2), p(10.4, 12.6), p(6.4, 12.6)], true);
      canvas.drawPath(cobalt, Paint()..color = const Color(0xFF2E6BFF));
    }

    canvas.drawRect(
      Rect.fromLTWH(borderWidth / 2, borderWidth / 2, n - borderWidth, n - borderWidth),
      Paint()
        ..color = pSet.borderStrong
        ..style = PaintingStyle.stroke
        ..strokeWidth = borderWidth,
    );
  }

  @override
  bool shouldRepaint(covariant _McastLogoPainter oldDelegate) =>
      oldDelegate.variant != variant ||
      oldDelegate.palette != palette ||
      oldDelegate.borderWidth != borderWidth;
}
