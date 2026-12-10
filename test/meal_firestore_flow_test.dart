import 'package:flutter_test/flutter_test.dart';
import 'package:inout_app/data/account_sync.dart';
import 'package:inout_app/data/auth_session.dart';
import 'package:inout_app/data/firestore_schema.dart';
import 'package:inout_app/shared/app_state.dart';
import 'package:inout_app/shared/calculations.dart';
import 'package:inout_app/shared/models.dart';

import 'support/fake_backend.dart';

const _uid = 'meal-owner';
final _day = DateTime(2026, 12, 10);

AccountProfile _profile() => AccountProfile(
  name: 'Damla',
  email: 'damla@example.com',
  dailyGoalKcal: 2000,
  createdAt: _day,
);

MealEntry _soup({double servings = 2, DateTime? day}) => MealEntry(
  id: 'soup-1',
  foodName: 'Lentil soup',
  kcalPerServing: 180,
  servings: servings,
  mealType: MealType.lunch,
  date: day ?? _day,
);

Future<void> _flush() async {
  await Future<void>.delayed(Duration.zero);
  await Future<void>.delayed(Duration.zero);
}

Future<({AuthSession session, AccountSync sync, InOutState state})> _bind(
  FakeAuthGateway auth,
  FakeUserData repository,
) async {
  final state = InOutState(
    clock: () => _day,
    loggedIn: false,
    seedDemoData: false,
  );
  final session = AuthSession(auth);
  final sync = AccountSync(
    session: session,
    repository: repository,
    state: state,
  );
  auth.emit(_uid);
  await _flush();
  repository.emitAll(
    _uid,
    profile: _profile(),
    meals: repository.meals[_uid] ?? const [],
  );
  await _flush();
  return (session: session, sync: sync, state: state);
}

void main() {
  test(
    'D2 add, edit date, delete, undo and restart keep source/list/total equal',
    () async {
      final auth = FakeAuthGateway()
        ..addAccount(
          uid: _uid,
          email: 'damla@example.com',
          password: 'secret1',
        );
      final repository = FakeUserData();
      final first = await _bind(auth, repository);
      const calculations = InOutCalculations();

      await first.state.saveMeal(_soup());
      await _flush();
      expect(repository.writes.single, 'saveMeal $_uid soup-1 new');
      expect(calculations.eatenOn(_day, first.state.meals), 360);

      final movedDay = DateTime(2026, 12, 9);
      await first.state.saveMeal(_soup(servings: 1, day: movedDay));
      await _flush();
      expect(repository.writes.last, 'saveMeal $_uid soup-1 edit');
      expect(first.state.mealsOn(_day), isEmpty);
      expect(calculations.eatenOn(movedDay, first.state.meals), 180);

      final deleted = first.state.meals.single;
      await first.state.deleteMeal(deleted.id);
      await _flush();
      expect(repository.meals[_uid], isEmpty);

      await first.state.restoreMeal(deleted);
      await _flush();
      expect(repository.meals[_uid], hasLength(1));
      expect(repository.meals[_uid]!.single.id, deleted.id);
      expect(repository.meals[_uid]!.single.date, movedDay);

      first.sync.dispose();
      first.session.dispose();
      final reopened = await _bind(auth, repository);
      addTearDown(reopened.session.dispose);
      addTearDown(reopened.sync.dispose);

      final source = repository.meals[_uid]!.single;
      final listed = reopened.state.meals.single;
      expect(listed.id, source.id);
      expect(listed.date, source.date);
      expect(listed.servings, 1);
      expect(calculations.eatenOn(movedDay, reopened.state.meals), 180);
    },
  );

  test('D2 rejected write does not change Provider state', () async {
    final auth = FakeAuthGateway()
      ..addAccount(uid: _uid, email: 'damla@example.com', password: 'secret1');
    final repository = FakeUserData();
    final bound = await _bind(auth, repository);
    addTearDown(bound.session.dispose);
    addTearDown(bound.sync.dispose);
    repository.failNextMealWrite = StateError('permission denied');

    await expectLater(bound.state.saveMeal(_soup()), throwsStateError);

    expect(bound.state.meals, isEmpty);
    expect(repository.meals[_uid], isEmpty);
    expect(bound.sync.writeError, isA<StateError>());
  });
}
