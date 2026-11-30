import 'dart:math' as math;
import 'package:flutter/material.dart';

/// Lightweight, device-independent recreation of Orbyx's approved
/// midnight-nebula / gold / Earth-at-night art direction.
class OrbyxCosmicBackground extends StatelessWidget {
  const OrbyxCosmicBackground({
    super.key,
    required this.child,
    this.earthHorizon = true,
    this.pureBlack = false,
    this.density = .75,
  });

  final Widget child;
  final bool earthHorizon;
  final bool pureBlack;
  final double density;

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      ColoredBox(color: pureBlack ? Colors.black : const Color(0xFF050B1D)),
      Positioned.fill(child: RepaintBoundary(child: CustomPaint(
        painter: _OrbyxCosmicPainter(horizon: false, density: density, pureBlack: pureBlack)))),
      if (earthHorizon)
        Positioned(
          bottom: 0, left: 0, right: 0,
          height: MediaQuery.sizeOf(context).height * .21,
          child: IgnorePointer(child: ShaderMask(
            blendMode: BlendMode.dstIn,
            shaderCallback: (bounds) => const LinearGradient(
              begin: Alignment.topCenter, end: Alignment.bottomCenter,
              stops: [0, .21, 1],
              colors: [Colors.transparent, Colors.white, Colors.white],
            ).createShader(bounds),
            child: Image.asset('assets/branding/orbit/orbyx_night_horizon.webp',
              fit: BoxFit.cover, alignment: Alignment.topCenter,
              filterQuality: FilterQuality.high),
          )),
        ),
      child,
    ],
  );
}

class OrbyxBrandLogo extends StatelessWidget {
  const OrbyxBrandLogo({super.key, this.width = 320});
  final double width;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: width,
    child: ClipRect(child: Align(
      alignment: Alignment.topCenter,
      child: Image.asset('assets/branding/orbit/orbyx_logo_blended.webp',
        width: width, fit: BoxFit.contain,
        filterQuality: FilterQuality.high,
        semanticLabel: 'Orbyx, the glowing orbital planet logo'),
    )),
  );
}

class OrbyxGlassPanel extends StatelessWidget {
  const OrbyxGlassPanel({super.key, required this.child,
    this.padding = const EdgeInsets.all(16), this.radius = 24,
    this.highlight = false});
  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;
  final bool highlight;

  @override
  Widget build(BuildContext context) => Container(
    padding: padding,
    decoration: BoxDecoration(
      gradient: const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xE5243556), Color(0xE80C1429)]),
      borderRadius: BorderRadius.circular(radius),
      border: Border.all(color: highlight
        ? const Color(0xFFFFD679) : const Color(0xFF62799F),
        width: highlight ? 1.25 : .9),
      boxShadow: highlight ? [BoxShadow(
        color: const Color(0xFFFFBD45).withValues(alpha: .16), blurRadius: 17)]
        : const [],
    ),
    child: child,
  );
}

class _OrbyxCosmicPainter extends CustomPainter {
  const _OrbyxCosmicPainter({required this.horizon, required this.density, required this.pureBlack});
  final bool horizon;
  final double density;
  final bool pureBlack;

  @override
  void paint(Canvas canvas, Size size) {
    if (!pureBlack) {
    final bounds = Offset.zero & size;
    canvas.drawRect(bounds, Paint()..shader = const LinearGradient(
      colors: [Color(0xFF060B1B), Color(0xFF101A38), Color(0xFF060A1B)],
      stops: [0, .48, 1],
      begin: Alignment.topCenter, end: Alignment.bottomCenter).createShader(bounds));

    void nebula(Offset center, double radius, Color color) {
      canvas.drawCircle(center, radius, Paint()..shader = RadialGradient(
        colors: [color.withValues(alpha: .38), color.withValues(alpha: .12),
          color.withValues(alpha: 0)],
        stops: const [0, .38, 1],
      ).createShader(Rect.fromCircle(center: center, radius: radius)));
    }
    nebula(Offset(size.width * .01, size.height * .08), size.width * .67,
      const Color(0xFF7B21AD));
    nebula(Offset(size.width * .89, size.height * .28), size.width * .6,
      const Color(0xFF4D1FB1));
    nebula(Offset(size.width * .55, size.height * .12), size.width * .57,
      const Color(0xFF0077BD));
    nebula(Offset(size.width * .84, size.height * .72), size.width * .48,
      const Color(0xFF571B9A));

    }
    final random = math.Random(31572);
    for (var i = 0; i < (145 * density).round(); i++) {
      final x = random.nextDouble() * size.width;
      final y = random.nextDouble() * size.height;
      final radius = random.nextDouble() * 1.15 + .3;
      final alpha = .22 + random.nextDouble() * .63;
      canvas.drawCircle(Offset(x, y), radius, Paint()
        ..color = const Color(0xFFDBE9FF).withValues(alpha: alpha));
    }
    if (!horizon) return;
    final horizonY = size.height * .90;
    final earthRect = Rect.fromLTWH(-size.width * .25, horizonY,
      size.width * 1.5, size.height * .58);
    final earthPath = Path()..addOval(earthRect);
    canvas.drawPath(earthPath, Paint()..shader = const LinearGradient(
      colors: [Color(0xFF245B8C), Color(0xFF0B2347), Color(0xFF020711)],
      begin: Alignment.topCenter, end: Alignment.bottomCenter)
      .createShader(earthRect));
    canvas.drawArc(earthRect, math.pi, math.pi, false,
      Paint()..color = const Color(0xFF40BCFF)..style = PaintingStyle.stroke
      ..strokeWidth = 5
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8));
    canvas.save();
    canvas.clipPath(earthPath);
    final lights = math.Random(7491);
    for (var i = 0; i < 420; i++) {
      final x = lights.nextDouble() * size.width;
      final y = horizonY + lights.nextDouble() * size.height * .18;
      canvas.drawCircle(Offset(x, y), .5 + lights.nextDouble() * 1.3,
        Paint()..color = const Color(0xFFFFBC51)
          .withValues(alpha: .24 + lights.nextDouble() * .64));
    }
    canvas.restore();
    nebula(Offset(size.width * .94, horizonY + 5), size.width * .24,
      const Color(0xFFFFB94D));
  }

  @override
  bool shouldRepaint(covariant _OrbyxCosmicPainter old) =>
    old.horizon != horizon || old.density != density || old.pureBlack != pureBlack;
}
