import 'dart:math' as math;

import 'package:flutter/material.dart';

class ChatSpaceBackdrop extends StatelessWidget {
  const ChatSpaceBackdrop({super.key, required this.night, this.child});
  final bool night;
  final Widget? child;

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: CustomPaint(painter: _SpacePainter(night), child: child),
  );
}

class _SpacePainter extends CustomPainter {
  const _SpacePainter(this.night);
  final bool night;

  @override
  void paint(Canvas canvas, Size size) {
    final bounds = Offset.zero & size;
    final gradient = RadialGradient(
      center: const Alignment(.7, -.6),
      radius: 1.2,
      colors: night
          ? const [Color(0xFF29234C), Color(0xFF10162B)]
          : const [Color(0xFFE4E2F9), Color(0xFFF6F3FC)],
    );
    canvas.drawRect(bounds, Paint()..shader = gradient.createShader(bounds));
    final random = math.Random(71);
    final stars = Paint()..color = night ? const Color(0x65D9D1FF) : const Color(0x587B68B8);
    for (var i = 0; i < 110; i++) {
      canvas.drawCircle(Offset(random.nextDouble() * size.width,
        random.nextDouble() * size.height), .45 + random.nextDouble(), stars);
    }
  }

  @override
  bool shouldRepaint(_SpacePainter oldDelegate) => oldDelegate.night != night;
}
