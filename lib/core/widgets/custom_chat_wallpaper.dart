import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<Uint8List?> loadChatWallpaper(String key) async {
  final prefs = await SharedPreferences.getInstance();
  final saved = prefs.getString(key);
  if (saved == null) return null;
  try {
    return base64Decode(saved);
  } on FormatException {
    return null;
  }
}

Future<void> changeChatWallpaper(BuildContext context, String key) async {
  try {
    final prefs = await SharedPreferences.getInstance();
    if (!context.mounted) return;
    final action = await showModalBottomSheet<String>(
      context: context,
      builder: (sheet) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: const Text('Choose from gallery'),
              onTap: () => Navigator.pop(sheet, 'pick'),
            ),
            if (prefs.containsKey(key))
              ListTile(
                leading: const Icon(Icons.restore),
                title: const Text('Restore theme wallpaper'),
                onTap: () => Navigator.pop(sheet, 'restore'),
              ),
          ],
        ),
      ),
    );
    if (action == 'restore') {
      if (!await prefs.remove(key))
        throw StateError('Wallpaper removal failed');
    } else if (action == 'pick') {
      final file = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        requestFullMetadata: false,
        maxWidth: 2200,
        maxHeight: 2200,
      );
      if (file == null || !context.mounted) return;
      final bytes = await file.readAsBytes();
      final codec = await ui.instantiateImageCodec(bytes);
      final Size photoSize;
      try {
        final frame = await codec.getNextFrame();
        photoSize = Size(
          frame.image.width.toDouble(),
          frame.image.height.toDouble(),
        );
        frame.image.dispose();
      } finally {
        codec.dispose();
      }
      if (!context.mounted) return;
      final crop = await Navigator.of(context).push<Uint8List>(
        MaterialPageRoute(
          builder: (_) => _WallpaperCrop(photo: bytes, photoSize: photoSize),
        ),
      );
      if (crop != null && !await prefs.setString(key, base64Encode(crop))) {
        throw StateError('Wallpaper save failed');
      }
    }
  } catch (_) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Could not update wallpaper. Try another photo.'),
        ),
      );
    }
  }
}

class _WallpaperCrop extends StatefulWidget {
  const _WallpaperCrop({required this.photo, required this.photoSize});

  final Uint8List photo;
  final Size photoSize;

  @override
  State<_WallpaperCrop> createState() => _WallpaperCropState();
}

class _WallpaperCropState extends State<_WallpaperCrop> {
  final _frame = GlobalKey();
  bool _saving = false;
  double _zoom = 1;
  double _gestureZoom = 1;
  Offset _position = const Offset(.5, .5);
  Offset _focalImagePoint = Offset.zero;

  Widget _cropFrame() => LayoutBuilder(
    builder: (context, constraints) {
      final frame = constraints.biggest;
      final baseScale = math.max(
        frame.width / widget.photoSize.width,
        frame.height / widget.photoSize.height,
      );
      final base = widget.photoSize * baseScale;
      final image = base * _zoom;
      final overflow = Offset(
        math.max(0.0, image.width - frame.width),
        math.max(0.0, image.height - frame.height),
      );
      final origin = Offset(
        -overflow.dx * _position.dx,
        -overflow.dy * _position.dy,
      );

      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onScaleStart: _saving
            ? null
            : (details) {
                final point = details.localFocalPoint - origin;
                _focalImagePoint = Offset(
                  point.dx / image.width,
                  point.dy / image.height,
                );
                _gestureZoom = _zoom;
              },
        onScaleUpdate: _saving
            ? null
            : (details) {
                final zoom = (_gestureZoom * details.scale)
                    .clamp(1.0, 5.0)
                    .toDouble();
                final next = base * zoom;
                final pointer = details.localFocalPoint;
                double fraction(double shift, double excess) => excess <= 0
                    ? .5
                    : (shift / excess).clamp(0.0, 1.0).toDouble();
                setState(() {
                  _zoom = zoom;
                  _position = Offset(
                    fraction(
                      _focalImagePoint.dx * next.width - pointer.dx,
                      next.width - frame.width,
                    ),
                    fraction(
                      _focalImagePoint.dy * next.height - pointer.dy,
                      next.height - frame.height,
                    ),
                  );
                });
              },
        child: ClipRect(
          child: Stack(
            children: [
              Positioned(
                left: origin.dx,
                top: origin.dy,
                width: image.width,
                height: image.height,
                child: Image.memory(widget.photo, fit: BoxFit.fill),
              ),
            ],
          ),
        ),
      );
    },
  );

  Future<void> _save() async {
    setState(() => _saving = true);
    ui.Image? image;
    try {
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted) return;
      final boundary =
          _frame.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      image = await boundary.toImage(
        pixelRatio: 640 / boundary.size.longestSide,
      );
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      if (bytes == null) throw StateError('Crop encoding failed');
      if (mounted) Navigator.pop(context, bytes.buffer.asUint8List());
    } catch (_) {
      if (mounted) {
        setState(() => _saving = false);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not crop this photo.')),
        );
      }
    } finally {
      image?.dispose();
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Crop wallpaper')),
    body: SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            const Text(
              'Drag to position the photo. Pinch or use Zoom to crop.',
            ),
            const SizedBox(height: 12),
            Expanded(
              child: Center(
                child: AspectRatio(
                  aspectRatio: MediaQuery.sizeOf(context).aspectRatio,
                  child: RepaintBoundary(key: _frame, child: _cropFrame()),
                ),
              ),
            ),
            Slider(
              label: 'Zoom',
              min: 1,
              max: 5,
              value: _zoom,
              onChanged: _saving
                  ? null
                  : (value) => setState(() => _zoom = value),
            ),
            FilledButton(
              onPressed: _saving ? null : _save,
              child: const Text('Set wallpaper'),
            ),
          ],
        ),
      ),
    ),
  );
}
