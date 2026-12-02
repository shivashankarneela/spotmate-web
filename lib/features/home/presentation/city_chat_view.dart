import '../../../core/widgets/orbyx_app_appearance.dart';
import '../../../core/widgets/orbyx_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../chat/presentation/room_presence.dart';
import '../../../core/optional_column.dart';
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../chat/presentation/hotspot_public_chat_screen.dart';
import '../../hotspots/presentation/create_community_hotspot_screen.dart';
import '../../profile/presentation/user_profile_detail_screen.dart';
import '../../../core/widgets/spotmate_avatar.dart';
import '../../../core/widgets/orbyx_cosmic_background.dart';
import '../../../core/widgets/orbyx_india_night_map.dart';

class CityChatView extends StatefulWidget {
  const CityChatView({super.key, this.onCityChanged});
  final ValueChanged<String>? onCityChanged;

  @override
  State<CityChatView> createState() => _CityChatViewState();
}

class _CityChatViewState extends State<CityChatView> {
  final _client = Supabase.instance.client;
  List<Map<String, dynamic>> _cities = [];
  Map<String, dynamic>? _city;
  Map<String, dynamic>? _room;
  bool _loading = true;
  bool _searchOpen = false;
  String _cityQuery = '';
  bool _showMap = false;
  String? _localCityName;
  List<String> _recentRoomIds = [];
  List<Map<String, dynamic>> _discoveryRooms = [];
  bool _discoveryLoading = true;

  String? get _recentRoomsKey {
    final userId = _client.auth.currentUser?.id;
    return userId == null ? null : 'orbyx_recent_city_rooms_$userId';
  }

  Future<void> _loadDiscovery() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final key = _recentRoomsKey;
      if (!mounted) return;
      setState(() {
        _localCityName = _client.auth.currentUser?.userMetadata?['orbit_city']
            ?.toString() ?? prefs.getString('orbyx_orbit_city');
        if (key != null) _recentRoomIds = prefs.getStringList(key) ?? [];
      });
    } catch (_) {
      // Local preferences are optional.
    }
    await _refreshDiscoveryRooms();
  }

  Future<void> _refreshDiscoveryRooms() async {
    try {
      final rows = await _client.rpc('orbyx_city_room_discovery');
      if (mounted) setState(() {
        _discoveryRooms = List<Map<String, dynamic>>.from(rows as List);
      });
    } catch (_) {
      // The existing city map and room list remain usable independently.
    } finally {
      if (mounted) setState(() => _discoveryLoading = false);
    }
  }

  Future<void> _rememberRecentRoom(String roomId) async {
    final key = _recentRoomsKey;
    if (key == null || !mounted) return;
    final recent = [roomId, ..._recentRoomIds.where((id) => id != roomId)]
        .take(5).toList();
    setState(() => _recentRoomIds = recent);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(key, recent);
    } catch (_) {
      // Recent rooms remain available for this session.
    }
  }

  void _joinDiscoveredRoom(Map<String, dynamic> room) {
    final city = _cities.where((city) => city['id'] == room['city_id']).firstOrNull;
    if (city != null) unawaited(_enter(city));
  }

  Widget _discoverySection(String title, List<Map<String, dynamic>> rooms,
      String emptyMessage, {bool local = false}) {
    return OrbyxGlassPanel(
      padding: const EdgeInsets.all(14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(title, style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 6),
        if (rooms.isEmpty) Text(emptyMessage,
          style: const TextStyle(color: OrbyxPalette.muted)),
        for (final room in rooms) _discoveryTile(room, local: local),
      ]),
    );
  }

  Widget _discoveryTile(Map<String, dynamic> room, {required bool local}) {
    final cityName = room['city_name']?.toString() ?? '';
    final image = switch (cityName.toLowerCase()) {
      'hyderabad' => 'assets/wallpapers/chat/hyderabad_chat_16x9.jpg',
      'warangal' => 'assets/wallpapers/chat/warangal_chat_16x9.jpg',
      _ => null,
    };
    final active = (room['active_people'] as num?)?.toInt() ?? 0;
    final game = room['game_running'] == true;
    final canJoin = !_loading && _cities.any((city) => city['id'] == room['city_id']);
    final showJoinLabel = local && MediaQuery.sizeOf(context).width >= 420;
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: image == null
          ? const Icon(Icons.forum_outlined, color: OrbyxPalette.accent)
          : ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: Image.asset(image, width: 52, height: 44,
                cacheWidth: 104, fit: BoxFit.cover,
                excludeFromSemantics: true),
            ),
      title: Text(room['name'].toString(),
        style: const TextStyle(fontWeight: FontWeight.w700)),
      subtitle: Text([
        '$cityName, ${room['state']}',
        if (active > 0) '$active active',
        if (game) 'Game running',
      ].join(' · ')),
      trailing: showJoinLabel ? FilledButton(
        onPressed: canJoin ? () => _joinDiscoveredRoom(room) : null,
        child: const Text('Join room'),
      ) : const Icon(Icons.chevron_right),
      onTap: canJoin ? () => _joinDiscoveredRoom(room) : null,
    );
  }

  Map<String, dynamic>? _destination;
  Future<List<Map<String, dynamic>>>? _destinationRooms;

  void _selectDestination(Map<String, dynamic> city) {
    setState(() {
      _destination = city;
      _destinationRooms = _client.from('hotspots').select('id,name,is_city_chat')
        .eq('city_id', city['id']).order('is_city_chat', ascending: false).limit(3);
    });
  }
  Future<void> _openDestinationRoom(Map<String, dynamic> room) async {
    final id = room['id']?.toString();
    if (id == null) return;
    if (room['is_city_chat'] == true && _destination != null) {
      await _enter(_destination!);
      return;
    }
    try {
      await _client.rpc('join_hotspot_room', params: {'p_hotspot_id': id});
      if (!mounted) return;
      await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) =>
        HotspotPublicChatScreen(hotspotId: id, hotspotName: room['name'].toString())));
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('Could not join the selected room.')));
    }
  }
  String? _error;
  Future<void> _joinQueue = Future.value();
  int _request = 0;

  @override
  void initState() {
    super.initState();
    _loadCities();
    unawaited(_loadDiscovery());
  }

  Future<void> _loadCities() async {
    try {
      final cities = await _client.from('cities')
          .select('id,name,state').eq('is_active', true).order('name');
      if (!mounted) return;
      setState(() {
        _cities = cities;
        _loading = false;
        _error = null;
      });
      if (cities.isNotEmpty) {
        _selectDestination(cities.where((city) => city['name'] == 'Hyderabad').firstOrNull ?? cities.first);
      }
    } catch (_) {
      if (mounted) setState(() {
        _loading = false;
        _error = 'Could not load regions. Try again.';
      });
    }
  }

  Future<void> _rememberOrbit(Map<String, dynamic> city) async {
    try {
      final preferences = await SharedPreferences.getInstance();
      await preferences.setString('orbyx_orbit_city', city['name'].toString());
      await preferences.setString('orbyx_orbit_state', city['state'].toString());
    } catch (_) {
      // Local preference storage may be unavailable in private browsing.
    }
  }

  Future<void> _enter(Map<String, dynamic> city) {
    final request = ++_request;
    setState(() {
      _city = city;
      widget.onCityChanged?.call(city['name'].toString());
      _room = null;
      _loading = true;
      _error = null;
    });
    _joinQueue = _joinQueue.then((_) async {
      if (!mounted || request != _request) return;
      try {
        final room = await _client.from('hotspots').select('id,name')
            .eq('city_id', city['id']).eq('is_city_chat', true).maybeSingle();
        if (!mounted || request != _request) return;
        if (room == null) throw StateError('No city chat available');
        await _client.rpc('join_hotspot_room', params: {'p_hotspot_id': room['id']});
        if (mounted && request == _request) {
          setState(() {
            _room = room;
            _loading = false;
          });
          unawaited(_rememberOrbit(city));
          unawaited(_rememberRecentRoom(room['id'].toString()));
        }
      } catch (_) {
        if (mounted && request == _request) setState(() {
          _loading = false;
          _error = 'Could not enter this city chat. Try again.';
        });
      }
    });
    return _joinQueue;
  }

  Future<void> _pickRegion() async {
    final states = _cities.map((city) => city['state']?.toString() ?? '')
        .where((state) => state.isNotEmpty).toSet().toList()..sort();
    String? state = _city?['state'] as String?;
    final picked = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheet) => StatefulBuilder(builder: (context, update) => SafeArea(
        child: FractionallySizedBox(heightFactor: .65, child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text('Choose a region', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 14),
            DropdownButtonFormField<String>(
              initialValue: state,
              decoration: const InputDecoration(labelText: 'State'),
              items: [for (final name in states)
                DropdownMenuItem(value: name, child: Text(name))],
              onChanged: (value) => update(() => state = value),
            ),
            if (state != null) ...[
              const SizedBox(height: 8),
              for (final city in _cities.where((city) => city['state'] == state))
                ListTile(title: Text(city['name'].toString()),
                  onTap: () => Navigator.pop(sheet, city)),
            ],
          ],
        )),
      )),
    );
    if (!mounted || picked == null || picked['id'] == _city?['id']) return;
    final oldRoom = _room?['id'];
    if (oldRoom != null) {
      try {
        await _client.rpc('city_visit', params: {'p_room': oldRoom, 'p_action': 'leave'});
        RoomPresence.leave(oldRoom as String);
      } catch (_) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not switch rooms. Please retry.')));
        return;
      }
    }
    if (mounted) await _enter(picked);
  }

  Future<void> _openSearch() async {
    if (_searchOpen) return;
    final city = _city;
    setState(() => _searchOpen = true);
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => _ExploreSearch(city: city)));
    if (!mounted) return;
    setState(() => _searchOpen = false);
  }

  @override
  Widget build(BuildContext context) {
    final region = _city == null ? 'Select region' : "${_city!['state']} / ${_city!['name']}";
    final room = _room;
    if (room != null) {
      return HotspotPublicChatScreen(
        key: ValueKey(room['id']),
        hotspotId: room['id'] as String,
        hotspotName: room['name'].toString(),
        cityRegion: region,
        onPickRegion: _pickRegion,
        onSearch: _openSearch,
      );
    }
    final destination = _destination;
    final query = _cityQuery.trim().toLowerCase();
    final matches = _cities.where((city) =>
      '${city['name']} ${city['state']}'.toLowerCase().contains(query)).toList();
    return OrbyxThemeWallpaper(child: Scaffold(
      backgroundColor: Colors.transparent,
      body: SafeArea(child: LayoutBuilder(builder: (context, box) {
        final wide = box.maxWidth >= 780;
        final mapHeight = wide
            ? (box.maxHeight - 182).clamp(330.0, 640.0).toDouble()
            : (box.maxWidth * 1.06).clamp(280.0, 520.0).toDouble();
        final map = OrbyxIndiaNightMap(cities: _cities, selected: destination, onSelect: _selectDestination);
        final byId = {for (final room in _discoveryRooms) room['id'].toString(): room};
        final local = _discoveryRooms.where((room) =>
          room['city_name'] == (_localCityName ?? destination?['name'])).take(1).toList();
        final recent = [for (final id in _recentRoomIds)
          if (byId[id] case final room?) room].take(3).toList();
        final active = _discoveryRooms.where((room) =>
          (room['active_people'] as num? ?? 0) > 0 || room['game_running'] == true).toList()
          ..sort((a, b) => (b['active_people'] as num? ?? 0)
            .compareTo(a['active_people'] as num? ?? 0));
        final roomMatches = query.isEmpty ? <Map<String, dynamic>>[] :
          _discoveryRooms.where((room) => room['name'].toString().toLowerCase()
            .contains(query)).take(6).toList();
        final details = OrbyxGlassPanel(highlight: true,
          padding: const EdgeInsets.all(18),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(destination == null ? 'Choose a city' : '${destination['name']} · ${destination['state']}',
              style: const TextStyle(color: OrbyxPalette.accent, fontSize: 24, fontWeight: FontWeight.bold)),
            const SizedBox(height: 12),
            if (destination != null) FutureBuilder<List<Map<String, dynamic>>>(
              future: _destinationRooms,
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const LinearProgressIndicator();
                }
                if (snapshot.hasError) return const Text('Rooms are temporarily unavailable.');
                return Column(children: [
                  for (final room in snapshot.data ?? <Map<String, dynamic>>[])
                    Card(color: OrbyxPalette.surface, child: ListTile(
                      leading: const Icon(Icons.forum_outlined, color: OrbyxPalette.accent),
                      title: Text(room['name'].toString(),
                        style: const TextStyle(color: OrbyxPalette.ink, fontWeight: FontWeight.w700)),
                      subtitle: Text(room['is_city_chat'] == true ? 'City chat' : 'Community room',
                        style: const TextStyle(color: OrbyxPalette.muted)),
                      trailing: const Icon(Icons.chevron_right, color: OrbyxPalette.accent),
                      onTap: () => _openDestinationRoom(room),
                    )),
                ]);
              },
            ),
            if (_error case final error?) Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(error, style: const TextStyle(color: OrbyxPalette.accent)),
            ),
            const SizedBox(height: 10),
            FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: OrbyxPalette.coral, foregroundColor: OrbyxPalette.ink,
                minimumSize: const Size.fromHeight(48)),
              onPressed: _loading ? null : destination == null ? _loadCities : () => _enter(destination),
              icon: const Icon(Icons.arrow_downward),
              label: Text(destination == null ? 'Reload cities' : 'Drop into ${destination['name']}'),
            ),
          ]),
        );
        final discovery = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (_discoveryLoading) const LinearProgressIndicator(),
          if (_discoveryRooms.isNotEmpty) ...[
            _discoverySection('Your local room', local, 'Choose a city to find its room.', local: true),
            const SizedBox(height: 12),
            _discoverySection('Recent rooms', recent, 'Rooms you visit will appear here.'),
            const SizedBox(height: 12),
            _discoverySection('Active rooms', active.take(5).toList(), 'No active rooms right now.'),
            const SizedBox(height: 12),
          ],
          details,
        ]);
        return Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 1180),
          child: ListView(padding: const EdgeInsets.fromLTRB(20, 24, 20, 24), children: [
            const Padding(padding: EdgeInsets.only(bottom: 16),
              child: Column(children: [
                Text('Explore', textAlign: TextAlign.center,
                  style: TextStyle(color: OrbyxPalette.ink, fontSize: 28,
                    fontWeight: FontWeight.w800)),
                SizedBox(height: 3),
                Text('Explore India’s cities and join live rooms',
                  style: TextStyle(color: OrbyxPalette.muted, fontSize: 13)),
              ])),
            Row(children: [
              const OrbyxBrandLogo(width: 110),
              const SizedBox(width: 12),
              Expanded(child: TextField(
                onChanged: (value) => setState(() => _cityQuery = value),
                textInputAction: TextInputAction.search,
                onSubmitted: (_) { if (matches.isNotEmpty) _selectDestination(matches.first); },
                decoration: const InputDecoration(labelText: 'Search cities and rooms', prefixIcon: Icon(Icons.search)),
              )),
            ]),
            if (query.isNotEmpty) Card(child: Column(children: [
              if (matches.isEmpty && roomMatches.isEmpty)
                const ListTile(title: Text('No matching cities or rooms')),
              for (final room in roomMatches) _discoveryTile(room, local: false),
              for (final city in matches.take(6))
                ListTile(title: Text(city['name'].toString()), subtitle: Text(city['state'].toString()),
                  selected: city == destination, onTap: () {
                    _selectDestination(city);
                    setState(() => _cityQuery = '');
                    FocusScope.of(context).unfocus();
                  }),
            ])),
            if (_loading) const LinearProgressIndicator(),
            const SizedBox(height: 16),
            if (wide) Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(flex: 3, child: SizedBox(height: mapHeight, child: map)),
              const SizedBox(width: 22),
              Expanded(flex: 2, child: discovery),
            ]) else ...[
              OutlinedButton.icon(
                onPressed: () => setState(() => _showMap = !_showMap),
                icon: const Icon(Icons.map_outlined),
                label: Text(_showMap ? 'Hide map' : 'Show map'),
              ),
              const SizedBox(height: 12),
              if (_showMap) ...[
                SizedBox(height: mapHeight, child: map),
                const SizedBox(height: 16),
              ],
              discovery,
            ],
          ]),
        ));
      })),
    ));
  }
}

class _ExploreSearch extends StatefulWidget {
  const _ExploreSearch({required this.city});

  final Map<String, dynamic>? city;

  @override
  State<_ExploreSearch> createState() => _ExploreSearchState();
}

class _ExploreSearchState extends State<_ExploreSearch> {
  final _client = Supabase.instance.client;
  List<Map<String, dynamic>> _people = [];
  List<Map<String, dynamic>> _rooms = [];
  bool _showRooms = false;
  bool _joining = false;
  bool _loading = false;
  bool _roomsLoading = true;
  bool _failed = false;
  bool _roomsFailed = false;
  String _query = '';
  Timer? _debounce;
  int _searchRequest = 0;

  @override
  void initState() {
    super.initState();
    _loadRooms();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }

  Future<void> _loadRooms() async {
    try {
      final rows = await _client.rpc('spotmate_room_directory');
      if (mounted) setState(() {
        _rooms = List<Map<String, dynamic>>.from(rows as List)
            .where((row) => row['city_id'] == widget.city?['id']).toList();
        _roomsLoading = false;
        _roomsFailed = false;
      });
    } catch (_) {
      if (mounted) setState(() {
        _roomsLoading = false;
        _roomsFailed = true;
      });
    }
  }

  void _search(String value) {
    final query = value.trim();
    final version = ++_searchRequest;
    _debounce?.cancel();
    setState(() {
      _query = query;
      _people = [];
      _loading = query.length >= 2;
      _failed = false;
    });
    if (query.length < 2) return;
    _debounce = Timer(const Duration(milliseconds: 300), () async {
      try {
        final rows = await _client.rpc('find_spotmate_people', params: {'p_query': query});
      final people = List<Map<String,dynamic>>.from(rows as List);
      final ids = people.map((p)=>p['id']).whereType<String>().toSet().toList();
      if (ids.isNotEmpty) {
        final looks = await selectOptionalColumn('profile_look',
          'id,profile_look',
          (fields) => _client.from('user_profiles').select(fields).inFilter('id',ids));
        final byId = {for (final p in looks) p['id']:p['profile_look']};
        for (final p in people) { p['profile_look'] = byId[p['id']]; }
      }
        if (mounted && version == _searchRequest) setState(() {
          _people = people;
          _loading = false;
        });
      } catch (_) {
        if (mounted && version == _searchRequest) setState(() {
          _loading = false;
          _failed = true;
        });
      }
    });
  }

  Future<void> _openRoom(Map<String, dynamic> room) async {
    if (_joining) return;
    setState(() => _joining = true);
    try {
      final id = room['id'] as String;
      await _client.rpc('join_hotspot_room', params: {'p_hotspot_id': id});
      if (!mounted) return;
      await Navigator.of(context).push(MaterialPageRoute(builder: (_) =>
        HotspotPublicChatScreen(hotspotId: id, hotspotName: room['name'].toString())));
      if (mounted) await _loadRooms();
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not enter this chat room.')));
    } finally {
      if (mounted) setState(() => _joining = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final rooms = _rooms.where((room) => (room['name']?.toString().toLowerCase() ?? '')
        .contains(_query.toLowerCase()));
    final city = widget.city;
    return Scaffold(
      appBar: AppBar(title: const Text('Search')),
      body: Center(child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 760),
        child: Column(children: [
          Padding(padding: const EdgeInsets.all(12), child: TextField(
            maxLength: 64,
            onChanged: _search,
            decoration: InputDecoration(
              hintText: _showRooms ? 'Search chat rooms' : 'Search by name or username',
              prefixIcon: const Icon(Icons.search), counterText: '',
            ),
          )),
          Wrap(spacing: 10, children: [
            ChoiceChip(label: const Text('People'), selected: !_showRooms,
              onSelected: (_) => setState(() => _showRooms = false)),
            ChoiceChip(label: const Text('Chat rooms'), selected: _showRooms,
              onSelected: (_) => setState(() => _showRooms = true)),
          ]),
          if (_showRooms ? _roomsLoading : _loading) const LinearProgressIndicator(),
          Expanded(child: ListView(padding: const EdgeInsets.all(12), children: [
            if (_showRooms) ...[
              if (_roomsFailed) TextButton(onPressed: _loadRooms, child: const Text('Could not load rooms. Retry')),
              if (city == null) const ListTile(title: Text('Choose a city in Explore to find chat rooms.')),
              if (city != null) ...[
                ListTile(
                  title: Text(city['name'].toString()),
                  trailing: OutlinedButton.icon(
                    icon: const Icon(Icons.add),
                    label: const Text('Create chat room'),
                    onPressed: _joining ? null : () async {
                      await Navigator.of(context).push(MaterialPageRoute(builder: (_) =>
                        CreateCommunityHotspotScreen(cityId: city['id'] as String)));
                      if (mounted) await _loadRooms();
                    },
                  ),
                ),
                for (final room in rooms)
                  ListTile(
                    title: Text(room['name'].toString()),
                    subtitle: Text("${room['member_count']} active members"),
                    leading: Icon(room['is_locked'] == true ? Icons.lock_outline : Icons.forum_outlined),
                    onTap: _joining || (room['is_locked'] == true && room['joined'] != true &&
                      room['owner_id'] != _client.auth.currentUser?.id) ? null : () => _openRoom(room),
                  ),
                if (!_roomsLoading && !_roomsFailed && rooms.isEmpty)
                  const ListTile(title: Text('No chat rooms found.')),
              ],
            ] else ...[
              if (_failed) TextButton(onPressed: () => _search(_query),
                child: const Text('Could not search people. Retry')),
              if (!_loading && !_failed && _query.length >= 2 && _people.isEmpty)
                const ListTile(title: Text('No people found.')),
              for (final person in _people)
                ListTile(
                  leading: SpotmateAvatar(photoUrl: person['profile_photo'] as String?,
                    avatarType: person['avatar_type']?.toString() ?? 'photo',
                    storeLook:person['profile_look'] as String?,emoticon: person['avatar_emoticon']?.toString() ?? 'boy_01'),
                  title: Text(person['name'].toString()),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) =>
                    UserProfileDetailScreen(userId: person['id'] as String))),
                ),
            ],
          ])),
        ]),
      )),
    );
  }
}

class _CityOrbitMap extends StatelessWidget {
  const _CityOrbitMap({required this.cities, required this.selected, required this.onSelect});
  final List<Map<String, dynamic>> cities;
  final Map<String, dynamic>? selected;
  final ValueChanged<Map<String, dynamic>> onSelect;

  static const points = <String, Offset>{
    'new delhi': Offset(.38,.26), 'delhi': Offset(.38,.26), 'jaipur': Offset(.29,.34),
    'mumbai': Offset(.22,.53), 'pune': Offset(.30,.59), 'hyderabad': Offset(.47,.62),
    'bengaluru': Offset(.37,.76), 'bangalore': Offset(.37,.76),
    'chennai': Offset(.49,.80), 'kochi': Offset(.31,.87), 'kolkata': Offset(.74,.45),
    'ahmedabad': Offset(.19,.41), 'lucknow': Offset(.53,.35),
    'visakhapatnam': Offset(.59,.56), 'warangal': Offset(.53,.60),
  };

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
    const ratio = 960 / 1118;
    final mapWidth = math.min(box.maxWidth, box.maxHeight * ratio);
    final mapHeight = mapWidth / ratio;
    final leftInset = (box.maxWidth - mapWidth) / 2;
    final topInset = (box.maxHeight - mapHeight) / 2;
    final pins = {
      for (final city in cities)
        if (points[city['name'].toString().toLowerCase()] case final point?) point: city,
    };
    final focus = points[selected?['name'].toString().toLowerCase()] ?? const Offset(.47,.62);
    return ClipRRect(
      borderRadius: BorderRadius.circular(24),
      child: Stack(clipBehavior: Clip.hardEdge, children: [
        const Positioned.fill(child: ColoredBox(color: OrbyxPalette.cream)),
        Positioned.fill(child: CustomPaint(
          painter: _OrbitMapPainter(focus, pins.keys.toList()))),
        // Complete India silhouette (Wikimedia Commons, CC BY-SA 3.0).
        Positioned(
          left: leftInset, top: topInset, width: mapWidth, height: mapHeight,
          child: IgnorePointer(child: Image.network(
            'https://upload.wikimedia.org/wikipedia/commons/thumb/b/b4/India_outline.svg/960px-India_outline.svg.png',
            fit: BoxFit.fill, filterQuality: FilterQuality.high,
            color: OrbyxPalette.border,
            colorBlendMode: BlendMode.srcIn,
            errorBuilder: (_, __, ___) => CustomPaint(
              painter: _IndiaFallbackPainter()),
          )),
        ),
        // City labels are taken from the live Orbyx city table.
        for (final entry in pins.entries)
          Positioned(
            left: leftInset + entry.key.dx * mapWidth - 21,
            top: topInset + entry.key.dy * mapHeight - 21,
            child: IconButton(
              tooltip: entry.value['name'].toString(),
              isSelected: entry.value == selected,
              icon: const Icon(Icons.circle, size: 11, color: OrbyxPalette.accent),
              selectedIcon: const Icon(Icons.adjust, size: 28, color: OrbyxPalette.accent),
              onPressed: () => onSelect(entry.value),
            ),
          ),
        if (selected != null)
          Positioned(
            left: (leftInset + focus.dx * mapWidth - 50).clamp(6.0, box.maxWidth - 120).toDouble(),
            top: (topInset + focus.dy * mapHeight + 23).clamp(6.0, box.maxHeight - 35).toDouble(),
            child: IgnorePointer(child: Text(selected!['name'].toString(),
              style: const TextStyle(color: OrbyxPalette.accent, fontSize: 17,
                fontWeight: FontWeight.bold,
                shadows: [Shadow(blurRadius: 12, color: Color(0xFFFFBD52))]))),
          ),
        const Positioned(bottom: 8, right: 10, child: IgnorePointer(
          child: Text('Outline: Wikimedia Commons · CC BY-SA 3.0',
            style: TextStyle(fontSize: 9, color: OrbyxPalette.muted)))),
      ]),
    );
  });
}

class _OrbitMapPainter extends CustomPainter {
  const _OrbitMapPainter(this.focus, this.pins);
  final Offset focus;
  final List<Offset> pins;

  @override
  void paint(Canvas canvas, Size size) {
    Offset scale(Offset point) => Offset(point.dx * size.width, point.dy * size.height);
    final random = math.Random(41);
    for (var i = 0; i < 220; i++) {
      final point = Offset(random.nextDouble() * size.width, random.nextDouble() * size.height);
      canvas.drawCircle(point, .5 + random.nextDouble()*.8, Paint()
        ..color = i.isEven ? const Color(0x66FFDC8C) : const Color(0x4471D5EE));
    }
    final origin = scale(focus);
    for (final pin in pins.where((pin) => pin != focus)) {
      final end = scale(pin);
      final arc = Path()..moveTo(origin.dx, origin.dy)
        ..quadraticBezierTo((origin.dx + end.dx) / 2, math.min(origin.dy, end.dy) - 48, end.dx, end.dy);
      canvas.drawPath(arc, Paint()..color = const Color(0x9984D9EE)
        ..style = PaintingStyle.stroke..strokeWidth = 1.1);
    }
    canvas.drawCircle(origin, 22, Paint()..color = const Color(0x55FFD881)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 10));
  }

  @override
  bool shouldRepaint(covariant _OrbitMapPainter old) => old.focus != focus || old.pins != pins;
}

/// Lightweight offline silhouette fallback while the full licensed map loads.
class _IndiaFallbackPainter extends CustomPainter {
  const _IndiaFallbackPainter();
  @override
  void paint(Canvas canvas, Size size) {
    const coast = <Offset>[
      Offset(.29,.05), Offset(.38,.06), Offset(.45,.13), Offset(.48,.24),
      Offset(.57,.28), Offset(.61,.31), Offset(.67,.39), Offset(.75,.36),
      Offset(.84,.32), Offset(.94,.37), Offset(.86,.45), Offset(.78,.43),
      Offset(.72,.50), Offset(.65,.52), Offset(.59,.58), Offset(.56,.64),
      Offset(.51,.72), Offset(.48,.82), Offset(.42,.94), Offset(.38,.96),
      Offset(.32,.86), Offset(.28,.78), Offset(.24,.72), Offset(.19,.63),
      Offset(.14,.56), Offset(.08,.51), Offset(.11,.42), Offset(.18,.36),
      Offset(.22,.29), Offset(.27,.25), Offset(.30,.17),
    ];
    final path = Path()..addPolygon(
      coast.map((p) => Offset(p.dx*size.width,p.dy*size.height)).toList(),true);
    canvas.drawPath(path, Paint()..shader = const LinearGradient(
      colors: [Color(0xFF375A79), Color(0xFF263A5D), Color(0xFF18243E)],
    ).createShader(Offset.zero & size));
    canvas.drawPath(path,Paint()..color=const Color(0xFF6A98B9)
      ..strokeWidth=1.6..style=PaintingStyle.stroke);
  }
  @override
  bool shouldRepaint(covariant _IndiaFallbackPainter old) => false;
}
