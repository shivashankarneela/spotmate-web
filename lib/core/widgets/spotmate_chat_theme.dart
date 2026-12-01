import 'orbyx_app_appearance.dart';
import 'orbyx_theme.dart';

import 'package:flutter/material.dart';

/// Personal visual preference, stored separately for every conversation.
class SpotmateChatTheme {
  const SpotmateChatTheme({
    required this.key, required this.name, required this.subtitle,
    required this.background, required this.header,
    required this.outgoing, required this.incoming,
    required this.text, required this.outgoingText,
    required this.secondaryText, required this.composer,
    required this.accent, this.wallpaper,
  });
  final String key, name, subtitle;
  final String? wallpaper;
  final Color background, header, outgoing, incoming, text,
      outgoingText, secondaryText, composer, accent;

  static const defaultTheme = SpotmateChatTheme(
    key: 'nordic_slate', name: 'Orbyx Space', subtitle: 'Soft midnight navy with violet accents',
    background: OrbyxPalette.cream, header: OrbyxPalette.surface,
    outgoing: OrbyxPalette.peach, incoming: OrbyxPalette.surface,
    text: OrbyxPalette.ink, outgoingText: OrbyxPalette.ink,
    secondaryText: OrbyxPalette.muted, composer: OrbyxPalette.surface,
    accent: OrbyxPalette.accent,
  );

  static final choices = List<SpotmateChatTheme>.unmodifiable([
    defaultTheme,
    SpotmateChatTheme(
      key: 'warm_sepia', name: 'Ivory', subtitle: 'Warm white and walnut',
      background: Color(0xFFF5F1E9), header: Color(0xFFFFFCF6),
      outgoing: Color(0xFF684B38), incoming: Color(0xFFFFFCF6),
      text: Color(0xFF352A24), outgoingText: Colors.white,
      secondaryText: Color(0xFF67584C), composer: Color(0xFFFFFCF6),
      accent: Color(0xFF69513C),
    ),
    SpotmateChatTheme(
      key: 'soft_sage', name: 'Sage', subtitle: 'Muted green and soft white',
      background: Color(0xFFEDF2EE), header: Color(0xFFFAFCFA),
      outgoing: Color(0xFF335748), incoming: Color(0xFFFAFCFA),
      text: Color(0xFF20372C), outgoingText: Colors.white,
      secondaryText: Color(0xFF495E53), composer: Color(0xFFFAFCFA),
      accent: Color(0xFF335748),
    ),
    SpotmateChatTheme(
      key: 'solarized_dusk', name: 'Ink', subtitle: 'Deep navy with cool blue',
      background: Color(0xFF111C2B), header: Color(0xFF192739),
      outgoing: Color(0xFF34577D), incoming: Color(0xFF233246),
      text: Color(0xFFEAF1F8), outgoingText: Colors.white,
      secondaryText: Color(0xFFB8C9DD), composer: Color(0xFF192739),
      accent: Color(0xFFA9C8EC),
    ),
    SpotmateChatTheme(
      key: 'obsidian_mist', name: 'Graphite', subtitle: 'Neutral charcoal and silver',
      background: Color(0xFF171A1E), header: Color(0xFF20242A),
      outgoing: Color(0xFF454E5B), incoming: Color(0xFF2B3037),
      text: Color(0xFFF2F4F7), outgoingText: Colors.white,
      secondaryText: Color(0xFFC0C7D0), composer: Color(0xFF20242A),
      accent: Color(0xFFBFCADB),
    ),
    for (final appearance in OrbyxAppearance.values)
      SpotmateChatTheme(
        key: 'orbyx_${appearance.name}',
        name: appearance.label,
        subtitle: 'Orbyx wallpaper',
        wallpaper: appearance.asset,
        background: appearance.surface,
        header: appearance.surface,
        outgoing: appearance.accent,
        incoming: appearance.surface,
        text: OrbyxPalette.ink,
        outgoingText: Colors.white,
        secondaryText: OrbyxPalette.muted,
        composer: appearance.surface,
        accent: appearance.accent,
      ),
  ]);

  static SpotmateChatTheme forKey(String? key) {
    final preferred = switch (key) {
      'forest_moss' => 'soft_sage',
      'muted_terracotta' || 'midnight_espresso' => 'warm_sepia',
      'twilight_indigo' => 'solarized_dusk',
      'cappuccino_mocha' => 'obsidian_mist',
      _ => key,
    };
    return choices.firstWhere((theme) => theme.key == preferred,
        orElse: () => defaultTheme);
  }
}
