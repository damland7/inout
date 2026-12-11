import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../shared/theme/app_colors.dart';

/// Device-wide appearance settings, shared by every account and signed-out UI.
class AppearancePreferences {
  AppearancePreferences._(this._preferences, this.mode, this.accent);

  static const modeKey = 'inout.appearance.theme_mode';
  static const accentKey = 'inout.appearance.accent_argb';

  final SharedPreferences? _preferences;
  final ThemeMode mode;
  final Color accent;
  Future<void> _pending = Future.value();

  static Future<AppearancePreferences> load() async {
    try {
      final preferences = await SharedPreferences.getInstance();
      final mode = switch (preferences.get(modeKey)) {
        'dark' => ThemeMode.dark,
        'light' => ThemeMode.light,
        _ => ThemeMode.system,
      };
      final storedAccent = preferences.get(accentKey);
      final accent = accentOptions
          .map((option) => option.color)
          .firstWhere(
            (color) => storedAccent is int && color.toARGB32() == storedAccent,
            orElse: () => AppColors.primary,
          );
      return AppearancePreferences._(preferences, mode, accent);
    } catch (_) {
      return AppearancePreferences._(null, ThemeMode.system, AppColors.primary);
    }
  }

  Future<void> save(ThemeMode mode, Color accent) {
    final preferences = _preferences;
    if (preferences == null) return Future.value();

    // Keep rapid selections in order even when a platform write is delayed.
    return _pending = _pending.then((_) async {
      try {
        final savedMode = await preferences.setString(modeKey, mode.name);
        final savedAccent = await preferences.setInt(
          accentKey,
          accent.toARGB32(),
        );
        if (!savedMode || !savedAccent) {
          debugPrint('Could not persist appearance preferences.');
        }
      } catch (error) {
        debugPrint('Could not persist appearance preferences: $error');
      }
    });
  }
}
