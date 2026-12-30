import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:inout_app/data/account_sync.dart';
import 'package:inout_app/data/auth_session.dart';
import 'package:inout_app/data/firestore_schema.dart';
import 'package:inout_app/shared/app_state.dart';
import 'package:inout_app/shared/models.dart';

import 'support/fake_backend.dart';

final _today = DateTime(2026, 12, 30);
final _now = DateTime(2026, 12, 30, 14, 32);

MealEntry _meal(String id) => MealEntry(
  id: id,
  foodName: 'Meal $id',
  kcalPerServing: 180,
  servings: 1,
  mealType: MealType.lunch,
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
    sync = AccountSync(
      session: session,
      repository: data,
      state: state,
      clock: () => _now,
      writeConfirmTimeout: const Duration(milliseconds: 50),
    );
  }

  final auth = FakeAuthGateway();
  final data = FakeUserData();
  final state = InOutState(clock: () => _today, seedDemoData: false);
  late final AuthSession session;
  late final AccountSync sync;

  Future<void> openHome(String uid, {List<MealEntry> meals = const []}) async {
    auth.emit(uid);
    await _drain();
    data.emitAll(uid, profile: _profile, meals: meals);
    await _drain();
  }

  void dispose() {
    sync.dispose();
    session.dispose();
  }
}

void main() {
  group('Step 5.2 offline cache status', () {
    test('cached snapshots mark the data as possibly out of date', () async {
      final s = _Sync();
      await s.openHome('A', meals: [_meal('oats')]);

      s.data.emitSyncStatus('A', fromCache: false);
      await _drain();
      expect(s.sync.isShowingCachedData, isFalse);
      expect(s.sync.lastServerUpdate, _now);

      var notified = 0;
      s.sync.addListener(() => notified++);
      s.data.emitSyncStatus('A', fromCache: true, hasPendingWrites: true);
      await _drain();
      expect(s.sync.isShowingCachedData, isTrue);
      expect(s.sync.hasPendingWrites, isTrue);
      expect(notified, 1);
      expect(
        s.state.meals.single.id,
        'oats',
        reason: 'the cached meals stay on screen',
      );

      s.data.emitSyncStatus('A', fromCache: false);
      await _drain();
      expect(s.sync.isShowingCachedData, isFalse);
      expect(s.sync.hasPendingWrites, isFalse);
      s.dispose();
    });

    test('the cache status starts over for the next account', () async {
      final s = _Sync();
      await s.openHome('A');
      s.data.emitSyncStatus('A', fromCache: false);
      s.data.emitSyncStatus('A', fromCache: true);
      await _drain();
      expect(s.sync.isShowingCachedData, isTrue);

      s.auth.emit('B');
      await _drain();
      expect(s.sync.isShowingCachedData, isFalse);
      expect(s.sync.lastServerUpdate, isNull);

      s.data.emitSyncStatus('A', fromCache: true);
      await _drain();
      expect(
        s.sync.isShowingCachedData,
        isFalse,
        reason: 'A is no longer listened to',
      );
      s.dispose();
    });
  });

  group('Step 5.2 saves without a connection', () {
    test('a save the server never confirms stops waiting', () async {
      final s = _Sync();
      await s.openHome('A');
      s.data.holdMealWrite = Completer<void>();

      var finished = false;
      final save = s.sync
          .saveMeal(_meal('soup'), isNew: true)
          .then((_) => finished = true);
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(finished, isFalse, reason: 'still within the timeout');

      await save.timeout(const Duration(seconds: 2));
      expect(finished, isTrue);
      expect(s.sync.writeError, isNull);

      // The connection is back: the queued change reaches the server.
      s.data.holdMealWrite!.complete();
      await _drain();
      expect(s.data.writes, ['saveMeal A soup new']);
      expect(s.state.meals.single.id, 'soup');
      s.dispose();
    });

    test('a failure that arrives after the timeout is still reported', () async {
      final s = _Sync();
      await s.openHome('A');
      s.data
        ..holdMealWrite = Completer<void>()
        ..failNextMealWrite = StateError('permission-denied');

      await s.sync.saveMeal(_meal('soup'), isNew: true);
      expect(s.sync.writeError, isNull);

      s.data.holdMealWrite!.complete();
      await _drain();
      expect(s.sync.writeError, isA<StateError>());
      s.dispose();
    });

    test('a quick server error still reaches the form', () async {
      final s = _Sync();
      await s.openHome('A');
      s.data.failNextMealWrite = StateError('permission-denied');

      await expectLater(
        s.sync.saveMeal(_meal('soup'), isNew: true),
        throwsStateError,
      );
      s.dispose();
    });
  });

  group('Step 5.2 cached data per account', () {
    test('after logout the next account never sees the previous meals', () async {
      final s = _Sync();
      await s.openHome('A', meals: [_meal('oats')]);
      expect(s.state.meals.single.id, 'oats');

      final shown = <String>[];
      s.state.addListener(
        () => shown.addAll(s.state.meals.map((meal) => meal.id)),
      );

      s.auth.emit(null);
      await _drain();
      expect(s.state.meals, isEmpty);
      expect(s.data.isListening('A'), isFalse);

      s.auth.emit('B');
      await _drain();
      // A late snapshot for A must not reach B's session.
      s.data.emitMeals('A', [_meal('late')]);
      s.data.emitAll('B', profile: _profile, meals: [_meal('tea')]);
      await _drain();

      expect(s.state.meals.map((meal) => meal.id), ['tea']);
      expect(shown, isNot(contains('oats')));
      expect(shown, isNot(contains('late')));
      s.dispose();
    });
  });
}
