import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'app_theme.dart';
import '../database/database_helper.dart';

/// Theme modes for the application (light and dark).
enum AppThemeMode { light, dark }

/// State holding the user's theme preference and computed dark mode flag.
class ThemeState {
  final AppThemeMode preference;
  final bool isDark;

  const ThemeState({
    this.preference = AppThemeMode.light,
    this.isDark = false,
  });

  ThemeState copyWith({
    AppThemeMode? preference,
    bool? isDark,
  }) {
    return ThemeState(
      preference: preference ?? this.preference,
      isDark: isDark ?? this.isDark,
    );
  }
}

class ThemeNotifier extends Notifier<ThemeState> {
  static const String _settingKey = 'theme_mode';

  @override
  ThemeState build() {
    // Default to white/light mode on first install
    AppTheme.setDark(false);
    return const ThemeState(preference: AppThemeMode.light, isDark: false);
  }

  /// Load persisted theme preference from SharedPreferences (Web-persistent)
  /// with SQLite fallback.
  Future<void> loadSavedTheme() async {
    try {
      String? saved;
      try {
        final prefs = await SharedPreferences.getInstance();
        saved = prefs.getString(_settingKey);
      } catch (_) {}
      saved ??= await DatabaseHelper().getSetting(_settingKey);
      if (!ref.mounted) return;
      if (saved != null) {
        final mode = saved == 'dark' ? AppThemeMode.dark : AppThemeMode.light;
        final isDark = mode == AppThemeMode.dark;
        AppTheme.setDark(isDark);
        state = ThemeState(preference: mode, isDark: isDark);
      } else {
        AppTheme.setDark(false);
        state = const ThemeState(preference: AppThemeMode.light, isDark: false);
      }
    } catch (_) {
      // Fallback silently if storage is not yet available
    }
  }

  /// Set the theme mode (light or dark).
  void setTheme(AppThemeMode mode) {
    final isDark = mode == AppThemeMode.dark;
    AppTheme.setDark(isDark);
    state = state.copyWith(preference: mode, isDark: isDark);

    // Persist to both SharedPreferences (survives Web refresh) and SQLite
    SharedPreferences.getInstance()
        .then((prefs) => prefs.setString(_settingKey, mode.name))
        .catchError((_) => false);
    DatabaseHelper().setSetting(_settingKey, mode.name).catchError((_) {});
  }

  /// Toggle between light and dark mode.
  void toggleTheme() {
    final next = state.isDark ? AppThemeMode.light : AppThemeMode.dark;
    setTheme(next);
  }

  /// Label for the current active mode.
  String get currentModeLabel {
    return state.isDark ? 'Dark Mode' : 'Light Mode';
  }
}

final themeProvider = NotifierProvider<ThemeNotifier, ThemeState>(() {
  return ThemeNotifier();
});
