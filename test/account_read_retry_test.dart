import 'package:flutter_test/flutter_test.dart';
import 'package:inout_app/data/account_sync.dart';
import 'package:inout_app/data/auth_session.dart';
import 'package:inout_app/data/firestore_schema.dart';
import 'package:inout_app/shared/app_state.dart';
import 'package:inout_app/shared/models.dart';

import 'support/fake_backend.dart';

final _today = DateTime(2026, 12, 11);

MealEntry _meal(String id) => MealEntry(
  id: id,
  foodName: 'Meal $id',
  kcalPerServing: 180,
  servings: 2,
  mealType: MealType.breakfast,
  date: _today,
);

WorkoutEntry _workout(String id) => WorkoutEntry(
  id: id,
  activity: 'Walk',
  minutes: 30,
  kcalBurned: 100,
  date: _today,
);

final _profile = AccountProfile(
  name: 'Ada',
  email: 'ada@example.com',
  dailyGoalKcal: 2000,
  createdAt: _today,
);

/// Delivers broadcast stream events in plain tests.
Future<void> _drain() async {
  for (var i = 0; i < 4; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

class _Sync {
  _Sync() {
    session = AuthSession(auth);
    sync = AccountSync(session: session, repository: data, state: state);
  }

  final auth = FakeAuthGateway();
  final data = FakeUserData();
  final state = InOutState(clock: () => _today, seedDemoData: false);
  late final AuthSession session;
  late final AccountSync sync;

  /// Signs [uid] in and delivers its first profile, meals and workouts.
  Future<void> openHome(String uid) async {
    auth.emit(uid);
    await _drain();
    data.emitAll(
      uid,
      profile: _profile,
      meals: [_meal('oats')],
      workouts: [_workout('walk')],
    );
    await _drain();
  }

  void dispose() {
    sync.dispose();
    session.dispose();
  }
}

void main() {
  group('D3 read errors after Home opened', () {
    test(
      'a meal read error keeps Home and the last meals, then retries',
      () async {
        final s = _Sync();
        await s.openHome('A');
        expect(s.sync.hasProfileFor('A'), isTrue);

        s.data.failMeals('A', StateError('unavailable'));
        await _drain();
        expect(s.sync.loadError, isNull, reason: 'Home must stay open');
        expect(s.sync.mealReadError, isA<StateError>());
        expect(s.sync.hasProfileFor('A'), isTrue);
        expect(s.state.meals.single.id, 'oats');

        final retry = s.sync.retryMeals();
        expect(s.sync.isRefreshingMeals, isTrue);
        expect(s.sync.mealReadError, isNull);
        await retry;
        await _drain();

        s.data.emitMeals('A', [_meal('oats'), _meal('soup')]);
        await _drain();
        expect(s.sync.isRefreshingMeals, isFalse);
        expect(s.state.meals.map((meal) => meal.id), ['oats', 'soup']);
        s.dispose();
      },
    );

    test('a meal read error before the first snapshot still blocks', () async {
      final s = _Sync();
      s.auth.emit('A');
      await _drain();
      s.data.failMeals('A', StateError('permission-denied'));
      await _drain();
      expect(s.sync.loadError, isA<StateError>());
      expect(s.sync.mealReadError, isNull);
      s.dispose();
    });

    test(
      'a workout read error keeps Home ready and retries in place',
      () async {
        final s = _Sync();
        await s.openHome('A');

        s.data.failWorkouts('A', StateError('unavailable'));
        await _drain();
        expect(s.sync.workoutReadError, isA<StateError>());
        expect(s.sync.isReadyFor('A'), isTrue);
        expect(s.state.workouts.single.id, 'walk');

        await s.sync.retryWorkouts();
        await _drain();
        expect(s.sync.workoutReadError, isNull);
        expect(s.sync.isRefreshingWorkouts, isTrue);
        expect(s.sync.isReadyFor('A'), isTrue);

        s.data.emitWorkouts('A', [_workout('walk'), _workout('run')]);
        await _drain();
        expect(s.sync.isRefreshingWorkouts, isFalse);
        expect(s.state.workouts, hasLength(2));
        s.dispose();
      },
    );

    test('an account switch drops the old account\'s read error', () async {
      final s = _Sync();
      await s.openHome('A');
      s.data.failMeals('A', StateError('unavailable'));
      await _drain();
      expect(s.sync.mealReadError, isNotNull);

      s.auth.emit('B');
      await _drain();
      expect(s.sync.mealReadError, isNull);
      expect(s.state.meals, isEmpty);
      await s.sync.retryMeals();
      expect(s.sync.isRefreshingMeals, isFalse);
      s.dispose();
    });
  });
}
