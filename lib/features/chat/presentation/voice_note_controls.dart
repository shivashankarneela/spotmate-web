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

class VoiceNotePlayback extends StatelessWidget {
  const VoiceNotePlayback({
    super.key, required this.player, required this.active, required this.onPlay, this.color,
  });

  final AudioPlayer player;
  final bool active;
  final VoidCallback onPlay;
  final Color? color;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 220,
    child: StreamBuilder<PlayerState>(
      stream: active ? player.onPlayerStateChanged : null,
      builder: (context, state) {
        final playing = active && (state.data ?? player.state) == PlayerState.playing;
        return Row(
          children: [
            IconButton(
              color: color,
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
                    final total = active ? duration.data ?? Duration.zero : Duration.zero;
                    final elapsed = active ? position.data ?? Duration.zero : Duration.zero;
                    final end = total.inMilliseconds;
                    return Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Slider(
                          activeColor: color,
                          value: end > 0 ? (elapsed.inMilliseconds / end).clamp(0.0, 1.0).toDouble() : 0,
                          onChanged: active && end > 0
                              ? (value) => player.seek(Duration(milliseconds: (end * value).round()))
                              : null,
                        ),
                        Text(active ? '${_clock(elapsed)} / ${_clock(total)}' : 'Voice note',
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
