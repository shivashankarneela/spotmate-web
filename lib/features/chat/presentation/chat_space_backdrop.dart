import 'package:flutter/material.dart';

class ChatSpaceBackdrop extends StatelessWidget {
  const ChatSpaceBackdrop({super.key, required this.night, this.black = false, this.child});
  final bool night;
  final bool black;
  final Widget? child;
  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft, end: Alignment.bottomRight,
          colors: [Color(0xFFFFE9D9), Color(0xFFF8DCEB), Color(0xFFE7DFFB), Color(0xFFD9F5FC)],
          stops: [0, .33, .67, 1],
        ),
      ),
      child: child,
    ),
  );
}
