import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/constants/supabase_constants.dart';
import '../../../core/utils/spotmate_image_upload.dart';

class LimitedChatPhoto {
  const LimitedChatPhoto(this.id, this.limit);

  final String id;
  final int limit;

  String get label => limit == 1 ? 'View Once photo' : 'View Twice photo';

  static final _marker = RegExp(r'^\[hb-photo:([0-9a-f-]{36}):([12])\]$');

  static LimitedChatPhoto? parse(String? text) {
    final match = text == null ? null : _marker.firstMatch(text);
    return match == null
        ? null
        : LimitedChatPhoto(match.group(1)!, int.parse(match.group(2)!));
  }

  static String? previewText(String? text) => parse(text)?.label ?? text;

  static Future<int?> chooseMode(BuildContext context) => showModalBottomSheet<int>(
    context: context,
    showDragHandle: true,
    builder: (sheet) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final option in const [(0, 'Normal photo'), (1, 'View Once'), (2, 'View Twice')])
            ListTile(
              leading: Icon(option.$1 == 0 ? Icons.photo_outlined : Icons.visibility_outlined),
              title: Text(option.$2),
              onTap: () => Navigator.pop(sheet, option.$1),
            ),
        ],
      ),
    ),
  );

  static Uri _endpoint(String name) =>
      Uri.parse('${SupabaseConstants.supabaseUrl}/functions/v1/$name');

  static Map<String, String> _headers() {
    final token = Supabase.instance.client.auth.currentSession?.accessToken;
    if (token == null) throw StateError('Sign in required');
    return {
      'apikey': SupabaseConstants.supabaseAnonKey,
      'Authorization': 'Bearer $token',
    };
  }

  static Future<void> send({
    required SpotmatePreparedImage image,
    required String target,
    required bool room,
    required int limit,
    String? reply,
  }) async {
    final request = http.MultipartRequest('POST', _endpoint('send-limited-chat-photo'))
      ..headers.addAll(_headers())
      ..fields.addAll({
        'target': target,
        'scope': room ? 'room' : 'direct',
        'limit': '$limit',
        if (reply != null) 'reply': reply,
      })
      ..files.add(http.MultipartFile.fromBytes(
        'photo', image.bytes,
        filename: 'photo.${image.extension}',
        contentType: MediaType.parse(image.mimeType),
      ));
    final response = await http.Response.fromStream(await request.send());
    if (response.statusCode != 200) throw StateError('Could not send limited-view photo');
  }
}

class LimitedChatPhotoButton extends StatefulWidget {
  const LimitedChatPhotoButton({
    super.key,
    required this.photo,
    required this.isSender,
    this.color,
  });

  final LimitedChatPhoto photo;
  final bool isSender;
  final Color? color;

  @override
  State<LimitedChatPhotoButton> createState() => _LimitedChatPhotoButtonState();
}

class _LimitedChatPhotoButtonState extends State<LimitedChatPhotoButton> {
  bool _opening = false;
  bool _unavailable = false;

  Future<void> _open() async {
    setState(() => _opening = true);
    try {
      final response = await http.post(
        LimitedChatPhoto._endpoint('open-limited-chat-photo'),
        headers: {...LimitedChatPhoto._headers(), 'Content-Type': 'application/json'},
        body: jsonEncode({'photoId': widget.photo.id}),
      );
      if (!mounted) return;
      if (response.statusCode == 404) {
        setState(() => _unavailable = true);
        return;
      }
      if (response.statusCode != 200) throw StateError('Could not open photo');
      if (response.headers['x-remaining-views'] == '0') {
        setState(() => _unavailable = true);
      }
      await showDialog<void>(
        context: context,
        builder: (dialog) => Dialog(
          clipBehavior: Clip.antiAlias,
          child: InteractiveViewer(
            child: Image.memory(response.bodyBytes, fit: BoxFit.contain),
          ),
        ),
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Photo could not be opened. Try again.')),
        );
      }
    } finally {
      if (mounted) setState(() => _opening = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final label = _unavailable ? 'Photo unavailable' : widget.photo.label;
    return Tooltip(
      message: label,
      child: SizedBox.square(
        dimension: 44,
        child: IconButton(
          color: widget.color,
          onPressed: widget.isSender || _opening || _unavailable ? null : _open,
          icon: _opening
              ? const SizedBox.square(dimension: 16, child: CircularProgressIndicator(strokeWidth: 2))
              : Icon(_unavailable ? Icons.visibility_off_outlined : Icons.photo_outlined, size: 19),
        ),
      ),
    );
  }
}
