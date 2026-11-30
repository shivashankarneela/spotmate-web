import 'dart:async';
import 'dart:ui' show ImageFilter;
import 'dart:math' as math;
import 'package:audioplayers/audioplayers.dart';
import 'package:spotmate/core/widgets/orbyx_cosmic_background.dart';
import 'package:spotmate/core/account_validation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import '../../chat/presentation/chat_space_backdrop.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class PlanetSpec {
  const PlanetSpec({
    required this.name,
    required this.subtitle,
    required this.gradientColors,
    required this.isHabitable,
    required this.rejectionReason,
    this.hdAssetPath,
    this.hasRing = false,
  });

  final String name;
  final String subtitle;
  final List<Color> gradientColors;
  final bool isHabitable;
  final String rejectionReason;
  /// Optional HD planet PNG/WebP path (e.g. 'assets/planets/earth.webp')
  final String? hdAssetPath;
  final bool hasRing;
}

const List<PlanetSpec> kSolarSystemPlanets = [
  PlanetSpec(
    name: 'Mercury',
    subtitle: '57.9M km from Sun',
    gradientColors: [Color(0xFFD6CEC2), Color(0xFF7D746A)],
    isHabitable: false,
    rejectionReason: 'Mercury hits 430°C — way too hot! Let\'s land on Earth!',
  ),
  PlanetSpec(
    name: 'Venus',
    subtitle: '108.2M km from Sun',
    gradientColors: [Color(0xFFF3C982), Color(0xFFB56E32)],
    isHabitable: false,
    rejectionReason: 'Venus has acid-rain clouds and zero cafés — let\'s land on Earth!',
  ),
  PlanetSpec(
    name: 'Earth',
    subtitle: 'Habitable · Live Orbit Active',
    gradientColors: [Color(0xFF38BDF8), Color(0xFF1D4ED8), Color(0xFF10B981)],
    isHabitable: true,
    rejectionReason: '',
  ),
  PlanetSpec(
    name: 'Mars',
    subtitle: '227.9M km from Sun',
    gradientColors: [Color(0xFFF97316), Color(0xFF991B1B)],
    isHabitable: false,
    rejectionReason: 'Mars has great views but zero Wi-Fi — let\'s land on Earth!',
  ),
  PlanetSpec(
    name: 'Jupiter',
    subtitle: '778.5M km from Sun',
    gradientColors: [Color(0xFFE9B384), Color(0xFFB85D3B), Color(0xFF7C3A21)],
    isHabitable: false,
    rejectionReason: 'Jupiter isn\'t inhabitable yet — let\'s land on Earth!',
  ),
  PlanetSpec(
    name: 'Saturn',
    subtitle: '1.43B km from Sun',
    gradientColors: [Color(0xFFF4DC98), Color(0xFFC29B48)],
    isHabitable: false,
    hasRing: true,
    rejectionReason: 'Saturn has cool rings but no solid ground — let\'s land on Earth!',
  ),
  PlanetSpec(
    name: 'Uranus',
    subtitle: '2.87B km from Sun',
    gradientColors: [Color(0xFFA5F3FC), Color(0xFF0891B2)],
    isHabitable: false,
    rejectionReason: 'Uranus is -195°C — too frozen to chill! Let\'s land on Earth!',
  ),
  PlanetSpec(
    name: 'Neptune',
    subtitle: '4.50B km from Sun',
    gradientColors: [Color(0xFF60A5FA), Color(0xFF1E3A8A)],
    isHabitable: false,
    rejectionReason: 'Neptune has supersonic winds — hard to hear music! Let\'s land on Earth!',
  ),
  PlanetSpec(
    name: 'Pluto',
    subtitle: '5.90B km from Sun',
    gradientColors: [Color(0xFFD6C7BC), Color(0xFF6B5B53)],
    isHabitable: false,
    rejectionReason: 'Pluto is way out in deep space — let\'s head to Earth for now!',
  ),
];

const Map<String, List<String>> kOrbyxStatesAndCities = {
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

/// Lightweight audio hook — connect `audioplayers` AudioPlayer to play
/// `assets/audio/jet_loop.mp3` when Launch Ship is pressed.
class JetSoundHook {
  final player = AudioPlayer();
  bool isMuted = false;

  Future<void> startJetLoop() async {
    if (isMuted) return;
    try {
      await player.setReleaseMode(ReleaseMode.loop);
      await player.play(AssetSource('branding/orbit/thruster.mp3'), volume: .42);
    } catch (_) {}
  }

  Future<void> stopJetLoop() async {
    try { await player.stop(); } catch (_) {}
  }

  Future<void> deploy() async {
    await stopJetLoop();
    if (isMuted) return;
    try {
      await player.setReleaseMode(ReleaseMode.release);
      await player.play(AssetSource('branding/orbit/canopy.mp3'), volume: .5);
    } catch (_) {}
  }
}

enum _Step { enterPlanet, lockCoordinates, deployCapsule, deployParachute }

class OrbyxSpaceDescentV2 extends StatefulWidget {
  const OrbyxSpaceDescentV2({
    super.key,
    required this.onAuthorizedLanding,
    this.jetSound,
    this.onSoundChanged,
  });

  final void Function(String stateName, String cityName, String username)
      onAuthorizedLanding;
  final JetSoundHook? jetSound;
  final ValueChanged<bool>? onSoundChanged;

  @override
  State<OrbyxSpaceDescentV2> createState() => _OrbyxSpaceDescentV2State();
}

class _OrbyxSpaceDescentV2State extends State<OrbyxSpaceDescentV2>
    with TickerProviderStateMixin {
  static const _obsidian = Colors.black;
  static const _gold = Color(0xFFFFC845);
  static const _cyan = Color(0xFF28D7FF);
  static const _magenta = Color(0xFFE83E8C);
  static const _alertRed = Color(0xFFE11D48);

  late final AnimationController _starCtrl;
  late final PageController _planetPageCtrl;
  bool _deploying = false;
  late final JetSoundHook _sound;

  _Step _step = _Step.enterPlanet;
  int _activePlanetIdx = 2; // Start centered on Earth (Mercury..Pluto scrollable)
  String? _rejectionToast;

  String _continent = 'Asia';
  String _country = 'India';
  String _state = 'Telangana';
  bool _soundMuted = false;

  @override
  void initState() {
    super.initState();
    _sound = widget.jetSound ?? JetSoundHook();
    _soundMuted = _sound.isMuted;
    _planetPageCtrl = PageController(initialPage: 2, viewportFraction: 0.77);
    _starCtrl = AnimationController(vsync: this, duration: const Duration(seconds: 24))
      ..repeat();
  }

  @override
  void dispose() {
    _sound.player.dispose();
    _planetPageCtrl.dispose();
    _starCtrl.dispose();
    super.dispose();
  }

  Widget _art(String name) => Expanded(child: RepaintBoundary(
    child: AnimatedBuilder(
      animation: _starCtrl,
      child: name == 'parachute' ? _nasaScene('parachute') : Image.asset(
        'assets/branding/orbit/$name.webp',
        fit: BoxFit.contain, filterQuality: FilterQuality.high),
      builder: (context, child) {
        final reduced = MediaQuery.disableAnimationsOf(context);
        final phase = _starCtrl.value * math.pi * 2;
        return Transform.translate(
          offset: reduced ? Offset.zero :
            Offset(math.sin(phase) * 5.5, math.cos(phase) * 7),
          child: Transform.rotate(
            angle: reduced ? 0 : math.sin(phase) * .012,
            child: child),
        );
      },
    ),
  ));

  // Approved hero art is bundled with the app for crisp, predictable
  // mobile rendering, including offline and restricted-network use.
  Widget _nasaScene(String kind) => Image.asset(
    kind == 'rocket'
      ? 'assets/branding/orbit/orbyx_rocket_hero.webp'
      : 'assets/branding/orbit/orbyx_parachute_hero.webp',
    fit: BoxFit.contain,
    filterQuality: FilterQuality.high,
    errorBuilder: (_, __, ___) => Image.asset(
      'assets/branding/orbit/${kind == 'rocket' ? 'capsule' : 'parachute'}.webp',
      fit: BoxFit.contain, filterQuality: FilterQuality.high),
  );

  int get _stepIndex => _step.index;

  void _moveToPlanet(int index) {
    if (!_planetPageCtrl.hasClients || index < 0 || index >= kSolarSystemPlanets.length) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      _planetPageCtrl.jumpToPage(index);
    } else {
      _planetPageCtrl.animateToPage(index, duration: const Duration(milliseconds: 440),
        curve: Curves.easeOutCubic);
    }
  }

  void _onPlanetTapped(PlanetSpec p) {
    if (!p.isHabitable) {
      setState(() => _rejectionToast = p.rejectionReason);
      return;
    }
    setState(() {
      _rejectionToast = null;
      _step = _Step.lockCoordinates;
    });
  }

  Future<void> _launchShip() async {
    if (!mounted) return;
    setState(() { _deploying = false; _step = _Step.deployCapsule; });
    // Keep the original rocket artwork; do not initialize or play video.
    if (!_soundMuted) await _sound.startJetLoop();
  }

  Future<void> _deployCapsule() async {
    if (_deploying) return;
    final animated = !MediaQuery.disableAnimationsOf(context);
    setState(() => _deploying = true);
    if (animated) await Future<void>.delayed(const Duration(milliseconds: 450));
    if (!mounted) return;
    await _sound.deploy();
    if (mounted) setState(() => _step = _Step.deployParachute);
  }

  Future<void> _onCityTapped(String city) async {
    final existingSession = Supabase.instance.client.auth.currentSession;
    if (existingSession != null) {
      widget.onAuthorizedLanding(
        _state,
        city,
        existingSession.user.userMetadata?['username']?.toString() ?? 'Explorer',
      );
      return;
    }

    // Show Red "AUTHORIZATION REQUIRED" Registration Modal
    final username = await showDialog<String>(
      context: context,
      barrierDismissible: true,
      builder: (_) => _AuthorizationRequiredDialog(
        stateName: _state,
        cityName: city,
      ),
    );

    if (username != null && mounted) {
      if (username == '__orbyx_existing_login__') {
        widget.onAuthorizedLanding('__orbyx_existing_login__', '', '');
      } else {
        widget.onAuthorizedLanding(_state, city, username);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF050B1D),
      body: OrbyxCosmicBackground(
        earthHorizon: _step == _Step.deployParachute,
        pureBlack: _step != _Step.deployParachute,
        density: .48, child: Stack(
        fit: StackFit.expand,
        children: [
          // Parallax Starfield / Cloud Warp
          AnimatedBuilder(
            animation: _starCtrl,
            builder: (_, __) => RepaintBoundary(child: CustomPaint(
              painter: _SpaceBgPainter(
                progress: _starCtrl.value,
                warp: _step == _Step.deployCapsule ? 2.2 : 1.0,
              ),
            )),
          ),

          SafeArea(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 460),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
                  child: Column(
                    children: [
                      // One compact header: brand, progress, music.
                      SizedBox(height: 46, child: Row(children: [
                        const Text('Orbyx', style: TextStyle(
                          color: Color(0xFFF6F5FC), fontSize: 22,
                          fontWeight: FontWeight.w800)),
                        const SizedBox(width: 12),
                        Expanded(child: Row(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: List.generate(4, (i) => AnimatedContainer(
                            duration: const Duration(milliseconds: 220),
                            height: 5, width: i == _stepIndex ? 22 : 13,
                            margin: const EdgeInsets.symmetric(horizontal: 3),
                            decoration: BoxDecoration(
                              color: i == _stepIndex ? _gold : const Color(0xFF59647F),
                              borderRadius: BorderRadius.circular(5)),
                          )),
                        )),
                        const SizedBox(width: 6),
                        IconButton(
                          tooltip: _soundMuted ? 'Unmute music' : 'Mute music',
                          visualDensity: VisualDensity.compact,
                          icon: Icon(_soundMuted ? Icons.volume_off_rounded
                            : Icons.volume_up_rounded, color: _gold, size: 22),
                          onPressed: () {
                            setState(() {
                              _soundMuted = !_soundMuted;
                              _sound.isMuted = _soundMuted;
                            });
                            widget.onSoundChanged?.call(_soundMuted);
                            if (_step == _Step.deployCapsule) {
                              if (_soundMuted) {
                                unawaited(_sound.stopJetLoop());
                              } else {
                                unawaited(_sound.startJetLoop());
                              }
                            }
                          },
                        ),
                      ])),
                      const SizedBox(height: 5),

                      Expanded(child: LayoutBuilder(builder: (context, box) => SingleChildScrollView(
                        child: SizedBox(height: math.max(box.maxHeight, 560.0), child: AnimatedSwitcher(
                          duration: Duration(milliseconds: MediaQuery.disableAnimationsOf(context) ? 0 : 620),
                          switchInCurve: Curves.easeOutCubic,
                          switchOutCurve: Curves.easeInCubic,
                          transitionBuilder: (child, animation) => FadeTransition(
                            opacity: animation,
                            child: ScaleTransition(
                              scale: Tween(begin: .965, end: 1.0).animate(animation),
                              child: child,
                            ),
                          ),
                          child: switch (_step) {
                            _Step.enterPlanet => _buildScreen1Planets(),
                            _Step.lockCoordinates => _buildScreen2Earth(),
                            _Step.deployCapsule => _buildScreen3Capsule(),
                            _Step.deployParachute => _buildScreen4Parachute(),
                          },
                        ))))),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      )),
    );
  }

  // User-approved transparent HD planet assets, bundled locally to avoid
  // remote atlas cropping, broken image CDN requests, and rectangular frames.
  Widget _fallbackPlanet(PlanetSpec planet) => Center(
    child: AspectRatio(aspectRatio: 1, child: DecoratedBox(
      decoration: BoxDecoration(shape: BoxShape.circle,
        gradient: RadialGradient(
          center: const Alignment(-.35, -.30), radius: .86,
          colors: [planet.gradientColors.first,
            planet.gradientColors.last, const Color(0xFF000000)],
          stops: const [0, .58, 1]),
      ),
    )),
  );

  Widget _planetArtwork(PlanetSpec planet, int index, {double height = 232}) {
    final asset = 'assets/branding/orbit/real_planets/${planet.name.toLowerCase()}.webp';
    return SizedBox(
      width: height,
      height: height,
      child: RepaintBoundary(
        child: Image.asset(asset,
          alignment: Alignment.center,
          fit: BoxFit.contain,
          filterQuality: FilterQuality.high,
          gaplessPlayback: true,
          semanticLabel: '${planet.name} planet in space',
          errorBuilder: (_, __, ___) => _fallbackPlanet(planet),
        ),
      ),
    );
  }

  Widget _buildScreen1Planets() {
    final planet = kSolarSystemPlanets[_activePlanetIdx];
    final distance = planet.isHabitable ? '149.6M km from Sun' : planet.subtitle;
    return LayoutBuilder(builder: (context, area) {
      final compact = area.maxHeight < 590;
      final heroHeight = compact ? 178.0 : 232.0;
      return Column(key: const ValueKey('s1'), children: [
        const Text('Choose Your Planet',
          textAlign: TextAlign.center,
          style: TextStyle(color: Colors.white, fontSize: 30,
            fontWeight: FontWeight.w800)),
        const SizedBox(height: 5),
        const Text('Pick a planet that represents your space in Orbyx.',
          textAlign: TextAlign.center,
          style: TextStyle(color: Color(0xFFC7C8CF), fontSize: 13)),
        const SizedBox(height: 10),
        Expanded(child: PageView.builder(
          scrollBehavior: const MaterialScrollBehavior().copyWith(
            dragDevices: {PointerDeviceKind.mouse, PointerDeviceKind.touch,
              PointerDeviceKind.trackpad, PointerDeviceKind.stylus}),
          controller: _planetPageCtrl,
          itemCount: kSolarSystemPlanets.length,
          onPageChanged: (index) => setState(() {
            _activePlanetIdx = index;
            _rejectionToast = null;
          }),
          itemBuilder: (context, index) {
            final current = kSolarSystemPlanets[index];
            final selected = _activePlanetIdx == index;
            return Semantics(
              label: current.name, selected: selected,
              child: GestureDetector(
                onTap: selected
                  ? () => _onPlanetTapped(current)
                  : () => _moveToPlanet(index),
                child: Center(child: AnimatedScale(
                  scale: selected ? 1.0 : .75,
                  duration: const Duration(milliseconds: 260),
                  curve: Curves.easeOutCubic,
                  child: RepaintBoundary(child:
                    _planetArtwork(current, index, height: heroHeight)),
                )),
              ),
            );
          },
        )),
        const SizedBox(height: 4),
        Text(planet.name,
          textAlign: TextAlign.center,
          style: const TextStyle(color: Colors.white,
            fontSize: 29, fontWeight: FontWeight.w800)),
        const SizedBox(height: 4),
        const Text('Distance from Sun',
          style: TextStyle(fontSize: 12, color: Color(0xFFB8BCC7))),
        const SizedBox(height: 4),
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          const Icon(Icons.wb_sunny_outlined,
            size: 19, color: Color(0xFFE8EAF2)),
          const SizedBox(width: 8),
          Text(distance,
            style: const TextStyle(color: Color(0xFFE8EAF2),
              fontWeight: FontWeight.w700, fontSize: 17)),
        ]),
        const SizedBox(height: 12),
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          for (var i = 0; i < kSolarSystemPlanets.length; i++)
            InkWell(onTap: () => _moveToPlanet(i),
              child: Padding(padding: const EdgeInsets.all(7),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  width: i == _activePlanetIdx ? 10 : 7,
                  height: i == _activePlanetIdx ? 10 : 7,
                  decoration: BoxDecoration(
                    color: i == _activePlanetIdx
                      ? _gold : const Color(0xFF53565F),
                    shape: BoxShape.circle),
                ))),
        ]),
        const SizedBox(height: 3),
        const Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          Icon(Icons.swipe_rounded, color: Color(0xFFC9AA75), size: 17),
          SizedBox(width: 8),
          Text('Swipe to explore planets',
            style: TextStyle(color: Color(0xFFB8BCC7), fontSize: 12)),
        ]),
        const SizedBox(height: 16),
        SizedBox(width: double.infinity, child: FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: _gold,
            foregroundColor: const Color(0xFF111111),
            minimumSize: Size.fromHeight(compact ? 46 : 55),
            shape: const StadiumBorder()),
          onPressed: () => _onPlanetTapped(planet),
          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            Flexible(child: Text('Continue with ${planet.name}',
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.w800,
                fontSize: 16))),
            const SizedBox(width: 10),
            const Icon(Icons.arrow_forward_rounded),
          ]),
        )),
        if (_rejectionToast != null) Padding(
          padding: const EdgeInsets.only(top: 9),
          child: Text(_rejectionToast!,
            textAlign: TextAlign.center,
            style: const TextStyle(color: Color(0xFFFFD679),
              fontSize: 12)),
        ),
        const SizedBox(height: 8),
        const Text('Planet imagery: Orbyx HD planet collection',
          style: TextStyle(color: Color(0xFF777E8D), fontSize: 9)),
      ]);
    });
  }

  // SCREEN 2: Live Earth View + Continent/Country Dropdowns
  /// Earth-entry art stays inside the real Flutter flow, not on the planet carousel.
  /// The approved artwork is expected in the bundled Orbyx assets.
  Widget _entryArtwork({required bool rocket}) {
    final newPath = rocket
        ? 'assets/branding/orbit/orbyx_rocket_descent.webp'
        : 'assets/branding/orbit/orbyx_capsule_india.webp';
    final previousPath = rocket
        ? 'assets/branding/orbit/orbyx_rocket_hero.webp'
        : 'assets/branding/orbit/orbyx_parachute_hero.webp';
    return Expanded(child: LayoutBuilder(builder: (context, bounds) {
      final reduced = MediaQuery.disableAnimationsOf(context);
      return RepaintBoundary(child: AnimatedBuilder(
        animation: _starCtrl,
        child: Image.asset(newPath,
          fit: BoxFit.contain,
          filterQuality: FilterQuality.high,
          errorBuilder: (_, __, ___) => Image.asset(previousPath,
            fit: BoxFit.contain, filterQuality: FilterQuality.high)),
        builder: (context, child) {
          final phase = _starCtrl.value * math.pi * 2;
          final direction = rocket ? 1.0 : .55;
          final vertical = reduced ? 0.0 : (7 * math.sin(phase)) * direction;
          return Transform.translate(offset: Offset(0, vertical),
            child: ShaderMask(
              blendMode: BlendMode.dstIn,
              shaderCallback: (rect) => const LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                stops: [0, .06, .89, 1],
                colors: [Colors.transparent, Colors.white,
                  Colors.white, Colors.transparent],
              ).createShader(rect),
              child: child,
            ),
          );
        },
      ));
    }));
  }

  Widget _entryTitle(String heading, String description) =>
    Column(children: [
      Text(heading, textAlign: TextAlign.center,
        style: const TextStyle(color: Colors.white,
          fontSize: 29, fontWeight: FontWeight.w800)),
      const SizedBox(height: 9),
      Text(description, textAlign: TextAlign.center,
        style: const TextStyle(color: Color(0xFFC4C9D6),
          fontSize: 13, height: 1.4)),
      const SizedBox(height: 12),
    ]);

  Widget _entryLocation(String subtitle) =>
    Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
      decoration: BoxDecoration(
        color: const Color(0xF0141C2A),
        border: Border.all(color: const Color(0xFF677D9E)),
        borderRadius: BorderRadius.circular(24)),
      child: Row(children: [
        const Icon(Icons.location_on, color: _gold, size: 27),
        const SizedBox(width: 14),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('India', style: TextStyle(color: Colors.white,
              fontSize: 19, fontWeight: FontWeight.w800)),
            Text(subtitle, style: const TextStyle(
              color: Color(0xFFBCC6D6), fontSize: 12)),
          ])),
        const Icon(Icons.keyboard_arrow_down, color: Color(0xFFBEC8DD)),
      ]),
    );

  Widget _entryButton(String title, VoidCallback? onPressed) =>
    SizedBox(width: double.infinity, child: ElevatedButton.icon(
      style: ElevatedButton.styleFrom(
        backgroundColor: _gold,
        foregroundColor: _obsidian,
        minimumSize: const Size(double.infinity, 54),
        shape: const StadiumBorder()),
      onPressed: onPressed,
      icon: const Icon(Icons.arrow_forward_rounded),
      label: Text(title, style: const TextStyle(
        fontSize: 16, fontWeight: FontWeight.w800)),
    ));

  // SCREEN 2: Rocket descends nose-first toward India's night-side Earth.
  Widget _buildScreen2Earth() => Column(
    key: const ValueKey('s2'),
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _entryTitle('Deploy Rocket',
        'Your rocket is approaching Earth. Get ready to land and start exploring.'),
      _entryArtwork(rocket: true),
      const SizedBox(height: 12),
      _entryLocation('Landing region'),
      const SizedBox(height: 14),
      _entryButton('Deploy & Land', _launchShip),
    ],
  );

  // SCREEN 3: Detached capsule close to India, followed by state selection.
  Widget _buildScreen3Capsule() {
    final states = kOrbyxStatesAndCities.keys.toList();
    return Column(
      key: const ValueKey('s3'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _entryTitle('Capsule Arrival',
          'Your Orbyx capsule is approaching India. Get ready to begin your journey.'),
        _entryArtwork(rocket: false),
        const SizedBox(height: 10),
        _NeonDropdown(
          prefix: 'State: ',
          value: _state,
          items: states,
          borderColor: _gold,
          onChanged: (value) => setState(() => _state = value!),
        ),
        const SizedBox(height: 12),
        _entryButton('Deploy Capsule',
          _deploying ? null : () { _deployCapsule(); }),
      ],
    );
  }

  // SCREEN 4: Deploy Parachute + City Pills (Triggers Red Authorization Gate)
  Widget _buildScreen4Parachute() {
    final cities = kOrbyxStatesAndCities[_state] ?? const ['Hyderabad', 'Warangal'];
    return Column(
      key: const ValueKey('s4'),
      children: [
        const Text(
          'Deploy Parachute',
          textAlign: TextAlign.center,
          style: TextStyle(color: Colors.white, fontSize: 30, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 12),
        _art('parachute'),
        const SizedBox(height: 22),
        Wrap(
          spacing: 12,
          runSpacing: 12,
          alignment: WrapAlignment.center,
          children: List.generate(cities.length, (i) {
            final city = cities[i];
            final accent = i.isEven ? _gold : _magenta;
            return OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                foregroundColor: Colors.white,
                side: BorderSide(color: accent, width: 1.8),
                backgroundColor: accent.withValues(alpha: 0.14),
                padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                shape: const StadiumBorder(),
              ),
              onPressed: () => _onCityTapped(city),
              icon: Icon(Icons.location_on_outlined, color: accent, size: 18),
              label: Text(city, style: const TextStyle(fontWeight: FontWeight.w700)),
            );
          }),
        ),
        const SizedBox(height: 20),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            gradient: const LinearGradient(colors: [Color(0xDA203555), Color(0xED0D1931)]),
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: _gold.withValues(alpha: .65)),
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  'Explore the People in $_state',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const CircleAvatar(backgroundColor: _cyan, child: Icon(Icons.person, color: _obsidian)),
              const SizedBox(width: 6),
              const CircleAvatar(backgroundColor: _magenta, child: Icon(Icons.person, color: Colors.white)),
            ],
          ),
        ),
        const SizedBox(height: 12),
        // Preview of 4-Tab Bottom Shell
        Container(
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(
            border: Border(top: BorderSide(color: Colors.white.withValues(alpha: 0.12))),
          ),
          child: const Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: [
              _MiniTab(Icons.explore_rounded, 'Explore', active: true),
              _MiniTab(Icons.favorite_outline_rounded, 'Matches'),
              _MiniTab(Icons.chat_bubble_outline_rounded, 'Chats'),
              _MiniTab(Icons.person_outline_rounded, 'Account'),
            ],
          ),
        ),
      ],
    );
  }
}

/// Red "AUTHORIZATION REQUIRED" Registration Gate (Email + Username + Passkey)
class _AuthorizationRequiredDialog extends StatefulWidget {
  const _AuthorizationRequiredDialog({
    required this.stateName,
    required this.cityName,
  });

  final String stateName;
  final String cityName;

  @override
  State<_AuthorizationRequiredDialog> createState() =>
      _AuthorizationRequiredDialogState();
}

class _AuthorizationRequiredDialogState extends State<_AuthorizationRequiredDialog> {
  static const _alertRed = Color(0xFFE11D48);
  final _emailCtrl = TextEditingController();
  final _usernameCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();
  final _confirmPasswordCtrl = TextEditingController();
  final _passkeyCtrl = TextEditingController();
  final _confirmPasskeyCtrl = TextEditingController();

  bool _obscure = true;
  bool _submitting = false;
  String? _error;

  @override
  void dispose() {
    _emailCtrl.dispose();
    _usernameCtrl.dispose();
    _passwordCtrl.dispose();
    _confirmPasswordCtrl.dispose();
    _passkeyCtrl.dispose();
    _confirmPasskeyCtrl.dispose();
    super.dispose();
  }

  Future<void> _register() async {
    final email = _emailCtrl.text.trim();
    final username = _usernameCtrl.text.trim();
    final password = _passwordCtrl.text;
    final passkey = _passkeyCtrl.text;

    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]{2,}$').hasMatch(email)) {
      setState(() => _error = 'Enter a valid email address.');
      return;
    }
    if (username.length < 3 || !isValidUsername(username)) {
      setState(() => _error = 'Username must be at least 3 characters.');
      return;
    }
    if (!isStrongPassword(password)) {
      setState(() => _error = passwordRequirements);
      return;
    }
    if (password != _confirmPasswordCtrl.text) {
      setState(() => _error = 'Passwords do not match.');
      return;
    }
    if (!RegExp(r'^\d{6}$').hasMatch(passkey)) {
      setState(() => _error = 'Choose a six-digit PASS KEY.');
      return;
    }
    if (passkey != _confirmPasskeyCtrl.text) {
      setState(() => _error = 'PASS KEY entries do not match.');
      return;
    }

    setState(() {
      _submitting = true;
      _error = null;
    });

    try {
      final response = await Supabase.instance.client.auth.signUp(
        email: email,
        password: password,
        data: {
          'orbyx_signup_pass_key': passkey,
          'username': username,
          'name': username,
          'orbit_state': widget.stateName,
          'orbit_city': widget.cityName,
        },
      );
      if (!mounted) return;
      if (response.session == null) {
        await showDialog<void>(context: context, builder: (d) => AlertDialog(
          title: const Text('Check your email'),
          content: const Text('Confirm your email, then sign in with your password. Your chosen PASS KEY is saved to your account.'),
          actions: [TextButton(onPressed: () => Navigator.pop(d), child: const Text('Continue'))]));
      }
      if (mounted) Navigator.of(context).pop(username);
    } on AuthException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) setState(() => _error = 'Registration failed. Please try again.');
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 20),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(26),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
          child: Container(
            constraints: BoxConstraints(maxWidth: 420, maxHeight: MediaQuery.sizeOf(context).height * .83),
            decoration: BoxDecoration(
              color: const Color(0xEE14111B),
              borderRadius: BorderRadius.circular(26),
              border: Border.all(color: _alertRed.withValues(alpha: 0.7), width: 1.5),
            ),
            child: SingleChildScrollView(child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Bold Red Authorization Required Banner
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
                  color: _alertRed,
                  child: const Row(
                    children: [
                      Icon(Icons.gpp_maybe_rounded, color: Colors.white, size: 22),
                      SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'AUTHORIZATION REQUIRED',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 14.5,
                            fontWeight: FontWeight.w900,
                            letterSpacing: 1.1,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

                Padding(
                  padding: const EdgeInsets.all(22),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        'Please register to land in ${widget.cityName}',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 16),
                      _AuthField(controller: _emailCtrl, hint: 'Email', icon: Icons.mail_outline_rounded),
                      const SizedBox(height: 12),
                      _AuthField(controller: _usernameCtrl, hint: 'Username', icon: Icons.alternate_email_rounded),
                      const SizedBox(height: 12),
                      _AuthField(
                        controller: _passwordCtrl,
                        hint: 'Create password',
                        icon: Icons.lock_outline_rounded,
                        obscure: _obscure,
                        suffix: IconButton(
                          icon: Icon(
                            _obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined,
                            color: Colors.white60, size: 19,
                          ),
                          onPressed: () => setState(() => _obscure = !_obscure),
                        ),
                      ),
                      const SizedBox(height: 12),
                      _AuthField(
                        controller: _confirmPasswordCtrl,
                        hint: 'Confirm password',
                        icon: Icons.lock_reset_rounded,
                        obscure: _obscure,
                      ),
                      const SizedBox(height: 12),
                      _AuthField(
                        controller: _passkeyCtrl,
                        hint: 'Create six-digit PASS KEY',
                        icon: Icons.pin_outlined,
                        obscure: true,
                        numericOnly: true,
                      ),
                      const SizedBox(height: 12),
                      _AuthField(
                        controller: _confirmPasskeyCtrl,
                        hint: 'Confirm PASS KEY',
                        icon: Icons.verified_user_outlined,
                        obscure: true,
                        numericOnly: true,
                      ),
                      const SizedBox(height: 6),
                      const Text('Use your PASS KEY on a linked device. Your password is available for account recovery.',
                        style: TextStyle(color: Colors.white70, fontSize: 11.5)),
                      if (_error != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 10),
                          child: Text(
                            _error!,
                            style: const TextStyle(color: Color(0xFFFF7597), fontSize: 13),
                          ),
                        ),
                      const SizedBox(height: 18),
                      ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: _alertRed,
                          foregroundColor: Colors.white,
                          minimumSize: const Size(double.infinity, 50),
                          shape: const StadiumBorder(),
                        ),
                        onPressed: _submitting ? null : _register,
                        child: Text(
                          _submitting ? 'Authorizing...' : 'Register & Land in ${widget.cityName} →',
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                      ),
                      const SizedBox(height: 8),
                      TextButton(
                        onPressed: _submitting ? null : () =>
                          Navigator.of(context).pop('__orbyx_existing_login__'),
                        child: const Text('Already have an account? Sign in',
                          style: TextStyle(color: Color(0xFFFFD679),
                            fontWeight: FontWeight.w700)),
                      ),
                    ],
                  ),
                ),
              ],
            )),
          ),
        ),
      ),
    );
  }
}

class _AuthField extends StatelessWidget {
  const _AuthField({
    required this.controller,
    required this.hint,
    required this.icon,
    this.obscure = false,
    this.numericOnly = false,
    this.suffix,
  });

  final TextEditingController controller;
  final String hint;
  final IconData icon;
  final bool obscure;
  final bool numericOnly;
  final Widget? suffix;

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      obscureText: obscure,
      keyboardType: numericOnly ? TextInputType.number : TextInputType.text,
      inputFormatters: numericOnly
        ? [FilteringTextInputFormatter.digitsOnly,
           LengthLimitingTextInputFormatter(6)]
        : null,
      style: const TextStyle(color: Colors.white, fontSize: 14.5),
      decoration: InputDecoration(
        hintText: hint,
        hintStyle: const TextStyle(color: Colors.white54),
        prefixIcon: Icon(icon, color: Colors.white60, size: 19),
        suffixIcon: suffix,
        filled: true,
        fillColor: Colors.white.withValues(alpha: 0.08),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(999),
          borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.18)),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(999),
          borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.18)),
        ),
      ),
    );
  }
}

class _NeonDropdown extends StatelessWidget {
  const _NeonDropdown({
    required this.prefix,
    required this.value,
    required this.items,
    required this.borderColor,
    required this.onChanged,
  });

  final String prefix;
  final String value;
  final List<String> items;
  final Color borderColor;
  final ValueChanged<String?> onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 4),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: borderColor, width: 1.5),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          value: value,
          isExpanded: true,
          dropdownColor: const Color(0xFF151322),
          iconEnabledColor: Colors.white,
          style: const TextStyle(color: Colors.white, fontSize: 15.5, fontWeight: FontWeight.w600),
          items: items
              .map((it) => DropdownMenuItem(value: it, child: Text('$prefix$it')))
              .toList(),
          onChanged: onChanged,
        ),
      ),
    );
  }
}

class _MiniTab extends StatelessWidget {
  const _MiniTab(this.icon, this.label, {this.active = false});
  final IconData icon;
  final String label;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final c = active ? const Color(0xFFFFC845) : Colors.white54;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, color: c, size: 20),
        const SizedBox(height: 2),
        Text(label, style: TextStyle(color: c, fontSize: 11, fontWeight: FontWeight.w600)),
      ],
    );
  }
}

class _SpaceBgPainter extends CustomPainter {
  _SpaceBgPainter({required this.progress, required this.warp});
  final double progress;
  final double warp;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = Colors.white.withValues(alpha: 0.5);
    final rng = math.Random(77);
    for (int i = 0; i < 70; i++) {
      final x = rng.nextDouble() * size.width;
      final y = (rng.nextDouble() * size.height + progress * size.height * warp * (0.3 + rng.nextDouble())) % size.height;
      canvas.drawCircle(Offset(x, y), 0.7 + rng.nextDouble() * 1.2, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _SpaceBgPainter old) =>
      old.progress != progress || old.warp != warp;
}
