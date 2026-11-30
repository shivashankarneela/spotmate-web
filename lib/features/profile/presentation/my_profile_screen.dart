import '../../../core/widgets/orbyx_theme.dart';
import 'package:spotmate/core/orbyx_pass_key.dart';
import 'email_verification_tile.dart';
import 'my_photos_screen.dart';
import 'package:spotmate/core/account_validation.dart';
import 'friends_screen.dart';
import '../../../core/optional_column.dart';
import 'package:spotmate/features/store/presentation/store_avatar.dart';
import 'dart:async';
import 'package:spotmate/features/store/presentation/store_screen.dart';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:spotmate/core/utils/spotmate_image_upload.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:spotmate/core/widgets/spotmate_avatar.dart';
import 'package:spotmate/core/widgets/avatar_profile_updates.dart';
import 'package:spotmate/features/wallet/presentation/recharge_screen.dart';

class MyProfileScreen extends StatefulWidget {
  const MyProfileScreen({super.key, this.notificationsAction});

  final Widget? notificationsAction;

  @override
  State<MyProfileScreen> createState() => _MyProfileScreenState();
}

class _MyProfileScreenState extends State<MyProfileScreen> {
  String? _storeAvatar;
  Timer? _avatarExpiry;
  int _avatarRead = 0;

  Future<void> _loadStoreAvatar() async {
    final uid = _supabase.auth.currentUser?.id;
    if (uid == null) return;
    final read = ++_avatarRead;
    try {
      final rows = await selectOptionalColumn('show_on_profile',
          'item_id,expires_at,show_on_profile',
          (fields) => _supabase.from('store_inventory').select(fields)
        .eq('user_id',uid).eq('equipped',true));
      if (!mounted || read != _avatarRead || uid != _supabase.auth.currentUser?.id) return;
      _avatarExpiry?.cancel();
      String? active;
      rows.sort((a,b)=>(storeAvatarIds.contains(b['item_id'])?1:0).compareTo(storeAvatarIds.contains(a['item_id'])?1:0));
      for (final row in rows) {
        if (!storeAvatarIds.contains(row['item_id'])) continue;
        final expiry = DateTime.tryParse(row['expires_at']?.toString() ?? '');
        if (expiry != null && !expiry.isAfter(DateTime.now())) continue;
        active = (row['show_on_profile'] == true || (!row.containsKey('show_on_profile') && storeAvatarIds.contains(row['item_id']))) ? row['item_id'] as String : null;
        if (expiry != null) _avatarExpiry = Timer(expiry.difference(DateTime.now()),_loadStoreAvatar);
        break;
      }
      setState(() => _storeAvatar = active);
    } on PostgrestException {
      // The default profile portrait remains available offline.
    }
  }
  final _supabase = Supabase.instance.client;
  final _nameController = TextEditingController();
  final _usernameController = TextEditingController();
  String? _savedUsername;
  final _bioController = TextEditingController();
  final _emailController = TextEditingController();

  String? _gender;
  String? _lookingFor;
  DateTime? _dateOfBirth;
  String? _selectedCityId;
  String? _photoUrl;
  String _avatarType='photo';
  String _avatarEmoticon='boy_01';
  int? _walletBalance;
  List<Map<String,dynamic>> _walletHistory=[];
  String? _spotmateId;
  bool _isVerified = false;
  List<Map<String, dynamic>> _cities = [];

  Uint8List? _newImageBytes;
  String? _newImageExt;
  bool _isLoading = true;
  bool _isSaving = false;
  bool _isEditing = false;

  @override
  void initState() {
    super.initState();
    storeChanges.addListener(_loadStoreAvatar);
    unawaited(_loadStoreAvatar());
    _loadProfile();
  }

  bool _accountBusy = false;

  Future<void> _manageAccount() async {
    if (_accountBusy) return;
    final action = await showModalBottomSheet<String>(context: context,showDragHandle:true,
      builder:(sheet)=>SafeArea(child:ListView(shrinkWrap:true,children:[
        const ListTile(title: Text('Manage your account')),
        const _PassKeyTile(),
        ListTile(
          leading: const Icon(Icons.lock_reset_rounded, color: OrbyxPalette.accent),
          title: const Text('Reset PASS KEY'),
          subtitle: const Text('Choose a new six-digit key'),
          onTap: () => Navigator.pop(sheet, 'Reset PASS KEY'),
        ),
        for(final label in ['Blocked users','Change password','Delete account'])
          ListTile(title:Text(label),onTap:()=>Navigator.pop(sheet,label)),
      ])));
    if (!mounted || action == null) return;
    if (action == 'Blocked users') { await _blockedUsers(); return; }
    if (action == 'Reset PASS KEY') { await _resetPassKey(); return; }
    final deleting = action == 'Delete account';
    String password = '', confirm = '';
    final ok = await showDialog<bool>(context:context,builder:(dialog)=>StatefulBuilder(
      builder:(context,refresh)=>AlertDialog(title:Text(action),
        content:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
          if(deleting) const Text('Permanently delete your account? This action cannot be undone.'),
          if(!deleting) ...[
            TextField(obscureText:true,decoration:const InputDecoration(labelText:'New password', helperText: passwordRequirements, helperMaxLines: 3),onChanged:(s)=>refresh(()=>password=s)),
            TextField(obscureText:true,decoration:const InputDecoration(labelText:'Confirm new password'),onChanged:(s)=>refresh(()=>confirm=s)),
          ],
        ])),
        actions:[
          TextButton(onPressed:()=>Navigator.pop(dialog,false),child:const Text('Cancel')),
          FilledButton(onPressed:deleting || (isStrongPassword(password) && password==confirm) ? ()=>Navigator.pop(dialog,true) : null,child:Text(action)),
        ])));
    if(ok != true || !mounted || _accountBusy) return;
    _accountBusy = true;
    try {
      if(deleting) {
        await _supabase.rpc('delete_my_spotmate_account');
        await _supabase.auth.signOut(scope:SignOutScope.local);
      } else {
        await _supabase.auth.updateUser(UserAttributes(password:password));
        if(mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Password updated')));
      }
    } on AuthException catch(error) {
      if(mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(error.message)));
    } catch (_) {
      if(mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(deleting ? 'Account deletion could not be completed.' : 'Could not update password.')));
    } finally { _accountBusy=false; }
  }

  Future<void> _resetPassKey() async {
    if (_accountBusy || _supabase.auth.currentUser == null) return;

    final currentPassword = TextEditingController();
    final newKey = TextEditingController();
    final confirmKey = TextEditingController();
    ({String password, String key})? result;
    try {
      result = await showDialog<({String password, String key})>(
        context: context,
        builder: (dialog) => StatefulBuilder(
          builder: (context, refresh) {
            final valid = currentPassword.text.isNotEmpty &&
                RegExp(r'^\d{6}$').hasMatch(newKey.text) &&
                newKey.text == confirmKey.text;
            return AlertDialog(
              title: const Text('Reset PASS KEY'),
              content: SingleChildScrollView(child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Your new six-digit PASS KEY will replace the '
                      'old one. Previous trusted devices will be disconnected, '
                      'and you will be signed out.'),
                  const SizedBox(height: 16),
                  TextField(
                    controller: currentPassword,
                    obscureText: true,
                    autofillHints: const [AutofillHints.password],
                    onChanged: (_) => refresh(() {}),
                    decoration: const InputDecoration(
                      labelText: 'Current account password'),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: newKey,
                    obscureText: true,
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly,
                      LengthLimitingTextInputFormatter(6)],
                    onChanged: (_) => refresh(() {}),
                    decoration: const InputDecoration(
                      labelText: 'New six-digit PASS KEY'),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: confirmKey,
                    obscureText: true,
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly,
                      LengthLimitingTextInputFormatter(6)],
                    onChanged: (_) => refresh(() {}),
                    decoration: const InputDecoration(
                      labelText: 'Confirm new PASS KEY'),
                  ),
                ],
              )),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialog),
                  child: const Text('Cancel'),
                ),
                FilledButton(
                  onPressed: valid ? () => Navigator.pop(dialog,
                    (password: currentPassword.text, key: newKey.text)) : null,
                  child: const Text('Reset and sign out'),
                ),
              ],
            );
          },
        ),
      );
    } finally {
      // Dialog has finished reading controllers; discard passwords from memory.
      currentPassword.dispose();
      newKey.dispose();
      confirmKey.dispose();
    }
    if (result == null || !mounted) return;

    setState(() => _accountBusy = true);
    try {
      await OrbyxPassKey.resetPassKey(
        currentPassword: result.password, newKey: result.key);
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('PASS KEY updated. Sign in with the new key.')));
    } catch (error) {
      if (!mounted) return;
      final message = error is StateError && error.message is String
          ? error.message as String
          : 'Could not reset PASS KEY. Check your account password and connection.';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(message)));
    } finally {
      if (mounted) setState(() => _accountBusy = false);
    }
  }

  Future<void> _blockedUsers() async {
    final uid = _supabase.auth.currentUser?.id;
    if (uid == null) return;
    try {
      final blocks = await _supabase.from('user_blocks').select('blocked_id').eq('blocker_id',uid);
      final ids = blocks.map((row) => row['blocked_id'].toString()).toList();
      final names = <String,String>{};
      if (ids.isNotEmpty) {
        final profiles = await _supabase.from('user_profiles').select('id,name').inFilter('id',ids);
        for (final p in profiles) { names[p['id'].toString()] = p['name']?.toString() ?? 'Member'; }
      }
      if (!mounted) return;
      final pending = <String>{};
      await showModalBottomSheet<void>(context: context,showDragHandle:true,builder:(sheet) =>
        StatefulBuilder(builder:(context,refresh) => SafeArea(child:ListView(shrinkWrap:true,children:[
          const ListTile(title:Text('Blocked users')),
          if (ids.isEmpty) const ListTile(title: Text('No blocked users')),
          for (final id in ids) ListTile(title:Text(names[id] ?? 'Member'),subtitle: names[id]==null ? Text(id) : null,
            trailing: TextButton(onPressed: pending.contains(id) ? null : () async {
              refresh(()=>pending.add(id));
              try {
                await _supabase.from('user_blocks').delete().eq('blocker_id',uid).eq('blocked_id',id);
                if(context.mounted) refresh(()=>ids.remove(id));
              } catch (_) {
                if(context.mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Could not unblock user.')));
              } finally { if(context.mounted) refresh(()=>pending.remove(id)); }
            },child:const Text('Unblock'))),
        ]))));
    } catch (_) {
      if(mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Could not load blocked users.')));
    }
  }

  bool _isValidEmail(String email) {
    return RegExp(r'^[\w-\.]+@([\w-]+\.)+[\w-]{2,4}$').hasMatch(email);
  }

  Future<void> _loadProfile() async {
    final user = _supabase.auth.currentUser;
    if (user == null) return;

    setState(() => _isLoading = true);

    try {
      final citiesRes = await _supabase.from('cities').select('id, name, state').eq('is_active', true);
      _cities = List<Map<String, dynamic>>.from(citiesRes);

      final profile = await _supabase.from('user_profiles').select('*').eq('id', user.id).maybeSingle();
      String? privateId;
      try {
        final rows = await _supabase.rpc('visible_spotmate_ids', params: {
          'p_users': [user.id],
        }) as List;
        if (rows.isNotEmpty) privateId = rows.first['spotmate_id'] as String?;
      } on PostgrestException {
        // The public value is used only for this signed-in user's own account.
      }


      try {
        final balanceRow=await _supabase.from('wallets').select('balance').eq('user_id',user.id).maybeSingle();
        final txRows=await _supabase.from('wallet_transactions')
            .select('amount,transaction_type,description,created_at').eq('user_id',user.id)
            .order('created_at',ascending:false).limit(10);
        _walletBalance=(balanceRow?['balance'] as num?)?.toInt();
        _walletHistory=List<Map<String,dynamic>>.from(txRows);
      } catch (_) {}
      if (profile != null && mounted) {
        _nameController.text = profile['name'] ?? '';
        _savedUsername = profile['username'] as String?;
        _usernameController.text = _savedUsername ?? '';
        _bioController.text = profile['bio'] ?? '';
        _emailController.text = user.email ?? '';
        _gender = profile['gender'];
        _lookingFor = profile['looking_for'];
        _selectedCityId = profile['city_id'];
        _photoUrl = profile['profile_photo'];
        _avatarType=profile['avatar_type'] ?? 'photo';
        _avatarEmoticon=profile['avatar_emoticon'] ?? 'boy_01';
        _spotmateId = privateId ?? profile['spotmate_id'] ?? 'SM-${Random().nextInt(900000) + 100000}';
        _isVerified = profile['is_verified'] == true;
        if (profile['date_of_birth'] != null) {
          _dateOfBirth = DateTime.tryParse(profile['date_of_birth']);
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error loading profile: $e'), backgroundColor: Colors.red),
        );
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _pickImage() async {
    final picker = ImagePicker();
    final pickedFile = await picker.pickImage(source: ImageSource.gallery, maxWidth: 800, imageQuality: 80);
    if (pickedFile != null) {
      final image = await prepareSpotmateImage(
          await pickedFile.readAsBytes(), maxBytes: 5 * 1024 * 1024);
      if (!mounted) return;
      setState(() {
        _newImageBytes = image.bytes;
        _avatarType = 'photo';
        _isEditing = true;
        _newImageExt = image.extension;
      });
    }
  }

  Future<void> _saveProfile() async {
    final user = _supabase.auth.currentUser;
    if (user == null) return;

    final email = _emailController.text.trim();
    if (!_isValidEmail(email)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please enter a valid email address.'), backgroundColor: Colors.red),
      );
      return;
    }

    if (_bioController.text.trim().runes.length < 50) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Write at least 50 characters about yourself.')),
      );
      return;
    }
    final username = _usernameController.text.trim();
    if ((username.isNotEmpty || _savedUsername != null) && !isValidUsername(username)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text(usernameRequirements)),
      );
      return;
    }

    setState(() => _isSaving = true);

    try {
      String? updatedPhotoUrl = _photoUrl;

      if (_newImageBytes != null && _newImageExt != null) {
        final filePath = '${user.id}/avatar.$_newImageExt';
        await _supabase.storage.from('profile_photos').uploadBinary(
          filePath,
          _newImageBytes!,
          fileOptions: FileOptions(upsert: true, contentType: mimeTypeForSpotmateExtension(_newImageExt!)),
        );
        updatedPhotoUrl = '${_supabase.storage.from('profile_photos').getPublicUrl(filePath)}?v=${DateTime.now().millisecondsSinceEpoch}';
      }

      await _supabase.from('user_profiles').upsert({
        'id': user.id,
        'name': _nameController.text.trim(),
        if (username.isNotEmpty && username != _savedUsername) 'username': username,
        'bio': _bioController.text.trim(),
        'gender': _gender,
        'looking_for': _lookingFor,
        'city_id': _selectedCityId,
        'avatar_type': _avatarType,
        'avatar_emoticon': _avatarEmoticon,
        'spotmate_id': _spotmateId,
        'is_verified': _isVerified,
        if (_dateOfBirth != null) 'date_of_birth': DateFormat('yyyy-MM-dd').format(_dateOfBirth!),
        if (updatedPhotoUrl != null) 'profile_photo': updatedPhotoUrl,
        'updated_at': DateTime.now().toIso8601String(),
      });

      notifyAvatarProfileSaved();
      setState(() {
        if (username.isNotEmpty) _savedUsername = username;
        _photoUrl = updatedPhotoUrl;
        _newImageBytes = null;
        _isEditing = false;
      });

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Profile saved successfully!'), backgroundColor: Colors.green),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e is PostgrestException && e.code == '23505' && (e.message.contains('username') || e.details.toString().contains('username')) ? 'That username is already taken.' : 'Failed to save profile: ${e is PostgrestException ? e.message : e}'), backgroundColor: Colors.red),
        );
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  void dispose() {
    storeChanges.removeListener(_loadStoreAvatar);
    _avatarExpiry?.cancel();
    _nameController.dispose();
    _usernameController.dispose();
    _bioController.dispose();
    _emailController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final user = _supabase.auth.currentUser;

    if (_isLoading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    final cityName = _cities.firstWhere(
      (c) => c['id'] == _selectedCityId,
      orElse: () => {'name': 'Not set'},
    )['name'];

    return Scaffold(
      backgroundColor: OrbyxPalette.cream,
      appBar: AppBar(
        title: Text(_isEditing ? 'Edit profile' : 'Account'),
        backgroundColor: OrbyxPalette.cream,
        actions: [
          if (!_isEditing && widget.notificationsAction != null) widget.notificationsAction!,
          if (!_isEditing)
            IconButton(tooltip: 'Settings', icon: const Icon(Icons.settings_outlined),
              onPressed: _manageAccount),
          if (_isEditing)
            Padding(
              padding: const EdgeInsets.only(right: 56),
              child: TextButton(
                onPressed: _isSaving ? null : () {
                  setState(() {
                    _isEditing = false;
                    _newImageBytes = null;
                    _newImageExt = null;
                  });
                  _loadProfile();
                },
                child: const Text('Cancel'),
              ),
            ),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 680),
          child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Stack(
              children: [
                CircleAvatar(
                  radius: 44,
                  backgroundColor: Colors.grey[200],
                  backgroundImage: _avatarType=='emoticon' ? null : _newImageBytes != null
                      ? MemoryImage(_newImageBytes!)
                      : (_photoUrl != null && _photoUrl!.isNotEmpty ? NetworkImage(_photoUrl!) as ImageProvider : null),
                  child: _storeAvatar != null && !_isEditing ? SpotmateAvatar(storeLook:_storeAvatar,size:86,emoticon:_avatarEmoticon) : _avatarType=='emoticon'
                      ? SpotmateAvatar(size:86,avatarType:'emoticon',emoticon:_avatarEmoticon)
                      : (_photoUrl == null || _photoUrl!.isEmpty) && _newImageBytes == null
                          ? const Icon(Icons.person, size: 44, color: Colors.grey)
                          : null,
                ),
                Positioned(
                    bottom: 0,
                    right: 0,
                    child: CircleAvatar(
                      backgroundColor: theme.colorScheme.primary,
                      radius: 16,
                      child: IconButton(
                        icon: const Icon(Icons.camera_alt, size: 20, color: Colors.white),
                        tooltip: 'Change photo anytime',
                        onPressed: () {
                          _pickImage();
                        },
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            if (!_isEditing) ...[
              Text(_nameController.text, style: theme.textTheme.titleLarge,
                textAlign: TextAlign.center),
              const SizedBox(height: 4),
              if (_savedUsername != null) Text('@$_savedUsername'),
              Text(cityName.toString(), style: theme.textTheme.bodyMedium),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: () => setState(() => _isEditing = true),
                icon: const Icon(Icons.edit_outlined, size: 18),
                label: const Text('Edit profile'),
              ),
              const SizedBox(height: 12),
            ],
            if (!_isEditing)
              TextButton.icon(
                icon: const Icon(Icons.inventory_2_outlined),
                label: const Text('Owned items'),
                onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                  builder: (_) => const StoreScreen(owned: true),
                )),
              ),
            Card(
              margin: EdgeInsets.zero,
              elevation: 0,
              color: theme.colorScheme.surfaceContainer,
              child: Padding(padding: const EdgeInsets.all(16), child: const AccountPhotoStrip()),
            ),
            if (!_isEditing) const EmailVerificationTile(),
            const SizedBox(height: 16),
            if (_isEditing) ...[
              SpotmateAvatarPicker(
                avatarType:_avatarType,emoticon:_avatarEmoticon,
                onChoice:(type,emoticon)=>setState((){
                  _avatarType=type; _avatarEmoticon=emoticon;
                }),
                onPickPhoto:_pickImage,
              ),
              const SizedBox(height: 16),
            ],
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              decoration: BoxDecoration(
                color: theme.colorScheme.primary.withOpacity(0.08),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: theme.colorScheme.primary.withOpacity(0.3)),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.badge, size: 18, color: OrbyxPalette.accent),
                  const SizedBox(width: 6),
                  Text(
                    'User ID: ${_spotmateId ?? "SM-XXXXXX"}',
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: OrbyxPalette.accent),
                  ),
                  const SizedBox(width: 8),
                  InkWell(
                    onTap: () {
                      if (_spotmateId != null) {
                        Clipboard.setData(ClipboardData(text: _spotmateId!));
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('User ID copied to clipboard!')),
                        );
                      }
                    },
                    child: const Icon(Icons.copy, size: 16, color: OrbyxPalette.accent),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),

            if (_isVerified)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(color: Colors.green.shade50, borderRadius: BorderRadius.circular(12), border: Border.all(color: Colors.green)),
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.verified, color: Colors.green, size: 16),
                    SizedBox(width: 4),
                    Text('Verified Account', style: TextStyle(color: Colors.green, fontWeight: FontWeight.bold, fontSize: 12)),
                  ],
                ),
              ),

            const SizedBox(height: 16),

            if (!_isEditing) ...[
              Align(alignment: Alignment.centerLeft,
                child: Text('Profile details', style: theme.textTheme.titleMedium)),
              const SizedBox(height: 8),
              Card(
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                child: Padding(
                  padding: const EdgeInsets.all(16.0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _buildInfoRow(Icons.email_outlined, 'Email', user?.email ?? _emailController.text),
                      const Divider(),
                      _buildInfoRow(Icons.person_outline, 'Gender', _gender ?? 'Not set'),
                      const Divider(),
                      _buildInfoRow(Icons.favorite_border, 'Looking For', _lookingFor ?? 'Everyone'),
                      const Divider(),
                      _buildInfoRow(Icons.cake_outlined, 'Birthday', _dateOfBirth != null ? DateFormat('dd MMM yyyy').format(_dateOfBirth!) : 'Not set'),
                      const Divider(),
                      _buildInfoRow(Icons.notes_rounded, 'Bio', _bioController.text.isEmpty ? 'No bio added yet.' : _bioController.text),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 20),
              const FriendsPreview(),
              const SizedBox(height: 16),
              Card(
                color: OrbyxPalette.surface,
                shape: RoundedRectangleBorder(borderRadius:BorderRadius.circular(20)),
                child: Padding(
                  padding:const EdgeInsets.all(18),
                  child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
                    const Row(children:[
                      Icon(Icons.account_balance_wallet_outlined,color:OrbyxPalette.accent),
                      SizedBox(width:10),
                      Text('Wallet',style:TextStyle(color:OrbyxPalette.ink,fontSize:16,fontWeight:FontWeight.bold)),
                    ]),
                    const SizedBox(height:10),
                    Text('${_walletBalance ?? '—'} SC',
                      style: const TextStyle(color:OrbyxPalette.accent,fontSize:30,fontWeight:FontWeight.w800)),
                    const SizedBox(height:14),
                    OutlinedButton.icon(
                      onPressed:()=>Navigator.push(context,MaterialPageRoute(
                        builder:(_)=>const SpotmateRechargeScreen())),
                      icon:const Icon(Icons.add_card,color:OrbyxPalette.accent),
                      label:const Text('Recharge options',style:TextStyle(color:OrbyxPalette.ink)),
                    ),
                    const SizedBox(height:14),
                    const Text('Recent activity',style:TextStyle(color:OrbyxPalette.ink,fontWeight:FontWeight.w700)),
                    if(_walletHistory.isEmpty) const Padding(
                      padding:EdgeInsets.only(top:6),child:Text('No transactions yet',
                      style:TextStyle(color:OrbyxPalette.muted))),
                    ..._walletHistory.take(4).map((tx)=>Padding(
                      padding:const EdgeInsets.only(top:8),
                      child:Row(mainAxisAlignment:MainAxisAlignment.spaceBetween,children:[
                        Expanded(child:Text(tx['description']?.toString() ?? tx['transaction_type'].toString(),
                          style:const TextStyle(color:OrbyxPalette.muted,fontSize:12),maxLines:1,overflow:TextOverflow.ellipsis)),
                        Text('${(tx['amount'] as num).toInt()>0?'+':''}${tx['amount']} SC',
                          style:const TextStyle(color:OrbyxPalette.accent,fontWeight:FontWeight.bold)),
                      ]),
                    )),
                  ]),
                ),
              ),
            ] else ...[
              TextField(
                controller: _usernameController,
                autocorrect: false,
                decoration: const InputDecoration(
                  labelText: 'Username',
                  helperText: 'Up to 2 changes every 30 days',
                  
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _nameController,
                decoration: const InputDecoration(
                  labelText: 'Full Name',
                  border: OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(12))),
                ),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: _emailController,
                keyboardType: TextInputType.emailAddress,
                decoration: const InputDecoration(
                  labelText: 'Valid Email Address',
                  border: OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(12))),
                ),
              ),
              const SizedBox(height: 14),
              DropdownButtonFormField<String>(
                value: _gender,
                decoration: const InputDecoration(
                  labelText: 'Gender',
                  border: OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(12))),
                ),
                items: const [
                  DropdownMenuItem(value: 'Male', child: Text('Male')),
                  DropdownMenuItem(value: 'Female', child: Text('Female')),
                  DropdownMenuItem(value: 'Non-Binary', child: Text('Non-Binary')),
                  DropdownMenuItem(value: 'Other', child: Text('Other')),
                ],
                onChanged: (v) => setState(() => _gender = v),
              ),
              const SizedBox(height: 14),
              DropdownButtonFormField<String>(
                value: _lookingFor,
                decoration: const InputDecoration(
                  labelText: 'Looking For',
                  border: OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(12))),
                ),
                items: const [
                  DropdownMenuItem(value: 'Women', child: Text('Women')),
                  DropdownMenuItem(value: 'Men', child: Text('Men')),
                  DropdownMenuItem(value: 'Everyone', child: Text('Everyone')),
                ],
                onChanged: (v) => setState(() => _lookingFor = v),
              ),
              const SizedBox(height: 14),
              if (_cities.isNotEmpty)
                DropdownButtonFormField<String>(
                  value: _selectedCityId,
                  decoration: const InputDecoration(
                    labelText: 'Primary City',
                    border: OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(12))),
                  ),
                  items: _cities.map((c) => DropdownMenuItem<String>(value: c['id'], child: Text('${c['name']}, ${c['state']}'))).toList(),
                  onChanged: (v) => setState(() => _selectedCityId = v),
                ),
              const SizedBox(height: 14),
              TextField(
                controller: _bioController,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: 'About you', helperText: '50 characters minimum',
                  border: OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(12))),
                ),
              ),
              const SizedBox(height: 20),
              ElevatedButton(
                onPressed: _isSaving ? null : _saveProfile,
                style: ElevatedButton.styleFrom(
                  backgroundColor: theme.colorScheme.primary,
                  foregroundColor: Colors.white,
                  minimumSize: const Size.fromHeight(48),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                child: _isSaving
                    ? const SizedBox(height: 20, width: 20, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                    : const Text('Save Changes', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
              ),
            ],
            const SizedBox(height: 32),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: () async => await _supabase.auth.signOut(),
                icon: const Icon(Icons.logout_rounded, size: 18),
                label: const Text('Sign Out'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: OrbyxPalette.accent,
                  side: const BorderSide(color: Color(0xFFF0DBE1)),
                  minimumSize: const Size.fromHeight(48),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
              ),
            ),
          ],
        ),
          ),
        ),
      ),
    );
  }

  Widget _buildInfoRow(IconData icon, String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8.0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 20, color: OrbyxPalette.accent),
          const SizedBox(width: 12),
          Text('$label: ', style: const TextStyle(fontWeight: FontWeight.bold, color: OrbyxPalette.muted)),
          Expanded(child: Text(value, style: const TextStyle(color: OrbyxPalette.ink))),
        ],
      ),
    );
  }
}




class _PassKeyTile extends StatefulWidget {
  const _PassKeyTile();
  @override
  State<_PassKeyTile> createState() => _PassKeyTileState();
}
class _PassKeyTileState extends State<_PassKeyTile> {
  String? keyValue;
  bool busy = false;
  Future<void> toggle() async {
    if (keyValue != null) { setState(() => keyValue = null); return; }
    setState(() => busy = true);
    try {
      final value = await Supabase.instance.client.rpc('my_orbyx_key');
      if (value is! String || value.length != 6) throw StateError('Unavailable');
      await OrbyxPassKey.enroll();
      if (mounted) setState(() => keyValue = value);
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Could not load your PASS KEY. Try again.')));
    } finally { if (mounted) setState(() => busy = false); }
  }
  @override
  Widget build(BuildContext context) => ListTile(title: const Text('PASS KEY'),
    subtitle: Text(keyValue ?? '••••••'), trailing: IconButton(onPressed: busy ? null : toggle,
      tooltip: keyValue == null ? 'Reveal PASS KEY and trust this device' : 'Hide PASS KEY',
      icon: Icon(keyValue == null ? Icons.visibility_outlined : Icons.visibility_off_outlined)));
}
