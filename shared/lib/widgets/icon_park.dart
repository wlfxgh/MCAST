import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

/// Renders a Lucide outline SVG icon bundled in `mcast_shared/assets/icons/`.
class IconParkIcon extends StatelessWidget {
  const IconParkIcon(
    this.name, {
    super.key,
    this.size = 18,
    this.color = const Color(0xFFEDF0F5),
  });

  final String name;
  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return SvgPicture.asset(
      'packages/mcast_shared/assets/icons/$name.svg',
      width: size,
      height: size,
      colorFilter: ColorFilter.mode(color, BlendMode.srcIn),
    );
  }
}
