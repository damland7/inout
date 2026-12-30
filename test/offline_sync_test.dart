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
}
