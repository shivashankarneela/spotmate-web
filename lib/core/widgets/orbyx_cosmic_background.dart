import 'orbyx_theme.dart';

import 'package:flutter/material.dart';

/// Warm backdrop with the original Earth horizon where requested.
class OrbyxCosmicBackground extends StatelessWidget {
  const OrbyxCosmicBackground({
    super.key,
    required this.child,
    this.earthHorizon = true,
  });

  final Widget child;
  final bool earthHorizon;

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      const DecoratedBox(
        decoration: BoxDecoration(gradient: OrbyxPalette.backdrop),
      ),
      if (earthHorizon)
        Positioned(
          bottom: 0,
          left: 0,
          right: 0,
          height: MediaQuery.sizeOf(context).height * .21,
          child: IgnorePointer(
            child: ShaderMask(
              blendMode: BlendMode.dstIn,
              shaderCallback: (bounds) => const LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                stops: [0, .21, 1],
                colors: [Colors.transparent, Colors.white, Colors.white],
              ).createShader(bounds),
              child: Image.asset(
                'assets/branding/orbit/orbyx_night_horizon.webp',
                fit: BoxFit.cover,
                alignment: Alignment.topCenter,
                filterQuality: FilterQuality.high,
              ),
            ),
          ),
        ),
      child,
    ],
  );
}

class OrbyxBrandLogo extends StatelessWidget {
  const OrbyxBrandLogo({super.key, this.width = 320});
  final double width;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      ClipOval(
        child: Image.asset(
          'assets/branding/orbit/peach-icon.webp',
          width: width * .42,
          filterQuality: FilterQuality.high,
          excludeFromSemantics: true,
        ),
      ),
      Text(
        'Orbyx',
        style: TextStyle(
          color: OrbyxPalette.ink,
          fontSize: width * .125,
          fontWeight: FontWeight.w800,
          letterSpacing: -.5,
        ),
      ),
    ],
  );
}

class OrbyxGlassPanel extends StatelessWidget {
  const OrbyxGlassPanel({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.radius = 24,
    this.highlight = false,
  });
  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;
  final bool highlight;

  @override
  Widget build(BuildContext context) => Container(
    padding: padding,
    decoration: BoxDecoration(
      color: OrbyxPalette.surface,
      borderRadius: BorderRadius.circular(radius),
      border: Border.all(color: OrbyxPalette.border),
      boxShadow: highlight
          ? const [
              BoxShadow(
                color: OrbyxPalette.shadow,
                blurRadius: 18,
                offset: Offset(0, 6),
              ),
            ]
          : const [],
    ),
    child: child,
  );
}
