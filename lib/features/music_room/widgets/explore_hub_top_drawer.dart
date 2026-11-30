import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Orbyx approved dark-and-gold Explore menu. Preserves the existing
/// navigation callbacks, whether the user long-presses on mobile or desktop.
class ExploreLongPressTrigger extends StatelessWidget {
  const ExploreLongPressTrigger({
    super.key,
    required this.child,
    required this.onGamesSelected,
    required this.onLiveSelected,
    required this.onReelsSelected,
    required this.onMusicRoomSelected,
    this.onStoreSelected,
  });

  final Widget child;
  final VoidCallback onGamesSelected;
  final VoidCallback onLiveSelected;
  final VoidCallback onReelsSelected;
  final VoidCallback onMusicRoomSelected;
  final VoidCallback? onStoreSelected;

  static const _gold = Color(0xFFFFCE74);
  static const _cream = Color(0xFFF6F7FB);
  static const _sheet = Color(0xFF080E1C);

  Future<void> _open(BuildContext context) async {
    HapticFeedback.selectionClick();
    final entries = <({String label, IconData icon, VoidCallback action})>[
      (label: 'Games Arena', icon: Icons.sports_esports_rounded,
        action: onGamesSelected),
      (label: 'Music Room', icon: Icons.headphones_rounded,
        action: onMusicRoomSelected),
      (label: 'Live TV', icon: Icons.live_tv_rounded,
        action: onLiveSelected),
      (label: 'Reels', icon: Icons.video_library_rounded,
        action: onReelsSelected),
      if (onStoreSelected != null)
        (label: 'Store', icon: Icons.storefront_rounded,
          action: onStoreSelected!),
    ];
    final int? selected = await showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      barrierColor: const Color(0xD9000008),
      builder: (sheetContext) => LayoutBuilder(
        builder: (context, constraints) {
          final mobile = constraints.maxWidth < 700;
          final width = mobile ? constraints.maxWidth : 480.0;
          return Align(
            alignment: Alignment.bottomCenter,
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: width,
                maxHeight: constraints.maxHeight * .86),
              child: Container(
                padding: EdgeInsets.fromLTRB(mobile ? 20 : 24, 10,
                  mobile ? 20 : 24, 20),
                decoration: BoxDecoration(
                  color: _sheet,
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(34)),
                  border: Border.all(color: const Color(0xFF42506B)),
                  boxShadow: const [
                    BoxShadow(color: Color(0x663F2A0F),
                      blurRadius: 32, offset: Offset(0, -7)),
                  ],
                ),
                child: Stack(children: [
                  const Positioned.fill(child: IgnorePointer(
                    child: CustomPaint(painter: _ExploreStarPainter()))),
                  SingleChildScrollView(
                    child: Column(mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                      Center(child: Container(width: 48, height: 5,
                        margin: const EdgeInsets.only(bottom: 22),
                        decoration: BoxDecoration(
                          color: const Color(0xFF778397),
                          borderRadius: BorderRadius.circular(5)))),
                      const Row(children: [
                        SizedBox(width: 4,
                          height: 27, child: ColoredBox(color: _gold)),
                        SizedBox(width: 15),
                        Expanded(child: Text('Explore more',
                          style: TextStyle(color: _cream,
                            fontSize: 29, fontWeight: FontWeight.w800))),
                        Icon(Icons.auto_awesome_rounded,
                          color: _gold, size: 21),
                      ]),
                      const SizedBox(height: 24),
                      for (var i = 0; i < entries.length; i++)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: Material(
                            color: const Color(0xF0101829),
                            borderRadius: BorderRadius.circular(22),
                            child: InkWell(
                              borderRadius: BorderRadius.circular(22),
                              onTap: () => Navigator.of(sheetContext).pop(i),
                              child: Container(
                                constraints: const BoxConstraints(minHeight: 76),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 15, vertical: 10),
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(22),
                                  border: Border.all(
                                    color: const Color(0xFF46526B),
                                    width: 1),
                                ),
                                child: Row(children: [
                                  Container(
                                    width: 53, height: 53,
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(17),
                                      gradient: const LinearGradient(
                                        begin: Alignment.topLeft,
                                        end: Alignment.bottomRight,
                                        colors: [Color(0xFF453825),
                                          Color(0xFF171B26)]),
                                      border: Border.all(
                                        color: const Color(0xFF765D32)),
                                    ),
                                    child: Icon(entries[i].icon,
                                      color: _gold, size: 29),
                                  ),
                                  const SizedBox(width: 17),
                                  Expanded(child: Text(entries[i].label,
                                    style: const TextStyle(
                                      color: _cream, fontSize: 19,
                                      fontWeight: FontWeight.w700))),
                                  const Icon(Icons.chevron_right_rounded,
                                    size: 27, color: _gold),
                                ]),
                              ),
                            ),
                          ),
                        ),
                      const SizedBox(height: 4),
                    ])),
                ]),
              ),
            ),
          );
        },
      ),
    );
    if (!context.mounted || selected == null) return;
    entries[selected].action();
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    onLongPress: () => _open(context),
    child: child);
}

class _ExploreStarPainter extends CustomPainter {
  const _ExploreStarPainter();
  @override
  void paint(Canvas canvas, Size size) {
    // Fixed deterministic star points: no frames or repaint loops.
    for (var i = 0; i < 46; i++) {
      final x = ((i * 71 + 17) % 101) / 101 * size.width;
      final y = ((i * 47 + 29) % 103) / 103 * size.height;
      canvas.drawCircle(Offset(x, y), i % 9 == 0 ? 1.1 : .55,
        Paint()..color = const Color(0x667B91BA));
    }
  }
  @override
  bool shouldRepaint(covariant _ExploreStarPainter old) => false;
}
