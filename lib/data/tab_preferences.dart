import 'package:shared_preferences/shared_preferences.dart';

import '../shared/models.dart';

/// A tab belongs to one account, even when several people share a phone.
class TabPreferences {
  TabPreferences._(this._preferences);

  final SharedPreferences? _preferences;
  Future<void> _pending = Future.value();

  static Future<TabPreferences> load() async {
    try {
      return TabPreferences._(await SharedPreferences.getInstance());
    } catch (_) {
      return TabPreferences._(null);
    }
  }

  String _key(String uid) => 'inout.home.last_tab.$uid';

  MainTab read(String uid) {
    final saved = _preferences?.get(_key(uid));
    return MainTab.values.firstWhere(
      (tab) => tab.name == saved,
      orElse: () => MainTab.home,
    );
  }

  Future<void> save(String uid, MainTab tab) {
    // Keep rapid selections in order and capture the uid before each write.
    return _pending = _pending.then((_) async {
      try {
        await _preferences?.setString(_key(uid), tab.name);
      } catch (_) {
        // A failed preference write must not interrupt navigation.
      }
    });
  }
}
