import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inout_app/app/app_routes.dart';
import 'package:inout_app/app/inout_app.dart';
import 'package:inout_app/data/appearance_preferences.dart';
import 'package:inout_app/data/account_sync.dart';
import 'package:inout_app/data/auth_session.dart';
import 'package:inout_app/features/food_workout_appearance_routes.dart';
import 'package:inout_app/shared/app_services.dart';
import 'package:inout_app/shared/app_state.dart';
import 'package:inout_app/shared/theme/app_colors.dart';
import 'package:inout_app/shared/theme/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fake_backend.dart';

final _purple = accentOptions
    .singleWhere((option) => option.name == 'Purple')
    .color;

InOutState _state(AppearancePreferences saved) => InOutState(
  initialThemeMode: saved.mode,
  initialAccent: saved.accent,
  onAppearanceChanged: saved.save,
);

Future<void> _show(
  WidgetTester tester,
  InOutState state, {
  bool settle = true,
}) async {
  await tester.pumpWidget(
    InOutApp(
      services: createAppServices(state: state),
      initialRoute: AppRoutes.appearance,
      featureRoutes: foodWorkoutAppearanceRoutes,
      themeBuilder: buildAppTheme,
    ),
  );
  if (settle) await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('missing appearance preferences use System and Red', () async {
    SharedPreferences.setMockInitialValues({});
    final preferences = await AppearancePreferences.load();
    expect(preferences.mode, ThemeMode.system);
    expect(preferences.accent, AppColors.primary);
  });

  test(
    'invalid types and outdated selections fall back independently',
    () async {
      SharedPreferences.setMockInitialValues({
        AppearancePreferences.modeKey: 'night',
        AppearancePreferences.accentKey: _purple.toARGB32(),
      });
      final invalidMode = await AppearancePreferences.load();
      expect(invalidMode.mode, ThemeMode.system);
      expect(invalidMode.accent, _purple);

      for (final invalidAccent in [
        _purple.toARGB32().toDouble(),
        0xFF123456,
        'purple',
      ]) {
        SharedPreferences.setMockInitialValues({
          AppearancePreferences.modeKey: 'dark',
          AppearancePreferences.accentKey: invalidAccent,
        });
        final preferences = await AppearancePreferences.load();
        expect(preferences.mode, ThemeMode.dark);
        expect(preferences.accent, AppColors.primary);
      }
    },
  );

  testWidgets(
    'Dark and Purple update the app and preview and survive recreation',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(800, 1000);
      addTearDown(tester.view.reset);
      final first = _state(await AppearancePreferences.load());
      addTearDown(first.dispose);
      await _show(tester, first);

      await tester.tap(find.text('Dark'));
      await tester.pump();
      expect(
        tester.widget<MaterialApp>(find.byType(MaterialApp)).themeMode,
        ThemeMode.dark,
      );
      await tester.tap(find.byKey(const ValueKey('accent-Purple')));
      await tester.pumpAndSettle();
      final preview = find.text('1,248 kcal');
      final darkPurple = buildAppTheme(
        Brightness.dark,
        _purple,
      ).colorScheme.primary;
      expect(Theme.of(tester.element(preview)).brightness, Brightness.dark);
      expect(tester.widget<Text>(preview).style?.color, darkPurple);

      await tester.pumpWidget(const SizedBox.shrink());
      SharedPreferences.resetStatic();
      final restored = _state(await AppearancePreferences.load());
      addTearDown(restored.dispose);
      await _show(tester, restored, settle: false);
      final app = tester.widget<MaterialApp>(find.byType(MaterialApp));
      expect(app.themeMode, ThemeMode.dark);
      expect(restored.profile.accentColor, _purple);
      expect(app.darkTheme!.colorScheme.primary, darkPurple);
      await tester.pumpAndSettle();

      await tester.tap(find.text('System'));
      await tester.pumpAndSettle();
      SharedPreferences.resetStatic();
      final system = await AppearancePreferences.load();
      expect(system.mode, ThemeMode.system);
      expect(system.accent, _purple);
      expect((await SharedPreferences.getInstance()).getKeys(), {
        AppearancePreferences.modeKey,
        AppearancePreferences.accentKey,
      });
    },
  );

  test('appearance survives account changes and sign-out', () async {
    SharedPreferences.setMockInitialValues({});
    final preferences = await AppearancePreferences.load();
    final state = _state(preferences);
    final auth = FakeAuthGateway();
    final session = AuthSession(auth);
    final sync = AccountSync(
      session: session,
      repository: FakeUserData(),
      state: state,
    );
    addTearDown(state.dispose);
    addTearDown(session.dispose);
    addTearDown(sync.dispose);

    auth.emit('A');
    await Future<void>.delayed(Duration.zero);
    state.updateAppearance(mode: ThemeMode.dark, accent: _purple);
    for (final uid in ['B', null]) {
      auth.emit(uid);
      await Future<void>.delayed(Duration.zero);
      expect(state.accountUid, uid);
      expect(state.profile.themeMode, ThemeMode.dark);
      expect(state.profile.accentColor, _purple);
    }
    expect((await AppearancePreferences.load()).accent, _purple);
  });
}
