import '../../../core/widgets/orbyx_app_appearance.dart';
import '../../wallet/presentation/recharge_screen.dart';
import 'package:intl/intl.dart';
import 'package:spotmate/core/widgets/avatar_profile_updates.dart';
import 'dart:math';
import 'fighter_artwork.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

final storeChanges = ValueNotifier<int>(0);

class StoreScreen extends StatefulWidget {
  const StoreScreen({super.key, this.owned = false});
  final bool owned;
  @override
  State<StoreScreen> createState() => _StoreState();
}

class _StoreState extends State<StoreScreen> {
  final db = Supabase.instance.client;
  final pendingPurchases = SharedPreferencesAsync();
  List<Map<String, dynamic>> items = [], owned = [];
  bool busy = false;
  bool loading = true;
  String category = 'Avatars';
  String? selectedId;
  int? pose;
  String? error;
  int balance = 0;
  static const groups = ['Avatars', 'Pets', 'Vehicles'];
  @override
  void initState() {
    super.initState();
    refresh();
  }

  Future<void> refresh() async {
    try {
      final u = db.auth.currentUser!.id;
      final rows = await db
          .from('store_items')
          .select()
          .inFilter('category', groups)
          .order('title');
      final inventory =
          await db.from('store_inventory').select().eq('user_id', u);
      final wallet = await db
          .from('wallets')
          .select('balance')
          .eq('user_id', u)
          .maybeSingle();
      if (mounted)
        setState(() {
          items = rows;
          owned = inventory
              .where((row) =>
                  row['expires_at'] == null ||
                  DateTime.parse(row['expires_at'] as String)
                      .isAfter(DateTime.now()))
              .toList();
          loading = false;
          balance = wallet?['balance'] as int? ?? 0;
          error = null;
        });
    } catch (_) {
      if (mounted)
        setState(() {
          loading = false;
          error = 'Store inventory is unavailable.';
        });
    }
  }

  String requestId() {
    final r = Random.secure();
    return 'xxxxxxxx-xxxx-4xxx-yxxx-xxxxxxxxxxxx'
        .split('')
        .map((c) => c == 'x'
            ? r.nextInt(16).toRadixString(16)
            : c == 'y'
                ? (8 + r.nextInt(4)).toRadixString(16)
                : c)
        .join();
  }

  Future<void> act(
      Map<String, dynamic> item, Map<String, dynamic>? stock) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      final id = item['id'] as String;
      if (widget.owned) {
        final on = stock?['equipped'] != true;
        if (item['category'] == 'Avatars') {
          await db.rpc('set_store_appearance', params: {
            'p_item': id,
            'p_on': on,
            'p_everywhere': on,
          });
          notifyAvatarProfileSaved();
        } else {
          await db.rpc('equip_store_item', params: {'p_item': id, 'p_on': on});
        }
      } else {
        const days = [1, 3, 7, 0];
        final prices = item['prices'] as List;
        final user = db.auth.currentUser!.id;
        final pending = await pendingPurchases.getKeys();
        if (!mounted || db.auth.currentUser?.id != user) return;
        final duration = await showDialog<int>(
            context: context,
            builder: (ctx) =>
                SimpleDialog(title: Text('Buy ${item['title']}'), children: [
                  Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 24),
                      child: Text('Balance: $balance Orbs')),
                  for (var i = 0; i < days.length; i++)
                    SimpleDialogOption(
                        onPressed: balance < (prices[i] as int) &&
                                !pending.contains(
                                    'store.pending.$user.$id.${days[i]}')
                            ? null
                            : () => Navigator.pop(ctx, days[i]),
                        child: Text(
                            '${days[i] == 0 ? 'Permanent' : "${days[i]} day${days[i] == 1 ? '' : 's'}"} · ${prices[i]} Orbs')),
                  SimpleDialogOption(
                      onPressed: () => Navigator.pop(ctx),
                      child: const Text('Cancel')),
                ]));
        if (duration == null || !mounted) return;
        final key = 'store.pending.$user.$id.$duration';
        final saved = await pendingPurchases.getString(key);
        final request = saved ?? requestId();
        if (saved == null) await pendingPurchases.setString(key, request);
        if (db.auth.currentUser?.id != user) return;
        await db.rpc('buy_store_item',
            params: {'p_item': id, 'p_days': duration, 'p_request': request});
        if (await pendingPurchases.getString(key) == request)
          await pendingPurchases.remove(key);
      }
      storeChanges.value++;
      await refresh();
      if (mounted && !widget.owned)
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('Added to My Locker')));
    } catch (e) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(e is PostgrestException
                ? e.message
                    .replaceAll(RegExp('credits', caseSensitive: false), 'Orbs')
                : 'Could not complete the request. Please retry.')));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  static const _space = Color(0xFF0C0E18);
  static const _panel = Color(0xFF191C29);
  static const _border = Color(0xFF393E55);
  static const _gold = Color(0xFFFFD574);
  static const _cyan = Color(0xFF6DE5F6);
  static const _violet = Color(0xFFE78AD9);

  Color _accent(Map<String, dynamic> item) {
    final id = item['id'] as String;
    if (id.endsWith('_luxury')) return _gold;
    return item['category'] == 'Avatars' ? _violet : _cyan;
  }

  Widget _art(Map<String, dynamic> item, {int? pose}) {
    final id = item['id'] as String;
    if (fighterPoses(id).isNotEmpty) return FighterArtwork(id, pose: pose);
    return Image.asset(
      'assets/store/$id.webp',
      fit: BoxFit.contain,
      errorBuilder: (_, error, stack) =>
          const Center(child: Icon(Icons.inventory_2_outlined)),
    );
  }

  BoxDecoration _surface() => BoxDecoration(
        color: _panel,
        border: Border.all(color: _border),
        borderRadius: BorderRadius.circular(18),
      );

  Widget _stage(
      Map<String, dynamic> item, Map<String, dynamic>? stock, bool wide) {
    final id = item['id'] as String;
    final poses = fighterPoses(id);
    final color = _accent(item);
    final permanent = stock != null && stock['expires_at'] == null;
    final equipped = stock?['equipped'] == true;
    final prices = item['prices'] as List;
    final action = widget.owned
        ? equipped
            ? 'Remove'
            : item['category'] == 'Avatars'
                ? 'Equip avatar'
                : 'Show in lobby'
        : permanent
            ? 'Owned'
            : stock != null
                ? 'Extend rental'
                : 'Unlock from ${prices.first} Orbs';
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: _surface(),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          const Expanded(
              child: Text('Try-On Stage',
                  style: TextStyle(fontWeight: FontWeight.w700))),
          if (id.endsWith('_luxury'))
            Chip(
                label: Text('Luxury', style: TextStyle(color: color)),
                visualDensity: VisualDensity.compact),
        ]),
        const SizedBox(height: 8),
        SizedBox(
          height: wide ? 340 : 228,
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              gradient: RadialGradient(
                center: const Alignment(0, .35),
                radius: .76,
                colors: [color.withValues(alpha: .24), _space],
              ),
            ),
            child: Stack(fit: StackFit.expand, children: [
              Align(
                alignment: const Alignment(0, .84),
                child: FractionallySizedBox(
                  widthFactor: .70,
                  child: Container(
                    height: 42,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(100),
                      border: Border.all(
                          color: color.withValues(alpha: .73), width: 2),
                      boxShadow: [
                        BoxShadow(
                            color: color.withValues(alpha: .26), blurRadius: 22)
                      ],
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 6, 8, 22),
                child: InteractiveViewer(
                    maxScale: 4, child: _art(item, pose: pose)),
              ),
            ]),
          ),
        ),
        const SizedBox(height: 10),
        Text(item['title'] as String,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
        if (stock != null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              equipped
                  ? 'Equipped'
                  : permanent
                      ? 'Permanently owned'
                      : 'Rental ends ${DateFormat.yMMMd().format(DateTime.parse(stock['expires_at'] as String).toLocal())}',
              textAlign: TextAlign.center,
            ),
          ),
        if (poses.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(children: [
                for (var index = -1; index < poses.length; index++)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      label: Text(index == -1 ? 'Base' : poses[index]),
                      selected: (pose ?? -1) == index,
                      onSelected: (_) =>
                          setState(() => pose = index == -1 ? null : index),
                    ),
                  ),
              ]),
            ),
          ),
        const SizedBox(height: 12),
        FilledButton(
          style: FilledButton.styleFrom(
              backgroundColor: _gold,
              foregroundColor: _space,
              minimumSize: const Size(0, 48)),
          onPressed: busy || (!widget.owned && permanent)
              ? null
              : () => act(item, stock),
          child: Text(action),
        ),
      ]),
    );
  }

  Widget _tile(
      Map<String, dynamic> item, Map<String, dynamic>? stock, bool selected) {
    final color = _accent(item);
    final id = item['id'] as String;
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: _panel,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(
              color: color.withValues(alpha: selected ? 1 : .55),
              width: selected ? 2 : 1),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () {
            setState(() {
              selectedId = id;
              pose = category == 'Actions' ? 0 : null;
            });
            if (MediaQuery.sizeOf(context).width < 900 && _scroll.hasClients) {
              _scroll.animateTo(0,
                  duration: const Duration(milliseconds: 250),
                  curve: Curves.easeOut);
            }
          },
          child: Padding(
            padding: const EdgeInsets.all(9),
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(
                child: Container(
                  width: double.infinity,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(9),
                    gradient: RadialGradient(
                        colors: [color.withValues(alpha: .22), _space]),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: _art(item, pose: category == 'Actions' ? 0 : null),
                ),
              ),
              const SizedBox(height: 6),
              Text(item['title'] as String,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w700)),
              const SizedBox(height: 2),
              Text(
                  stock?['equipped'] == true
                      ? 'Equipped'
                      : stock != null
                          ? 'In My Locker'
                          : '${(item['prices'] as List).first} Orbs',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: color, fontSize: 12)),
            ]),
          ),
        ),
      ),
    );
  }

  Future<void> _previewWallpaper(
      BuildContext context, OrbyxAppearance wallpaper) async {
    final applied = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(wallpaper.label),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: AspectRatio(
                aspectRatio: 16 / 9,
                child: Image.asset(wallpaper.asset,
                    fit: BoxFit.cover, cacheWidth: 880),
              ),
            ),
            const SizedBox(height: 12),
            const Text(
                'Applies to your app theme and public chats that use it.'),
          ]),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(dialog),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(dialog, true),
              child: const Text('Apply free theme')),
        ],
      ),
    );
    if (applied == true && context.mounted)
      await applyOrbyxAppearance(context, wallpaper);
  }

  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final stock = {for (final entry in owned) entry['item_id']: entry};
    final tabs = widget.owned
        ? groups
        : const ['Avatars', 'Actions', 'Wallpapers', 'Pets', 'Vehicles'];
    final catalog = items.where((item) {
      if (widget.owned && !stock.containsKey(item['id'])) return false;
      if (category == 'Actions')
        return fighterPoses(item['id'] as String).isNotEmpty;
      return item['category'] == category;
    }).toList();
    final selected =
        catalog.where((item) => item['id'] == selectedId).firstOrNull ??
            catalog
                .where((item) => item['id'] == 'naruto_uzumaki_normal')
                .firstOrNull ??
            catalog.firstOrNull;
    final dark = ThemeData.dark().copyWith(
      scaffoldBackgroundColor: _space,
      colorScheme: const ColorScheme.dark(
          primary: _gold, secondary: _cyan, surface: _panel),
    );

    return Theme(
      data: dark,
      child: Scaffold(
        appBar: AppBar(
          backgroundColor: _panel,
          title: Text(widget.owned ? 'My Locker' : 'Orbit Store'),
          actions: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: TextButton.icon(
                style: TextButton.styleFrom(foregroundColor: _gold),
                icon: const Icon(Icons.toll_outlined, size: 18),
                label: Text(
                    '${NumberFormat.decimalPattern().format(balance)} Orbs'),
                onPressed: () async {
                  await Navigator.of(context).push(MaterialPageRoute<void>(
                    builder: (_) => const SpotmateRechargeScreen(),
                  ));
                  if (mounted) await refresh();
                },
              ),
            ),
            if (!widget.owned)
              IconButton(
                tooltip: 'My Locker',
                icon: const Icon(Icons.inventory_2_outlined),
                onPressed: () async {
                  await Navigator.of(context).push(MaterialPageRoute<void>(
                    builder: (_) => const StoreScreen(owned: true),
                  ));
                  if (mounted) await refresh();
                },
              ),
          ],
        ),
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1240),
            child: LayoutBuilder(builder: (context, limits) {
              final wide = limits.maxWidth >= 900;
              final stage = selected == null
                  ? null
                  : _stage(selected, stock[selected['id']], wide);
              final catalogView = RefreshIndicator(
                onRefresh: refresh,
                child: CustomScrollView(
                  controller: _scroll,
                  physics: const AlwaysScrollableScrollPhysics(),
                  slivers: [
                    if (!wide && stage != null)
                      SliverPadding(
                        padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
                        sliver: SliverToBoxAdapter(child: stage),
                      ),
                    SliverToBoxAdapter(
                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        padding: const EdgeInsets.all(12),
                        child: Row(children: [
                          for (final tab in tabs)
                            Padding(
                              padding: const EdgeInsets.only(right: 7),
                              child: ChoiceChip(
                                label: Text(tab),
                                selected: category == tab,
                                onSelected: (_) => setState(() {
                                  category = tab;
                                  selectedId = null;
                                  pose = tab == 'Actions' ? 0 : null;
                                }),
                              ),
                            ),
                        ]),
                      ),
                    ),
                    if (category == 'Wallpapers')
                      SliverPadding(
                        padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                        sliver: SliverGrid.builder(
                          gridDelegate:
                              SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: wide ? 3 : 2,
                            crossAxisSpacing: 10,
                            mainAxisSpacing: 10,
                            childAspectRatio: 1.15,
                          ),
                          itemCount: OrbyxAppearance.values.length,
                          itemBuilder: (context, index) {
                            final wallpaper = OrbyxAppearance.values[index];
                            return Card(
                              color: _panel,
                              clipBehavior: Clip.antiAlias,
                              child: InkWell(
                                onTap: () =>
                                    _previewWallpaper(context, wallpaper),
                                child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      Expanded(
                                          child: Image.asset(wallpaper.asset,
                                              fit: BoxFit.cover,
                                              cacheWidth: 480)),
                                      Padding(
                                          padding: const EdgeInsets.all(8),
                                          child: Text(
                                              '${wallpaper.label} · Free',
                                              maxLines: 2)),
                                    ]),
                              ),
                            );
                          },
                        ),
                      )
                    else if (loading || error != null || catalog.isEmpty)
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.all(18),
                          child: loading
                              ? const Center(child: CircularProgressIndicator())
                              : error != null
                                  ? ListTile(
                                      title: Text(error!),
                                      trailing: TextButton(
                                          onPressed: refresh,
                                          child: const Text('Retry')),
                                    )
                                  : Text(widget.owned
                                      ? 'No items in My Locker for this category.'
                                      : 'No items available.'),
                        ),
                      )
                    else
                      SliverPadding(
                        padding: const EdgeInsets.fromLTRB(12, 0, 12, 14),
                        sliver: SliverGrid.builder(
                          gridDelegate:
                              SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: wide ? 3 : 2,
                            crossAxisSpacing: 10,
                            mainAxisSpacing: 10,
                            mainAxisExtent: 176,
                          ),
                          itemCount: catalog.length,
                          itemBuilder: (context, index) {
                            final item = catalog[index];
                            return _tile(
                                item, stock[item['id']], item == selected);
                          },
                        ),
                      ),
                  ],
                ),
              );
              if (!wide || stage == null) return catalogView;
              return Padding(
                padding: const EdgeInsets.all(16),
                child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                          flex: 4, child: SingleChildScrollView(child: stage)),
                      const SizedBox(width: 14),
                      Expanded(
                          flex: 6,
                          child: DecoratedBox(
                              decoration: _surface(), child: catalogView)),
                    ]),
              );
            }),
          ),
        ),
      ),
    );
  }
}
