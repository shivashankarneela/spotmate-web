import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../chat/presentation/chat_space_backdrop.dart';
import '../../onboarding/presentation/orbyx_space_onboarding_screen.dart';
import 'orbyx_launch_video.dart';
import 'package:spotmate/core/account_validation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:supabase_flutter/supabase_flutter.dart';

class AuthScreen extends StatefulWidget {
  const AuthScreen({super.key, required this.onSignupInProgress});

  final ValueChanged<bool> onSignupInProgress;
  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _nameController = TextEditingController();
  final _supabase = Supabase.instance.client;
  bool _isSignUp = false;
  bool _isLoading = false;
  bool _obscurePassword = true;
  bool _isResetEmailSending = false;
  bool _usingSound = false;
  final _score = AudioPlayer();
  bool _switchingSound = false;
  Timer? _activityRefresh;
  String? _orbitState;
  String? _orbitCity;
  int? _activePeople;
  int? _activePods;

  @override
  void initState() {
    super.initState();
    unawaited(_loadOrbitSelection());
    _activityRefresh = Timer.periodic(const Duration(seconds: 30), (_) => _refreshActivity());
  }

  Future<void> _loadOrbitSelection() async {
    final preferences = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() {
      _orbitState = preferences.getString('orbyx_orbit_state');
      _orbitCity = preferences.getString('orbyx_orbit_city');
    });
    await _refreshActivity();
  }

  Future<void> _refreshActivity() async {
    final city = _orbitCity;
    final state = _orbitState;
    try {
      final data = await _supabase.rpc('orbyx_orbit_activity',
        params: {'p_state': state, 'p_city': city}).single();
      if (!mounted || city != _orbitCity || state != _orbitState) return;
      setState(() {
        _activePeople = city == null ? null : (data['active_people'] as num?)?.toInt();
        _activePods = (data['active_music_pods'] as num?)?.toInt();
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _activePeople = null;
        _activePods = null;
      });
    }
  }

  Future<void> _saveOrbit(String state, String city) async {
    setState(() {
      _orbitState = state;
      _orbitCity = city;
      _activePeople = null;
    });
    try {
      final preferences = await SharedPreferences.getInstance();
      await preferences.setString('orbyx_orbit_state', state);
      await preferences.setString('orbyx_orbit_city', city);
    } catch (_) {
      // Signup can continue without local preferences.
    }
    if (mounted) unawaited(_refreshActivity());
  }

  Future<void> _playScore() async {
    await _score.setReleaseMode(ReleaseMode.loop);
    final track = _isSignUp ? 'signup.mp3' : 'ambient.mp3';
    await _score.play(AssetSource('branding/orbit/$track'), volume: .6);
  }

  Future<void> _switchMode() async {
    setState(() => _isSignUp = !_isSignUp);
    if (!_usingSound) return;
    try {
      await _score.stop();
      await _playScore();
    } catch (_) {
      if (mounted) setState(() => _usingSound = false);
    }
  }

  Future<void> _toggleScore() async {
    if (_switchingSound) return;
    setState(() => _switchingSound = true);
    try {
      if (_usingSound) {
        await _score.stop();
      } else {
        await _playScore();
      }
      if (mounted) setState(() => _usingSound = !_usingSound);
    } catch (_) {
      if (mounted) _showMessage('Audio is unavailable on this device.');
    } finally {
      if (mounted) setState(() => _switchingSound = false);
    }
  }

  Future<({String state, String city})?> _spaceJourney() async {
    var regions = <String, List<String>>{};
    try {
      final rows = await _supabase.from('cities').select('state,name')
          .eq('is_active', true).order('state').order('name')
          .timeout(const Duration(seconds: 4));
      for (final row in rows) {
        final state = row['state']?.toString();
        final city = row['name']?.toString();
        if (state != null && city != null) {
          regions.putIfAbsent(state, () => []).add(city);
        }
      }
    } catch (_) {
      // Public city reads may be gated until the first sign-in.
    }
    if (regions.isEmpty) regions = {
      'Telangana': ['Hyderabad', 'Warangal'],
      'Andhra Pradesh': ['Visakhapatnam', 'Vijayawada'],
      'Delhi': ['New Delhi'],
      'Gujarat': ['Ahmedabad'],
      'Karnataka': ['Bengaluru'],
      'Kerala': ['Kochi'],
      'Maharashtra': ['Mumbai', 'Pune'],
      'Rajasthan': ['Jaipur'],
      'Tamil Nadu': ['Chennai', 'Coimbatore'],
      'Uttar Pradesh': ['Lucknow'],
      'West Bengal': ['Kolkata'],
    };
    if (!mounted) return null;
    if (!MediaQuery.disableAnimationsOf(context)) {
      await Navigator.of(context).push<void>(MaterialPageRoute(
        builder: (_) => OrbyxLaunchVideo(sound: _usingSound),
      ));
    }
    if (!mounted) return null;
    return Navigator.of(context).push<({String state, String city})>(MaterialPageRoute(
      builder: (route) => OrbyxSpaceOnboardingScreen(
        regions: regions,
        onLandingComplete: (state, city) => Navigator.pop(route, (state: state, city: city)),
      ),
    ));
  }

  bool _isValidEmail(String email) =>
      RegExp(r'^[^ @]+@[^ @]+[.][^ @]+$').hasMatch(email);

  Future<void> _handlePasswordSubmit() async {
    if (_isLoading) return;
    final email = _emailController.text.trim();
    final password = _passwordController.text;
    final name = _nameController.text.trim();

    if (!_isValidEmail(email)) {
      _showMessage('Enter a valid email address.');
      return;
    }
    if (_isSignUp && !isStrongPassword(password)) {
      _showMessage(passwordRequirements);
      return;
    }
    if (_isSignUp && name.isEmpty) {
      _showMessage('Please enter your name.');
      return;
    }
    final signingUp = _isSignUp;
    if (signingUp) widget.onSignupInProgress(true);
    setState(() => _isLoading = true);
    try {
      if (_isSignUp) {
        if (_usingSound) await _score.pause();
        final destination = await _spaceJourney();
        if (!mounted || destination == null) return;
        await _saveOrbit(destination.state, destination.city);
        if (!mounted) return;
        final result = await _supabase.auth.signUp(
          email: email, password: password, data: {
            'name': name,
            'orbit_state': destination.state,
            'orbit_city': destination.city,
          },
        );
        if (result.session != null) {
          await _supabase.auth.signOut(scope: SignOutScope.local);
        }
        if (!mounted) return;
        _passwordController.clear();
        setState(() => _isSignUp = false);
        _showMessage(result.session == null
            ? 'Account created. Please sign in. If prompted, check your inbox.'
            : 'Account created. Please sign in.');
      } else {
        await _supabase.auth.signInWithPassword(email: email, password: password);
      }
    } on AuthException catch (e) {
      if (mounted) _showMessage(e.message);
    } catch (_) {
      if (mounted) _showMessage('Something went wrong. Please try again.');
    } finally {
      widget.onSignupInProgress(false);
      if (mounted) {
        setState(() => _isLoading = false);
        if (signingUp && _usingSound) {
          try { await _playScore(); } catch (_) {}
        }
      }
    }
  }

  Future<void> _showForgotPassword() async {
    if (_isLoading || _isResetEmailSending) return;
    var recoveryEmail = _emailController.text.trim();
    await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Reset your password'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Enter your account email. We will send you a secure password reset link.'),
              const SizedBox(height: 16),
              TextFormField(
                initialValue: recoveryEmail,
                onChanged: (value) => recoveryEmail = value,
                autofocus: true,
                keyboardType: TextInputType.emailAddress,
                autofillHints: const [AutofillHints.email],
                decoration: const InputDecoration(
                  labelText: 'Email address',
                  prefixIcon: Icon(Icons.mail_outline_rounded),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () async {
                final address = recoveryEmail.trim();
                if (!_isValidEmail(address)) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Enter a valid email address.')),
                  );
                  return;
                }
                if (_isResetEmailSending) return;
                _isResetEmailSending = true;
                try {
                  await _supabase.auth.resetPasswordForEmail(
                    address,
                    // The web app receives the recovery token at its own origin.
                    // Add each preview origin to Supabase Auth redirect allowlist
                    // before testing recovery on that preview.
                    redirectTo: kIsWeb ? '${Uri.base.origin}/' : null,
                  );
                  if (!mounted || !dialogContext.mounted) return;
                  Navigator.of(dialogContext).pop();
                  _showMessage('If an account exists for that email, check your inbox for a reset link.');
                } on AuthException catch (e) {
                  if (mounted) _showMessage(e.message);
                } catch (_) {
                  if (mounted) _showMessage('Could not send the reset link. Please try again.');
                } finally {
                  _isResetEmailSending = false;
                }
              },
              child: const Text('Send reset link'),
            ),
          ],
        ),
      );
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    _nameController.dispose();
    _activityRefresh?.cancel();
    unawaited(_score.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const gold = Color(0xFFFFD679);
    final dark = ThemeData(
      brightness: Brightness.dark,
      colorScheme: ColorScheme.fromSeed(seedColor: gold, brightness: Brightness.dark),
      useMaterial3: true,
      inputDecorationTheme: InputDecorationThemeData(
        filled: true,
        fillColor: const Color(0xFF11121B),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(24)),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(24),
          borderSide: const BorderSide(color: Color(0xFF4A4B59)),
        ),
        contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 17),
      ),
    );
    return Theme(data: dark, child: Scaffold(
      backgroundColor: const Color(0xFF0A0910),
      body: ChatSpaceBackdrop(night: true, black: true, child: SafeArea(
        child: LayoutBuilder(builder: (context, constraints) {
          final desktop = constraints.maxWidth >= 860;
          final city = _orbitCity;
          final people = _activePeople;
          final region = city == null ? null : [city, if (_orbitState case final state?) state].join(', ');
          final pods = _activePods;
          final brand = Column(mainAxisSize: MainAxisSize.min, children: [
            ShaderMask(
              blendMode: BlendMode.dstIn,
              shaderCallback: (bounds) => const RadialGradient(
                radius: .78,
                colors: [Colors.white, Colors.white, Colors.transparent],
                stops: [0, .63, 1],
              ).createShader(bounds),
              child: Image.asset('assets/branding/orbit/orbyx-logo.webp',
                semanticLabel: 'Orbyx. Find people in your orbit.',
                fit: BoxFit.contain, filterQuality: FilterQuality.high),
            ),
            Wrap(alignment: WrapAlignment.center, spacing: 10, runSpacing: 8, children: [
              Chip(
                avatar: const Icon(Icons.location_on_outlined, size: 18),
                label: Text(region == null ? 'Choose your region during signup'
                    : people == null ? region : '$region · $people active'),
              ),
              Chip(
                avatar: const Icon(Icons.graphic_eq, size: 18),
                label: Text(pods == null ? 'Live Music Pods' : 'Live Music Pods · $pods active'),
              ),
              const Chip(
                avatar: Icon(Icons.sports_esports_outlined, size: 18),
                label: Text('Games Arena'),
              ),
            ]),
          ]);
          final form = ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: Container(
              padding: EdgeInsets.all(desktop ? 34 : 24),
              child: AutofillGroup(child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(_isSignUp ? 'Create your account' : 'Welcome back.',
                    style: const TextStyle(fontSize: 32, fontWeight: FontWeight.w800, letterSpacing: -1)),
                  const SizedBox(height: 24),
                  if (_isSignUp) ...[
                    TextField(controller: _nameController, enabled: !_isLoading,
                      autofillHints: const [AutofillHints.name],
                      textCapitalization: TextCapitalization.words, textInputAction: TextInputAction.next,
                      decoration: const InputDecoration(labelText: 'Name')),
                    const SizedBox(height: 14),
                  ],
                  TextField(controller: _emailController, enabled: !_isLoading,
                    keyboardType: TextInputType.emailAddress, textInputAction: TextInputAction.next,
                    autofillHints: const [AutofillHints.email],
                    decoration: const InputDecoration(labelText: 'Email')),
                  const SizedBox(height: 14),
                  TextField(controller: _passwordController, enabled: !_isLoading,
                    obscureText: _obscurePassword,
                    autofillHints: [_isSignUp ? AutofillHints.newPassword : AutofillHints.password],
                    onSubmitted: (_) => _handlePasswordSubmit(),
                    decoration: InputDecoration(labelText: 'Password',
                      helperText: _isSignUp ? passwordRequirements : null, helperMaxLines: 3,
                      suffixIcon: IconButton(
                        tooltip: _obscurePassword ? 'Show password' : 'Hide password',
                        onPressed: () => setState(() => _obscurePassword = !_obscurePassword),
                        icon: Icon(_obscurePassword ? Icons.visibility_outlined : Icons.visibility_off_outlined)))),
                  if (!_isSignUp)
                    Align(alignment: Alignment.centerRight, child: TextButton(
                      onPressed: _isLoading ? null : _showForgotPassword,
                      child: const Text('Forgot password?'))),
                  const SizedBox(height: 16),
                  FilledButton(
                    onPressed: _isLoading ? null : _handlePasswordSubmit,
                    style: FilledButton.styleFrom(backgroundColor: gold,
                      foregroundColor: const Color(0xFF17101A), minimumSize: const Size.fromHeight(54)),
                    child: _isLoading
                        ? const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2))
                        : Text(_isSignUp ? 'Launch New Ship' : 'Enter Orbit',
                            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                  ),
                  const SizedBox(height: 12),
                  if (const bool.fromEnvironment('GOOGLE_OAUTH_ENABLED'))
                    OutlinedButton(
                      onPressed: _isLoading ? null : () async {
                        try {
                          await _supabase.auth.signInWithOAuth(OAuthProvider.google,
                            redirectTo: kIsWeb ? '${Uri.base.origin}/' : null);
                        } catch (_) {
                          if (mounted) _showMessage('Google sign-in is unavailable. Try again.');
                        }
                      },
                      child: const Text('Continue with Google'),
                    ),
                  TextButton(
                    onPressed: _isLoading || _switchingSound ? null : _switchMode,
                    child: Text(_isSignUp ? 'Already have an account? Sign in' : 'New here? Create an account'),
                  ),
                ],
              )),
            ),
          );
          return Stack(children: [
            Center(child: SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(desktop ? 48 : 16, 58, desktop ? 48 : 16, 28),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1140),
                child: desktop
                    ? Row(children: [
                        Expanded(flex: 6, child: brand),
                        const SizedBox(width: 42),
                        Expanded(flex: 5, child: form),
                      ])
                    : Column(children: [
                        SizedBox(width: 410, child: brand),
                        const SizedBox(height: 20),
                        form,
                      ]),
              ),
            )),
            Positioned(top: 8, right: 12, child: IconButton(
              color: gold,
              tooltip: _usingSound ? 'Mute space score' : 'Play space score',
              onPressed: _isLoading || _switchingSound ? null : _toggleScore,
              icon: Icon(_usingSound ? Icons.volume_up_outlined : Icons.volume_off_outlined),
            )),
          ]);
        }),
      )),
    ));
  }

}

/// Shown only after Supabase verifies the recovery link and opens a session.
/// Do not ask for the old password or allow normal navigation before reset.
class PasswordResetScreen extends StatefulWidget {
  const PasswordResetScreen({super.key, required this.onFinished});
  final VoidCallback onFinished;

  @override
  State<PasswordResetScreen> createState() => _PasswordResetScreenState();
}

class _PasswordResetScreenState extends State<PasswordResetScreen> {
  final _password = TextEditingController();
  final _confirm = TextEditingController();
  bool _busy = false;
  bool _hidden = true;
  String? _error;

  @override
  void dispose() {
    _password.dispose();
    _confirm.dispose();
    super.dispose();
  }

  Future<void> _savePassword() async {
    if (_busy) return;
    final newPassword = _password.text;
    if (!isStrongPassword(newPassword)) {
      setState(() => _error = passwordRequirements);
      return;
    }
    if (newPassword != _confirm.text) {
      setState(() => _error = 'Passwords do not match.');
      return;
    }
    setState(() { _busy = true; _error = null; });
    try {
      await Supabase.instance.client.auth.updateUser(
        UserAttributes(password: newPassword),
      );
      // Recovery sessions must not be treated as regular sign-in.
      await Supabase.instance.client.auth.signOut(scope: SignOutScope.local);
      if (mounted) widget.onFinished();
    } on AuthException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) setState(() => _error = 'Unable to update password. Try again.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: const Color(0xFFFFF8F8),
    body: SafeArea(
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Card(
              child: Padding(
                padding: const EdgeInsets.all(26),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Icon(Icons.lock_reset_rounded, color: Color(0xFFA8325C), size: 48),
                    const SizedBox(height: 16),
                    const Text('Create a new password', textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800, color: Color(0xFF392733))),
                    const SizedBox(height: 8),
                    const Text('Choose a strong password for your Orbyx account.',
                      textAlign: TextAlign.center, style: TextStyle(color: Color(0xFF746B74))),
                    const SizedBox(height: 24),
                    TextField(
                      controller: _password,
                      obscureText: _hidden,
                      autofillHints: const [AutofillHints.newPassword],
                      decoration: InputDecoration(
                        labelText: 'New password',
                        suffixIcon: IconButton(
                          tooltip: _hidden ? 'Show password' : 'Hide password',
                          icon: Icon(_hidden ? Icons.visibility_off_outlined : Icons.visibility_outlined),
                          onPressed: () => setState(() => _hidden = !_hidden),
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    TextField(
                      controller: _confirm,
                      obscureText: _hidden,
                      autofillHints: const [AutofillHints.newPassword],
                      decoration: const InputDecoration(labelText: 'Confirm new password'),
                    ),
                    if (_error != null) ...[
                      const SizedBox(height: 12),
                      Text(_error!, style: const TextStyle(color: Color(0xFFAB304D))),
                    ],
                    const SizedBox(height: 22),
                    FilledButton(
                      onPressed: _busy ? null : _savePassword,
                      child: _busy
                        ? const SizedBox(width: 18, height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2))
                        : const Text('Update password'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
