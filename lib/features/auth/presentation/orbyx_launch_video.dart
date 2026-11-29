import 'dart:async';
import '../../chat/presentation/chat_space_backdrop.dart';

import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

class OrbyxLaunchVideo extends StatefulWidget {
  const OrbyxLaunchVideo({super.key, required this.sound});
  final bool sound;

  @override
  State<OrbyxLaunchVideo> createState() => _OrbyxLaunchVideoState();
}

class _OrbyxLaunchVideoState extends State<OrbyxLaunchVideo> {
  final _video = VideoPlayerController.asset('assets/branding/orbit/launch.mp4');
  Timer? _timeout;
  bool _closing = false;
  bool _ready = false;
  bool _sound = false;

  @override
  void initState() {
    super.initState();
    _sound = widget.sound;
    _timeout = Timer(const Duration(seconds: 9), _finish);
    unawaited(_start());
  }

  Future<void> _start() async {
    try {
      await _video.initialize();
      if (!mounted || _closing) return;
      _video.addListener(_checkEnd);
      await _video.setVolume(_sound ? .75 : 0);
      if (!mounted || _closing) return;
      setState(() => _ready = true);
      try {
        await _video.play();
      } catch (_) {
        if (!mounted || _closing) return;
        await _video.setVolume(0);
        setState(() => _sound = false);
        await _video.play();
      }
    } catch (_) {
      _finish();
    }
  }

  void _checkEnd() {
    final value = _video.value;
    if (value.hasError || (value.duration > Duration.zero &&
        value.position >= value.duration)) _finish();
  }

  void _finish() {
    if (!mounted || _closing || ModalRoute.of(context)?.isCurrent != true) return;
    _closing = true;
    Navigator.pop(context);
  }

  @override
  void dispose() {
    _timeout?.cancel();
    _video.removeListener(_checkEnd);
    unawaited(_video.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: const Color(0xFF242753),
    body: ChatSpaceBackdrop(night: true, child: SafeArea(child: Stack(fit: StackFit.expand, children: [
      Center(child: _ready
          ? AspectRatio(aspectRatio: _video.value.aspectRatio, child: ShaderMask(blendMode: BlendMode.dstIn, shaderCallback: (bounds) => const RadialGradient(radius: .72, colors: [Colors.white, Colors.white, Colors.transparent], stops: [0, .57, 1]).createShader(bounds), child: VideoPlayer(_video)))
          : Image.asset('assets/branding/orbit/orbyx-logo.webp', fit: BoxFit.contain)),
      Positioned(top: 8, right: 12, child: Row(children: [
        IconButton(
          color: Colors.white,
          tooltip: _sound ? 'Mute launch' : 'Play launch sound',
          onPressed: !_ready ? null : () async {
            setState(() => _sound = !_sound);
            try {
              await _video.setVolume(_sound ? .75 : 0);
              if (mounted && !_closing && !_video.value.isPlaying) await _video.play();
            } catch (_) {
              if (mounted) setState(() => _sound = false);
            }
          },
          icon: Icon(_sound ? Icons.volume_up_outlined : Icons.volume_off_outlined),
        ),
        TextButton(onPressed: _finish, child: const Text('Skip', style: TextStyle(color: Colors.white))),
      ]))),
    ]))),
  );
}
