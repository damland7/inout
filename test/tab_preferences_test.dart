import 'package:flutter_test/flutter_test.dart';
import 'package:inout_app/data/tab_preferences.dart';
import 'package:inout_app/shared/models.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a saved tab name restores History for its owner only', () async {
    SharedPreferences.setMockInitialValues({
      'inout.home.last_tab.A': 'history',
    });
    final tabs = await TabPreferences.load();
    expect(tabs.read('A'), MainTab.history);
    expect(tabs.read('B'), MainTab.home);
  });

  test(
    'missing, empty, obsolete and non-string tabs default to Home',
    () async {
      SharedPreferences.setMockInitialValues({
        'inout.home.last_tab.A': '',
        'inout.home.last_tab.B': 'settings',
        'inout.home.last_tab.C': 1,
      });
      final tabs = await TabPreferences.load();
      for (final uid in ['A', 'B', 'C', 'D']) {
        expect(tabs.read(uid), MainTab.home, reason: uid);
      }
    },
  );

  test('rapid changes persist the final tab name for each account', () async {
    SharedPreferences.setMockInitialValues({});
    final tabs = await TabPreferences.load();
    await Future.wait([
      tabs.save('A', MainTab.history),
      tabs.save('B', MainTab.profile),
      tabs.save('A', MainTab.home),
    ]);
    SharedPreferences.resetStatic();
    final stored = await SharedPreferences.getInstance();
    expect(stored.getString('inout.home.last_tab.A'), 'home');
    expect(stored.getString('inout.home.last_tab.B'), 'profile');
  });
}
