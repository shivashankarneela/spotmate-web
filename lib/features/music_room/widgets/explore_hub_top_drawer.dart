import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// The long-press Explore menu follows Orbyx's approved black-and-gold design.
/// All menu rows preserve their existing navigation callbacks.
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

  static const Color _gold = Color(0xFFFFCB72);
  static const Color _panel = Color(0xFF080E1B);
  static const Color _card = Color(0xFF141D2F);
  static const Color _outline = Color(0xFF3D4A60);

  Future<void> _open(BuildContext context) async {
    HapticFeedback.selectionClick();
    const fixedEntries = <(String, IconData)>[
      ('Games Arena', Icons.sports_esports_outlined),
      ('Music Room', Icons.headphones_outlined),
      ('Live TV', Icons.live_tv_outlined),
      ('Reels', Icons.video_collection_outlined),
    ];
    final entries = <(String, IconData)>[
      ...fixedEntries,
      if (onStoreSelected != null) ('Store', Icons.storefront_outlined),
    ];
    final int? choice;

    if (MediaQuery.sizeOf(context).width >= 700) {
      final anchor = context.findRenderObject() as RenderBox;
      final overlay = Overlay.of(context).context.findRenderObject() as RenderBox;
      final point = anchor.localToGlobal(Offset.zero, ancestor: overlay);
      choice = await showMenu<int>(
        context: context,
        color: _panel,
        elevation: 18,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: const BorderSide(color: _outline)),
        position: RelativeRect.fromLTRB(point.dx,
          (point.dy - 255).clamp(0.0, overlay.size.height).toDouble(),
          overlay.size.width - point.dx - anchor.size.width,
          overlay.size.height - point.dy),
        items: [
          for (var i = 0; i < entries.length; i++)
            PopupMenuItem<int>(
              value: i,
              child: Row(children: [
                Icon(entries[i].$2, color: _gold, size: 22),
                const SizedBox(width: 12),
                Text(entries[i].$1, style: const TextStyle(
                  color: Color(0xFFF7F8FC), fontWeight: FontWeight.w600)),
                const Spacer(),
                const Icon(Icons.chevron_right_rounded, color: _gold, size: 20),
              ]),
            ),
        ],
      );
    } else {
      choice = await showModalBottomSheet<int>(
        context: context,
        isScrollControlled: true,
        backgroundColor: _panel,
        barrierColor: const Color(0xB8000000),
        elevation: 24,
        clipBehavior: Clip.antiAlias,
        showDragHandle: false,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(32)),
          side: BorderSide(color: Color(0xFF596174), width: .9)),
        builder: (sheet) => SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 12, 18, 18),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Container(width: 42, height: 5,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(4),
                  color: const Color(0xFF8793AC))),
              const SizedBox(height: 20),
              Row(children: [
                Container(width: 3, height: 27,
                  decoration: BoxDecoration(
                    color: _gold, borderRadius: BorderRadius.circular(3))),
                const SizedBox(width: 13),
                const Expanded(child: Text('Explore more',
                  style: TextStyle(color: Color(0xFFF8F8FD),
                    fontSize: 25, fontWeight: FontWeight.w800))),
                const Icon(Icons.auto_awesome_rounded, color: _gold, size: 19),
              ]),
              const SizedBox(height: 18),
              for (var i = 0; i < entries.length; i++)
                Padding(
                  padding: const EdgeInsets.only(bottom: 9),
                  child: Material(
                    color: _card,
                    borderRadius: BorderRadius.circular(17),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(17),
                      onTap: () => Navigator.of(sheet).pop(i),
                      child: Container(
                        constraints: const BoxConstraints(minHeight: 65),
                        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(17),
                          border: Border.all(color: _outline, width: 1)),
                        child: Row(children: [
                          Container(
                            width: 43, height: 43,
                            decoration: BoxDecoration(
                              gradient: const LinearGradient(colors: [
                                Color(0xFF3E3325), Color(0xFF151B26)]),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: const Color(0xFF55452C))),
                            child: Icon(entries[i].$2, color: _gold, size: 25)),
                          const SizedBox(width: 15),
                          Expanded(child: Text(entries[i].$1,
                            style: const TextStyle(
                              color: Color(0xFFF7F8FC), fontSize: 17,
                              fontWeight: FontWeight.w700))),
                          const Icon(Icons.chevron_right_rounded,
                            color: _gold, size: 26),
                        ]),
                      ),
                    ),
                  ),
                ),
            ]),
          ),
        ),
      );
    }

    if (!context.mounted || choice == null) return;
    final actions = <VoidCallback>[
      onGamesSelected,
      onMusicRoomSelected,
      onLiveSelected,
      onReelsSelected,
      if (onStoreSelected != null) onStoreSelected!,
    ];
    if (choice >= 0 && choice < actions.length) actions[choice]();
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    onLongPress: () => _open(context),
    child: child,
  );
}
