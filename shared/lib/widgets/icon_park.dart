import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

/// Immutable SVG color mapper that recolors strokes directly at vector parse time,
/// avoiding offscreen `canvas.saveLayer` rasterization blur caused by `colorFilter`.
class _SolidColorMapper extends ColorMapper {
  const _SolidColorMapper(this.target);

  final Color target;

  @override
  Color substitute(String? id, String elementName, String attributeName, Color color) {
    if (color.a == 0) return color;
    return target;
  }

  @override
  bool operator ==(Object other) =>
      other is _SolidColorMapper && other.target.toARGB32() == target.toARGB32();

  @override
  int get hashCode => target.toARGB32().hashCode;
}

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
      colorMapper: _SolidColorMapper(color),
    );
  }
}
