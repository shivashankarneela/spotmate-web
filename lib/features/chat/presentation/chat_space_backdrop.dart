import 'package:flutter/material.dart';

import '../../../core/widgets/orbyx_theme.dart';

class ChatSpaceBackdrop extends StatelessWidget {
  const ChatSpaceBackdrop({super.key, this.child});

  final Widget? child;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: const BoxDecoration(gradient: OrbyxPalette.backdrop),
    child: child,
  );
}
