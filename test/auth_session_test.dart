import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inout_app/app/inout_app.dart';
import 'package:inout_app/app/inout_root.dart';
import 'package:inout_app/data/account_sync.dart';
import 'package:inout_app/data/auth_session.dart';
import 'package:inout_app/data/firestore_schema.dart';
import 'package:inout_app/data/tab_preferences.dart';
import 'package:inout_app/features/account/account_routes.dart';
import 'package:inout_app/features/account/login_screen.dart';
import 'package:inout_app/features/food_workout_appearance_routes.dart';
import 'package:inout_app/features/home/home_screen.dart';
import 'package:inout_app/features/home_meal_routes.dart';
import 'package:inout_app/shared/app_services.dart';
import 'package:inout_app/shared/app_state.dart';
import 'package:inout_app/shared/models.dart';
import 'package:inout_app/shared/theme/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fake_backend.dart';

final _today = DateTime(2026, 12, 8);

MealEntry _meal(String id, String food, {double kcal = 300}) => MealEntry(
  id: id,
  foodName: food,
  kcalPerServing: kcal,
  servings: 1,
  mealType: MealType.breakfast,
  date: _today,
);

WorkoutEntry _workout(String id) => WorkoutEntry(
  id: id,
  activity: 'Running',
  minutes: 30,
  kcalBurned: 250,
  date: _today,
);

AccountProfile _profile(String name) => AccountProfile(
  name: name,
  email: '${name.toLowerCase()}@example.com',
  dailyGoalKcal: 2100,
  createdAt: _today,
);

const _splash = ValueKey('session-splash');

/// Lets stream events reach the session, then draws the result. The splash
/// spinner never settles, so this does not use pumpAndSettle.
Future<void> _flush(WidgetTester tester) async {
  await tester.pump();
  await tester.pump();
}

/// Delivers stream events in plain (non-widget) tests.
Future<void> _drain() async {
  await Future<void>.delayed(Duration.zero);
  await Future<void>.delayed(Duration.zero);
}

class _Harness {
  _Harness({
    FakeUserData? repository,
    TabPreferences? tabs,
    FakeAuthGateway? gateway,
  }) : state = InOutState(
         clock: () => _today,
         seedDemoData: false,
         tabPreferences: tabs,
       ),
       auth = gateway ?? FakeAuthGateway(),
       data = repository ?? FakeUserData();

  final InOutState state;
  final FakeAuthGateway auth;
  final FakeUserData data;

  Future<void> pump(WidgetTester tester) async {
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
}

// signOut completes and clears currentUser before the stream catches up.
class _DelayedSignOut extends FakeAuthGateway {
  final notification = Completer<void>();

  @override
  Stream<String?> uidChanges() => super.uidChanges().asyncMap((uid) async {
    if (uid == null) await notification.future;
    return uid;
  });
}

class _WorkoutReadData extends FakeUserData {
  final attempts = <String, List<StreamController<List<WorkoutEntry>>>>{};
  Completer<void>? holdCancellation;

  @override
  Stream<List<WorkoutEntry>> watchWorkouts(String uid) {
    final controller = StreamController<List<WorkoutEntry>>(
      onCancel: () => holdCancellation?.future,
    );
    (attempts[uid] ??= []).add(controller);
    return controller.stream;
  }
}

void main() {
  testWidgets('the signed-in shell restores each account tab after reset', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      'inout.home.last_tab.A': 'history',
    });
    final h = _Harness(tabs: await TabPreferences.load());
    await h.pump(tester);

    Future<void> open(String uid) async {
      h.auth.emit(uid);
      await _flush(tester);
      h.data.emitAll(uid, profile: _profile(uid));
      await tester.pumpAndSettle();
    }

    await open('A');
    expect(find.text('No history yet'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('nav-profile')));
    await tester.pumpAndSettle();
    expect(find.text('a@example.com'), findsOneWidget);

    h.auth.emit(null);
    await tester.pumpAndSettle();
    expect(h.state.activeTab, MainTab.home);
    expect(find.byType(LoginScreen), findsOneWidget);

    await open('B');
    expect(find.byKey(const ValueKey('home-add')), findsOneWidget);
    await open('A');
    expect(find.text('a@example.com'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(h.state.activeTab, MainTab.home);

    SharedPreferences.resetStatic();
    final restored = await TabPreferences.load();
    expect(restored.read('A'), MainTab.home);
  });

  group('R3 workout read states', () {
    testWidgets('workout loading resolves to the Home empty state', (
      tester,
    ) async {
      final data = _WorkoutReadData();
      final h = _Harness(repository: data);
      await h.pump(tester);
      h.auth.emit('A');
      await _flush(tester);
      data.emitProfile('A', _profile('Ayse'));
      data.emitMeals('A', []);
      await _flush(tester);
      expect(find.text('Loading your workouts…'), findsOneWidget);
      expect(find.byType(HomeScreen), findsNothing);
      data.attempts['A']!.single.add([]);
      await tester.pumpAndSettle();
      expect(find.text('No entries yet'), findsOneWidget);
    });

    testWidgets(
      'retry waits for cancellation and opens one historical stream',
      (tester) async {
        final data = _WorkoutReadData()..holdCancellation = Completer<void>();
        final h = _Harness(repository: data);
        await h.pump(tester);
        h.auth.emit('A');
        await _flush(tester);
        data.emitProfile('A', _profile('Ayse'));
        data.emitMeals('A', []);
        final first = data.attempts['A']!.single;
        first.addError(StateError('read failed'));
        await _flush(tester);

        expect(find.text('Could not load your workouts.'), findsOneWidget);
        final retry = find.text('Retry');
        await tester.tap(retry);
        await tester.tap(retry);
        await _flush(tester);
        expect(find.text('Loading your workouts…'), findsOneWidget);
        expect(data.attempts['A'], hasLength(1));
        expect(first.hasListener, isFalse);

        data.holdCancellation!.complete();
        await _flush(tester);
        expect(data.attempts['A'], hasLength(2));
        final historical = DateTime(2025, 6, 1);
        data.attempts['A']!.last.add([
          WorkoutEntry(
            id: 'history',
            activity: 'Walking',
            minutes: 30,
            kcalBurned: 125.5,
            date: historical,
          ),
        ]);
        await tester.pumpAndSettle();
        expect(find.byType(HomeScreen), findsOneWidget);
        expect(h.state.workouts.single.date, historical);
        expect(h.state.workouts.single.kcalBurned, 125.5);
        expect(h.state.profile.name, 'Ayse');
      },
    );

    testWidgets('retry from the old account stops after an account switch', (
      tester,
    ) async {
      final data = _WorkoutReadData()..holdCancellation = Completer<void>();
      final h = _Harness(repository: data);
      await h.pump(tester);
      h.auth.emit('A');
      await _flush(tester);
      final old = data.attempts['A']!.single;
      old.addError(StateError('read failed'));
      await _flush(tester);
      await tester.tap(find.text('Retry'));
      await _flush(tester);

      h.auth.emit('B');
      await _flush(tester);
      data.emitProfile('B', _profile('Bora'));
      data.emitMeals('B', []);
      data.attempts['B']!.single.add([_workout('B-only')]);
      data.holdCancellation!.complete();
      old.add([_workout('A-stale')]);
      await tester.pumpAndSettle();

      expect(find.byType(HomeScreen), findsOneWidget);
      expect(h.state.workouts.single.id, 'B-only');
      expect(data.attempts['A'], hasLength(1));
      expect(data.attempts['B'], hasLength(1));
    });

    testWidgets('returning to an account waits for its previous listener', (
      tester,
    ) async {
      final data = _WorkoutReadData()..holdCancellation = Completer<void>();
      final h = _Harness(repository: data);
      await h.pump(tester);
      h.auth.emit('A');
      await _flush(tester);
      h.auth.emit('B');
      await _flush(tester);
      h.auth.emit('A');
      await _flush(tester);

      expect(data.attempts['A'], hasLength(1));
      expect(data.attempts['A']!.single.hasListener, isFalse);
      expect(find.byType(HomeScreen), findsNothing);

      data.holdCancellation!.complete();
      await _flush(tester);
      expect(data.attempts['A'], hasLength(2));
      data.emitProfile('A', _profile('Ayse'));
      data.emitMeals('A', []);
      data.attempts['A']!.last.add([_workout('A-current')]);
      await tester.pumpAndSettle();
      expect(h.state.workouts.single.id, 'A-current');
      expect(find.byType(HomeScreen), findsOneWidget);
    });
  });

  group('H1 auth gate (controlled fake session)', () {
    testWidgets('cold start shows no protected screen until the session is '
        'known, then Log In when signed out', (tester) async {
      final h = _Harness();
      await h.pump(tester);
      await tester.pump();

      expect(find.byKey(_splash), findsOneWidget);
      expect(find.text('Checking your session…'), findsOneWidget);
      expect(find.byType(InOutApp), findsNothing);
      expect(find.byType(HomeScreen), findsNothing);
      expect(find.byType(LoginScreen), findsNothing);

      h.auth.emit(null);
      await _flush(tester);
      await tester.pumpAndSettle();

      expect(find.byKey(_splash), findsNothing);
      expect(find.byKey(const ValueKey('session-signed-out')), findsOneWidget);
      expect(find.byType(LoginScreen), findsOneWidget);
      expect(find.byType(HomeScreen), findsNothing);
      expect(h.state.loggedIn, isFalse);
    });

    testWidgets('account A -> B cancels A\'s streams and Home waits for B\'s '
        'data', (tester) async {
      final h = _Harness();
      await h.pump(tester);

      // A signs in: splash until A's profile, meals and workouts arrive.
      h.auth.emit('A');
      await _flush(tester);
      expect(find.text('Loading your data…'), findsOneWidget);
      expect(find.byType(HomeScreen), findsNothing);
      expect(h.data.isListening('A'), isTrue);

      h.data.emitAll(
        'A',
        profile: _profile('Ayse'),
        meals: [_meal('meal-a', 'Oats of A')],
        workouts: [_workout('workout-a')],
      );
      await _flush(tester);
      await tester.pumpAndSettle();
      expect(find.byType(HomeScreen), findsOneWidget);
      expect(find.text('Oats of A'), findsWidgets);
      expect(h.state.profile.name, 'Ayse');

      // Switch to B: A's streams stop, nothing of A stays on screen.
      h.auth.emit('B');
      await _flush(tester);
      expect(h.data.isListening('A'), isFalse);
      expect(h.data.isListening('B'), isTrue);
      expect(find.byKey(_splash), findsOneWidget);
      expect(find.byType(HomeScreen), findsNothing);
      expect(find.text('Oats of A'), findsNothing);
      expect(h.state.accountUid, 'B');
      expect(h.state.meals, isEmpty);
      expect(h.state.workouts, isEmpty);
      expect(h.state.profile.name, isEmpty);
      expect(h.state.profile.email, isEmpty);

      // A late snapshot for A is ignored.
      h.data.emitMeals('A', [_meal('meal-a2', 'Late A')]);
      await _flush(tester);
      expect(h.state.meals, isEmpty);

      // Only part of B's data: still waiting.
      h.data.emitMeals('B', [_meal('meal-b', 'Toast of B')]);
      await _flush(tester);
      expect(find.byKey(_splash), findsOneWidget);
      expect(find.byType(HomeScreen), findsNothing);

      h.data
        ..emitProfile('B', _profile('Berk'))
        ..emitWorkouts('B', const []);
      await _flush(tester);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('session-B')), findsOneWidget);
      expect(find.byType(HomeScreen), findsOneWidget);
      expect(find.text('Toast of B'), findsWidgets);
      expect(find.text('Oats of A'), findsNothing);
      expect(find.text('Late A'), findsNothing);
      expect(h.state.profile.name, 'Berk');
    });

    testWidgets(
      'Back cannot reopen Home while the signed-out event is delayed',
      (tester) async {
        final gateway = _DelayedSignOut();
        final h = _Harness(gateway: gateway);
        await h.pump(tester);
        h.auth.emit('A');
        await _flush(tester);
        h.data.emitAll(
          'A',
          profile: _profile('Ayse'),
          meals: [_meal('a', 'Oats')],
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('nav-profile')));
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          find.text('Log out'),
          180,
          scrollable: find.descendant(
            of: find.byKey(const PageStorageKey('profile-scroll')),
            matching: find.byType(Scrollable),
          ),
        );
        await tester.tap(find.text('Log out'));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(FilledButton, 'Log Out'));
        await tester.pumpAndSettle();
        expect(gateway.signOutCalls, 1);
        expect(gateway.currentUser, isNull);

        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.byType(HomeScreen, skipOffstage: false), findsNothing);
        expect(find.byType(LoginScreen), findsOneWidget);
        expect(h.state.accountUid, isNull);
        expect(h.state.meals, isEmpty);
        expect(h.data.isListening('A'), isFalse);

        gateway.notification.complete();
        await tester.pumpAndSettle();
        final login = tester.element(find.byType(LoginScreen));
        expect(Navigator.of(login).canPop(), isFalse);
      },
    );

    testWidgets('logging out signs out of the backend and returns to Log In', (
      tester,
    ) async {
      final h = _Harness();
      await h.pump(tester);
      h.auth.emit('A');
      await _flush(tester);
      h.data.emitAll(
        'A',
        profile: _profile('Ayse'),
        meals: [_meal('meal-a', 'Oats of A')],
      );
      await _flush(tester);
      await tester.pumpAndSettle();
      expect(find.byType(HomeScreen), findsOneWidget);

      h.state.logOut();
      await _flush(tester);
      await tester.pumpAndSettle();

      expect(h.auth.signOutCalls, 1);
      expect(h.data.isListening('A'), isFalse);
      expect(find.byType(LoginScreen), findsOneWidget);
      expect(find.byType(HomeScreen), findsNothing);
      expect(h.state.loggedIn, isFalse);
      expect(h.state.accountUid, isNull);
      expect(h.state.meals, isEmpty);
    });

    testWidgets('a failing read shows a notice with Sign out, not Home', (
      tester,
    ) async {
      final h = _Harness();
      await h.pump(tester);
      h.auth.emit('A');
      await _flush(tester);

      h.data.failMeals('A', StateError('permission-denied'));
      await _flush(tester);
      expect(find.byType(HomeScreen), findsNothing);
      expect(find.text('Sign out'), findsOneWidget);

      await tester.tap(find.text('Sign out'));
      await _flush(tester);
      await tester.pumpAndSettle();
      expect(h.auth.signOutCalls, 1);
      expect(find.byType(LoginScreen), findsOneWidget);
    });
  });

  group('H1 AuthSession and AccountSync', () {
    test('AuthSession separates loading, signed out and signed in', () async {
      final auth = FakeAuthGateway();
      final session = AuthSession(auth);
      final seen = <AuthState>[];
      session.addListener(() => seen.add(session.state));

      expect(session.state, isA<AuthLoading>());
      expect(session.uid, isNull);

      auth.emit('A');
      await _drain();
      expect(session.state, const SignedIn('A'));
      expect(session.uid, 'A');

      auth.emit('A'); // same account again: no extra notification
      auth.emit(null);
      await _drain();
      expect(session.state, isA<SignedOut>());
      expect(seen, [const SignedIn('A'), const SignedOut()]);
      session.dispose();
    });

    test('writes go to users/{uid} of the account that is bound now', () async {
      final auth = FakeAuthGateway();
      final data = FakeUserData();
      final state = InOutState(clock: () => _today, seedDemoData: false);
      final session = AuthSession(auth);
      final sync = AccountSync(
        session: session,
        repository: data,
        state: state,
      );

      auth.emit('A');
      await _drain();
      expect(sync.boundUid, 'A');

      await state.saveMeal(_meal('m1', 'Soup'));
      await state.saveMeal(_meal('m1', 'Soup', kcal: 350));
      await state.deleteMeal('m1');
      await state.saveWorkout(_workout('w1'));
      await state.deleteWorkout('w1');
      await _drain();

      auth.emit('B');
      await _drain();
      await state.saveMeal(_meal('m2', 'Rice'));
      await _drain();

      expect(data.writes, [
        'saveMeal A m1 new',
        'saveMeal A m1 edit',
        'deleteMeal A m1',
        'saveWorkout A w1 new',
        'deleteWorkout A w1',
        'saveMeal B m2 new',
      ]);

      sync.dispose();
      session.dispose();
    });

    test('a signed-out backend leaves a demo session alone and never '
        'writes', () async {
      final auth = FakeAuthGateway();
      final data = FakeUserData();
      final state = InOutState(clock: () => _today, seedDemoData: false);
      final session = AuthSession(auth);
      final sync = AccountSync(
        session: session,
        repository: data,
        state: state,
      );

      auth.emit(null);
      await _drain();
      state
        ..logIn()
        ..saveMeal(_meal('m1', 'Soup'));
      auth.emit(null);
      await _drain();

      expect(state.loggedIn, isTrue);
      expect(state.meals, hasLength(1));
      expect(state.accountUid, isNull);
      state.removeEntry('m1');
      await _drain();
      expect(data.writes, isEmpty);

      sync.dispose();
      session.dispose();
    });
  });
}
