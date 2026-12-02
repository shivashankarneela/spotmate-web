import '../../../core/widgets/custom_chat_wallpaper.dart';
import 'private_chat_lobby.dart';
import 'chat_space_backdrop.dart';
import 'package:flutter/rendering.dart';
import 'chat_photo_editor.dart';
import 'voice_note_controls.dart';
import 'voice_note_gesture.dart';
import '../../chat_keyboard/widgets/chat_expression_sheet.dart';
import 'call_media.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart' show MediaStream;
import '../../../core/widgets/horizontal_swipe_action.dart';
import '../../media/media_navigation.dart';
import '../../../core/optional_column.dart';
import 'chat_expression_picker.dart';
import 'dart:async';
import 'dart:typed_data';
import 'package:flutter/services.dart';
import 'package:file_picker/file_picker.dart';
import 'package:record/record.dart';
import 'package:audioplayers/audioplayers.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:spotmate/core/utils/spotmate_image_upload.dart';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:spotmate/features/chat/presentation/call_host.dart';
import 'package:spotmate/features/profile/presentation/user_profile_detail_screen.dart';
import 'package:spotmate/core/widgets/spotmate_avatar.dart';
import 'package:spotmate/core/widgets/spotmate_chat_theme.dart';

class ChatScreen extends StatefulWidget {
  final String conversationId;
  final String otherUserName;
  final String? otherUserPhoto;
  final String? otherUserAvatarType;
  final String? otherUserAvatarEmoticon;
  final String? otherUserId;
  final String? connectionId;

  const ChatScreen({
    super.key,
    required this.conversationId,
    required this.otherUserName,
    this.otherUserPhoto,
    this.otherUserAvatarType,
    this.otherUserAvatarEmoticon,
    this.otherUserId,
    this.connectionId,
  });

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final _supabase = Supabase.instance.client;
  final _messageController = TextEditingController();
  final _composerFocus = FocusNode();
  Map<String, dynamic>? _replyTarget;

  RealtimeChannel? _typingChannel;
  Timer? _localTypingTimeout;
  Timer? _remoteTypingTimeout;
  bool _typingReady = false;
  bool _otherUserTyping = false;
  DateTime? _lastTypingSent;

  void _subscribeToTyping() {
    _typingChannel = _supabase
        .channel(
          'haloberry-dm-typing:${widget.conversationId}',
          opts: const RealtimeChannelConfig(private: true),
        )
        .onBroadcast(event: 'typing', callback: (payload) {
          if (!mounted ||
              payload['sender'] == _supabase.auth.currentUser?.id) return;
          _remoteTypingTimeout?.cancel();
          final active = payload['active'] == true;
          if (_otherUserTyping != active) setState(() => _otherUserTyping = active);
          if (active) {
            _remoteTypingTimeout = Timer(const Duration(seconds: 5), () {
              if (mounted) setState(() => _otherUserTyping = false);
            });
          }
        })
        .subscribe((status, _) {
          _typingReady = status == RealtimeSubscribeStatus.subscribed;
        });
  }

  Future<void> _broadcastTyping(bool active) async {
    if (!_typingReady) return;
    try {
      await _typingChannel?.sendBroadcastMessage(event: 'typing', payload: {
        'sender': _supabase.auth.currentUser?.id,
        'active': active,
      });
    } catch (error) {
      debugPrint('Private typing broadcast unavailable: $error');
    }
  }

  void _stopTyping() {
    _localTypingTimeout?.cancel();
    if (_lastTypingSent == null) return;
    _lastTypingSent = null;
    unawaited(_broadcastTyping(false));
  }

  void _onTypingChanged(String text) {
    if (text.trim().isEmpty) {
      _stopTyping();
      return;
    }
    _localTypingTimeout?.cancel();
    final now = DateTime.now();
    final last = _lastTypingSent;
    if (_typingReady &&
        (last == null || now.difference(last) >= const Duration(seconds: 1))) {
      _lastTypingSent = now;
      unawaited(_broadcastTyping(true));
    }
    _localTypingTimeout = Timer(const Duration(seconds: 2), _stopTyping);
  }

  void _selectReply(Map<String, dynamic> message) {
    setState(() => _replyTarget = message);
    _composerFocus.requestFocus();
  }

  Map<String, dynamic>? _findMessage(Object? id) =>
      _messages.where((message) => message['id'] == id).firstOrNull;

  Widget _quotedMessage(Map<String, dynamic>? message) {
    final body = message?['message']?.toString();
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: _chatTheme.accent.withOpacity(.10),
        border: Border(left: BorderSide(color: _chatTheme.accent, width: 3)),
      ),
      child: Text(
        body == null || body.isEmpty ? 'Earlier message' : body,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(color: _chatTheme.text, fontSize: 12),
      ),
    );
  }

  Future<void> _insertMessage(
    Map<String, dynamic> values, {
    required Map<String, dynamic>? reply,
  }) async {
    await _supabase.from('messages').insert({
      ...values,
      if (reply != null) 'reply_to': reply['id'],
    });
    if (mounted && reply != null && identical(_replyTarget, reply)) {
      setState(() => _replyTarget = null);
    }
  }
  final ScrollController _scrollController = ScrollController();
  final List<Map<String, dynamic>> _messages = [];
  RealtimeChannel? _subscription;
  RealtimeChannel? _profileSubscription;
  final AudioRecorder _recorder = AudioRecorder();
  final AudioPlayer _player = AudioPlayer();
  StreamSubscription<Uint8List>? _recordStream;
  final BytesBuilder _recordBytes = BytesBuilder(copy: false);
  Timer? _recordTimer;
  bool _recording = false;
  bool _searching = false;
  String _search = '';
  Timer? _searchDebounce;
  Future<List<Map<String, dynamic>>>? _searchResults;

  void _updateSearch(String value) {
    _searchDebounce?.cancel();
    final query = value.trim();
    setState(() {
      _search = query;
      _searchResults = null;
    });
    if (query.isEmpty) return;
    _searchDebounce = Timer(const Duration(milliseconds: 300), () {
      if (mounted) {
        setState(() => _searchResults = _readMessageHistory(search: query));
      }
    });
  }

  Future<List<Map<String, dynamic>>> _readMessageHistory({String? search}) async {
    final collected = <Map<String, dynamic>>[];
    const batchSize = 200;
    Map<String, dynamic>? cursor;
    while (mounted) {
      final rows = await selectOptionalColumn(
        'reply_to',
        'id, sender_id, message, image_url, attachment_path, attachment_name, attachment_type, created_at, read_at, reply_to',
        (fields) {
          var query = _supabase.from('messages').select(fields)
              .eq('conversation_id', widget.conversationId);
          if (search == null) {
            query = query.or('image_url.not.is.null,attachment_path.not.is.null');
          }
          if (cursor != null) {
            final time = cursor!['created_at'];
            final id = cursor!['id'];
            query = query.or('created_at.lt.$time,and(created_at.eq.$time,id.lt.$id)');
          }
          return query.order('created_at', ascending: false)
              .order('id', ascending: false).limit(batchSize);
        },
      );
      if (search != null && search != _search) return [];
      final term = search?.toLowerCase();
      collected.addAll(rows.where((row) => term == null ||
          (row['message']?.toString().toLowerCase().contains(term) ?? false) ||
          (row['attachment_name']?.toString().toLowerCase().contains(term) ?? false)));
      if (rows.length < batchSize) break;
      cursor = rows.last;
    }
    return collected;
  }
  String? _playingMessage;
  String? _currentPhoto;
  String? _currentName;
  String? _currentAvatarType;
  String? _currentAvatarEmoticon;
  String? _currentStoreLook;
  String get _wallpaperKey =>
      'orbyx.wallpaper.private.${_supabase.auth.currentUser?.id}.${widget.conversationId}';
  late Future<Uint8List?> _wallpaper = loadChatWallpaper(_wallpaperKey);
  bool _showGameLobby = false;

  Future<void> _pickWallpaper() async {
    if (_supabase.auth.currentUser == null) return;
    await changeChatWallpaper(context, _wallpaperKey);
    if (mounted) setState(() => _wallpaper = loadChatWallpaper(_wallpaperKey));
  }

  SpotmateChatTheme _chatTheme = SpotmateChatTheme.defaultTheme;
  RealtimeChannel? _themeChannel;
  bool _savingTheme = false;
  int _themeRequest = 0;
  final _searchController = TextEditingController();
  bool _isLoading = true;
  String? _hoveredMessageId;
  bool _isUploadingImage = false;
  bool _otherUserOnline = false;
  DateTime? _otherUserLastSeen;
  Timer? _presenceRefreshTimer;

  final Map<String, Future<String>> _signedImageLinks = {};
  static const maxAttachmentSize = 1024 * 1024 - 1;
  static const _maxVoiceSeconds = 15;
  static const Map<String, String> _allowedFiles = {
    'pdf': 'application/pdf', 'txt': 'text/plain', 'csv': 'text/csv',
    'docx': 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
    'xlsx': 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
    'pptx': 'application/vnd.openxmlformats-officedocument.presentationml.presentation',
    'zip': 'application/zip',
  };

  Future<String> _getChatImageUrl(String imagePath) {
    if (imagePath.startsWith('https://')) return Future.value(imagePath);
    return _signedImageLinks.putIfAbsent(imagePath, () =>
      _supabase.storage.from('chat_media').createSignedUrl(imagePath, 3600));
  }



  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_checkVisibleMessages);
    _fetchMessages();
    _subscribeToRealtime();
    _subscribeToTyping();
    _subscribeReactions();
    _fetchOtherUserPresence();
    _loadContact();
    _subscribeToProfile();
    _loadChatTheme();
    _subscribeTheme();

    _presenceRefreshTimer = Timer.periodic(
      const Duration(seconds: 15),
      (_) {
        _fetchOtherUserPresence();
        _checkVisibleMessages();
      },
    );
  }
  Future<void> _loadContact() async {
    final id = widget.otherUserId;
    if (id == null || id.isEmpty) return;
    try {
      final row = await selectOptionalColumn('profile_look',
          'name,profile_photo,profile_look,avatar_type,avatar_emoticon,last_seen_at',
          (fields) => _supabase.from('user_profiles')
          .select(fields).eq('id', id).maybeSingle());
      if (!mounted || row == null) return;
      final seen = DateTime.tryParse(row['last_seen_at']?.toString() ?? '')?.toLocal();
      setState(() {
        _currentStoreLook = row['profile_look'] as String?;
        _currentPhoto = row['profile_photo']?.toString();
        _currentName = row['name']?.toString();
        _currentAvatarType = row['avatar_type']?.toString() ?? 'emoticon';
        _currentAvatarEmoticon = row['avatar_emoticon']?.toString() ?? 'boy_01';
        _otherUserLastSeen = seen;
        _otherUserOnline = seen != null &&
            DateTime.now().difference(seen).inSeconds < 60;
      });
    } catch (_) {}
  }

  void _subscribeToProfile() {
    final id = widget.otherUserId;
    if (id == null || id.isEmpty) return;
    _profileSubscription = _supabase.channel('chat-profile-$id-${widget.conversationId}')
      .onPostgresChanges(event: PostgresChangeEvent.update,
          schema: 'public', table: 'user_profiles',
          filter: PostgresChangeFilter(type: PostgresChangeFilterType.eq,
              column: 'id', value: id),
          callback: (_) => _loadContact())
      .subscribe((status, error) {
        if (status == RealtimeSubscribeStatus.subscribed) _loadContact();
      });
  }


  Future<void> _loadChatTheme() async {
    final user = _supabase.auth.currentUser;
    if (user == null || _savingTheme) return;
    final request = ++_themeRequest;
    try {
      final row = await _supabase.from('chat_theme_preferences')
        .select('theme_key')
        .eq('conversation_id', widget.conversationId)
        .eq('user_id', user.id).maybeSingle();
      if (mounted && request == _themeRequest &&
          _supabase.auth.currentUser?.id == user.id) {
        setState(() => _chatTheme =
            SpotmateChatTheme.forKey(row?['theme_key']?.toString()));
      }
    } catch (_) {
      // Keep the default palette without blocking messaging.
    }
  }

  void _subscribeTheme() {
    final user = _supabase.auth.currentUser;
    if (user == null) return;
    _themeChannel = _supabase.channel('chat-theme-${widget.conversationId}-${user.id}')
      .onPostgresChanges(event:PostgresChangeEvent.all,
        schema:'public',table:'chat_theme_preferences',
        filter: PostgresChangeFilter(type:PostgresChangeFilterType.eq,
          column:'conversation_id',value:widget.conversationId),
        callback:(_)=>_loadChatTheme())
      .subscribe((status,error) {
        if (status==RealtimeSubscribeStatus.subscribed) _loadChatTheme();
      });
  }

  Future<void> _saveChatTheme(SpotmateChatTheme choice) async {
    final user = _supabase.auth.currentUser;
    if (user == null || _savingTheme || choice.key == _chatTheme.key) return;
    final old = _chatTheme;
    _themeRequest++;
    setState(() {
      _savingTheme = true;
      _chatTheme = choice;
    });
    try {
      await _supabase.from('chat_theme_preferences').upsert({
        'conversation_id':widget.conversationId,
        'user_id':user.id,
        'theme_key':choice.key,
        'updated_at':DateTime.now().toUtc().toIso8601String(),
      },onConflict:'conversation_id,user_id');
    } catch (_) {
      if (mounted) {
        setState(() => _chatTheme = old);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not save the chat theme. Try again.')));
      }
    } finally {
      if (mounted) setState(() => _savingTheme = false);
    }
  }

  void _chooseTheme() {
    showModalBottomSheet<void>(context:context,isScrollControlled:true,
      showDragHandle:true,builder:(sheet) => SafeArea(
        child:FractionallySizedBox(heightFactor:.78,child:Column(children:[
          const Padding(padding:EdgeInsets.all(16),child:Column(children:[
            Text('Choose a chat theme',style:TextStyle(
              fontSize:21,fontWeight:FontWeight.bold)),
            SizedBox(height:5),
            Text('Themes apply to your view of this conversation.',
              textAlign:TextAlign.center),
          ])),
          Expanded(child:GridView.builder(
            padding:const EdgeInsets.fromLTRB(12,4,12,24),
            gridDelegate:const SliverGridDelegateWithMaxCrossAxisExtent(
              maxCrossAxisExtent:240,mainAxisSpacing:12,crossAxisSpacing:12,
              mainAxisExtent:180),
            itemCount:SpotmateChatTheme.choices.length,
            itemBuilder:(ctx,index) {
              final theme=SpotmateChatTheme.choices[index];
              final selected=_chatTheme.key==theme.key;
              return InkWell(borderRadius:BorderRadius.circular(16),
                onTap:() {Navigator.pop(sheet);_saveChatTheme(theme);},
                child:Container(
                  decoration:BoxDecoration(
                    color: theme.background,
                    image: theme.wallpaper == null ? null : DecorationImage(
                      image: ResizeImage(AssetImage(theme.wallpaper!), width: 480),
                      fit: BoxFit.cover,
                    ),
                    border:Border.all(
                      color:selected ? Theme.of(context).colorScheme.primary
                        : theme.accent.withValues(alpha: .35),
                      width:selected?3:1),
                    borderRadius:BorderRadius.circular(16)),
                  child:Column(children:[
                    Container(height:24,decoration:BoxDecoration(
                      color:theme.header,
                      borderRadius:const BorderRadius.vertical(
                        top:Radius.circular(14))),
                      child:Center(child:Icon(selected ? Icons.check_circle_outline : Icons.more_horiz,
                        size:18,color:theme.text))),
                    Expanded(child:Padding(
                      padding:const EdgeInsets.all(10),
                      child:Column(mainAxisAlignment:MainAxisAlignment.center,
                        crossAxisAlignment:CrossAxisAlignment.stretch,children:[
                        Align(alignment:Alignment.centerLeft,
                          child:Container(
                            padding:const EdgeInsets.all(7),
                            decoration:BoxDecoration(color:theme.incoming,
                              borderRadius:BorderRadius.circular(8)),
                            child:Text('Hello',style:TextStyle(
                              fontSize:11,color:theme.text)))),
                        const SizedBox(height:8),
                        Align(alignment:Alignment.centerRight,
                          child:Container(
                            padding:const EdgeInsets.all(7),
                            decoration:BoxDecoration(color:theme.outgoing,
                              borderRadius:BorderRadius.circular(8)),
                            child:Text('Hi there!',style:TextStyle(
                              fontSize:11,color:theme.outgoingText)))),
                      ]))),
                    Container(
                      width: double.infinity,
                      decoration: BoxDecoration(
                        color: theme.header,
                        borderRadius: const BorderRadius.vertical(
                          bottom: Radius.circular(12),
                        ),
                      ),
                      padding: const EdgeInsets.fromLTRB(7,6,7,10),
                      child:Column(children:[
                        Text(theme.name,style:TextStyle(
                          color:theme.text,fontSize:13,fontWeight:FontWeight.w700)),
                        const SizedBox(height:2),
                        Text(theme.subtitle,maxLines:2,textAlign:TextAlign.center,
                          style:TextStyle(color:theme.secondaryText,fontSize:9)),
                      ])),
                  ]),
                ));
            })),
        ]))));
  }

  void _openProfile() {
    final id = widget.otherUserId;
    if (id == null) return;
    Navigator.push(context, MaterialPageRoute(builder: (_) =>
      UserProfileDetailScreen(userId: id, connectionId: widget.connectionId)))
      .then((_) => _loadContact());
  }

  Future<void> _fetchOtherUserPresence() async {
    final otherUserId = widget.otherUserId;
    if (otherUserId == null) return;

    try {
      final profile = await _supabase
          .from('user_profiles')
          .select('last_seen_at')
          .eq('id', otherUserId)
          .maybeSingle();

      if (!mounted) return;

      final rawLastSeen = profile?['last_seen_at'];
      final lastSeen = rawLastSeen != null
          ? DateTime.tryParse(rawLastSeen.toString())?.toLocal()
          : null;

      final isOnline = lastSeen != null &&
          DateTime.now().difference(lastSeen).inSeconds < 60;

      setState(() {
        _otherUserLastSeen = lastSeen;
        _otherUserOnline = isOnline;
      });
    } catch (_) {}
  }

  String _presenceText() {
    if (_otherUserOnline) return 'Online';

    final lastSeen = _otherUserLastSeen;
    if (lastSeen == null) return 'Offline';

    final difference = DateTime.now().difference(lastSeen);

    if (difference.inSeconds < 60) {
      return 'Last seen just now';
    }

    if (difference.inMinutes < 60) {
      final minutes = difference.inMinutes;
      return 'Last seen $minutes min ago';
    }

    if (difference.inHours < 24) {
      final hours = difference.inHours;
      return 'Last seen $hours ${hours == 1 ? 'hour' : 'hours'} ago';
    }

    if (difference.inDays == 1) {
      return 'Last seen yesterday';
    }

    return 'Last seen ${DateFormat('dd MMM').format(lastSeen)}';
  }
  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.minScrollExtent,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOut,
        );
      }
    });
  }

  final _unreadMessageKeys = <String, GlobalKey>{};
  final _readingMessages = <String>{};
  bool _readCheckQueued = false;

  void _checkVisibleMessages() {
    if (!mounted || _readCheckQueued) return;
    _readCheckQueued = true;
    WidgetsBinding.instance.ensureVisualUpdate();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _readCheckQueued = false;
      if (!mounted || ModalRoute.of(context)?.isCurrent != true ||
          WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) return;
      final ids = <String>[];
      for (final entry in _unreadMessageKeys.entries) {
        if (_readingMessages.contains(entry.key)) continue;
        final row = entry.value.currentContext?.findRenderObject();
        if (row is! RenderBox || !row.attached || !row.hasSize) continue;
        final Object? viewport = RenderAbstractViewport.maybeOf(row);
        if (viewport is! RenderBox || !viewport.attached || !viewport.hasSize) continue;
        final top = row.localToGlobal(Offset.zero, ancestor: viewport).dy;
        final bottom = top + row.size.height;
        final visible = (bottom.clamp(0.0, viewport.size.height) -
            top.clamp(0.0, viewport.size.height));
        final threshold = row.size.height < viewport.size.height
            ? row.size.height / 2 : viewport.size.height / 2;
        if (visible >= threshold && visible > 0) ids.add(entry.key);
      }
      if (ids.isNotEmpty) unawaited(_markVisibleMessagesRead(ids));
    });
  }

  Future<void> _markVisibleMessagesRead(List<String> ids) async {
    final user = _supabase.auth.currentUser?.id;
    if (user == null) return;
    _readingMessages.addAll(ids);
    final time = DateTime.now().toUtc().toIso8601String();
    try {
      final rows = await _supabase.from('messages')
          .update({'read_at': time})
          .eq('conversation_id', widget.conversationId)
          .neq('sender_id', user)
          .isFilter('read_at', null)
          .inFilter('id', ids)
          .select('id');
      if (!mounted) return;
      final updated = rows.map((row) => row['id']).toSet();
      if (updated.isNotEmpty) setState(() {
        for (final message in _messages) {
          if (updated.contains(message['id'])) message['read_at'] ??= time;
        }
      });
    } catch (error) {
      debugPrint('Could not mark visible messages as read: $error');
    } finally {
      _readingMessages.removeAll(ids);
    }
  }

  static const _messagePageSize = 30;
  Map<String, dynamic>? _messageCursor;
  bool _hasOlderMessages = false;
  bool _readingMessagePage = false;

  Future<void> _fetchMessages({bool older = false}) async {
    if (_supabase.auth.currentUser == null || _readingMessagePage) return;
    final cursor = older ? _messageCursor : null;
    if (older && (!_hasOlderMessages || cursor == null)) return;
    setState(() => _readingMessagePage = true);
    final previousIds = _messages.map((message) => message['id']).toSet();

    try {
      final response = await selectOptionalColumn(
        'reply_to',
        'id, sender_id, message, image_url, attachment_path, attachment_name, attachment_type, created_at, read_at, reply_to',
        (fields) {
          var query = _supabase.from('messages').select(fields)
              .eq('conversation_id', widget.conversationId);
          if (cursor != null) {
            final time = cursor['created_at'];
            final id = cursor['id'];
            query = query.or('created_at.lt.$time,and(created_at.eq.$time,id.lt.$id)');
          }
          return query.order('created_at', ascending: false)
              .order('id', ascending: false).limit(_messagePageSize);
        },
      );
      if (!mounted) return;
      final page = List<Map<String, dynamic>>.from(response);
      setState(() {
        if (!older) {
          _messages.removeWhere((message) => previousIds.contains(message['id']));
        }
        final currentIds = _messages.map((message) => message['id']).toSet();
        _messages.insertAll(0, page.reversed.where((message) => currentIds.add(message['id'])));
        _messageCursor = page.isEmpty ? cursor : page.last;
        _hasOlderMessages = page.length == _messagePageSize;
        _isLoading = false;
      });
      unawaited(_loadReactions());
      if (!older) _scrollToBottom();
    } catch (_) {
      if (!mounted) return;
      setState(() => _isLoading = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not load messages. Try again.')),
      );
    } finally {
      if (mounted) setState(() => _readingMessagePage = false);
    }
  }

  void _subscribeToRealtime() {

    _subscription = _supabase
        .channel('public:messages:${widget.conversationId}')
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'messages',
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'conversation_id',
            value: widget.conversationId,
          ),
          callback: (payload) async {
            if (!mounted) return;

            if (payload.eventType == PostgresChangeEvent.insert) {
              final newMsg = payload.newRecord;
              
              if (!_messages.any((m) => m['id'] == newMsg['id'])) {
                final followLatest = !_scrollController.hasClients ||
                    _scrollController.position.extentBefore < 48;
                setState(() {
                  _messages.add(newMsg);
                });
                if (followLatest) _scrollToBottom();
              }

            } else if (payload.eventType == PostgresChangeEvent.update) {
              final updated = payload.newRecord;
              setState(() {
                final idx = _messages.indexWhere((m) => m['id'] == updated['id']);
                if (idx != -1) {
                  _messages[idx] = updated;
                }
              });
            } else if (payload.eventType == PostgresChangeEvent.delete) {
              final deletedId = payload.oldRecord['id'];
              setState(() {
                _messages.removeWhere((m) => m['id'] == deletedId);
                if (_replyTarget?['id'] == deletedId) _replyTarget = null;
              });
            }
          },
        )
        .subscribe();
  }

  Future<void> _sendMessage({String? imageUrl}) async {
    final text = _messageController.text.trim();
    final user = _supabase.auth.currentUser;
    if ((text.isEmpty && imageUrl == null) || user == null) return;

    _messageController.clear();
    _stopTyping();

    try {
      await _insertMessage({
        'conversation_id': widget.conversationId,
        'sender_id': user.id,
        'message': text.isNotEmpty ? text : (imageUrl != null ? '📷 Photo' : ''),
        if (imageUrl != null) 'image_url': imageUrl,
      }, reply: _replyTarget);
      _scrollToBottom();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to send: $e'), backgroundColor: Colors.red),
        );
      }
    }
  }


  Future<void> _sendAttachment(Uint8List bytes, String extension,
      String mime, String name, {bool voice = false}) async {
    if (bytes.isEmpty || bytes.length >= 1024 * 1024) {
      throw const FormatException('Attachments must be smaller than 1 MB.');
    }
    final user = _supabase.auth.currentUser;
    if (user == null) throw StateError('Please sign in again.');
    final reply = _replyTarget;
    final path = '${widget.conversationId}/${DateTime.now().microsecondsSinceEpoch}.$extension';
    await _supabase.storage.from('chat_media').uploadBinary(path, bytes,
      fileOptions: FileOptions(contentType: mime, upsert: false));
    try {
      await _insertMessage({
        'conversation_id': widget.conversationId,
        'sender_id': user.id,
        'message': voice ? 'Voice message' : name,
        'attachment_path': path,
        'attachment_name': name,
        'attachment_type': voice ? 'voice' : mime,
      }, reply: reply);
    } catch (_) {
      await _supabase.storage.from('chat_media').remove([path]);
      rethrow;
    }
  }

  Future<void> _pickAttachment() async {
    if (_isUploadingImage || _recording) return;
    try {
      final selection = await FilePicker.platform.pickFiles(
        type: FileType.custom, allowedExtensions: _allowedFiles.keys.toList(),
        withData: true);
      if (selection == null || selection.files.isEmpty) return;
      final file = selection.files.single;
      final ext = file.extension?.toLowerCase() ?? '';
      final mime = _allowedFiles[ext];
      if (mime == null) throw const FormatException('Unsupported file type.');
      if (file.size >= 1024 * 1024) {
        throw const FormatException('Choose a file smaller than 1 MB.');
      }
      final bytes = file.bytes;
      if (bytes == null) throw const FormatException('Unable to read the attachment.');
      if (!mounted) return;
      setState(() => _isUploadingImage = true);
      await _sendAttachment(bytes, ext, mime, file.name);
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Attachment failed: $e')));
    } finally {
      if (mounted) setState(() => _isUploadingImage = false);
    }
  }

  Future<void> _startVoiceNote() async {
    if (_recording || _isUploadingImage) return;
    try {
      if (!await _recorder.hasPermission()) {
        throw StateError('Microphone permission was not granted.');
      }
      _recordBytes.clear();
      final stream = await _recorder.startStream(
        const RecordConfig(encoder: AudioEncoder.pcm16bits,
          sampleRate: 16000, numChannels: 1));
      _recordStream = stream.listen((chunk) {
        _recordBytes.add(chunk);
        if (_recordBytes.length >= 850000) _finishVoiceNote();
      });
      if (!mounted) return;
      setState(() => _recording = true);
      _recordTimer = Timer(const Duration(seconds: _maxVoiceSeconds),
          () => _finishVoiceNote());
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Recording unavailable: $e')));
    }
  }

  Uint8List _makeWav(Uint8List pcm) {
    final output = Uint8List(44 + pcm.length);
    final d = ByteData.sublistView(output);
    void ascii(int offset, String value) {
      for (var i=0; i<value.length; i++) output[offset+i]=value.codeUnitAt(i);
    }
    ascii(0,'RIFF'); d.setUint32(4,36+pcm.length,Endian.little);
    ascii(8,'WAVE'); ascii(12,'fmt ');
    d.setUint32(16,16,Endian.little);
    d.setUint16(20,1,Endian.little);
    d.setUint16(22,1,Endian.little);
    d.setUint32(24,16000,Endian.little);
    d.setUint32(28,32000,Endian.little);
    d.setUint16(32,2,Endian.little);
    d.setUint16(34,16,Endian.little);
    ascii(36,'data'); d.setUint32(40,pcm.length,Endian.little);
    output.setRange(44,output.length,pcm);
    return output;
  }

  Future<void> _finishVoiceNote({bool cancel = false}) async {
    if (!_recording) return;
    _recordTimer?.cancel();
    setState(() { _recording=false; _isUploadingImage=!cancel; });
    try {
      await _recorder.stop();
      await _recordStream?.cancel();
      _recordStream = null;
      final raw = _recordBytes.takeBytes();
      if (cancel) return;
      if (raw.length < 3200) throw const FormatException('Recording too short.');
      await _sendAttachment(_makeWav(raw), 'wav', 'audio/wav',
          'Voice note.wav', voice:true);
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Voice note failed: $e')));
    } finally {
      if (mounted) setState(() => _isUploadingImage=false);
    }
  }

  Future<void> _openAttachment(String path, {bool voice=false, String? id}) async {
    try {
      final url = await _getChatImageUrl(path);
      if (voice) {
        if (_playingMessage == id) {
          if (_player.state == PlayerState.playing) {
            await _player.pause();
          } else if (_player.state == PlayerState.paused) {
            await _player.resume();
          } else {
            await _player.play(UrlSource(url));
          }
        } else {
          if (!mounted) return;
          setState(() => _playingMessage = id);
          await WidgetsBinding.instance.endOfFrame;
          if (!mounted || _playingMessage != id) return;
          await _player.play(UrlSource(url));
        }
      } else {
        final opened = await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
        if (!opened) throw StateError('Unable to open the file.');
      }
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Cannot open attachment: $e')));
    }
  }

  void _showSharedMedia() {
    final media = _readMessageHistory();
    showModalBottomSheet<void>(context: context, showDragHandle:true,
      builder: (ctx) => SafeArea(child: SizedBox(height: 400,
        child: Column(children:[
          const ListTile(title: Text('Shared media and files')),
          Expanded(child: FutureBuilder<List<Map<String, dynamic>>>(
            future: media,
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return const Center(child: Text('Could not load shared media.'));
              }
              final shared = snapshot.data;
              if (shared == null) {
                return const Center(child: CircularProgressIndicator());
              }
              return shared.isEmpty
            ? const Center(child: Text('No shared media yet.'))
            : ListView.builder(itemCount: shared.length,
                itemBuilder: (ctx,i) {
                  final m=shared[i];
                  final path=(m['attachment_path'] ?? m['image_url']).toString();
                  return ListTile(
                    leading: Icon(m['attachment_type']=='voice'
                      ? Icons.mic : m['image_url']!=null ? Icons.image : Icons.insert_drive_file),
                    title: Text(m['attachment_name']?.toString() ??
                        m['message']?.toString() ?? 'Photo'),
                    onTap: () {
                      Navigator.pop(ctx);
                      _openAttachment(path,voice:m['attachment_type']=='voice',
                        id:m['id'].toString());
                    });
                });
            },
          )),
        ]))));
  }

  void _showCallHistory() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _CallHistorySheet(conversationId: widget.conversationId),
    );
  }

  RealtimeChannel? _reactionsChannel;
  List<Map<String, dynamic>> _reactions = [];
  int _reactionRequest = 0;
  bool _savingReaction = false;
  static const _reactionChoices = ['👍', '❤️', '😂', '😮', '😢', '🔥'];

  void _subscribeReactions() {
    _reactionsChannel = _supabase.channel('direct-reactions:${widget.conversationId}')
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'direct_message_reactions',
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'conversation_id',
            value: widget.conversationId,
          ),
          callback: (_) => _loadReactions(),
        )
        .subscribe((state, _) {
          if (state == RealtimeSubscribeStatus.subscribed) _loadReactions();
        });
  }

  Future<void> _loadReactions() async {
    final version = ++_reactionRequest;
    try {
      final ids = _messages.map((message) => message['id'].toString()).toList();
      final results = <Map<String, dynamic>>[];
      const batchSize = 100;
      const pageSize = 500;
      for (var offset = 0; offset < ids.length; offset += batchSize) {
        final batch = ids.skip(offset).take(batchSize).toList();
        for (var start = 0; mounted && version == _reactionRequest; start += pageSize) {
          final rows = await _supabase.from('direct_message_reactions')
              .select('message_id,user_id,reaction')
              .eq('conversation_id', widget.conversationId)
              .inFilter('message_id', batch)
              .not('reaction', 'is', null)
              .order('message_id').order('user_id')
              .range(start, start + pageSize - 1);
          results.addAll(rows);
          if (rows.length < pageSize) break;
        }
      }
      if (mounted && version == _reactionRequest) {
        setState(() => _reactions = results);
      }
    } catch (_) {
      // A later realtime event or manual refresh retries the read.
    }
  }

  Future<void> _pickReaction(String messageId) async {
    final userId = _supabase.auth.currentUser?.id;
    if (userId == null || _savingReaction) return;
    String? current;
    for (final row in _reactions) {
      if (row['message_id'] == messageId && row['user_id'] == userId) {
        current = row['reaction'] as String?;
        break;
      }
    }
    final choice = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (sheet) => SafeArea(child: Wrap(
        alignment: WrapAlignment.center,
        children: [
          for (final reaction in _reactionChoices)
            TextButton(
              onPressed: () => Navigator.pop(sheet, reaction),
              child: Text(reaction, style: const TextStyle(fontSize: 24)),
            ),
          if (current != null)
            TextButton(
              onPressed: () => Navigator.pop(sheet, 'remove'),
              child: const Text('Remove reaction'),
            ),
        ],
      )),
    );
    if (!mounted || choice == null || _savingReaction) return;
    _savingReaction = true;
    try {
      await _supabase.from('direct_message_reactions').upsert({
        'message_id': messageId,
        'conversation_id': widget.conversationId,
        'user_id': userId,
        'reaction': choice == 'remove' || choice == current ? null : choice,
      }, onConflict: 'message_id,user_id');
      await _loadReactions();
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not save reaction. Try again.')),
      );
    } finally {
      _savingReaction = false;
    }
  }

  void _showMessageOptions(Map<String,dynamic> msg) {
    final own = msg['sender_id'] == _supabase.auth.currentUser?.id;
    showModalBottomSheet<void>(context:context,showDragHandle:true,
      builder:(sheet) => SafeArea(child: Wrap(children:[
        ListTile(leading: const Icon(Icons.add_reaction_outlined),
          title: const Text('React'),
          onTap: () { Navigator.pop(sheet); _pickReaction(msg['id'].toString()); }),
        if (msg.containsKey('reply_to')) ListTile(
          leading: const Icon(Icons.reply_outlined),
          title: const Text('Reply'),
          onTap: () {
            Navigator.pop(sheet);
            _selectReply(msg);
          },
        ),
        if ((msg['message']?.toString() ?? '').isNotEmpty)
          ListTile(leading:const Icon(Icons.copy),title:const Text('Copy text'),
            onTap:(){
              Clipboard.setData(ClipboardData(text:msg['message'].toString()));
              Navigator.pop(sheet);
            }),
        if (own) ListTile(leading:const Icon(Icons.delete_outline,color:Colors.red),
          title:const Text('Delete for everyone'),
          onTap:(){Navigator.pop(sheet);_deleteSingleMessage(msg['id'].toString());}),
      ])));
  }

  Future<void> _showRichKeyboard() => showChatExpressionSheet(
    context,
    insertText: (text) {
      insertChatExpression(_messageController, text);
      _composerFocus.requestFocus();
    },
    sendSticker: (sticker) => _sendKeyboardImage(() => renderMemeSticker(sticker), 'image/png', sticker.label),
    sendGif: (gif) => _sendKeyboardImage(() => downloadChatGif(gif), 'image/gif', gif.title),
    openExistingPack: _pickPack,
  );

  Future<void> _sendKeyboardImage(
    Future<Uint8List> Function() load, String mime, String label,
  ) async {
    final extension = chatImageExtensions[mime];
    if (extension == null || _isUploadingImage || _recording) return;
    setState(() => _isUploadingImage = true);
    try {
      final bytes = await load();
      if (!mounted) return;
      if (bytes.isEmpty || bytes.length > 1024 * 1024) {
        throw const FormatException('Choose an image smaller than 1 MB.');
      }
      final user = _supabase.auth.currentUser;
      if (user == null) return;
      final reply = _replyTarget;
      final path = '${widget.conversationId}/${DateTime.now().microsecondsSinceEpoch}.$extension';
      final bucket = _supabase.storage.from('chat_media');
      await bucket.uploadBinary(path, bytes, fileOptions: FileOptions(contentType: mime));
      try {
        await _insertMessage({
          'conversation_id': widget.conversationId,
          'sender_id': user.id,
          'message': label,
          'image_url': path,
        }, reply: reply);
      } catch (_) {
        await bucket.remove([path]);
        rethrow;
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not send this image. Try an image under 1 MB.')),
        );
      }
    } finally {
      if (mounted) setState(() => _isUploadingImage = false);
    }
  }

  Future<void> _pickPack() async {
    if (_isUploadingImage || _recording) return;
    final item = await chooseChatExpression(context);
    if (!mounted || item == null) return;
    if (item.path.startsWith('emoji/')) {
      final next = _messageController.text + item.symbol;
      
      _messageController.value = TextEditingValue(text:next,selection:TextSelection.collapsed(offset:next.length));
      return;
    }
    setState(()=>_isUploadingImage = true);
    try {
      final bytes = await item.bytes();
      final path = '${widget.conversationId}/${DateTime.now().microsecondsSinceEpoch}.${item.ext}';
      await _supabase.storage.from('chat_media').uploadBinary(path,bytes,fileOptions:FileOptions(contentType:item.mime));
      try {
        await _insertMessage({'conversation_id':widget.conversationId,'sender_id':_supabase.auth.currentUser!.id,'message':item.title,'image_url':path}, reply: _replyTarget);
      } catch (_) { await _supabase.storage.from('chat_media').remove([path]); rethrow; }
    } catch (_) {
      if(mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Could not send chat media.')));
    } finally { if(mounted) setState(()=>_isUploadingImage = false); }
  }
  Future<void> _pickAndSendPhoto() async {
    final picker = ImagePicker();
    final pickedFile = await picker.pickImage(source: ImageSource.gallery, maxWidth: 1024, imageQuality: 82);
    if (pickedFile == null || !mounted) return;

    setState(() => _isUploadingImage = true);

    try {
      final bytes = await pickedFile.readAsBytes();
      if (!mounted) return;
      final edited = await editChatPhoto(context, bytes);
      if (edited == null || !mounted) return;
      final image = await prepareSpotmateImage(edited.bytes, maxBytes: 5 * 1024 * 1024);
      final fileName = '${widget.conversationId}/${DateTime.now().millisecondsSinceEpoch}.${image.extension}';

      await _supabase.storage.from('chat_media').uploadBinary(
        fileName,
        image.bytes,
        fileOptions: FileOptions(upsert: false, contentType: image.mimeType),
      );

      try {
        await _insertMessage({
          'conversation_id': widget.conversationId,
          'sender_id': _supabase.auth.currentUser!.id,
          'message': edited.caption.isEmpty ? '📷 Photo' : edited.caption,
          'image_url': fileName,
        }, reply: _replyTarget);
      } catch (_) {
        await _supabase.storage.from('chat_media').remove([fileName]);
        rethrow;
      }
      _scrollToBottom();

    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Photo upload failed: $e'), backgroundColor: Colors.red),
        );
      }
    } finally {
      if (mounted) setState(() => _isUploadingImage = false);
    }
  }

  Future<void> _clearChat() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: const Row(
          children: [
            Icon(Icons.delete_sweep_rounded, color: Colors.red),
            SizedBox(width: 8),
            Text('Clear Chat History?'),
          ],
        ),
        content: const Text('Are you sure you want to clear all messages in this conversation? This cannot be undone.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red, foregroundColor: Colors.white),
            child: const Text('Clear Chat'),
          ),
        ],
      ),
    );

    if (confirm == true) {
      try {
        await _supabase.from('messages').delete().eq('conversation_id', widget.conversationId);
        setState(() => _messages.clear());
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Chat history cleared.')),
          );
        }
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Failed to clear: $e'), backgroundColor: Colors.red),
          );
        }
      }
    }
  }

  Future<void> _deleteSingleMessage(String msgId) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Message?'),
        content: const Text('Do you want to delete this message?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red, foregroundColor: Colors.white),
            child: const Text('Delete'),
          ),
        ],
      ),
    );

    if (confirm == true) {
      try {
        await _supabase.from('messages').delete().eq('id', msgId);
      } catch (_) {}
    }
  }

  bool _requestingCall = false;

  Future<void> _initiateCall(bool isVideo) async {
    if (_requestingCall) return;
    final myId = _supabase.auth.currentUser?.id;
    if (myId == null || widget.otherUserId == null) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Unable to identify the other user. Reopen this conversation and try again.')));
      return;
    }

    if (ActiveCallManager.session.value != null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('You are already in a call.')));
      return;
    }
    _requestingCall = true;
    MediaStream? media;
    try {
      media = await openCallMedia(isVideo);
      if (!mounted || ActiveCallManager.session.value != null) return;
      final callRes = await _supabase.from('calls').insert({
        'caller_id': myId,
        'receiver_id': widget.otherUserId,
        'conversation_id': widget.conversationId,
        'call_type': isVideo ? 'video' : 'audio',
        'status': 'ringing',
      }).select('id').single();

      final id = callRes['id'].toString();
      if (ActiveCallManager.start(CallSession(
        id: id, name: widget.otherUserName,
        photo: widget.otherUserPhoto, isVideo: isVideo, isCaller: true,
        media: media,
      ))) {
        media = null;
      } else {
        await _supabase.from('calls').update({'status': 'ended'})
            .eq('id', id).eq('status', 'ringing');
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(media == null
            ? callPermissionMessage(isVideo)
            : const SnackBar(content: Text('Could not start the call. Please try again.')));
      }
    } finally {
      _requestingCall = false;
      if (media != null) await releaseCallMedia(media);
    }
  }

  void _showFullScreenImage(String imageUrl) {
    showDialog(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.all(12),
        child: Stack(
          alignment: Alignment.center,
          children: [
            InteractiveViewer(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(16),
                child: Image.network(imageUrl, fit: BoxFit.contain),
              ),
            ),
            Positioned(
              top: 10,
              right: 10,
              child: CircleAvatar(
                backgroundColor: Colors.black54,
                child: IconButton(
                  icon: const Icon(Icons.close, color: Colors.white),
                  onPressed: () => Navigator.pop(ctx),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  void dispose() {
    _stopTyping();
    _remoteTypingTimeout?.cancel();
    _typingChannel?.unsubscribe();
    _subscription?.unsubscribe();
    _reactionsChannel?.unsubscribe();
    _profileSubscription?.unsubscribe();
    _themeChannel?.unsubscribe();
    _recordTimer?.cancel();
    _recordStream?.cancel();
    _recorder.stop();
    _recorder.dispose();
    _player.dispose();
    _searchDebounce?.cancel();
    _searchController.dispose();
    _presenceRefreshTimer?.cancel();
    _composerFocus.dispose();
    _messageController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final myId = _supabase.auth.currentUser?.id;
    final unread = {
      for (final message in _messages)
        if (message['sender_id'] != myId && message['read_at'] == null)
          message['id'].toString(),
    };
    _unreadMessageKeys.removeWhere((id, _) => !unread.contains(id));

    final visibleMessages = _messages;
    return FutureBuilder<Uint8List?>(
      key: ValueKey(_wallpaperKey),
      future: _wallpaper,
      builder: (context, snapshot) => _buildChatScaffold(
        visibleMessages, myId, snapshot.data,
      ),
    );
  }

  Widget _buildChatScaffold(
    List<Map<String, dynamic>> messages, String? myId, Uint8List? custom,
  ) {
    final wallpaper = _chatTheme.wallpaper;
    final ImageProvider? background = custom != null
        ? MemoryImage(custom)
        : wallpaper != null ? AssetImage(wallpaper) : null;
    final scaffold = Scaffold(
      resizeToAvoidBottomInset: true,
      backgroundColor: Colors.transparent,
      appBar: AppBar(
        toolbarHeight: 58,
        titleSpacing: 0,
        foregroundColor: _chatTheme.text,
        backgroundColor: background == null
            ? _chatTheme.header : _chatTheme.header.withValues(alpha: .86),
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        title: InkWell(
          onTap: () {
            if (widget.otherUserId != null) {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => UserProfileDetailScreen(
                    userId: widget.otherUserId!,
                    connectionId: widget.connectionId,
                  ),
                ),
              );
            } else {
              ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                content: Text('User profile unavailable. Reopen the chat and try again.')));
            }
          },
          child: Row(
            children: [
              ClipOval(child:SpotmateAvatar(size:34,
                photoUrl:_currentPhoto ?? widget.otherUserPhoto,
                avatarType:_currentAvatarType ?? widget.otherUserAvatarType ?? 'emoticon',
                storeLook:_currentStoreLook,
                emoticon:_currentAvatarEmoticon ?? widget.otherUserAvatarEmoticon ?? 'boy_01')),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(_currentName ?? widget.otherUserName, maxLines: 1,
                      overflow: TextOverflow.ellipsis, style: TextStyle(fontSize:16,fontWeight:FontWeight.bold,color:_chatTheme.text)),
                    Text(_otherUserTyping ? 'Typing…' : _presenceText(), style: TextStyle(fontSize:11,color:_otherUserOnline ? Colors.green : _chatTheme.secondaryText,fontWeight:FontWeight.w600)),
                  ],
                ),
              ),
            ],
          ),
        ),
        actions: [
          IconButton(
            icon: Icon(Icons.call_rounded,color:_chatTheme.accent),
            tooltip: 'Audio Call',
            onPressed: () => _initiateCall(false),
          ),
          IconButton(
            icon: Icon(Icons.videocam_rounded,color:_chatTheme.accent),
            tooltip: 'Video Call',
            onPressed: () => _initiateCall(true),
          ),
          PopupMenuButton<String>(
            icon: Icon(Icons.more_vert_rounded,color:_chatTheme.text),
            onSelected: (val) {
              switch(val) {
                case 'profile': _openProfile(); break;
                case 'calls': _showCallHistory(); break;
                case 'search':
                  setState(() => _searching = !_searching);
                  if (!_searching) {
                    _searchController.clear();
                    _updateSearch('');
                  }
                  break;
                case 'theme': _chooseTheme(); break;
                case 'wallpaper': _pickWallpaper(); break;
                case 'media': _showSharedMedia(); break;
                case 'refresh': _loadContact(); _fetchMessages(); break;
                case 'clear': _clearChat(); break;
              }
            },
            itemBuilder: (ctx) => [
              const PopupMenuItem(value:'calls',child:ListTile(
                dense:true,leading:Icon(Icons.history),title:Text('Call history'))),
              const PopupMenuItem(value:'profile',child:ListTile(
                dense:true,leading:Icon(Icons.person_outline),title:Text('View contact'))),
              PopupMenuItem(value: 'theme', enabled: !_savingTheme, child: const ListTile(
                dense: true, leading: Icon(Icons.palette_outlined), title: Text('Themes'))),
              const PopupMenuItem(value: 'wallpaper', child: ListTile(
                dense: true, leading: Icon(Icons.wallpaper_outlined), title: Text('Wallpaper'))),
              const PopupMenuItem(value:'search',child:ListTile(
                dense:true,leading:Icon(Icons.search),title:Text('Search chat'))),
              const PopupMenuItem(value:'media',child:ListTile(
                dense:true,leading:Icon(Icons.photo_library_outlined),title:Text('Media, files and voice notes'))),
              const PopupMenuItem(value:'refresh',child:ListTile(
                dense:true,leading:Icon(Icons.refresh),title:Text('Refresh chat'))),
              const PopupMenuItem(
                value: 'clear',
                child: Row(
                  children: [
                    Icon(Icons.delete_sweep_outlined, color: Colors.red, size: 20),
                    SizedBox(width: 8),
                    Text('Clear Chat History', style: TextStyle(color: Colors.red)),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
      body: _buildConversation(messages, myId),
    );
    if (background != null) {
      return DecoratedBox(
        decoration: BoxDecoration(
          color: _chatTheme.background,
          image: DecorationImage(image: background, fit: BoxFit.cover),
        ),
        child: scaffold,
      );
    }
    if (_chatTheme.key == SpotmateChatTheme.defaultTheme.key) {
      return ChatSpaceBackdrop(child: scaffold);
    }
    return ColoredBox(color: _chatTheme.background, child: scaffold);
  }

  Widget _buildConversation(List<Map<String, dynamic>> visibleMessages, String? myId) {
    return Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: Column(
        children: [
          if (widget.otherUserId case final peerId?)
            PrivateChatLobby(
              key: ValueKey(peerId),
              peerId: peerId,
              peerName: widget.otherUserName,
              peerAvatar: SpotmateAvatar(
                size: 30,
                photoUrl: _currentPhoto ?? widget.otherUserPhoto,
                avatarType: _currentAvatarType ?? widget.otherUserAvatarType ?? 'emoticon',
                storeLook: _currentStoreLook,
                emoticon: _currentAvatarEmoticon ?? widget.otherUserAvatarEmoticon ?? 'boy_01',
              ),
              expanded: _showGameLobby,
              onToggle: () => setState(() => _showGameLobby = !_showGameLobby),
            ),
          if (_searching) Padding(padding:const EdgeInsets.all(8),
            child:TextField(controller:_searchController,
              onChanged: _updateSearch,
              decoration:InputDecoration(hintText:'Search messages',
                prefixIcon:const Icon(Icons.search),
                suffixIcon:IconButton(icon:const Icon(Icons.close),onPressed:(){
                  _searchController.clear();
                  setState(() => _searching = false);
                  _updateSearch('');
                })))),
          if (_isUploadingImage)
            const LinearProgressIndicator(color: Color(0xFF6C63FF), minHeight: 3),

          Expanded(
            child: _search.isNotEmpty
                ? FutureBuilder<List<Map<String, dynamic>>>(
                    future: _searchResults,
                    builder: (context, snapshot) {
                      if (snapshot.hasError) {
                        return const Center(child: Text('Could not search messages.'));
                      }
                      final results = snapshot.data;
                      if (results == null) {
                        return const Center(child: CircularProgressIndicator());
                      }
                      if (results.isEmpty) {
                        return const Center(child: Text('No matching messages.'));
                      }
                      return ListView.builder(
                        itemCount: results.length,
                        itemBuilder: (context, index) {
                          final message = results[index];
                          final path = message['attachment_path'] ?? message['image_url'];
                          return ListTile(
                            title: Text(message['attachment_name']?.toString() ??
                                message['message']?.toString() ?? 'Photo'),
                            subtitle: Text(message['created_at']?.toString() ?? ''),
                            onTap: path == null ? null : () => _openAttachment(
                              path.toString(),
                              voice: message['attachment_type'] == 'voice',
                              id: message['id'].toString(),
                            ),
                          );
                        },
                      );
                    },
                  )
                : _isLoading
                ? const Center(child: CircularProgressIndicator())
                : visibleMessages.isEmpty && !_hasOlderMessages
                    ? Center(
                        child: Container(
                          margin: const EdgeInsets.all(16),
                          padding: const EdgeInsets.all(20),
                          decoration: BoxDecoration(
                            color: _chatTheme.incoming,
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                padding: const EdgeInsets.all(16),
                                decoration: BoxDecoration(color: const Color(0xFF6C63FF).withOpacity(0.1), shape: BoxShape.circle),
                                child: const Icon(Icons.favorite_rounded, size: 40, color: Color(0xFF6C63FF)),
                              ),
                              const SizedBox(height: 12),
                              Text('You matched with ${widget.otherUserName}!', textAlign: TextAlign.center, style: TextStyle(color: _chatTheme.text, fontWeight: FontWeight.bold, fontSize: 16)),
                              const SizedBox(height: 4),
                              Text('Say hi or share a photo to start talking.', textAlign: TextAlign.center, style: TextStyle(color: _chatTheme.secondaryText, fontSize: 13)),
                            ],
                          ),
                        ),
                      )
                    : ListView.builder(
                        controller: _scrollController,
                        // Anchor the latest message above the composer as its viewport shrinks.
                        reverse: true,
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                        itemCount: visibleMessages.length + (_hasOlderMessages ? 1 : 0),
                        findChildIndexCallback: (key) {
                          if (key is! ValueKey<String>) return null;
                          final index = visibleMessages.indexWhere(
                            (message) => message['id'].toString() == key.value,
                          );
                          return index < 0 ? null : visibleMessages.length - 1 - index;
                        },
                        itemBuilder: (context, index) {
                          if (index == visibleMessages.length) {
                            return Center(child: TextButton(
                              onPressed: _readingMessagePage
                                  ? null : () => _fetchMessages(older: true),
                              child: Text(_readingMessagePage
                                  ? 'Loading older messages…' : 'Load older messages'),
                            ));
                          }
                          final msg = visibleMessages[visibleMessages.length - 1 - index];
                          final isMe = msg['sender_id'] == myId;
                          final messageId = msg['id'].toString();
                          final reactions = <String, int>{};
                          for (final entry in _reactions.where((r) => r['message_id'] == messageId)) {
                            final reaction = entry['reaction'] as String;
                            reactions.update(reaction, (count) => count + 1, ifAbsent: () => 1);
                          }
                          final isRead = msg['read_at'] != null;
                          final imageUrl = msg['image_url'] as String?;
                          final text = msg['message']?.toString() ?? '';
                          final mediaCard=sharedMediaCard(context,text);
                          final time = DateTime.tryParse(msg['created_at'] ?? '')?.toLocal();
                          final formattedTime = time != null ? DateFormat('hh:mm a').format(time) : '';

                          final unreadKey = !isMe && !isRead
                              ? _unreadMessageKeys.putIfAbsent(messageId, () => GlobalKey())
                              : null;
                          if (unreadKey != null) _checkVisibleMessages();
                          return Align(
                            key: ValueKey(messageId),
                            alignment: isMe ? Alignment.centerRight : Alignment.centerLeft,
                            child: Column(
                              key: unreadKey,
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: isMe ? CrossAxisAlignment.end : CrossAxisAlignment.start,
                              children: [
                              MouseRegion(
                              onEnter: (_) => setState(() => _hoveredMessageId = messageId),
                              onExit: (_) {
                                if (_hoveredMessageId == messageId && mounted) {
                                  setState(() => _hoveredMessageId = null);
                                }
                              },
                              child: HorizontalSwipeAction(
                                onSwipe: msg.containsKey('reply_to')
                                    ? () => _selectReply(msg)
                                    : null,
                                child: GestureDetector(
                              onSecondaryTap: () => _showMessageOptions(msg),
                              onLongPress: () => _showMessageOptions(msg),
                              child: Container(
                                margin: const EdgeInsets.only(bottom: 8),
                                constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width < 640
                                    ? MediaQuery.sizeOf(context).width * .78 : 520),
                                decoration: BoxDecoration(
                                  color: isMe ? _chatTheme.outgoing : _chatTheme.incoming,
                                  borderRadius: BorderRadius.circular(20),
                                  boxShadow: [
                                    BoxShadow(color: Colors.black.withOpacity(0.04), blurRadius: 4, offset: const Offset(0, 2)),
                                  ],
                                ),
                                child: Padding(
                                  padding: const EdgeInsets.all(8.0),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.end,
                                    children: [
                                      if (msg['reply_to'] != null)
                                        _quotedMessage(_findMessage(msg['reply_to'])),
                                      if (imageUrl != null && imageUrl.isNotEmpty) ...[
                                        FutureBuilder<String>(
                                          future: _getChatImageUrl(imageUrl),
                                          builder: (context, snapshot) {
                                            if (snapshot.hasError) {
                                              return const Text('Image unavailable');
                                            }
                                            if (!snapshot.hasData) {
                                              return const SizedBox(
                                                height: 140,
                                                child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
                                              );
                                            }
                                            final signedUrl = snapshot.data!;
                                            return GestureDetector(
                                              onTap: () => _showFullScreenImage(signedUrl),
                                              child: ClipRRect(
                                                borderRadius: BorderRadius.circular(14),
                                                child: Image.network(signedUrl, fit: BoxFit.cover),
                                              ),
                                            );
                                          },
                                        ),
                                        const SizedBox(height: 6),
                                      ],

                                      if (msg['attachment_path'] != null && msg['attachment_type'] == 'voice')
                                        VoiceNotePlayback(
                                          player: _player,
                                          active: _playingMessage == messageId,
                                          color: isMe ? _chatTheme.outgoingText : _chatTheme.accent,
                                          onPlay: () => _openAttachment(
                                            msg['attachment_path'].toString(), voice: true, id: messageId),
                                        )
                                      else if (msg['attachment_path'] != null)
                                        InkWell(
                                          onTap:()=>_openAttachment(
                                            msg['attachment_path'].toString(),
                                            voice:msg['attachment_type']=='voice',
                                            id:msg['id'].toString()),
                                          child: Padding(padding:const EdgeInsets.all(5),
                                            child:Row(mainAxisSize:MainAxisSize.min,children:[
                                              Icon(Icons.insert_drive_file,
                                                color:isMe?_chatTheme.outgoingText:_chatTheme.accent),
                                              const SizedBox(width:7),
                                              Flexible(child:Text(
                                                msg['attachment_name']?.toString() ?? 'Attachment',
                                                overflow:TextOverflow.ellipsis,
                                                style:TextStyle(color:isMe?_chatTheme.outgoingText:_chatTheme.text))),
                                            ]))),
                                      if(mediaCard!=null) mediaCard else if (text.isNotEmpty && text != '📷 Photo' &&
                                          msg['attachment_path'] == null)
                                        Padding(
                                          padding: const EdgeInsets.symmetric(horizontal: 4.0),
                                          child: Text(
                                            text,
                                            style: TextStyle(
                                              color: isMe ? _chatTheme.outgoingText : _chatTheme.text,
                                              fontSize: 15,
                                              height: 1.3,
                                            ),
                                          ),
                                        ),

                                      if (reactions.isNotEmpty)
                                        Wrap(spacing: 4, children: [
                                          for (final entry in reactions.entries)
                                            ActionChip(
                                              label: Text('${entry.key} ${entry.value}'),
                                              onPressed: () => _pickReaction(messageId),
                                            ),
                                        ]),
                                      const SizedBox(height: 3),
                                      Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Text(
                                            formattedTime,
                                            style: TextStyle(
                                              color: isMe ? _chatTheme.outgoingText.withOpacity(.72) : _chatTheme.secondaryText,
                                              fontSize: 10,
                                            ),
                                          ),
                                          if (_hoveredMessageId == messageId)
                                          IconButton(
                                            tooltip: 'React to message',
                                            visualDensity: VisualDensity.compact,
                                            constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
                                            padding: EdgeInsets.zero,
                                            icon: Icon(Icons.add_reaction_outlined, size: 16,
                                              color: isMe ? _chatTheme.outgoingText : _chatTheme.secondaryText),
                                            onPressed: () => _pickReaction(messageId),
                                          ),
                                          if (isMe && !isRead) ...[
                                            const SizedBox(width: 5),
                                            Tooltip(
                                              message: 'Sent · not seen yet',
                                              child: Icon(Icons.check_rounded, size: 15,
                                                color: _chatTheme.outgoingText.withOpacity(.72)),
                                            ),
                                          ],
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                              ),
                            ),
                            ),
                              if (isMe && isRead)
                                Padding(
                                  padding: const EdgeInsets.only(right: 5, bottom: 7),
                                  child: Tooltip(
                                    message: 'Seen by recipient',
                                    child: Icon(Icons.visibility_outlined, size: 14,
                                      color: _chatTheme.secondaryText, semanticLabel: 'Message seen'),
                                  ),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
          ),

          if (_replyTarget != null)
            Row(children: [
              Expanded(child: _quotedMessage(_replyTarget)),
              IconButton(
                tooltip: 'Cancel reply',
                icon: const Icon(Icons.close),
                onPressed: () => setState(() => _replyTarget = null),
              ),
            ]),
          if (_recording) VoiceNoteRecording(
            onDiscard: () => _finishVoiceNote(cancel: true),
            onSend: _finishVoiceNote,
          ),
          SafeArea(
            top: false,
            minimum: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
              decoration: BoxDecoration(
                color: _chatTheme.composer,
                borderRadius: BorderRadius.circular(32),
                border: Border.all(color: _chatTheme.accent.withOpacity(.14)),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x0F000000),
                    blurRadius: 20,
                    offset: Offset(0, 6),
                  ),
                ],
              ),
              child: Row(
                children: [
                  PopupMenuButton<String>(
                    tooltip: 'Add a photo or file',
                    enabled: !_isUploadingImage,
                    icon: Icon(Icons.add_rounded, color: _chatTheme.accent),
                    style: IconButton.styleFrom(
                      backgroundColor: _chatTheme.accent.withOpacity(.10),
                      shape: const CircleBorder(),
                    ),
                    onSelected: (choice) {
                      if (choice == 'photo') {
                        _pickAndSendPhoto();
                      } else {
                        _pickAttachment();
                      }
                    },
                    itemBuilder: (_) => const [
                      PopupMenuItem(value: 'photo', child: Text('Add photo')),
                      PopupMenuItem(value: 'file', child: Text('Attach file (under 1 MB)')),
                    ],
                  ),

                  Expanded(
                    child: TextField(
                      controller: _messageController,
                      focusNode: _composerFocus,
                      onChanged: _onTypingChanged,
                      contentInsertionConfiguration: ContentInsertionConfiguration(
                        allowedMimeTypes: chatImageExtensions.keys.toList(growable: false),
                        onContentInserted: (content) {
                          final data = content.data;
                          if (data != null) {
                            _sendKeyboardImage(() async => data, content.mimeType, 'Image');
                          }
                        },
                      ),
                      maxLines: 5,
                      minLines: 1,
                      textInputAction: TextInputAction.newline,
                      textCapitalization: TextCapitalization.sentences,
                      style:TextStyle(color:_chatTheme.text),
                      decoration: InputDecoration(
                        hintText: 'Message ${widget.otherUserName}…',
                        hintStyle: TextStyle(color: _chatTheme.secondaryText),
                        filled: false,
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 10,
                        ),
                      ),
                    ),
                  ),

                  IconButton(
                    icon: Icon(
                      Icons.emoji_emotions_outlined,
                      color: _chatTheme.accent,
                    ),
                    onLongPress: _pickPack,
                    onPressed: _showRichKeyboard,
                  ),

                  if (widget.otherUserId != null)
                    IconButton(
                      tooltip: 'Chat games',
                      icon: Icon(Icons.sports_esports_outlined, color: _chatTheme.accent),
                      onPressed: () {
                        _composerFocus.unfocus();
                        setState(() => _showGameLobby = !_showGameLobby);
                      },
                    ),

                  ValueListenableBuilder<TextEditingValue>(
                    valueListenable: _messageController,
                    builder: (context, value, _) {
                      final canSend = !_recording && value.text.trim().isNotEmpty;
                      return VoiceNoteGesture(
                        enabled: !canSend && !_recording && !_isUploadingImage,
                        onStart: _startVoiceNote,
                        onFinish: _finishVoiceNote,
                        child: AnimatedSwitcher(
                        duration: const Duration(milliseconds: 180),
                        transitionBuilder: (child, animation) => ScaleTransition(
                          scale: animation,
                          child: FadeTransition(opacity: animation, child: child),
                        ),
                        child: IconButton.filled(
                          key: ValueKey(_recording ? 'recording' : canSend ? 'send' : 'mic'),
                          tooltip: _recording
                              ? 'Send voice note'
                              : canSend ? 'Send message' : 'Record voice note',
                          style: IconButton.styleFrom(
                            backgroundColor: _chatTheme.accent,
                            foregroundColor: _chatTheme.background,
                          ),
                          onPressed: _recording
                              ? _finishVoiceNote
                              : canSend ? () => _sendMessage() : _startVoiceNote,
                          icon: Icon(_recording
                              ? Icons.stop_circle_outlined
                              : canSend ? Icons.send_rounded : Icons.mic_none_rounded),
                        ),
                        ),
                      );
                    },
                  ),
                ],
              ),
            ),
          ),
        ],
          ),
        ),
      );
  }
}







class _CallHistorySheet extends StatefulWidget {
  const _CallHistorySheet({required this.conversationId});

  final String conversationId;

  @override
  State<_CallHistorySheet> createState() => _CallHistorySheetState();
}

class _CallHistorySheetState extends State<_CallHistorySheet> {
  static const _pageSize = 30;
  final _client = Supabase.instance.client;
  final _calls = <Map<String, dynamic>>[];
  bool _loading = false;
  bool _hasMore = true;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (_loading) return;
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      final rows = await _client.from('calls')
          .select('id,caller_id,call_type,status,created_at,answered_at,ended_at,end_reason')
          .eq('conversation_id', widget.conversationId)
          .order('created_at', ascending: false)
          .order('id', ascending: false)
          .range(_calls.length, _calls.length + _pageSize - 1);
      if (mounted) setState(() {
        _calls.addAll(rows);
        _hasMore = rows.length == _pageSize;
      });
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = _client.auth.currentUser?.id;
    return SafeArea(
      child: FractionallySizedBox(
        heightFactor: .65,
        child: Column(children: [
          Text('Call history', style: Theme.of(context).textTheme.titleLarge),
          Expanded(child: ListView.builder(
            itemCount: _calls.length + 1,
            itemBuilder: (context, index) {
              if (index == _calls.length) {
                if (_loading) return const Center(child: CircularProgressIndicator());
                if (_failed || _hasMore) return TextButton(
                  onPressed: _load,
                  child: Text(_failed ? 'Retry loading calls' : 'Load older calls'),
                );
                return _calls.isEmpty
                    ? const Center(child: Text('No calls yet'))
                    : const SizedBox.shrink();
              }
              final call = _calls[index];
              final video = call['call_type'] == 'video';
              final outgoing = call['caller_id'] == user;
              final created = DateTime.tryParse(call['created_at'] as String)?.toLocal();
              final answered = DateTime.tryParse(call['answered_at']?.toString() ?? '');
              final ended = DateTime.tryParse(call['ended_at']?.toString() ?? '');
              final duration = answered != null && ended != null
                  ? ended.difference(answered) : null;
              final outcome = switch (call['end_reason'] ?? call['status']) {
                'missed' => 'Missed',
                'cancelled' => 'Cancelled',
                'failed' => 'Connection failed',
                'completed' => 'Completed',
                'declined' => 'Declined',
                'ringing' => created != null &&
                    DateTime.now().difference(created).inSeconds >= 30
                    ? 'Outcome unavailable' : 'Ringing',
                'accepted' => 'Accepted',
                _ => 'Ended',
              };
              final timestamp = created == null ? '' : DateFormat.yMMMd().add_jm().format(created);
              final elapsed = duration == null || duration.isNegative ? '' :
                  ' · ${duration.inMinutes}m ${duration.inSeconds % 60}s';
              return ListTile(
                leading: Icon(video ? Icons.videocam_outlined : Icons.call_outlined),
                title: Text('${outgoing ? 'Outgoing' : 'Incoming'} ${video ? 'video' : 'audio'} call'),
                subtitle: Text('$outcome · $timestamp$elapsed'),
              );
            },
          )),
        ]),
      ),
    );
  }
}
