import 'dart:async';
import 'package:flutter/services.dart';
import 'package:spotmate/core/orbyx_pass_key.dart';

import 'package:audioplayers/audioplayers.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../../core/widgets/orbyx_cosmic_background.dart';
import '../../onboarding/presentation/orbyx_space_onboarding_screen.dart';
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
  final _pinController = TextEditingController();
  final _supabase = Supabase.instance.client;
  bool _isSignUp = false;
  bool _recovery = false;
  int _misses = 0;
  bool _isLoading = false;
  bool _obscurePassword = true;
  bool _isResetEmailSending = false;
  bool _usingSound = true;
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
    if (_isLoading) return;
    widget.onSignupInProgress(true);
    setState(() { _isLoading = true; _isSignUp = true; });
    try {
      if (_usingSound) await _score.pause();
      if (!mounted) return;
      if (_usingSound) {
        try { await _playScore(); } catch (_) { /* Browser playback permissions vary. */ }
      }
      final destination = await Navigator.of(context).push<({String state,String city})>(
        MaterialPageRoute(builder: (route) => OrbyxSpaceDescentV2(
          jetSound: JetSoundHook()..isMuted = !_usingSound,
          onSoundChanged: (muted) {
            if (!mounted) return;
            setState(() => _usingSound = !muted);
            if (muted) {
              unawaited(_score.pause());
            } else {
              unawaited(_playScore());
            }
          },
          onAuthorizedLanding: (state,city,_) => Navigator.pop(route,(state:state,city:city)))));
      if (!mounted || destination == null) return;
      await _saveOrbit(destination.state,destination.city);
      if (_supabase.auth.currentSession != null) {
        await OrbyxPassKey.enroll();
        final key = await _supabase.rpc('my_orbyx_key');
        if (mounted && key is String) {
          await showDialog<void>(context: context, builder: (d) => AlertDialog(
            title: const Text('Your PASS KEY'), content: Text('$key\n\nFind it again under Account → Manage your account.'),
            actions: [TextButton(onPressed: () => Navigator.pop(d), child: const Text('Continue'))]));
        }
      } else if (mounted) {
        setState(() => _recovery = true);
      }
    } catch (_) {
      if (mounted) _showMessage('The journey was interrupted. Open Manage your account to set up your key after signing in.');
    } finally {
      if (mounted) {
        setState(() { _isSignUp = false; _isLoading = false; });
        if (_usingSound) { try { await _playScore(); } catch (_) {} }
        widget.onSignupInProgress(false);
      }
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

  bool _isValidEmail(String email) =>
      RegExp(r'^[^ @]+@[^ @]+[.][^ @]+$').hasMatch(email);

  Future<void> _handlePasswordSubmit() async {
    if (_isLoading) return;
    final handle = _emailController.text.trim();
    final pin = _pinController.text;
    if (!_recovery && !RegExp(r'^\d{6}$').hasMatch(pin)) {
      _showMessage('Enter your six-digit PASS KEY.');
      return;
    }
    if (_recovery && (handle.isEmpty || _passwordController.text.isEmpty)) {
      _showMessage('Enter your User ID or email and password.');
      return;
    }
    setState(() => _isLoading = true);
    try {
      if (_recovery) {
        if (handle.contains('@')) {
          await _supabase.auth.signInWithPassword(
            email: handle, password: _passwordController.text);
        } else if (!await OrbyxPassKey.recover(handle, _passwordController.text)) {
          if (mounted) _showMessage('Check your User ID and password.');
          return;
        }
        if (mounted) setState(() { _misses = 0; _pinController.clear(); });
        try { await OrbyxPassKey.enroll(); } catch (_) {}
      } else {
        // A missing trusted-device token is not an incorrect passkey attempt.
        if (!await OrbyxPassKey.hasTrustedDevice()) {
          if (mounted) setState(() { _recovery = true; _pinController.clear(); });
          if (mounted) _showMessage('This device is not linked. Sign in with your User ID and password.');
          return;
        }
        final signedIn = await OrbyxPassKey.login(pin);
        if (!mounted) return;
        if (signedIn) {
          setState(() { _misses = 0; _pinController.clear(); });
        } else {
          final attempts = _misses + 1;
          setState(() {
            _misses = attempts;
            _recovery = attempts >= 3;
            _pinController.clear();
          });
          _showMessage(_recovery
              ? 'Three incorrect PASS KEY attempts. Sign in with your User ID and password.'
              : 'Incorrect PASS KEY. ${3 - attempts} attempts remaining.');
        }
      }
    } catch (_) {
      if (mounted) _showMessage(_recovery
          ? 'Could not sign in. Check your credentials and connection.'
          : 'Could not verify PASS KEY. Check your connection and try again.');
    } finally {
      if (mounted) setState(() => _isLoading = false);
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
    _pinController.dispose();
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
        fillColor: const Color(0xEF111B34),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(28)),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(28),
          borderSide: const BorderSide(color: Color(0xFF7187B4), width: 1.2),
        ),
        contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 17),
      ),
    );
    return Theme(data: dark, child: Scaffold(
      backgroundColor: const Color(0xFF060B1B),
      body: OrbyxCosmicBackground(earthHorizon: false, pureBlack: true,
        density: .48, child: SafeArea(
        child: LayoutBuilder(builder: (context, constraints) {
          final desktop = constraints.maxWidth >= 860;
          final city = _orbitCity;
          final people = _activePeople;
          final region = city == null ? null : [city, if (_orbitState case final state?) state].join(', ');
          final pods = _activePods;
          Widget featureChip(IconData icon, String title) => OrbyxGlassPanel(
            highlight: true, radius: 24,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(icon, size: 19, color: gold),
              const SizedBox(width: 8),
              Text(title, style: const TextStyle(
                color: Color(0xFFF5F1E9), fontWeight: FontWeight.w600)),
            ]),
          );
          final brand = Column(mainAxisSize: MainAxisSize.min, children: [
            OrbyxBrandLogo(width: desktop ? 420 : 290),
            const SizedBox(height: 5),
            const Text('Find people in your orbit',
              textAlign: TextAlign.center, style: TextStyle(
                color: Color(0xFFF4F4FE), fontSize: 20,
                fontWeight: FontWeight.w700, letterSpacing: .12)),
            const SizedBox(height: 18),
            OrbyxGlassPanel(highlight: true, radius: 24,
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 13),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                const Icon(Icons.location_on_outlined, color: gold),
                const SizedBox(width: 9),
                Flexible(child: Text(region ?? 'Choose a region during signup',
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Color(0xFFF5F1E9),
                    fontSize: 16, fontWeight: FontWeight.w600))),
              ]),
            ),
            const SizedBox(height: 14),
            Wrap(alignment: WrapAlignment.center, spacing: 10, runSpacing: 10,
              children: [
                featureChip(Icons.graphic_eq_rounded, 'Live Music Pods'),
                featureChip(Icons.sports_esports_outlined, 'Games Arena'),
              ]),
          ]);
          final form = ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: Container(
              padding: EdgeInsets.all(desktop ? 34 : 18),
              child: AutofillGroup(child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (!_recovery) ...[
                    TextField(controller: _pinController, enabled: !_isLoading,
                      keyboardType: TextInputType.number, obscureText: true,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly,
                        LengthLimitingTextInputFormatter(6)],
                      onSubmitted: (_) => _handlePasswordSubmit(),
                      decoration: const InputDecoration(labelText: 'PASS KEY',
                        hintText: 'Enter your key')),
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton(
                        onPressed: _isLoading ? null : () => setState(() {
                          _recovery = true;
                          _pinController.clear();
                        }),
                        child: const Text('Sign in with User ID and password',
                          style: TextStyle(color: Color(0xFFFFD679),
                            fontSize: 12)),
                      ),
                    ),
                  ],
                  if (_recovery) ...[
                    TextButton.icon(
                      onPressed: _isLoading ? null : () => setState(() { _recovery = false; _misses = 0; }),
                      icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 15),
                      label: const Text('PASS KEY'),
                    ),
                    TextField(controller: _emailController, enabled: !_isLoading, autofillHints: const [AutofillHints.username],
                      decoration: const InputDecoration(labelText: 'User ID, username, or email')),
                    const SizedBox(height:14),
                    TextField(controller: _passwordController, enabled: !_isLoading, obscureText:_obscurePassword,
                      autofillHints: const [AutofillHints.password], onSubmitted: (_) => _handlePasswordSubmit(),
                      decoration: InputDecoration(labelText:'Password',suffixIcon: IconButton(tooltip:'Toggle password visibility',
                        onPressed:()=>setState(()=>_obscurePassword=!_obscurePassword), icon:Icon(_obscurePassword?Icons.visibility_outlined:Icons.visibility_off_outlined)))),
                    TextButton(onPressed:_isLoading?null:_showForgotPassword,child:const Text('Forgot password?')),
                  ],
                  const SizedBox(height: 16),
                  FilledButton(
                    onPressed: _isLoading ? null : _handlePasswordSubmit,
                    style: FilledButton.styleFrom(backgroundColor: gold,
                      foregroundColor: const Color(0xFF17101A), minimumSize: const Size.fromHeight(58),
                      shape: const StadiumBorder(), elevation: 7,
                      shadowColor: Color(0x77FFCE61)),
                    child: _isLoading
                        ? const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2))
                        : Text(_isSignUp ? 'Launch New Ship' : 'Enter Orbit',
                            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                  ),
                  const SizedBox(height: 12),
                  if (_recovery && const bool.fromEnvironment('GOOGLE_OAUTH_ENABLED'))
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
                    child: Text(_isSignUp ? 'Sign in' : 'Join Orbyx',
                      style: const TextStyle(color: gold, fontWeight: FontWeight.w800,
                        fontSize: 18)),
                  ),
                ],
              )),
            ),
          );
          return Stack(children: [
            Center(child: SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(desktop ? 48 : 16, desktop ? 48 : 22,
                desktop ? 48 : 16, 32),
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
                        const SizedBox(height: 28),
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
