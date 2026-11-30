import 'dart:async';
import 'package:flutter/material.dart';
import '../models/chat_game_models.dart';
import '../plugins/chat_game_plugin.dart';

/// Compact in-chat bot card designed for Orbyx's Warm Paper (#FAF8F3) public chat rooms.
class ChatGameBotCard extends StatefulWidget {
  const ChatGameBotCard({
    super.key,
    required this.session,
    this.onRequestHint,
    this.onExpired,
  });

  final ChatGameSession session;
  final VoidCallback? onRequestHint;
  final VoidCallback? onExpired;

  @override
  State<ChatGameBotCard> createState() => _ChatGameBotCardState();
}

class _ChatGameBotCardState extends State<ChatGameBotCard> {
  Timer? _ticker;
  bool _expiredFired = false;

  @override
  void initState() {
    super.initState();
    _syncTimer();
  }

  @override
  void didUpdateWidget(covariant ChatGameBotCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.session.id != widget.session.id ||
        oldWidget.session.status != widget.session.status ||
        oldWidget.session.expiresAt != widget.session.expiresAt) {
      _expiredFired = false;
      _syncTimer();
    }
  }

  void _syncTimer() {
    _ticker?.cancel();
    if (widget.session.status != ChatGameStatus.active) return;
    _ticker = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) return;
      setState(() {});
      if (widget.session.remainingTime != Duration.zero || _expiredFired) return;
      timer.cancel();
      _expiredFired = true;
      widget.onExpired?.call();
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final plugin = ChatGamePluginRegistry.of(widget.session.gameType);
    final hintLine = plugin.formatHintLine(widget.session);
    final seconds = (widget.session.remainingTime.inMilliseconds + 999) ~/ 1000;
    final title = widget.session.gameType.title;

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: const Color(0xFFFFFFFF),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: plugin.accentColor.withOpacity(0.28), width: 1.2),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.05),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Icon(plugin.icon, size: 13, color: plugin.accentColor),
            const SizedBox(width: 5),
            Expanded(
              child: Text(
                widget.session.category.isEmpty ? title : '$title · ${widget.session.category}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: plugin.accentColor),
              ),
            ),
            if (widget.session.status == ChatGameStatus.active)
              Padding(
                padding: const EdgeInsets.only(left: 8),
                child: Semantics(
                  label: '$seconds seconds remaining',
                  excludeSemantics: true,
                  child: Container(
                    constraints: const BoxConstraints(minWidth: 55),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10, vertical: 7),
                    decoration: BoxDecoration(
                      color: const Color(0xFFE5EAF3),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: const Color(0xFF8B98AD))),
                    child: Text('${seconds}s',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Color(0xFF17213B),
                        fontSize: 14, fontWeight: FontWeight.w800,
                        fontFeatures: [FontFeature.tabularFigures()])),
                  ),
                ),
              ),
          ]),
          const SizedBox(height: 4),

          // Main Prompt
          Text(
            plugin.formatHeadline(widget.session),
            style: TextStyle(
              fontSize: widget.session.gameType == ChatGameType.hangman ? 18 : 15,
              fontWeight: FontWeight.w700,
              letterSpacing: widget.session.gameType == ChatGameType.hangman ? 1.5 : 0.0,
              color: const Color(0xFF0F172A),
            ),
          ),

          // 5-Letter Word Attempts Grid
          if (widget.session.gameType == ChatGameType.fiveLetter &&
              widget.session.fiveLetterAttempts.isNotEmpty) ...[
            const SizedBox(height: 10),
            ...widget.session.fiveLetterAttempts.map(_buildFiveLetterRow),
          ],

          // Hint line
          if (hintLine != null) ...[
            const SizedBox(height: 8),
            Text(
              hintLine,
              style: const TextStyle(fontSize: 12.5, color: Color(0xFF475569)),
            ),
          ],

          if (widget.session.status == ChatGameStatus.active &&
              widget.onRequestHint != null &&
              widget.session.gameType != ChatGameType.fiveLetter)
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: widget.onRequestHint,
                style: TextButton.styleFrom(
                  backgroundColor: const Color(0xFFE8ECF5),
                  foregroundColor: const Color(0xFF1D325C),
                  disabledForegroundColor: const Color(0xFF36435B),
                  minimumSize: const Size(78, 36),
                  padding: const EdgeInsets.symmetric(horizontal: 13),
                  shape: RoundedRectangleBorder(
                    side: const BorderSide(color: Color(0xFF8B98AD)),
                    borderRadius: BorderRadius.circular(14)),
                  tapTargetSize: MaterialTapTargetSize.padded,
                ),
                child: const Row(mainAxisSize: MainAxisSize.min, children: [
                  Icon(Icons.lightbulb_outline, size: 17),
                  SizedBox(width: 5),
                  Text('Hint', style: TextStyle(
                    color: Color(0xFF1D325C),
                    fontSize: 13, fontWeight: FontWeight.w800)),
                ]),
              ),
            ),

          // Solved or Expired Footer Banner
          if (widget.session.status == ChatGameStatus.solved) ...[
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: const Color(0xFFDCFCE7),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                '🎉 ${widget.session.winnerDisplayName ?? "Winner"} solved it! '
                'Answer: ${widget.session.revealedAnswer ?? ""}',
                style: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF166534),
                ),
              ),
            ),
          ] else if (widget.session.status == ChatGameStatus.expired) ...[
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: const Color(0xFFFEE2E2),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                '⏱ Time up! Answer: ${widget.session.revealedAnswer ?? ""}',
                style: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF991B1B),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildFiveLetterRow(FiveLetterAttempt attempt) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 5),
      child: Row(
        children: [
          for (var i = 0; i < attempt.guess.length; i++)
            Container(
              width: 28,
              height: 28,
              margin: const EdgeInsets.only(right: 4),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: _tileColor(i < attempt.statuses.length ? attempt.statuses[i] : 'absent'),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                attempt.guess[i],
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w800,
                  fontSize: 13,
                ),
              ),
            ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              attempt.displayName,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 11.5, color: Color(0xFF64748B)),
            ),
          ),
        ],
      ),
    );
  }

  Color _tileColor(String status) {
    switch (status) {
      case 'correct':
        return const Color(0xFF16A34A);
      case 'present':
        return const Color(0xFFCA8A04);
      default:
        return const Color(0xFF64748B);
    }
  }
}
