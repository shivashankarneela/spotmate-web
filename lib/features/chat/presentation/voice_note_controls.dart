import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';

String _clock(Duration time) {
  final seconds = (time.inSeconds % 60).toString().padLeft(2, '0');
  return '${time.inMinutes}:$seconds';
}

class VoiceNoteRecording extends StatefulWidget {
  const VoiceNoteRecording({super.key, required this.onDiscard, required this.onSend});

  final VoidCallback onDiscard;
  final VoidCallback onSend;

  @override
  State<VoiceNoteRecording> createState() => _VoiceNoteRecordingState();
}

class _VoiceNoteRecordingState extends State<VoiceNoteRecording> {
  final _elapsed = Stopwatch();
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _elapsed.start();
    _timer = Timer.periodic(const Duration(milliseconds: 250), (_) => setState(() {}));
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 8),
    child: Row(
      children: [
        const Icon(Icons.fiber_manual_record, color: Colors.redAccent, size: 14),
        const SizedBox(width: 6),
        Text(_clock(_elapsed.elapsed)),
        const SizedBox(width: 8),
        const Expanded(child: Text('Slide left to cancel · up to lock', maxLines: 2)),
        IconButton(tooltip: 'Discard recording', onPressed: widget.onDiscard,
          icon: const Icon(Icons.delete_outline)),
        IconButton(tooltip: 'Send voice note', onPressed: widget.onSend,
          icon: const Icon(Icons.send_rounded)),
      ],
    ),
  );
}

class VoiceNotePlayback extends StatefulWidget {
  const VoiceNotePlayback({
    super.key, required this.player, required this.active, required this.onPlay, this.color, this.avatar,
  });

  final AudioPlayer player;
  final bool active;
  final VoidCallback onPlay;
  final Color? color;
  final Widget? avatar;

  @override
  State<VoiceNotePlayback> createState() => _VoiceNotePlaybackState();
}

class _VoiceNotePlaybackState extends State<VoiceNotePlayback> {
  bool _changingSpeed = false;

  Future<void> _cycleSpeed() async {
    if (_changingSpeed) return;
    final player = widget.player;
    final current = player.playbackRate;
    setState(() => _changingSpeed = true);
    try {
      await player.setPlaybackRate(current < 1.5 ? 1.5 : current < 2 ? 2 : 1);
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not change playback speed.')),
      );
    } finally {
      if (mounted) setState(() => _changingSpeed = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final VoiceNotePlayback(:player, :active, :onPlay, :color, :avatar) = widget;
    final tint = color ?? Theme.of(context).colorScheme.primary;
    return SizedBox(
    width: 226,
    child: StreamBuilder<PlayerState>(
      stream: active ? player.onPlayerStateChanged : null,
      builder: (context, state) {
        final playing = active && (state.data ?? player.state) == PlayerState.playing;
        return Row(
          children: [
            SizedBox(
              width: 40,
              height: 38,
              child: active
                  ? Center(child: TextButton(
                      style: TextButton.styleFrom(
                        foregroundColor: tint,
                        backgroundColor: tint.withValues(alpha: .12),
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        minimumSize: const Size(36, 28),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      onPressed: _changingSpeed ? null : _cycleSpeed,
                      child: Text('${player.playbackRate.toStringAsFixed(player.playbackRate == 1.5 ? 1 : 0)}×',
                        style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700)),
                    ))
                  : Center(child: avatar ?? CircleAvatar(
                      radius: 15,
                      backgroundColor: tint.withValues(alpha: .12),
                      child: Icon(Icons.mic_none_rounded, color: tint, size: 16),
                    )),
            ),
            IconButton(
              color: tint,
              visualDensity: VisualDensity.compact,
              tooltip: playing ? 'Pause voice note' : 'Play voice note',
              onPressed: onPlay,
              icon: Icon(playing ? Icons.pause_rounded : Icons.play_arrow_rounded),
            ),
            Expanded(
              child: StreamBuilder<Duration>(
                stream: active ? player.onDurationChanged : null,
                builder: (context, duration) => StreamBuilder<Duration>(
                  stream: active ? player.onPositionChanged : null,
                  builder: (context, position) {
                    final total = duration.data ?? Duration.zero;
                    final elapsed = active ? position.data ?? Duration.zero : Duration.zero;
                    final end = total.inMilliseconds;
                    return Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(
                          height: 24,
                          child: SliderTheme(
                            data: SliderTheme.of(context).copyWith(
                              trackHeight: 2,
                              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 4),
                              overlayShape: const RoundSliderOverlayShape(overlayRadius: 9),
                            ),
                            child: Slider(
                          activeColor: tint,
                          value: end > 0 ? (elapsed.inMilliseconds / end).clamp(0.0, 1.0).toDouble() : 0,
                          onChanged: active && end > 0
                              ? (value) => player.seek(Duration(milliseconds: (end * value).round()))
                              : null,
                            ),
                          ),
                        ),
                        Text(end > 0 ? _clock(active ? elapsed : total) : 'Voice note',
                          style: TextStyle(color: color, fontSize: 11)),
                      ],
                    );
                  },
                ),
              ),
            ),
          ],
        );
      },
    ),
    );
  }
}
