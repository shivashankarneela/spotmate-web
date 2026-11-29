import 'dart:math' as math;
import 'package:flutter/material.dart';

class _PlanetOption {
  const _PlanetOption({
    required this.name,
    required this.color,
    required this.isHabitable,
    required this.message,
    this.hasRing = false,
  });

  final String name;
  final Color color;
  final bool isHabitable;
  final String message;
  final bool hasRing;
}

enum _DescentStage {
  selectPlanet,
  selectEarthRegion,
  deployCapsuleState,
  deployParachuteCity,
}

const List<_PlanetOption> _kPlanets = [
  _PlanetOption(
    name: 'Mercury',
    color: Color(0xFFB4A99A),
    isHabitable: false,
    message: 'Mercury hits 430°C—way too hot for a first hangout. Let\'s head to Earth for now!',
  ),
  _PlanetOption(
    name: 'Venus',
    color: Color(0xFFE8B86D),
    isHabitable: false,
    message: 'Venus has acid-rain clouds and zero cafés. Let\'s land on Earth for now!',
  ),
  _PlanetOption(
    name: 'Earth',
    color: Color(0xFF2EC4FF),
    isHabitable: true,
    message: 'Earth locked! Great music, great people, strong Wi-Fi.',
  ),
  _PlanetOption(
    name: 'Mars',
    color: Color(0xFFE06343),
    isHabitable: false,
    message: 'Mars has great views but terrible Wi-Fi. Let\'s drop into Earth for now!',
  ),
  _PlanetOption(
    name: 'Jupiter',
    color: Color(0xFFD99A6C),
    isHabitable: false,
    message: 'Jupiter is not inhabitable—crushing gravity and no solid ground! Let\'s go to Earth for now.',
  ),
  _PlanetOption(
    name: 'Saturn',
    color: Color(0xFFE5C97B),
    isHabitable: false,
    hasRing: true,
    message: 'Saturn has iconic rings, but zero coffee shops. Let\'s orbit Earth instead!',
  ),
  _PlanetOption(
    name: 'Uranus',
    color: Color(0xFF7DE2E6),
    isHabitable: false,
    message: 'Uranus is freezing at -195°C—a bit too chill! Let\'s head to Earth for now.',
  ),
  _PlanetOption(
    name: 'Neptune',
    color: Color(0xFF4B7BFF),
    isHabitable: false,
    message: 'Neptune has supersonic winds—hard to hear music together! Let\'s land on Earth.',
  ),
];

/// Interactive 4-stage Space Descent Onboarding for Orbyx.
/// Calls [onLandingComplete] with the chosen state & city to open Main Shell.
class OrbyxSpaceOnboardingScreen extends StatefulWidget {
  const OrbyxSpaceOnboardingScreen({
    super.key,
    required this.onLandingComplete,
    required this.regions,
  });

  final void Function(String stateName, String cityName) onLandingComplete;
  final Map<String, List<String>> regions;

  @override
  State<OrbyxSpaceOnboardingScreen> createState() => _OrbyxSpaceOnboardingScreenState();
}

class _OrbyxSpaceOnboardingScreenState extends State<OrbyxSpaceOnboardingScreen>
    with SingleTickerProviderStateMixin {
  static const _obsidian = Color(0xFF0A0910);
  static const _gold = Color(0xFFFFC845);
  static const _cyan = Color(0xFF28D7FF);
  static const _magenta = Color(0xFFE83E8C);

  late final AnimationController _starController;

  _DescentStage _stage = _DescentStage.selectPlanet;
  String? _planetNotice;
  String _selectedContinent = 'Asia';
  String _selectedCountry = 'India';
  late String _selectedState;
  late String _selectedCity;

  @override
  void initState() {
    super.initState();
    _selectedState = widget.regions.keys.first;
    _selectedCity = widget.regions[_selectedState]!.first;
    _starController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 18),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _starController.stop();
    } else if (!_starController.isAnimating) {
      _starController.repeat();
    }
  }

  @override
  void dispose() {
    _starController.dispose();
    super.dispose();
  }

  double get _altitudeKm => switch (_stage) {
        _DescentStage.selectPlanet => 384000,
        _DescentStage.selectEarthRegion => 420,
        _DescentStage.deployCapsuleState => 120,
        _DescentStage.deployParachuteCity => 8,
      };

  void _onTapPlanet(_PlanetOption planet) {
    if (!planet.isHabitable) {
      setState(() => _planetNotice = planet.message);
      return;
    }
    setState(() {
      _planetNotice = null;
      _stage = _DescentStage.selectEarthRegion;
    });
  }

  void _onStateChanged(String nextState) {
    final cities = widget.regions[nextState] ?? const ['Hyderabad'];
    setState(() {
      _selectedState = nextState;
      _selectedCity = cities.first;
    });
  }

  @override
  Widget build(BuildContext context) {
    // Atmosphere smoothly shifts from deep space -> orbital blue -> twilight sky
    final bgTop = switch (_stage) {
      _DescentStage.selectPlanet => _obsidian,
      _DescentStage.selectEarthRegion => const Color(0xFF091326),
      _DescentStage.deployCapsuleState => const Color(0xFF0E2346),
      _DescentStage.deployParachuteCity => const Color(0xFF1E325C),
    };
    final bgBottom = switch (_stage) {
      _DescentStage.selectPlanet => const Color(0xFF140D1E),
      _DescentStage.selectEarthRegion => const Color(0xFF161A38),
      _DescentStage.deployCapsuleState => const Color(0xFF29214A),
      _DescentStage.deployParachuteCity => const Color(0xFF472546),
    };

    return Scaffold(
      backgroundColor: _obsidian,
      body: AnimatedContainer(
        duration: const Duration(milliseconds: 900),
        curve: Curves.easeOutCubic,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [bgTop, bgBottom],
          ),
        ),
        child: Stack(
          fit: StackFit.expand,
          children: [
            // 60fps Lightweight Animated Starfield
            AnimatedBuilder(
              animation: _starController,
              builder: (_, __) => CustomPaint(
                painter: _StarfieldPainter(
                  progress: _starController.value,
                  warpSpeed: _stage == _DescentStage.deployCapsuleState ? 3.5 : 1.0,
                ),
              ),
            ),

            SafeArea(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 520),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
                    child: Column(
                      children: [
                        // Top Cockpit Telemetry Bar + Skip Option
                        Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.08),
                                borderRadius: BorderRadius.circular(999),
                                border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(Icons.public_rounded, color: _gold, size: 15),
                                  const SizedBox(width: 6),
                                  Text(
                                    'ALT ${_altitudeKm.toInt()} km',
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                      letterSpacing: 0.6,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const Spacer(),
                            TextButton(
                              onPressed: () => widget.onLandingComplete(_selectedState, _selectedCity),
                              child: const Text(
                                'Skip descent',
                                style: TextStyle(color: Colors.white70, fontSize: 13),
                              ),
                            ),
                          ],
                        ),

                        const SizedBox(height: 12),

                        // Animated Spaceship / Capsule / Parachute Visual Centerpiece
                        Expanded(
                          child: AnimatedSwitcher(
                            duration: const Duration(milliseconds: 520),
                            switchInCurve: Curves.easeOutCubic,
                            switchOutCurve: Curves.easeInCubic,
                            transitionBuilder: (child, anim) => FadeTransition(
                              opacity: anim,
                              child: SlideTransition(
                                position: Tween<Offset>(
                                  begin: const Offset(0, 0.08),
                                  end: Offset.zero,
                                ).animate(anim),
                                child: child,
                              ),
                            ),
                            child: _buildStageContent(),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStageContent() {
    switch (_stage) {
      case _DescentStage.selectPlanet:
        return _buildPlanetStage();
      case _DescentStage.selectEarthRegion:
        return _buildEarthCoordsStage();
      case _DescentStage.deployCapsuleState:
        return _buildCapsuleStateStage();
      case _DescentStage.deployParachuteCity:
        return _buildParachuteCityStage();
    }
  }

  // STAGE 1: Enter Planet
  Widget _buildPlanetStage() {
    return Column(
      key: const ValueKey('planet'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Enter Planet',
          textAlign: TextAlign.center,
          style: TextStyle(
            color: Colors.white,
            fontSize: 30,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.5,
          ),
        ),
        const SizedBox(height: 6),
        const Text(
          'Choose a world to find people in your orbit.',
          textAlign: TextAlign.center,
          style: TextStyle(color: Colors.white70, fontSize: 14),
        ),
        const SizedBox(height: 18),

        // Witty Uninhabitable Planet Toast
        AnimatedSize(
          duration: const Duration(milliseconds: 240),
          child: _planetNotice == null
              ? const SizedBox.shrink()
              : Container(
                  margin: const EdgeInsets.only(bottom: 14),
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  decoration: BoxDecoration(
                    color: _magenta.withValues(alpha: 0.2),
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: _magenta.withValues(alpha: 0.55)),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.rocket_launch_rounded, color: _gold, size: 20),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          _planetNotice!,
                          style: const TextStyle(color: Colors.white, fontSize: 13.5, height: 1.4),
                        ),
                      ),
                    ],
                  ),
                ),
        ),

        Expanded(
          child: GridView.builder(
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              mainAxisSpacing: 12,
              crossAxisSpacing: 12,
              childAspectRatio: 1.45,
            ),
            itemCount: _kPlanets.length,
            itemBuilder: (_, i) {
              final p = _kPlanets[i];
              return InkWell(
                onTap: () => _onTapPlanet(p),
                borderRadius: BorderRadius.circular(20),
                child: Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: p.isHabitable ? 0.14 : 0.06),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: p.isHabitable ? _gold : Colors.white.withValues(alpha: 0.14),
                      width: p.isHabitable ? 1.8 : 1,
                    ),
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Container(
                        width: 42,
                        height: 42,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: p.color,
                          boxShadow: [
                            BoxShadow(
                              color: p.color.withValues(alpha: 0.5),
                              blurRadius: 14,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        p.name,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      if (p.isHabitable)
                        const Text(
                          'Habitable · Tap to enter',
                          style: TextStyle(color: _gold, fontSize: 11, fontWeight: FontWeight.w600),
                        ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  // STAGE 2: Earth -> Continent (Asia) & Country (India)
  Widget _buildEarthCoordsStage() {
    return Column(
      key: const ValueKey('earth'),
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Icon(Icons.public_rounded, size: 84, color: _cyan),
        const SizedBox(height: 16),
        const Text(
          'Earth Orbit Locked',
          textAlign: TextAlign.center,
          style: TextStyle(color: Colors.white, fontSize: 28, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 6),
        const Text(
          'Set your landing coordinates to launch your ship.',
          textAlign: TextAlign.center,
          style: TextStyle(color: Colors.white70, fontSize: 14),
        ),
        const SizedBox(height: 26),
        _GlassDropdown(
          label: 'CONTINENT',
          value: _selectedContinent,
          items: const ['Asia'],
          onChanged: (v) => setState(() => _selectedContinent = v!),
        ),
        const SizedBox(height: 14),
        _GlassDropdown(
          label: 'COUNTRY',
          value: _selectedCountry,
          items: const ['India'],
          onChanged: (v) => setState(() => _selectedCountry = v!),
        ),
        const SizedBox(height: 26),
        _PrimaryOrbitButton(
          label: 'Launch Spaceship →',
          onTap: () => setState(() => _stage = _DescentStage.deployCapsuleState),
        ),
      ],
    );
  }

  // STAGE 3: Spaceship Descent -> Select State to Deploy Capsule
  Widget _buildCapsuleStateStage() {
    final states = widget.regions.keys.toList();
    return Column(
      key: const ValueKey('capsule'),
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Icon(Icons.rocket_rounded, size: 80, color: _gold),
        const SizedBox(height: 16),
        const Text(
          'Entering Atmosphere',
          textAlign: TextAlign.center,
          style: TextStyle(color: Colors.white, fontSize: 28, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 6),
        const Text(
          'Select your state to deploy the landing capsule.',
          textAlign: TextAlign.center,
          style: TextStyle(color: Colors.white70, fontSize: 14),
        ),
        const SizedBox(height: 26),
        _GlassDropdown(
          label: 'SELECT STATE (INDIA)',
          value: _selectedState,
          items: states,
          onChanged: (v) => _onStateChanged(v!),
        ),
        const SizedBox(height: 26),
        _PrimaryOrbitButton(
          label: 'Deploy Capsule →',
          onTap: () => setState(() => _stage = _DescentStage.deployParachuteCity),
        ),
      ],
    );
  }

  // STAGE 4: Capsule Descent -> Select City to Deploy Parachute -> Land in Main App
  Widget _buildParachuteCityStage() {
    final cities = widget.regions[_selectedState] ?? const ['Hyderabad'];
    return Column(
      key: const ValueKey('parachute'),
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Icon(Icons.paragliding_rounded, size: 80, color: _cyan),
        const SizedBox(height: 16),
        Text(
          'Approaching $_selectedState',
          textAlign: TextAlign.center,
          style: const TextStyle(color: Colors.white, fontSize: 28, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 6),
        const Text(
          'Select your city to deploy the parachute and land.',
          textAlign: TextAlign.center,
          style: TextStyle(color: Colors.white70, fontSize: 14),
        ),
        const SizedBox(height: 26),
        _GlassDropdown(
          label: 'SELECT CITY IN ${_selectedState.toUpperCase()}',
          value: _selectedCity,
          items: cities,
          onChanged: (v) => setState(() => _selectedCity = v!),
        ),
        const SizedBox(height: 26),
        _PrimaryOrbitButton(
          label: 'Deploy Parachute & Land in $_selectedCity →',
          onTap: () => widget.onLandingComplete(_selectedState, _selectedCity),
        ),
      ],
    );
  }
}

class _GlassDropdown extends StatelessWidget {
  const _GlassDropdown({
    required this.label,
    required this.value,
    required this.items,
    required this.onChanged,
  });

  final String label;
  final String value;
  final List<String> items;
  final ValueChanged<String?> onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Colors.white.withValues(alpha: 0.18)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(
              color: Color(0xFFFFC845),
              fontSize: 11,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.8,
            ),
          ),
          DropdownButtonHideUnderline(
            child: DropdownButton<String>(
              value: value,
              isExpanded: true,
              dropdownColor: const Color(0xFF1A1426),
              iconEnabledColor: Colors.white,
              style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w600),
              items: items
                  .map((item) => DropdownMenuItem(value: item, child: Text(item)))
                  .toList(),
              onChanged: onChanged,
            ),
          ),
        ],
      ),
    );
  }
}

class _PrimaryOrbitButton extends StatelessWidget {
  const _PrimaryOrbitButton({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ElevatedButton(
      style: ElevatedButton.styleFrom(
        backgroundColor: const Color(0xFFFFC845),
        foregroundColor: const Color(0xFF0A0910),
        minimumSize: const Size(double.infinity, 54),
        shape: const StadiumBorder(),
        elevation: 6,
      ),
      onPressed: onTap,
      child: Text(
        label,
        style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800),
      ),
    );
  }
}

class _StarfieldPainter extends CustomPainter {
  _StarfieldPainter({required this.progress, required this.warpSpeed});

  final double progress;
  final double warpSpeed;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = Colors.white.withValues(alpha: 0.55);
    final rng = math.Random(42);
    for (int i = 0; i < 65; i++) {
      final x = rng.nextDouble() * size.width;
      final baseY = rng.nextDouble() * size.height;
      final speed = (0.4 + rng.nextDouble()) * warpSpeed;
      final y = (baseY + progress * size.height * speed) % size.height;
      final radius = 0.8 + rng.nextDouble() * 1.4;
      canvas.drawCircle(Offset(x, y), radius, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _StarfieldPainter oldDelegate) =>
      oldDelegate.progress != progress || oldDelegate.warpSpeed != warpSpeed;
}
