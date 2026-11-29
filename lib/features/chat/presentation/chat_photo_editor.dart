import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

typedef EditedChatPhoto = ({Uint8List bytes, String caption});

Future<EditedChatPhoto?> editChatPhoto(BuildContext context, Uint8List bytes) async {
  final codec = await ui.instantiateImageCodec(bytes, targetWidth: 1280, allowUpscaling: false);
  try {
    final frame = await codec.getNextFrame();
    try {
      if (!context.mounted) return null;
      return await Navigator.of(context).push<EditedChatPhoto>(
        MaterialPageRoute(builder: (_) => _ChatPhotoEditor(image: frame.image)),
      );
    } finally {
      frame.image.dispose();
    }
  } finally {
    codec.dispose();
  }
}

typedef _PhotoEdit = ({int turns, bool square, bool mono, String text, List<List<Offset>> strokes});

class _ChatPhotoEditor extends StatefulWidget {
  const _ChatPhotoEditor({required this.image});
  final ui.Image image;

  @override
  State<_ChatPhotoEditor> createState() => _ChatPhotoEditorState();
}

class _ChatPhotoEditorState extends State<_ChatPhotoEditor> {
  final _caption = TextEditingController();
  final _history = <_PhotoEdit>[(turns: 0, square: false, mono: false, text: '', strokes: [])];
  int _index = 0;
  bool _drawing = false;
  bool _exporting = false;
  List<Offset>? _stroke;
  _PhotoEdit get _edit => _history[_index];

  void _save(_PhotoEdit edit) {
    setState(() {
      _history.removeRange(_index + 1, _history.length);
      _history.add(edit);
      _index++;
    });
  }

  void _change({int? turns, bool? square, bool? mono, String? text, List<List<Offset>>? strokes}) {
    final edit = _edit;
    _save((turns: turns ?? edit.turns, square: square ?? edit.square,
      mono: mono ?? edit.mono, text: text ?? edit.text, strokes: strokes ?? edit.strokes));
  }

  Future<void> _addText() async {
    var value = _edit.text;
    final text = await showDialog<String>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Text or emoji'),
        content: TextFormField(initialValue: value, autofocus: true, maxLength: 80,
          onChanged: (text) => value = text),
        actions: [TextButton(onPressed: () => Navigator.pop(dialog, value.trim()),
          child: const Text('Apply'))],
      ),
    );
    if (mounted && text != null) _change(text: text);
  }

  Future<void> _export() async {
    final painter = _PhotoPainter(widget.image, _edit, null);
    setState(() => _exporting = true);
    try {
      final size = painter.imageSize;
      final recorder = ui.PictureRecorder();
      painter.paint(Canvas(recorder), size);
      final picture = recorder.endRecording();
      try {
        final image = await picture.toImage(size.width.round(), size.height.round());
        try {
          final data = await image.toByteData(format: ui.ImageByteFormat.png);
          if (data == null) throw StateError('Image could not be encoded');
          if (mounted) Navigator.pop(context, (
            bytes: data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
            caption: _caption.text.trim(),
          ));
        } finally {
          image.dispose();
        }
      } finally {
        picture.dispose();
      }
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not prepare this photo.')),
      );
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  @override
  void dispose() {
    _caption.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final painter = _PhotoPainter(widget.image, _edit, _stroke);
    return Scaffold(
      appBar: AppBar(title: const Text('Edit photo')),
      body: SafeArea(child: Column(children: [
        SingleChildScrollView(scrollDirection: Axis.horizontal, child: Row(children: [
          IconButton(tooltip: 'Undo', icon: const Icon(Icons.undo), onPressed: _index > 0 ? () => setState(() => _index--) : null),
          IconButton(tooltip: 'Redo', icon: const Icon(Icons.redo), onPressed: _index + 1 < _history.length ? () => setState(() => _index++) : null),
          IconButton(tooltip: 'Rotate', icon: const Icon(Icons.rotate_right), onPressed: () => _change(turns: (_edit.turns + 1) % 4)),
          IconButton(tooltip: 'Toggle square crop', isSelected: _edit.square, icon: const Icon(Icons.crop_square), onPressed: () => _change(square: !_edit.square)),
          IconButton(tooltip: 'Black and white', isSelected: _edit.mono, icon: const Icon(Icons.filter_b_and_w), onPressed: () => _change(mono: !_edit.mono)),
          IconButton(tooltip: 'Draw', isSelected: _drawing, icon: const Icon(Icons.draw_outlined), onPressed: () => setState(() => _drawing = !_drawing)),
          IconButton(tooltip: 'Add text or emoji', icon: const Icon(Icons.text_fields), onPressed: _addText),
        ])),
        Expanded(child: Center(child: Padding(
          padding: const EdgeInsets.all(16),
          child: AspectRatio(
            aspectRatio: painter.imageSize.aspectRatio,
            child: LayoutBuilder(builder: (context, constraints) {
              Offset normalize(Offset point) => Offset(
                (point.dx / constraints.maxWidth).clamp(0.0, 1.0).toDouble(),
                (point.dy / constraints.maxHeight).clamp(0.0, 1.0).toDouble(),
              );
              return GestureDetector(
                onPanStart: _drawing ? (d) => setState(() => _stroke = [normalize(d.localPosition)]) : null,
                onPanUpdate: _drawing ? (d) => setState(() => _stroke?.add(normalize(d.localPosition))) : null,
                onPanEnd: _drawing ? (_) {
                  final stroke = _stroke;
                  _stroke = null;
                  if (stroke != null) _change(strokes: [..._edit.strokes, stroke]);
                } : null,
                onPanCancel: _drawing ? () => setState(() => _stroke = null) : null,
                child: CustomPaint(painter: painter, size: Size.infinite),
              );
            }),
          ),
        ))),
        Padding(padding: const EdgeInsets.all(12), child: Row(children: [
          Expanded(child: TextField(controller: _caption, maxLength: 240,
            decoration: const InputDecoration(hintText: 'Add a caption', counterText: ''))),
          const SizedBox(width: 12),
          FilledButton.icon(onPressed: _exporting ? null : _export,
            icon: const Icon(Icons.send_rounded), label: const Text('Send')),
        ])),
      ])),
    );
  }
}

class _PhotoPainter extends CustomPainter {
  const _PhotoPainter(this.image, this.edit, this.stroke);
  final ui.Image image;
  final _PhotoEdit edit;
  final List<Offset>? stroke;

  Size get imageSize {
    final w = image.width.toDouble();
    final h = image.height.toDouble();
    if (edit.square) return Size.square(w < h ? w : h);
    return edit.turns.isOdd ? Size(h, w) : Size(w, h);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final bounds = Offset.zero & size;
    final sourceSize = Size(image.width.toDouble(), image.height.toDouble());
    final cropped = edit.square ? Size.square(imageSize.width) : sourceSize;
    final source = Alignment.center.inscribe(cropped, Offset.zero & sourceSize);
    final targetSize = edit.turns.isOdd ? Size(size.height, size.width) : size;
    final target = Rect.fromCenter(center: Offset.zero, width: targetSize.width, height: targetSize.height);
    canvas.save();
    canvas.clipRect(bounds);
    canvas.save();
    canvas.translate(size.width / 2, size.height / 2);
    canvas.rotate(edit.turns * 1.5707963267948966);
    final imagePaint = Paint()..filterQuality = FilterQuality.medium;
    if (edit.mono) {
      imagePaint.colorFilter = const ColorFilter.matrix([
        .3, .59, .11, 0, 0, .3, .59, .11, 0, 0, .3, .59, .11, 0, 0, 0, 0, 0, 1, 0,
      ]);
    }
    canvas.drawImageRect(image, source, target, imagePaint);
    canvas.restore();
    final ink = Paint()..color = const Color(0xFFFF5B9A)
      ..strokeWidth = size.shortestSide * .012
      ..strokeCap = StrokeCap.round;
    for (final line in [...edit.strokes, if (stroke case final points?) points]) {
      Offset scale(Offset p) => Offset(p.dx * size.width, p.dy * size.height);
      if (line.length == 1) canvas.drawCircle(scale(line.first), ink.strokeWidth / 2, ink);
      for (var i = 1; i < line.length; i++) {
        canvas.drawLine(scale(line[i - 1]), scale(line[i]), ink);
      }
    }
    if (edit.text.isNotEmpty) {
      final text = TextPainter(
        text: TextSpan(text: edit.text, style: TextStyle(color: Colors.white,
          fontWeight: FontWeight.bold, fontSize: size.shortestSide * .08,
          shadows: const [Shadow(color: Colors.black, blurRadius: 5)])),
        textDirection: TextDirection.ltr, textAlign: TextAlign.center,
      )..layout(maxWidth: size.width * .9);
      text.paint(canvas, Offset((size.width - text.width) / 2, size.height * .12));
      text.dispose();
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_PhotoPainter oldDelegate) => true;
}
