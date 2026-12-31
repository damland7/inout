import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inout_app/app/app_routes.dart';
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

final _today = DateTime(2026, 12, 11);

MealEntry _meal(String id, {double servings = 2, DateTime? date}) => MealEntry(
  id: id,
  foodName: 'Meal $id',
  kcalPerServing: 180,
  servings: servings,
  mealType: MealType.breakfast,
  date: date ?? DateTime(2026, 12, 11, 8),
);

WorkoutEntry _workout(String id, {DateTime? date}) => WorkoutEntry(
  id: id,
  activity: 'Walk $id',
  minutes: 30,
  kcalBurned: 100,
  date: date ?? DateTime(2026, 12, 11, 18),
);

final _profile = AccountProfile(
  name: 'Ada',
  email: 'ada@example.com',
  dailyGoalKcal: 2000,
  createdAt: _today,
);

/// One app start on a fake account backend (Firestore-shaped streams).
class _App {
  _App({FakeUserData? data, FakeAuthGateway? auth})
    : data = data ?? FakeUserData(),
      auth = auth ?? FakeAuthGateway(),
      state = InOutState(clock: () => _today, seedDemoData: false);

  final FakeUserData data;
  final FakeAuthGateway auth;
  final InOutState state;

  Future<void> start(WidgetTester tester) async {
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
  }

  /// Signs [uid] in and lets Firestore answer the first reads.
  Future<void> openHome(
    WidgetTester tester, {
    String uid = 'A',
    List<MealEntry>? meals,
    List<WorkoutEntry>? workouts,
  }) async {
    auth.emit(uid);
    await _flush(tester);
    data.emitAll(
      uid,
      profile: data.profiles[uid] ?? _profile,
      meals: meals ?? data.meals[uid] ?? const [],
      workouts: workouts ?? data.workouts[uid] ?? const [],
    );
    await _flush(tester);
    await tester.pumpAndSettle();
    expect(find.byType(HomeScreen), findsOneWidget);
  }
}

/// Delivers stream events without waiting for spinners to settle.
Future<void> _flush(WidgetTester tester) async {
  await tester.pump();
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50));
}

Finder _remaining(String kcal) => find.descendant(
  of: find.byKey(const ValueKey('home-balance')),
  matching: find.text('$kcal kcal'),
);

void main() {
  testWidgets('rapid Save Meal taps attempt one account write', (tester) async {
    final app = _App();
    await app.start(tester);
    await app.openHome(tester);
    tester
        .state<NavigatorState>(find.byType(Navigator))
        .pushNamed(
          AppRoutes.mealEditor,
          arguments: MealEditorArguments(
            date: _today,
            food: const FoodItem(
              id: 'catalog-oats',
              name: 'Catalog oats',
              servingLabel: '1 bowl',
              kcalPerServing: 180,
              imageUrl: '',
            ),
          ),
        );
    await tester.pumpAndSettle();

    final heldWrite = Completer<void>();
    app.data.holdMealWrite = heldWrite;
    final save = find.byKey(const ValueKey('meal-save'));
    await tester.ensureVisible(save);
    await tester.tap(save);
    // Deliver both taps before the next rebuild can disable the button.
    await tester.tap(save);
    await _flush(tester);
    expect(app.data.mealWriteAttempts, 1);
    expect(app.data.meals['A'], isEmpty);
    expect(find.text('Meal saved'), findsNothing);

    heldWrite.complete();
    await tester.pumpAndSettle();
    expect(app.data.mealWriteAttempts, 1);
    expect(app.data.meals['A']!.single.foodName, 'Catalog oats');
    expect(find.text('Meal saved'), findsOneWidget);
  });

  testWidgets('an offline meal edit is shown as waiting to sync', (
    tester,
  ) async {
    final app = _App();
    await app.start(tester);
    await app.openHome(tester, meals: [_meal('oats')]);
    await tester.tap(find.byKey(const ValueKey('home-meal-oats')));
    await tester.pumpAndSettle();

    final decrease = find.byKey(const ValueKey('meal-servings-decrease'));
    await tester.ensureVisible(decrease);
    await tester.tap(decrease);
    await tester.pump();

    final heldWrite = Completer<void>();
    app.data.holdMealWrite = heldWrite;
    final save = find.byKey(const ValueKey('meal-save'));
    await tester.ensureVisible(save);
    await tester.tap(save);
    await tester.pump();
    app.data.emitMeals('A', [_meal('oats', servings: 1.5)]);
    app.data.emitSyncStatus('A', fromCache: true, hasPendingWrites: true);
    await _flush(tester);
    expect(find.byKey(const ValueKey('meal-saved-ok')), findsNothing);

    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();

    expect(find.text('Meal updated'), findsNothing);
    expect(find.text('Saved on this device'), findsOneWidget);
    expect(find.textContaining('Waiting to sync'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('meal-saved-ok')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('home-meal-oats')), findsOneWidget);

    heldWrite.complete();
    app.data.emitSyncStatus('A', fromCache: false);
    await _flush(tester);
    expect(app.data.meals['A']!.single.servings, 1.5);
  });

  group('D3 Home waiting and error states', () {
    testWidgets('a meal read error after loading stays on Home and retries', (
      tester,
    ) async {
      final app = _App();
      await app.start(tester);
      await app.openHome(
        tester,
        meals: [_meal('oats')],
        workouts: [_workout('walk')],
      );
      expect(_remaining('1,740'), findsOneWidget);

      app.data.failMeals('A', StateError('unavailable'));
      await _flush(tester);
      expect(find.byType(HomeScreen), findsOneWidget);
      expect(find.byKey(const ValueKey('home-read-error')), findsOneWidget);
      expect(
        find.textContaining('Could not refresh your meals'),
        findsOneWidget,
      );
      expect(_remaining('1,740'), findsOneWidget, reason: 'last data stays');

      await tester.tap(find.byKey(const ValueKey('home-read-retry')));
      await _flush(tester);
      expect(find.byKey(const ValueKey('home-read-error')), findsNothing);
      expect(find.byKey(const ValueKey('home-refreshing')), findsOneWidget);

      app.data.emitMeals('A', [_meal('oats', servings: 1)]);
      await _flush(tester);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('home-refreshing')), findsNothing);
      expect(_remaining('1,920'), findsOneWidget);
    });

    testWidgets('a workout read error after loading stays on Home', (
      tester,
    ) async {
      final app = _App();
      await app.start(tester);
      await app.openHome(
        tester,
        meals: [_meal('oats')],
        workouts: [_workout('walk')],
      );

      app.data.failWorkouts('A', StateError('unavailable'));
      await _flush(tester);
      expect(find.byType(HomeScreen), findsOneWidget);
      expect(
        find.textContaining('Could not refresh your workouts'),
        findsOneWidget,
      );
      expect(find.text('Loading your workouts…'), findsNothing);

      await tester.tap(find.byKey(const ValueKey('home-read-retry')));
      await _flush(tester);
      app.data.emitWorkouts('A', [_workout('walk'), _workout('run')]);
      await _flush(tester);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('home-read-error')), findsNothing);
      expect(_remaining('1,840'), findsOneWidget);
    });

    testWidgets('Home without errors shows no notice', (tester) async {
      final app = _App();
      await app.start(tester);
      await app.openHome(tester, meals: [_meal('oats')]);
      expect(find.byKey(const ValueKey('home-read-error')), findsNothing);
      expect(find.byKey(const ValueKey('home-refreshing')), findsNothing);
    });
  });

  group('D3 meal delete while Firestore saves', () {
    testWidgets('the card is locked until the delete is saved; undo restores', (
      tester,
    ) async {
      final app = _App();
      await app.start(tester);
      await app.openHome(
        tester,
        meals: [_meal('oats')],
        workouts: [_workout('walk')],
      );
      expect(_remaining('1,740'), findsOneWidget);

      app.data.holdMealWrite = Completer<void>();
      final delete = find.byKey(const ValueKey('home-delete-oats'));
      await tester.tap(delete);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('home-delete-confirm')));
      await _flush(tester);
      // Let the dialog's exit transition finish; the spinner keeps
      // pumpAndSettle from returning while the write is held.
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byKey(const ValueKey('home-delete-confirm')), findsNothing);

      // Saving: spinner, no second dialog, totals unchanged until accepted.
      expect(find.byKey(const ValueKey('home-meal-deleting')), findsOneWidget);
      await tester.tap(delete, warnIfMissed: false);
      await _flush(tester);
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byKey(const ValueKey('home-delete-confirm')), findsNothing);
      expect(app.data.mealWriteAttempts, 1);
      expect(_remaining('1,740'), findsOneWidget);

      app.data.holdMealWrite!.complete();
      await _flush(tester);
      expect(find.byKey(const ValueKey('home-meal-oats')), findsNothing);
      expect(_remaining('2,100'), findsOneWidget);
      expect(find.text('Meal oats deleted'), findsOneWidget);

      // The snackbar slides in; tap UNDO once it has arrived.
      await tester.pumpAndSettle();
      await tester.tap(find.text('UNDO'));
      await _flush(tester);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('home-meal-oats')), findsOneWidget);
      expect(_remaining('1,740'), findsOneWidget);
      expect(app.data.meals['A']!.single.id, 'oats');
    });
  });

  group('D3 acceptance on the account backend', () {
    final yesterday = DateTime(2026, 12, 10, 21);

    testWidgets('1,740 becomes 1,920 after editing to one serving; '
        'yesterday stays on yesterday', (tester) async {
      final app = _App();
      await app.start(tester);
      await app.openHome(
        tester,
        meals: [
          _meal('oats'),
          _meal('late-dinner', servings: 3, date: yesterday),
        ],
        workouts: [_workout('walk')],
      );
      expect(_remaining('1,740'), findsOneWidget);
      expect(find.byKey(const ValueKey('home-meal-late-dinner')), findsNothing);

      // Edit through S07: 2 -> 1.5 -> 1 serving, Save, OK.
      await tester.tap(find.byKey(const ValueKey('home-meal-oats')));
      await tester.pumpAndSettle();
      final decrease = find.byKey(const ValueKey('meal-servings-decrease'));
      await tester.ensureVisible(decrease);
      await tester.tap(decrease);
      await tester.pump();
      await tester.tap(decrease);
      await tester.pump();
      final save = find.byKey(const ValueKey('meal-save'));
      await tester.ensureVisible(save);
      await tester.tap(save);
      await _flush(tester);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('meal-saved-ok')));
      await tester.pumpAndSettle();

      expect(find.byType(HomeScreen), findsOneWidget);
      expect(_remaining('1,920'), findsOneWidget);
      expect(app.data.meals['A']!.first.servings, 1);

      // Yesterday: only yesterday's dinner, no workout.
      await tester.tap(find.byKey(const ValueKey('home-date-previous')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('home-meal-late-dinner')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('home-meal-oats')), findsNothing);
      expect(_remaining('1,460'), findsOneWidget);
    });

    testWidgets('a late snapshot never replaces the day on screen; tabs and '
        'today keep their state', (tester) async {
      final app = _App();
      await app.start(tester);
      await app.openHome(
        tester,
        meals: [_meal('oats')],
        workouts: [_workout('walk')],
      );

      await tester.tap(find.byKey(const ValueKey('home-date-previous')));
      await tester.pumpAndSettle();
      expect(find.text('Thu 10 Dec'), findsOneWidget);
      expect(_remaining('2,000'), findsOneWidget);

      // Today's data changes on the server while yesterday is open.
      app.data.emitMeals('A', [_meal('oats'), _meal('soup', servings: 1)]);
      await _flush(tester);
      expect(find.text('Thu 10 Dec'), findsOneWidget);
      expect(_remaining('2,000'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('nav-history')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('nav-home')));
      await tester.pumpAndSettle();
      expect(find.text('Thu 10 Dec'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('home-back-today')));
      await tester.pumpAndSettle();
      expect(find.text('Today, Fri 11 Dec'), findsOneWidget);
      expect(_remaining('1,560'), findsOneWidget);
    });

    testWidgets('a restart shows the same saved totals', (tester) async {
      final auth = FakeAuthGateway();
      final data = FakeUserData();
      final first = _App(auth: auth, data: data);
      await first.start(tester);
      await first.openHome(
        tester,
        meals: [_meal('oats', servings: 1)],
        workouts: [_workout('walk')],
      );
      expect(_remaining('1,920'), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      final restarted = _App(auth: auth, data: data);
      await restarted.start(tester);
      await restarted.openHome(tester);
      expect(_remaining('1,920'), findsOneWidget);
      expect(find.byKey(const ValueKey('home-meal-oats')), findsOneWidget);
    });

    testWidgets('a failed delete keeps the meal and the totals', (
      tester,
    ) async {
      final app = _App();
      await app.start(tester);
      await app.openHome(
        tester,
        meals: [_meal('oats')],
        workouts: [_workout('walk')],
      );

      app.data.failNextMealWrite = StateError('unavailable');
      await tester.tap(find.byKey(const ValueKey('home-delete-oats')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('home-delete-confirm')));
      await _flush(tester);
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('meal-write-error')), findsOneWidget);
      expect(find.byKey(const ValueKey('home-meal-oats')), findsOneWidget);
      expect(_remaining('1,740'), findsOneWidget);
    });
  });
}
