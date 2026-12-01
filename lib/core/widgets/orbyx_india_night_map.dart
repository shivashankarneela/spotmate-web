import 'dart:convert';
import 'orbyx_theme.dart';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

/// Geographic (longitude/latitude) view so Orbyx room pins and links stay
/// anchored to actual cities instead of arbitrary illustration coordinates.
class OrbyxIndiaNightMap extends StatefulWidget {
  const OrbyxIndiaNightMap({
    super.key, required this.cities,
    required this.selected, required this.onSelect,
  });
  final List<Map<String, dynamic>> cities;
  final Map<String, dynamic>? selected;
  final ValueChanged<Map<String, dynamic>> onSelect;

  @override
  State<OrbyxIndiaNightMap> createState() => _OrbyxIndiaNightMapState();
}

class _OrbyxIndiaNightMapState extends State<OrbyxIndiaNightMap> {
  static const selectedPin = OrbyxPalette.accent;
  static const cityPin = OrbyxPalette.muted;

  // Public India states dataset, coordinates in geographic WGS84.
  static const _source = 'https://raw.githubusercontent.com/'
    'india-in-data/india-states-2019/master/india_states.geojson';

  static const _cities = <String, Offset>{
    // Offset(longitude, latitude), not widget-relative pixel guesses.
    'new delhi': Offset(77.2090, 28.6139),
    'delhi': Offset(77.2090, 28.6139),
    'jaipur': Offset(75.7873, 26.9124),
    'mumbai': Offset(72.8777, 19.0760),
    'pune': Offset(73.8567, 18.5204),
    'hyderabad': Offset(78.4867, 17.3850),
    'warangal': Offset(79.5941, 17.9689),
    'bengaluru': Offset(77.5946, 12.9716),
    'bangalore': Offset(77.5946, 12.9716),
    'chennai': Offset(80.2707, 13.0827),
    'kochi': Offset(76.2673, 9.9312),
    'kolkata': Offset(88.3639, 22.5726),
    'ahmedabad': Offset(72.5714, 23.0225),
    'lucknow': Offset(80.9462, 26.8467),
    'visakhapatnam': Offset(83.2185, 17.6868),
    'surat': Offset(72.8311, 21.1702),
    'bhopal': Offset(77.4126, 23.2599),
    'chandigarh': Offset(76.7794, 30.7333),
    'patna': Offset(85.1376, 25.5941),
    'bhubaneswar': Offset(85.8245, 20.2961),
    'guwahati': Offset(91.7362, 26.1445),
    'indore': Offset(75.8577, 22.7196),
    'coimbatore': Offset(76.9558, 11.0168),
    'mysuru': Offset(76.6394, 12.2958),
    'thiruvananthapuram': Offset(76.9366, 8.5241),
    'nagpur': Offset(79.0882, 21.1458),
  };

  late final Future<List<List<Offset>>> _stateOutlines;

  @override
  void initState() {
    super.initState();
    _stateOutlines = _loadOutlines();
  }

  static Future<List<List<Offset>>> _loadOutlines() async {
    final response = await http.get(Uri.parse(_source))
      .timeout(const Duration(seconds: 11));
    if (response.statusCode != 200) {
      throw StateError('India boundaries unavailable');
    }
    final root = jsonDecode(response.body) as Map<String, dynamic>;
    final result = <List<Offset>>[];

    void polygon(dynamic coords) {
      if (coords is! List) return;
      for (final ring in coords) {
        if (ring is! List || ring.length < 3) continue;
        final outline = <Offset>[];
        // Thin very dense source coastlines while preserving state topology.
        final stride = math.max(1, ring.length ~/ 350);
        for (var i = 0; i < ring.length; i += stride) {
          final entry = ring[i];
          if (entry is List && entry.length >= 2 &&
              entry[0] is num && entry[1] is num) {
            outline.add(Offset((entry[0] as num).toDouble(),
              (entry[1] as num).toDouble()));
          }
        }
        if (outline.length > 2) result.add(outline);
      }
    }

    for (final feature in root['features'] as List<dynamic>) {
      final geometry = (feature as Map<String, dynamic>)['geometry'];
      if (geometry is! Map<String, dynamic>) continue;
      final shape = geometry['coordinates'];
      if (geometry['type'] == 'MultiPolygon' && shape is List) {
        for (final part in shape) polygon(part);
      } else if (geometry['type'] == 'Polygon') {
        polygon(shape);
      }
    }
    return result;
  }

  // Exactly the same projection is used by the geometry, pins and arcs.
  static Offset _project(Offset lngLat) => Offset(
    (lngLat.dx - 66.5) / (98.5 - 66.5),
    (37.5 - lngLat.dy) / (37.5 - 6.0),
  );

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
    final mapWidth = math.min(box.maxWidth, box.maxHeight * .91);
    final mapHeight = mapWidth / .91;
    final left = (box.maxWidth - mapWidth) / 2;
    final top = (box.maxHeight - mapHeight) / 2;
    final pins = <Offset, Map<String, dynamic>>{};
    for (final city in widget.cities) {
      final loc = _cities[city['name'].toString().trim().toLowerCase()];
      if (loc != null) pins[loc] = city;
    }
    final selectedPoint = _cities[widget.selected?['name']
      ?.toString().trim().toLowerCase()] ?? const Offset(77.209, 28.614);
    return ClipRRect(borderRadius: BorderRadius.circular(23),
      child: Stack(children: [
        const Positioned.fill(child: ColoredBox(color: OrbyxPalette.surface)),
        Positioned(
          left: left, top: top, width: mapWidth, height: mapHeight,
          child: FutureBuilder<List<List<Offset>>>(
            future: _stateOutlines,
            builder: (context, snapshot) => CustomPaint(
              painter: _GeoPainter(
                states: snapshot.data ?? const [],
                hub: selectedPoint, cities: pins.keys.toList()),
              child: const SizedBox.expand()),
          ),
        ),
        if (pins.isEmpty) const Center(child: Text('Search cities to explore rooms',
          style: TextStyle(color: OrbyxPalette.muted))),
        for (final entry in pins.entries)
          Positioned(
            left: left + _project(entry.key).dx * mapWidth - 22,
            top: top + _project(entry.key).dy * mapHeight - 22,
            child: IconButton(
              tooltip: entry.value['name'].toString(),
              style: IconButton.styleFrom(
                backgroundColor: OrbyxPalette.cream,
                side: BorderSide(color: entry.value == widget.selected ? selectedPin : cityPin)),
              onPressed: () => widget.onSelect(entry.value),
              icon: Icon(entry.value == widget.selected
                ? Icons.radio_button_checked : Icons.circle,
                color: entry.value == widget.selected ? selectedPin : cityPin, size: 14),
            ),
          ),
        if (widget.selected != null)
          Positioned(
            left: (left + _project(selectedPoint).dx * mapWidth - 48)
              .clamp(6.0, math.max(6.0, box.maxWidth - 112)).toDouble(),
            top: (top + _project(selectedPoint).dy * mapHeight + 23)
              .clamp(5.0, math.max(5.0, box.maxHeight - 40)).toDouble(),
            child: IgnorePointer(child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
              decoration: BoxDecoration(color: OrbyxPalette.peach,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: selectedPin)),
              child: Text(widget.selected!['name'].toString(),
                style: const TextStyle(color: selectedPin, fontWeight: FontWeight.w800)))),
          ),
        const Positioned(bottom: 6, left: 7, child: Text(
          'India state borders: india-in-data · 2019',
          style: TextStyle(color: OrbyxPalette.muted, fontSize: 9))),
      ]),
    );
  });
}

class _GeoPainter extends CustomPainter {
  const _GeoPainter({required this.states, required this.hub,
    required this.cities});
  final List<List<Offset>> states;
  final Offset hub;
  final List<Offset> cities;

  static Offset place(Offset point, Size size) => Offset(
    (point.dx - 66.5) / 32 * size.width,
    (37.5 - point.dy) / 31.5 * size.height);

  @override
  void paint(Canvas canvas, Size size) {
    final land = Path();
    for (final ring in states) {
      if (ring.isEmpty) continue;
      land.moveTo(place(ring.first, size).dx, place(ring.first, size).dy);
      for (final pt in ring.skip(1)) {
        final xy = place(pt, size);
        land.lineTo(xy.dx, xy.dy);
      }
      land.close();
    }
    canvas.drawPath(land, Paint()..color = OrbyxPalette.peach);
    canvas.drawPath(land, Paint()
      ..color = const Color(0xFFAF654C)
      ..style = PaintingStyle.stroke..strokeWidth = 1.0);
    final random = math.Random(2026);
    for (var i = 0; i < 490; i++) {
      final p = Offset(random.nextDouble() * size.width,
        random.nextDouble() * size.height);
      if (!land.contains(p)) continue;
      canvas.drawCircle(p, random.nextDouble() * 1.1 + .32,
        Paint()..color = const Color(0xD5FFBF63)
          .withValues(alpha: .27 + random.nextDouble() * .7));
    }
    final origin = place(hub, size);
    for (final pt in cities) {
      if (pt == hub) continue;
      final end = place(pt, size);
      final path = Path()..moveTo(origin.dx, origin.dy)
        ..quadraticBezierTo((origin.dx + end.dx) / 2,
          math.min(origin.dy, end.dy) - 26, end.dx, end.dy);
      canvas.drawPath(path, Paint()
        ..color = const Color(0xB8BA6237)
        ..style = PaintingStyle.stroke..strokeWidth = 1.2);
    }
    final glow = Paint()..color = const Color(0x66FFCB60)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 12);
    canvas.drawCircle(origin, 18, glow);

    const labels = <String, Offset>{
      'PAKISTAN': Offset(69.6, 29.6),
      'CHINA': Offset(93.3, 34.6),
      'NEPAL': Offset(84.0, 29.0),
      'BHUTAN': Offset(90.9, 27.7),
      'BANGLADESH': Offset(91.2, 23.9),
      'MYANMAR': Offset(95.0, 21.6),
      'SRI LANKA': Offset(81.0, 7.2),
    };
    for (final e in labels.entries) {
      final p = place(e.value, size);
      final painter = TextPainter(
        text: TextSpan(text: e.key, style: const TextStyle(
          color: OrbyxPalette.muted, fontSize: 8,
          fontWeight: FontWeight.w700, letterSpacing: 1.2)),
        textDirection: TextDirection.ltr, maxLines: 1)..layout();
      painter.paint(canvas, Offset(
        (p.dx - painter.width / 2).clamp(2, math.max(2.0, size.width - painter.width - 2)),
        p.dy));
    }
  }

  @override
  bool shouldRepaint(covariant _GeoPainter previous) =>
    previous.states != states || previous.hub != hub ||
    previous.cities.length != cities.length;
}
