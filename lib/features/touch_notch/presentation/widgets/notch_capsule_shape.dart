import 'package:flutter/cupertino.dart';

Path buildNotchPath(
  Size size, {
  required bool isDynamicIsland,
  double earRadius = 12.0,
  double bottomRadius = 18.0,
}) {
  final path = Path();
  final width = size.width;
  final height = size.height;

  if (isDynamicIsland) {
    final rrect = RRect.fromRectAndRadius(
      Rect.fromLTWH(0, 0, width, height),
      Radius.circular(bottomRadius),
    );
    path.addRRect(rrect);
  } else {
    // Authentic Apple MacBook Notch geometry:
    // Starts flush at the top bezel of the display (y = 0)
    path.moveTo(0, 0);

    // 1. Top-left ear: concave fillet curving from (0, 0) outward into vertical edge
    path.cubicTo(
      earRadius * 0.55,
      0,
      earRadius,
      earRadius * 0.45,
      earRadius,
      earRadius,
    );

    // 2. Left vertical wall down to bottom corner
    path.lineTo(earRadius, height - bottomRadius);

    // 3. Bottom-left corner convex rounded arc
    path.cubicTo(
      earRadius,
      height - bottomRadius * 0.45,
      earRadius + bottomRadius * 0.45,
      height,
      earRadius + bottomRadius,
      height,
    );

    // 4. Horizontal bottom edge
    path.lineTo(width - earRadius - bottomRadius, height);

    // 5. Bottom-right corner convex rounded arc
    path.cubicTo(
      width - earRadius - bottomRadius * 0.45,
      height,
      width - earRadius,
      height - bottomRadius * 0.45,
      width - earRadius,
      height - bottomRadius,
    );

    // 6. Right vertical wall up to top ear
    path.lineTo(width - earRadius, earRadius);

    // 7. Top-right ear: concave fillet curving from vertical wall up flush to (width, 0)
    path.cubicTo(
      width - earRadius,
      earRadius * 0.45,
      width - earRadius * 0.55,
      0,
      width,
      0,
    );

    // 8. Flat top edge connecting seamlessly with monitor bezel
    path.lineTo(0, 0);
    path.close();
  }
  return path;
}

Path buildNotchBorderStrokePath(
  Size size, {
  required bool isDynamicIsland,
  double earRadius = 12.0,
  double bottomRadius = 18.0,
}) {
  if (isDynamicIsland) {
    return buildNotchPath(
      size,
      isDynamicIsland: true,
      earRadius: earRadius,
      bottomRadius: bottomRadius,
    );
  }

  // For MacBook Notch: stroke ears, sides and bottom ONLY.
  // Never stroke along y = 0 so the notch stays flush with top screen bezel!
  final path = Path();
  final width = size.width;
  final height = size.height;

  path.moveTo(0, 0);
  path.cubicTo(
    earRadius * 0.55,
    0,
    earRadius,
    earRadius * 0.45,
    earRadius,
    earRadius,
  );
  path.lineTo(earRadius, height - bottomRadius);
  path.cubicTo(
    earRadius,
    height - bottomRadius * 0.45,
    earRadius + bottomRadius * 0.45,
    height,
    earRadius + bottomRadius,
    height,
  );
  path.lineTo(width - earRadius - bottomRadius, height);
  path.cubicTo(
    width - earRadius - bottomRadius * 0.45,
    height,
    width - earRadius,
    height - bottomRadius * 0.45,
    width - earRadius,
    height - bottomRadius,
  );
  path.lineTo(width - earRadius, earRadius);
  path.cubicTo(
    width - earRadius,
    earRadius * 0.45,
    width - earRadius * 0.55,
    0,
    width,
    0,
  );

  return path;
}

class NotchCapsulePainter extends CustomPainter {
  const NotchCapsulePainter({
    required this.isExpanded,
    this.earRadius = 12.0,
    this.bottomRadius = 18.0,
    this.borderColor = const Color(0x338FA9C8),
    this.fillColor = const Color(0xEE0D0D11),
    this.isDynamicIsland = false,
  });

  final bool isExpanded;
  final double earRadius;
  final double bottomRadius;
  final Color borderColor;
  final Color fillColor;
  final bool isDynamicIsland;

  @override
  void paint(Canvas canvas, Size size) {
    final path = buildNotchPath(
      size,
      isDynamicIsland: isDynamicIsland,
      earRadius: earRadius,
      bottomRadius: bottomRadius,
    );

    // Shadow (only when expanded or floating dynamic island)
    if (isExpanded) {
      canvas.drawShadow(path, const Color(0x88000000), 16, true);
    } else if (isDynamicIsland) {
      canvas.drawShadow(path, const Color(0x44000000), 6, true);
    }

    // Background fill
    final fillPaint = Paint()
      ..color = fillColor
      ..style = PaintingStyle.fill;
    canvas.drawPath(path, fillPaint);

    // Rim stroke highlight
    if (borderColor.a > 0) {
      final borderPaint = Paint()
        ..color = borderColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0;

      final strokePath = buildNotchBorderStrokePath(
        size,
        isDynamicIsland: isDynamicIsland,
        earRadius: earRadius,
        bottomRadius: bottomRadius,
      );
      canvas.drawPath(strokePath, borderPaint);
    }
  }

  @override
  bool shouldRepaint(covariant NotchCapsulePainter oldDelegate) {
    return oldDelegate.isExpanded != isExpanded ||
        oldDelegate.isDynamicIsland != isDynamicIsland ||
        oldDelegate.fillColor != fillColor ||
        oldDelegate.borderColor != borderColor ||
        oldDelegate.earRadius != earRadius ||
        oldDelegate.bottomRadius != bottomRadius;
  }
}

class NotchCapsuleClipper extends CustomClipper<Path> {
  const NotchCapsuleClipper({
    required this.isDynamicIsland,
    this.earRadius = 12.0,
    this.bottomRadius = 18.0,
  });

  final bool isDynamicIsland;
  final double earRadius;
  final double bottomRadius;

  @override
  Path getClip(Size size) {
    return buildNotchPath(
      size,
      isDynamicIsland: isDynamicIsland,
      earRadius: earRadius,
      bottomRadius: bottomRadius,
    );
  }

  @override
  bool shouldReclip(covariant NotchCapsuleClipper oldClipper) {
    return oldClipper.isDynamicIsland != isDynamicIsland ||
        oldClipper.earRadius != earRadius ||
        oldClipper.bottomRadius != bottomRadius;
  }
}
