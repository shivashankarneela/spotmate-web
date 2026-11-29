import 'dart:async';
import 'dart:ui' show ImageFilter;
import 'dart:math' as math;
import 'package:audioplayers/audioplayers.dart';
import 'package:spotmate/core/widgets/orbyx_cosmic_background.dart';
import 'package:spotmate/core/account_validation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';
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
    _planetPageCtrl = PageController(initialPage: 2, viewportFraction: 0.64);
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
    child: TweenAnimationBuilder<double>(
      duration: Duration(milliseconds: MediaQuery.disableAnimationsOf(context) ? 0 : 1900),
      tween: Tween(begin: .96, end: 1.0), curve: Curves.easeOutCubic,
      builder: (_, scale, child) => Transform.scale(scale: scale, child: child),
      child: ShaderMask(
        blendMode: BlendMode.dstIn,
        shaderCallback: (rect) => const RadialGradient(
          radius: .78,
          colors: [Colors.white, Colors.white, Color(0xDDFFFFFF), Colors.transparent],
          stops: [0, .52, .78, 1],
        ).createShader(rect),
        child: name == 'parachute' ? _nasaScene('parachute') : Image.asset(
          'assets/branding/orbit/$name.webp',
          fit: BoxFit.contain, filterQuality: FilterQuality.high),
      ),
    ),
  ));

  // Genuine NASA photography, kept as a separate layer over the cosmic scene.
  // Wikimedia hosts these NASA/public-domain images with stable file redirects.
  // The original local illustrations remain as offline fallbacks.
  Widget _nasaScene(String kind) {
    final isRocket = kind == 'rocket';
    final source = isRocket
      ? 'https://commons.wikimedia.org/wiki/Special:Redirect/file/'
        'Launch_of_Artemis_1_%28KSC-20221116-PH-KED01_0007%29.jpg?width=900'
      : 'https://commons.wikimedia.org/wiki/Special:Redirect/file/'
        'Orion_splashdown_image.jpg?width=900';
    return Image.network(source, fit: BoxFit.cover,
      filterQuality: FilterQuality.high,
      loadingBuilder: (context, child, progress) =>
        progress == null ? child : Image.asset(
          'assets/branding/orbit/${isRocket ? 'capsule' : 'parachute'}.webp',
          fit: BoxFit.contain, filterQuality: FilterQuality.high),
      errorBuilder: (context, error, stack) => Image.asset(
        'assets/branding/orbit/${isRocket ? 'capsule' : 'parachute'}.webp',
        fit: BoxFit.contain, filterQuality: FilterQuality.high),
    );
  }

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
    await _sound.startJetLoop();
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
      widget.onAuthorizedLanding(_state, city, username);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _obsidian,
      body: OrbyxCosmicBackground(child: Stack(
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
                      // Top Header: Orbyx + 4-Step Progress + Sound Mute
                      Row(
                        children: [
                          const Text(
                            'Orbyx',
                            style: TextStyle(
                              color: const Color(0xFFF2F3FE),
                              fontSize: 23,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.4,
                            ),
                          ),
                          const Spacer(),
                          Row(
                            children: List.generate(4, (i) {
                              final active = i == _stepIndex;
                              return AnimatedContainer(
                                duration: const Duration(milliseconds: 220),
                                width: active ? 22 : 10,
                                height: 4,
                                margin: const EdgeInsets.only(left: 5),
                                decoration: BoxDecoration(
                                  color: active
                                      ? _gold
                                      : Colors.white.withValues(alpha: 0.25),
                                  borderRadius: BorderRadius.circular(99),
                                ),
                              );
                            }),
                          ),
                            const SizedBox(width: 8),
                            IconButton(
                              visualDensity: VisualDensity.compact,
                              icon: Icon(
                                _soundMuted
                                    ? Icons.volume_off_rounded
                                    : Icons.volume_up_rounded,
                                color: _gold,
                                size: 20,
                              ),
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
                        ],
                      ),
                      const SizedBox(height: 14),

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

  // SCREEN 1: Live Scrollable Planets (Mercury -> Pluto)
  Widget _buildScreen1Planets() {
    return Column(
      key: const ValueKey('s1'),
      children: [
        const Text(
          'Choose Your Planet',
          style: TextStyle(color: Colors.white, fontSize: 29, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 6),
        Text(
          'Pick a planet to join its orbit and meet people from around it.',
          style: TextStyle(color: Colors.white.withValues(alpha: 0.7), fontSize: 13.5),
        ),
        const SizedBox(height: 16),

        Expanded(
          child: PageView.builder(
            scrollBehavior: const MaterialScrollBehavior().copyWith(dragDevices: {PointerDeviceKind.mouse, PointerDeviceKind.touch, PointerDeviceKind.trackpad, PointerDeviceKind.stylus}),
            controller: _planetPageCtrl,
            itemCount: kSolarSystemPlanets.length,
            onPageChanged: (idx) => setState(() { _activePlanetIdx = idx; _rejectionToast = null; }),
            itemBuilder: (_, idx) {
              final p = kSolarSystemPlanets[idx];
              final isCurrent = idx == _activePlanetIdx;
              return GestureDetector(
                onTap: isCurrent ? () => _onPlanetTapped(p) : () => _moveToPlanet(idx),
                child: AnimatedScale(
                  scale: isCurrent ? 1.0 : 0.78,
                  duration: const Duration(milliseconds: 260),
                  curve: Curves.easeOutCubic,
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      if (p.isHabitable) SizedBox.square(dimension: 174, child: ShaderMask(
                        blendMode: BlendMode.dstIn,
                        shaderCallback: (bounds) => const RadialGradient(
                          colors: [Colors.white, Colors.white, Colors.transparent],
                          stops: [0, .92, 1],
                        ).createShader(bounds),
                        child: Image.asset('assets/branding/orbit/earth.webp',
                          fit: BoxFit.cover, filterQuality: FilterQuality.high),
                      ))
                      else Stack(
                        alignment: Alignment.center,
                        children: [
                          RepaintBoundary(child: Container(
                            width: 162,
                            height: 162,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              boxShadow: [
                                BoxShadow(
                                  color: p.gradientColors.first.withValues(alpha: .28),
                                  blurRadius: 26, spreadRadius: 1,
                                ),
                              ],
                            ),
                            child: ClipOval(child: Stack(fit: StackFit.expand, children: [
                              // NASA planet photography (a 3x3 solar-system composite).
                              // The same remote image is decoded once and reused for each tile.
                              DecoratedBox(decoration: BoxDecoration(
                                gradient: RadialGradient(center: const Alignment(-.35, -.4),
                                  radius: 1.1, colors: p.gradientColors))),
                              OverflowBox(
                                alignment: Alignment(-.80 + .80 * (idx % 3),
                                  -1.0 + (idx ~/ 3).toDouble()),
                                minWidth: 900, maxWidth: 900,
                                minHeight: 506, maxHeight: 506,
                                child: Image.network(
                                  'https://assets.science.nasa.gov/dynamicimage/assets/science/psd/solar/2023/10/planets3x3_pluto_colorMercury_axis_tilt_1080p.00001_print-1.jpg?format=jpeg&w=1600',
                                  width: 900, height: 506, fit: BoxFit.fill,
                                  filterQuality: FilterQuality.high,
                                  errorBuilder: (_, __, ___) =>
                                    const SizedBox.shrink(),
                                ),
                              ),
                              // Consistent directional light and soft terminator for a spherical look.
                              const DecoratedBox(decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  begin: Alignment.topLeft, end: Alignment.bottomRight,
                                  colors: [Color(0x22FFFFFF), Color(0x00000000),
                                    Color(0x66000716)],
                                  stops: [0, .43, 1],
                                ),
                              )),
                            ])),
                          )),
                          if (p.hasRing) Transform.rotate(
                            angle: -.30,
                            child: Container(
                              width: 218, height: 70,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: _gold.withValues(alpha: .72), width: 2,
                                ),
                                boxShadow: [
                                  BoxShadow(color: _gold.withValues(alpha: .12),
                                    blurRadius: 14),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 13),
                      Text(
                        p.name,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 24,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        p.subtitle,
                        style: TextStyle(
                          color: p.isHabitable ? _gold : Colors.white60,
                          fontSize: 13,
                          fontWeight: p.isHabitable ? FontWeight.w700 : FontWeight.w400,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),

        Padding(padding: const EdgeInsets.symmetric(horizontal: 8),
          child: OrbyxGlassPanel(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Row(children: [
              const Icon(Icons.public_rounded, color: _gold, size: 28),
              const SizedBox(width: 12),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(kSolarSystemPlanets[_activePlanetIdx].name,
                    style: const TextStyle(color: Colors.white,
                      fontSize: 17, fontWeight: FontWeight.w800)),
                  Text(kSolarSystemPlanets[_activePlanetIdx].isHabitable
                      ? 'A vibrant planet of diverse cultures, ideas, and people.'
                      : kSolarSystemPlanets[_activePlanetIdx].subtitle,
                    style: const TextStyle(color: Color(0xFFCAD4E9),fontSize: 12)),
                ])),
            ]),
          )),
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          IconButton(tooltip: 'Previous planet', icon: const Icon(Icons.chevron_left),
            onPressed: _activePlanetIdx == 0 ? null : () => _moveToPlanet(_activePlanetIdx - 1)),
          for (var i = 0; i < kSolarSystemPlanets.length; i++)
            Semantics(button: true, selected: i == _activePlanetIdx, label: kSolarSystemPlanets[i].name,
              child: InkWell(onTap: () => _moveToPlanet(i),
                child: SizedBox(width: 18, height: 38, child: Center(child: AnimatedContainer(
                  duration: const Duration(milliseconds: 240),
                  width: i == _activePlanetIdx ? 14 : 5, height: 5,
                  decoration: BoxDecoration(
                    color: i == _activePlanetIdx ? _gold : const Color(0xFF929DB8),
                    borderRadius: BorderRadius.circular(8),
                    boxShadow: i == _activePlanetIdx ? const [BoxShadow(color: _gold, blurRadius: 10)] : null,
                  ),
                ))))),
          IconButton(tooltip: 'Next planet', icon: const Icon(Icons.chevron_right),
            onPressed: _activePlanetIdx == kSolarSystemPlanets.length - 1
              ? null : () => _moveToPlanet(_activePlanetIdx + 1)),
        ]),
        Text('Swipe to explore planets',
          style: TextStyle(color: Colors.white.withValues(alpha: .75),
            fontSize: 12)),
        const SizedBox(height: 10),
        SizedBox(width: double.infinity, child: FilledButton.icon(
          style: FilledButton.styleFrom(
            backgroundColor: _gold, foregroundColor: _obsidian,
            minimumSize: const Size.fromHeight(48),
            shape: const StadiumBorder()),
          onPressed: () => _onPlanetTapped(kSolarSystemPlanets[_activePlanetIdx]),
          label: Text('Continue with ${kSolarSystemPlanets[_activePlanetIdx].name}',
            style: const TextStyle(fontWeight: FontWeight.w800)),
          icon: const Icon(Icons.arrow_forward_rounded))),
        // Planet Rejection Toast
        AnimatedSize(
          duration: const Duration(milliseconds: 220),
          child: _rejectionToast == null
              ? const SizedBox(height: 18)
              : Container(
                  width: double.infinity,
                  margin: const EdgeInsets.only(bottom: 12),
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: Colors.white.withValues(alpha: 0.2)),
                  ),
                  child: Text(
                    _rejectionToast!,
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.white, fontSize: 13.5),
                  ),
                ),
        ),
      ],
    );
  }

  // SCREEN 2: Live Earth View + Continent/Country Dropdowns
  Widget _buildScreen2Earth() {
    return Column(
      key: const ValueKey('s2'),
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Lock Coordinates',
          textAlign: TextAlign.center,
          style: TextStyle(color: Colors.white, fontSize: 30, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 22),
        _art('horizon'),
        const SizedBox(height: 30),
        _NeonDropdown(
          prefix: 'Continent: ',
          value: _continent,
          items: const ['Asia'],
          borderColor: _cyan,
          onChanged: (v) => setState(() => _continent = v!),
        ),
        const SizedBox(height: 14),
        _NeonDropdown(
          prefix: 'Country: ',
          value: _country,
          items: const ['India'],
          borderColor: _magenta,
          onChanged: (v) => setState(() => _country = v!),
        ),
        const SizedBox(height: 24),
        ElevatedButton(
          style: ElevatedButton.styleFrom(
            backgroundColor: _gold,
            foregroundColor: _obsidian,
            minimumSize: const Size(double.infinity, 54),
            shape: const StadiumBorder(),
          ),
          onPressed: _launchShip,
          child: const Text('Launch Ship', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
        ),
      ],
    );
  }

  // SCREEN 3: Deploy Capsule + Altitude 120 km + Jet Sound
  Widget _buildScreen3Capsule() {
    final states = kOrbyxStatesAndCities.keys.toList();
    return Column(
      key: const ValueKey('s3'),
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Deploy Capsule',
          textAlign: TextAlign.center,
          style: TextStyle(color: Colors.white, fontSize: 30, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 10),
        TweenAnimationBuilder<double>(duration: const Duration(seconds: 12), tween: Tween(begin: 120.0, end: 8.0), builder: (_, km, __) => Text(
          'Altitude  ${km.round()} km',
          textAlign: TextAlign.center,
          style: TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w700),
        ),
        ),
        const SizedBox(height: 12),
        Expanded(child: AnimatedOpacity(
          duration: Duration(milliseconds: MediaQuery.disableAnimationsOf(context) ? 0 : 450),
          opacity: _deploying ? 0 : 1,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(26),
            child: Stack(fit: StackFit.expand, children: [
              // A single original rocket image, with subtle cinematic movement.
              TweenAnimationBuilder<double>(
                duration: Duration(milliseconds: MediaQuery.disableAnimationsOf(context) ? 0 : 6500),
                tween: Tween(begin: 1.0, end: 1.035),
                curve: Curves.easeInOut,
                builder: (_, scale, child) => Transform.scale(scale: scale, child: child),
                child: ShaderMask(
                  blendMode: BlendMode.dstIn,
                  shaderCallback: (bounds) => const RadialGradient(
                    radius: .8,
                    colors: [Colors.white, Colors.white, Color(0xDDFFFFFF), Colors.transparent],
                    stops: [0, .54, .79, 1],
                  ).createShader(bounds),
                  child: _nasaScene('rocket')),
              ),
              IgnorePointer(child: DecoratedBox(decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter, end: Alignment.bottomCenter,
                  colors: [
                    Colors.black.withValues(alpha: .20),
                    Colors.transparent,
                    const Color(0xFF0A1635).withValues(alpha: .30),
                  ],
                  stops: const [0, .52, 1],
                ),
              ))),
            ]),
          ),
        )),
        const SizedBox(height: 30),
        _NeonDropdown(
          prefix: 'State: ',
          value: _state,
          items: states,
          borderColor: _gold,
          onChanged: (v) => setState(() => _state = v!),
        ),
        const SizedBox(height: 20),
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: const LinearGradient(colors: [Color(0xFFFFE18C), Color(0xFFF8B836)]),
            borderRadius: BorderRadius.circular(999),
          ),
          child: ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.transparent,
              shadowColor: Colors.transparent,
              foregroundColor: _obsidian,
              minimumSize: const Size(double.infinity, 54),
              shape: const StadiumBorder(),
            ),
            onPressed: _deploying ? null : _deployCapsule,
            child: const Text('Deploy Capsule', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
          ),
        ),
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
  final _passkeyCtrl = TextEditingController();

  bool _obscure = true;
  bool _submitting = false;
  String? _error;

  @override
  void dispose() {
    _emailCtrl.dispose();
    _usernameCtrl.dispose();
    _passkeyCtrl.dispose();
    super.dispose();
  }

  Future<void> _register() async {
    final email = _emailCtrl.text.trim();
    final username = _usernameCtrl.text.trim();
    final passkey = _passkeyCtrl.text;

    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]{2,}$').hasMatch(email)) {
      setState(() => _error = 'Enter a valid email address.');
      return;
    }
    if (username.length < 3 || !isValidUsername(username)) {
      setState(() => _error = 'Username must be at least 3 characters.');
      return;
    }
    if (!isStrongPassword(passkey)) {
      setState(() => _error = passwordRequirements);
      return;
    }

    setState(() {
      _submitting = true;
      _error = null;
    });

    try {
      final response = await Supabase.instance.client.auth.signUp(
        email: email,
        password: passkey,
        data: {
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
          content: const Text('Confirm your address, then sign in with your recovery password to view your PASS KEY.'),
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
            constraints: const BoxConstraints(maxWidth: 420),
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
                        controller: _passkeyCtrl,
                        hint: 'Recovery password',
                        icon: Icons.vpn_key_outlined,
                        obscure: _obscure,
                        suffix: IconButton(
                          icon: Icon(
                            _obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined,
                            color: Colors.white60,
                            size: 19,
                          ),
                          onPressed: () => setState(() => _obscure = !_obscure),
                        ),
                      ),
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
    this.suffix,
  });

  final TextEditingController controller;
  final String hint;
  final IconData icon;
  final bool obscure;
  final Widget? suffix;

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      obscureText: obscure,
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
