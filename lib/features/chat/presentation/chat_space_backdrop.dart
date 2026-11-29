import 'dart:math' as math;

import 'package:flutter/material.dart';

class ChatSpaceBackdrop extends StatelessWidget {
  const ChatSpaceBackdrop({super.key, required this.night, this.black = false, this.child});
  final bool night;
  final bool black;
  final Widget? child;

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: black ? const Color(0xFF000000) : const Color(0xFF1C2946),
        image: black ? null : const DecorationImage(image: AssetImage('assets/branding/orbit/nebula.webp'),
          fit: BoxFit.cover),
      ),
      child: CustomPaint(painter: _SpacePainter(night, black), child: child),
    ),
  );
}

class _SpacePainter extends CustomPainter {
  const _SpacePainter(this.night, this.black);
  final bool night;
  final bool black;

  @override
  void paint(Canvas canvas, Size size) {
    final bounds = Offset.zero & size;
    final gradient = RadialGradient(
      center: const Alignment(.7, -.6),
      radius: 1.2,
      // Translucent tint allows the nebula wallpaper to remain visible.
      colors: night
          ? const [Color(0x992C3F70), Color(0xB51C2743)]
          : const [Color(0x99E1E5FC), Color(0xBBE4E8F5)],
    );
    if (!black) {
      canvas.drawRect(bounds, Paint()..shader = gradient.createShader(bounds));
    }
    final random = math.Random(71);
    final stars = Paint()..color = night ? const Color(0x65D9D1FF) : const Color(0x587B68B8);
    for (var i = 0; i < 110; i++) {
      canvas.drawCircle(Offset(random.nextDouble() * size.width,
        random.nextDouble() * size.height), .45 + random.nextDouble(), stars);
    }
  }

  @override
  bool shouldRepaint(_SpacePainter oldDelegate) => oldDelegate.night != night || oldDelegate.black != black;
}
