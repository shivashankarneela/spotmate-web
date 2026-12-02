import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'orbyx_theme.dart';

enum OrbyxAppearance {
  peach('Peach Hearts', Color(0xFFA13D23), Color(0xFFFFF6EC)),
  firefly('Firefly Night', Color(0xFF35635D), Color(0xFFE7F3EC)),
  forest('Forest Mist', Color(0xFF35604B), Color(0xFFEEF5EB)),
  ocean('Ocean Wash', Color(0xFF156577), Color(0xFFEBF9FA)),
  paris('Paris Dusk', Color(0xFF7B4569), Color(0xFFFFF0F6)),
  obsidian('Midnight Obsidian', Color(0xFF4C4F58), Color(0xFFF1F0EE)),
  cosmic('Cosmic Navy', Color(0xFF385783), Color(0xFFEDF3FF)),
  sky('Sky Cloud Blue', Color(0xFF236582), Color(0xFFECF8FF)),
  lavender('Lavender Mist', Color(0xFF5E4F88), Color(0xFFF4EFFF));

  const OrbyxAppearance(this.label, this.accent, this.surface);

  final String label;
  final Color accent;
  final Color surface;
  String get asset => 'assets/themes/$name.webp';

  ThemeData theme() {
    final base = OrbyxPalette.theme();
    return base.copyWith(
      colorScheme: base.colorScheme.copyWith(
        primary: accent,
        surface: surface,
        secondaryContainer: Color.alphaBlend(accent.withValues(alpha: .12), surface),
      ),
      scaffoldBackgroundColor: surface,
      appBarTheme: base.appBarTheme.copyWith(backgroundColor: surface),
      cardTheme: base.cardTheme.copyWith(color: surface),
    );
  }
}

final orbyxAppearance = ValueNotifier<OrbyxAppearance?>(null);
String? _appearanceAccount;
int _appearanceRequest = 0;

Future<void> loadOrbyxAppearance(String account) async {
  if (_appearanceAccount != account) orbyxAppearance.value = null;
  _appearanceAccount = account;
  final request = ++_appearanceRequest;
  try {
    final prefs = await SharedPreferences.getInstance();
    final name = prefs.getString('orbyx.theme.$account');
    if (request != _appearanceRequest || _appearanceAccount != account) return;
    orbyxAppearance.value = OrbyxAppearance.values
        .where((theme) => theme.name == name).firstOrNull ?? OrbyxAppearance.peach;
  } catch (_) {
    if (request == _appearanceRequest) orbyxAppearance.value = OrbyxAppearance.peach;
  }
}

void clearOrbyxAppearance() {
  _appearanceRequest++;
  _appearanceAccount = null;
  orbyxAppearance.value = null;
}

Future<void> showOrbyxAppearancePicker(BuildContext context) async {
  final account = Supabase.instance.client.auth.currentUser?.id;
  if (account == null) return;
  final choice = await showModalBottomSheet<OrbyxAppearance>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (sheet) => FractionallySizedBox(
      heightFactor: .78,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        children: [
          Text('Change Theme', style: Theme.of(sheet).textTheme.titleLarge),
          const SizedBox(height: 4),
          const Text('Free themes for your app and public chats.'),
          const SizedBox(height: 12),
          for (final theme in OrbyxAppearance.values)
            ListTile(
              leading: ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: Image.asset(theme.asset, width: 70, height: 42,
                  fit: BoxFit.cover, cacheWidth: 150, excludeFromSemantics: true),
              ),
              title: Text(theme.label),
              selected: (orbyxAppearance.value ?? OrbyxAppearance.peach) == theme,
              trailing: (orbyxAppearance.value ?? OrbyxAppearance.peach) == theme
                  ? const Icon(Icons.check_circle_outline) : null,
              onTap: () => Navigator.pop(sheet, theme),
            ),
        ],
      ),
    ),
  );
  if (choice == null || !context.mounted || _appearanceAccount != account) return;
  await applyOrbyxAppearance(context, choice);
}

Future<void> applyOrbyxAppearance(BuildContext context, OrbyxAppearance choice) async {
  final account = Supabase.instance.client.auth.currentUser?.id;
  if (account == null || _appearanceAccount != account) return;
  _appearanceRequest++;
  orbyxAppearance.value = choice;
  try {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('orbyx.theme.$account', choice.name);
  } catch (_) {
    if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Theme applied for this session.')),
    );
  }
}

class OrbyxThemeWallpaper extends StatelessWidget {
  const OrbyxThemeWallpaper({
    super.key,
    required this.child,
    this.publicChat = false,
    this.photo,
  });

  final Widget child;
  final bool publicChat;
  final ImageProvider? photo;

  @override
  Widget build(BuildContext context) =>
      ValueListenableBuilder<OrbyxAppearance?>(
        valueListenable: orbyxAppearance,
        child: child,
        builder: (context, theme, child) {
          if (theme == null && photo == null)
            return DecoratedBox(
              decoration: const BoxDecoration(gradient: OrbyxPalette.backdrop),
              child: child,
            );
          return Stack(
            fit: StackFit.expand,
            children: [
              Image(
                image: photo ?? AssetImage(theme!.asset),
                fit: BoxFit.cover,
                alignment: Alignment.center,
                excludeFromSemantics: true,
                filterQuality: FilterQuality.medium,
              ),
              DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      (theme?.surface ?? OrbyxPalette.surface).withValues(
                        alpha: publicChat ? .24 : .74,
                      ),
                      (theme?.surface ?? OrbyxPalette.surface).withValues(
                        alpha: publicChat ? .12 : .42,
                      ),
                    ],
                  ),
                ),
              ),
              child!,
            ],
          );
        },
      );
}
