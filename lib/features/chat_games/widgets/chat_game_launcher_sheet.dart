import 'package:flutter/material.dart';
import '../models/chat_game_models.dart';
import '../plugins/chat_game_plugin.dart';

/// Accessible, scrollable launcher for all registered in-chat games.
///
/// The parent app theme uses light text, so every surface and label in this
/// sheet must set its own contrasting colors instead of inheriting defaults.
class ChatGameLauncherSheet extends StatelessWidget {
  const ChatGameLauncherSheet({super.key, required this.onSelectGame});

  final void Function(ChatGameType gameType) onSelectGame;

  static const Color _background = Color(0xFF0B1425);
  static const Color _surface = Color(0xFF1B2942);
  static const Color _border = Color(0xFF536482);
  static const Color _primaryText = Color(0xFFF7F8FD);
  static const Color _secondaryText = Color(0xFFD0D7E6);
  static const Color _gold = Color(0xFFFFD679);

  static Future<void> show(
    BuildContext context, {
    required void Function(ChatGameType gameType) onSelectGame,
  }) async {
    final game = await showModalBottomSheet<ChatGameType>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      barrierColor: const Color(0xB3000000),
      builder: (sheetContext) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.71,
        minChildSize: 0.42,
        maxChildSize: 0.94,
        builder: (context, scrollController) => ChatGameLauncherSheet(
          onSelectGame: (type) => Navigator.of(sheetContext).pop(type),
        )._buildSheet(context, scrollController),
      ),
    );
    if (game != null && context.mounted) onSelectGame(game);
  }

  Widget _buildSheet(BuildContext context, ScrollController scrollController) {
    final plugins = ChatGamePluginRegistry.all;
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: const BoxDecoration(
        color: _background,
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        border: Border(top: BorderSide(color: _border)),
      ),
      child: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 13),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(child: Container(
                height: 5,
                width: 48,
                decoration: BoxDecoration(
                  color: const Color(0xFF9BA7BD),
                  borderRadius: BorderRadius.circular(99),
                ),
              )),
              const SizedBox(height: 17),
              Row(children: [
                const Icon(Icons.sports_esports_rounded, color: _gold, size: 26),
                const SizedBox(width: 10),
                const Expanded(child: Text(
                  'Start a Room Game',
                  style: TextStyle(
                    color: _primaryText,
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                  ),
                )),
                Text(
                  '${plugins.length} games',
                  style: const TextStyle(
                    color: _gold,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ]),
              const SizedBox(height: 6),
              const Text(
                'Choose a game to play together in this room.',
                style: TextStyle(color: _secondaryText, fontSize: 13),
              ),
            ],
          ),
        ),
        const Divider(height: 1, color: _border),
        Expanded(
          child: ListView.builder(
            controller: scrollController,
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(16, 15, 16, 24),
            itemCount: plugins.length,
            itemBuilder: (context, index) {
              final plugin = plugins[index];
              return Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Material(
                  color: _surface,
                  borderRadius: BorderRadius.circular(18),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(18),
                    onTap: () => onSelectGame(plugin.type),
                    child: Container(
                      constraints: const BoxConstraints(minHeight: 79),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 13, vertical: 12),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(color: _border),
                      ),
                      child: Row(children: [
                        Container(
                          width: 46, height: 46,
                          decoration: BoxDecoration(
                            color: plugin.accentColor.withValues(alpha: .2),
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Icon(plugin.icon,
                            color: const Color(0xFFF6E3B8), size: 25),
                        ),
                        const SizedBox(width: 13),
                        Expanded(child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(plugin.type.title,
                              style: const TextStyle(
                                color: _primaryText,
                                fontSize: 15,
                                fontWeight: FontWeight.w750,
                              )),
                            const SizedBox(height: 3),
                            Text(plugin.type.subtitle,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: _secondaryText, fontSize: 12)),
                          ],
                        )),
                        const SizedBox(width: 8),
                        const Icon(Icons.play_circle_fill_rounded,
                          color: _gold, size: 28),
                      ]),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) =>
      _buildSheet(context, ScrollController());
}
