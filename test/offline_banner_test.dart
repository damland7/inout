import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inout_app/app/inout_app.dart';
import 'package:inout_app/app/inout_root.dart';
import 'package:inout_app/data/firestore_schema.dart';
import 'package:inout_app/features/account/account_routes.dart';
import 'package:inout_app/features/food_workout_appearance_routes.dart';
import 'package:inout_app/features/home/home_screen.dart';
import 'package:inout_app/features/home_meal_routes.dart';
import 'package:inout_app/shared/app_services.dart';
import 'package:inout_app/shared/app_state.dart';
import 'package:inout_app/shared/models.dart';
import 'package:inout_app/shared/theme/app_theme.dart';

import 'support/fake_backend.dart';

final _today = DateTime(2026, 12, 30);

final _profile = AccountProfile(
  name: 'Ada',
  email: 'ada@example.com',
  dailyGoalKcal: 2000,
  createdAt: _today,
);

MealEntry _meal(String id) => MealEntry(
  id: id,
  foodName: 'Meal $id',
  kcalPerServing: 180,
  servings: 1,
  mealType: MealType.lunch,
  date: DateTime(2026, 12, 30, 12),
);

/// Delivers stream events without waiting for spinners to settle.
Future<void> _flush(WidgetTester tester) async {
  await tester.pump();
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50));
}

Future<FakeUserData> _openHome(
  WidgetTester tester, {
  bool empty = false,
}) async {
  final data = FakeUserData();
  final auth = FakeAuthGateway();
  final state = InOutState(clock: () => _today, seedDemoData: false);
  final services = createAppServices(state: state);
  await tester.pumpWidget(
    InOutRoot(
      services: services,
      auth: auth,
      userData: data,
      themeBuilder: buildAppTheme,
      appBuilder: (key, initialRoute) => InOutApp(
        key: key,
        services: services,
        initialRoute: initialRoute,
        themeBuilder: buildAppTheme,
        homeBuilder: (_) => const HomeScreen(),
        featureRoutes: {
          ...accountRoutes,
          ...foodWorkoutAppearanceRoutes,
          ...homeMealRoutes,
        },
      ),
    ),
  );
  auth.emit('A');
  await _flush(tester);
  data.emitAll(
    'A',
    profile: _profile,
    meals: empty ? const [] : [_meal('oats')],
  );
  await _flush(tester);
  await tester.pumpAndSettle();
  expect(find.byType(HomeScreen), findsOneWidget);
  return data;
}

void main() {
  testWidgets(
    'empty History explains the cache and updates when a meal arrives',
    (tester) async {
      final data = await _openHome(tester, empty: true);
      data.emitSyncStatus('A', fromCache: true);
      await tester.tap(find.byKey(const ValueKey('nav-history')));
      await tester.pumpAndSettle();
      expect(find.text('No history yet'), findsOneWidget);
      expect(find.textContaining('saved on this device'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(
        find.textContaining('Offline: showing saved data'),
        findsOneWidget,
      );

      data.emitMeals('A', [_meal('oats')]);
      await tester.pumpAndSettle();
      expect(find.text('No history yet'), findsNothing);
      expect(find.byKey(const ValueKey('history-chart')), findsOneWidget);
      expect(
        find.textContaining('Offline: showing saved data'),
        findsOneWidget,
      );
    },
  );

  testWidgets('Profile labels cached data until the server reconnects', (
    tester,
  ) async {
    final data = await _openHome(tester);
    await tester.tap(find.byKey(const ValueKey('nav-profile')));
    data.emitSyncStatus('A', fromCache: true);
    await tester.pumpAndSettle();
    expect(find.text('ada@example.com'), findsOneWidget);
    expect(find.textContaining('Offline: showing saved data'), findsOneWidget);

    data.emitSyncStatus('A', fromCache: false);
    await _flush(tester);
    expect(find.textContaining('Offline: showing saved data'), findsNothing);
    expect(find.text('2000 kcal'), findsOneWidget);
  });

  testWidgets('Home shows an offline banner over the cached meals', (
    tester,
  ) async {
    final data = await _openHome(tester);
    final banner = find.byKey(const ValueKey('home-offline-banner'));
    expect(banner, findsNothing);

    data.emitSyncStatus('A', fromCache: true, hasPendingWrites: true);
    await _flush(tester);
    expect(banner, findsOneWidget);
    expect(find.textContaining('Offline: showing saved data'), findsOneWidget);
    expect(find.textContaining('will sync when you are back'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('home-meal-oats')),
      findsOneWidget,
      reason: 'the cached meal is still listed',
    );

    // The connection is back: Firestore answers from the server again.
    data.emitSyncStatus('A', fromCache: false);
    await _flush(tester);
    expect(banner, findsNothing);
  });
}
