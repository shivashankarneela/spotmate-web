import 'dart:async';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../arena_games/models/arena_models.dart';
import '../../arena_games/screens/match_shell_screen.dart';
import '../../arena_games/services/arena_service.dart';

class PrivateChatLobby extends StatefulWidget {
  const PrivateChatLobby({
    super.key,
    required this.peerId,
    required this.peerName,
    required this.peerAvatar,
    required this.expanded,
    required this.onToggle,
  });

  final String peerId;
  final String peerName;
  final Widget peerAvatar;
  final bool expanded;
  final VoidCallback onToggle;

  @override
  State<PrivateChatLobby> createState() => _PrivateChatLobbyState();
}

class _PrivateChatLobbyState extends State<PrivateChatLobby> {
  final _service = ArenaService();
  final _client = Supabase.instance.client;
  RealtimeChannel? _channel;
  Timer? _expiry;
  ArenaChallenge? _challenge;
  bool _busy = false;
  int _loadVersion = 0;

  String get _displayName =>
      _client.auth.currentUser?.userMetadata?['name']?.toString() ?? 'Player';

  @override
  void initState() {
    super.initState();
    final id = _client.auth.currentUser?.id;
    if (id == null) return;
    final channel = _client.channel('private-chat-lobby:$id:${widget.peerId}');
    for (final column in ['to_user_id', 'from_user_id']) {
      channel.onPostgresChanges(
        event: PostgresChangeEvent.all,
        schema: 'public',
        table: 'arena_game_challenges',
        filter: PostgresChangeFilter(
          type: PostgresChangeFilterType.eq,
          column: column,
          value: id,
        ),
        callback: (_) => unawaited(_load()),
      );
    }
    _channel = channel.subscribe((status, _) {
      if (status == RealtimeSubscribeStatus.subscribed) unawaited(_load());
    });
    unawaited(_load());
  }

  @override
  void dispose() {
    _expiry?.cancel();
    if (_channel case final channel?) unawaited(_client.removeChannel(channel));
    super.dispose();
  }

  void _setChallenge(ArenaChallenge? challenge) {
    _expiry?.cancel();
    final remaining = challenge?.expiresAt.difference(DateTime.now());
    if (challenge?.status == 'pending' &&
        remaining != null &&
        remaining > Duration.zero) {
      _expiry = Timer(remaining, () {
        if (mounted) setState(() {});
      });
    }
    setState(() => _challenge = challenge);
  }

  Future<void> _load() async {
    final id = _client.auth.currentUser?.id;
    if (id == null || !mounted) return;
    final version = ++_loadVersion;
    try {
      final other = widget.peerId;
      final rows = await _client
          .from('arena_game_challenges')
          .select()
          .or(
            'and(from_user_id.eq.$id,to_user_id.eq.$other),'
            'and(from_user_id.eq.$other,to_user_id.eq.$id)',
          )
          .neq('game_type', 'carrom')
          .order('created_at', ascending: false)
          .limit(1);
      if (!mounted || version != _loadVersion) return;
      _setChallenge(rows.isEmpty ? null : ArenaChallenge.fromJson(rows.first));
    } catch (_) {
      // Keep the last known challenge when the connection drops.
    }
  }

  Future<void> _sendInvite() async {
    final game = await showModalBottomSheet<ArenaGameType>(
      context: context,
      builder: (sheet) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final game in ArenaGameType.values)
              if (game.enabledInPhase1 && game != ArenaGameType.carrom)
                ListTile(
                  leading: const Icon(Icons.sports_esports_outlined),
                  title: Text(game.title),
                  subtitle: Text(game.subtitle),
                  onTap: () => Navigator.pop(sheet, game),
                ),
          ],
        ),
      ),
    );
    if (game == null || !mounted) return;
    await _run(() async {
      final rows = await _client.rpc(
        'visible_spotmate_ids',
        params: {
          'p_users': [widget.peerId],
        },
      ) as List;
      final peerId = rows.isEmpty ? null : rows.first['spotmate_id'] as String?;
      if (peerId == null || peerId.isEmpty)
        throw StateError('Player unavailable');
      final invite = await _service.createSpotmateIdChallenge(
        toSpotmateId: peerId,
        gameType: game,
        stakeSc: 0,
        displayName: _displayName,
      );
      if (mounted) _setChallenge(invite);
    });
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
      await _load();
    } catch (_) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not complete the game request. Try again.'),
          ),
        );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _open(ArenaMatch match) {
    if (!mounted) return;
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) =>
            MatchShellScreen(initialMatch: match, openedFromArena: false),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final challenge = _challenge;
    final pending =
        challenge?.status == 'pending' &&
        challenge!.expiresAt.isAfter(DateTime.now());
    final incoming = pending && challenge.fromUserId == widget.peerId;
    final colors = Theme.of(context).colorScheme;
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      color: colors.surface.withValues(alpha: .91),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            dense: true,
            leading: widget.peerAvatar,
            title: Text(widget.expanded ? 'Game lobby' : 'Chat games'),
            subtitle: Text(
              incoming ? 'Game invitation' : widget.peerName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            trailing: Icon(
              widget.expanded ? Icons.expand_less : Icons.expand_more,
            ),
            onTap: () {
              widget.onToggle();
              unawaited(_load());
            },
          ),
          if (widget.expanded && MediaQuery.viewInsetsOf(context).bottom == 0)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
              child: Wrap(
                spacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (pending)
                    Text(
                      incoming
                          ? '${challenge.gameType.title} invitation'
                          : 'Waiting for ${widget.peerName}',
                    ),
                  if (incoming)
                    for (final accept in [false, true])
                      TextButton(
                        onPressed: _busy
                            ? null
                            : () => _run(() async {
                                final match = await _service.respondToChallenge(
                                  challengeId: challenge.id,
                                  accept: accept,
                                  displayName: _displayName,
                                );
                                if (match != null) _open(match);
                              }),
                        child: Text(accept ? 'Accept' : 'Decline'),
                      ),
                  if (!pending)
                    TextButton(
                      onPressed: _busy ? null : _sendInvite,
                      child: const Text('Choose game'),
                    ),
                  if (challenge?.status == 'accepted' &&
                      challenge?.matchId != null)
                    TextButton(
                      onPressed: _busy
                          ? null
                          : () => _run(() async {
                              _open(
                                await _service.fetchMatchState(
                                  challenge!.matchId!,
                                ),
                              );
                            }),
                      child: const Text('Open game'),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
