import 'dart:async';

import 'package:flutter/material.dart';

/// Keeps a single gesture active while microphone permission and startup finish.
class VoiceNoteGesture extends StatefulWidget {
  const VoiceNoteGesture({
    super.key,
    required this.onStart,
    required this.onFinish,
    required this.enabled,
    required this.child,
  });

  final Future<void> Function() onStart;
  final Future<void> Function({bool cancel}) onFinish;
  final bool enabled;
  final Widget child;

  @override
  State<VoiceNoteGesture> createState() => _VoiceNoteGestureState();
}

class _VoiceNoteGestureState extends State<VoiceNoteGesture> {
  Future<void>? _starting;
  bool _locked = false;
  bool _cancelled = false;

  void _start(LongPressStartDetails details) {
    if (_starting != null) return;
    _locked = false;
    _cancelled = false;
    _starting = widget.onStart();
  }

  void _move(LongPressMoveUpdateDetails details) {
    if (_locked || _cancelled || _starting == null) return;
    final offset = details.localOffsetFromOrigin;
    if (offset.dx < -60) {
      _cancelled = true;
    } else if (offset.dy < -60) {
      _locked = true;
    }
  }

  Future<void> _release({bool interrupted = false}) async {
    final starting = _starting;
    if (starting == null) return;
    final cancel = interrupted || _cancelled;
    final locked = _locked && !cancel;
    try {
      await starting;
      if (mounted && !locked) await widget.onFinish(cancel: cancel);
    } finally {
      _starting = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final active = widget.enabled || _starting != null;
    return GestureDetector(
      onLongPressStart: active ? _start : null,
      onLongPressMoveUpdate: active ? _move : null,
      onLongPressEnd: active ? (_) => unawaited(_release()) : null,
      onLongPressCancel: active ? () => unawaited(_release(interrupted: true)) : null,
      child: widget.child,
    );
  }
}
