import 'package:flutter_test/flutter_test.dart';
import 'package:inout_app/data/firestore_schema.dart';
import 'package:inout_app/shared/app_state.dart';
import 'package:inout_app/shared/calculations.dart';
import 'package:inout_app/shared/models.dart';

import 'support/fake_backend.dart';

MealEntry _meal(
  String id, {
  String name = 'Lentil soup',
  double kcal = 180,
  double servings = 2,
  MealType type = MealType.lunch,
  DateTime? date,
}) => MealEntry(
  id: id,
  foodName: name,
  kcalPerServing: kcal,
  servings: servings,
  mealType: type,
  date: date ?? DateTime(2026, 12, 8),
);

Map<String, Object?> _mealDocument({
  Object? kcal = 180,
  Object? servings = 2.0,
  Object? type = 'lunch',
  Object? day = '2026-12-08',
}) => {
  MealFields.foodName: 'Lentil soup',
  MealFields.kcalPerServing: kcal,
  MealFields.servings: servings,
  MealFields.mealType: type,
  MealFields.day: day,
  MealFields.addedAt: 10,
};

void main() {
  group('D1 MealEntry Firestore contract', () {
    test('round-trips identity, local day, type and 2 x 180 = 360', () {
      const calculations = InOutCalculations();
      final original = _meal('meal-1');
      final map = FirestoreCodec.mealToFirestore(original, addedAtMs: 10);
      final decoded = FirestoreCodec.mealFromFirestore('meal-1', map)!;

      expect(decoded.id, 'meal-1');
      expect(decoded.foodName, 'Lentil soup');
      expect(decoded.kcalPerServing, 180);
      expect(decoded.servings, 2);
      expect(decoded.mealType, MealType.lunch);
      expect(decoded.date, DateTime(2026, 12, 8));
      expect(calculations.mealTotal(decoded), 360);
    });

    test('accepts int/double numbers and preserves a half serving', () {
      final half = FirestoreCodec.mealFromFirestore(
        'meal-half',
        _mealDocument(kcal: 180, servings: 0.5),
      )!;
      final whole = FirestoreCodec.mealFromFirestore(
        'meal-whole',
        _mealDocument(kcal: 180.5, servings: 2),
      )!;

      expect(half.kcalPerServing, 180.0);
      expect(half.servings, 0.5);
      expect(whole.kcalPerServing, 180.5);
      expect(whole.servings, 2.0);
    });

    test('missing or invalid day is skipped and never replaced with today', () {
      final missingDay = _mealDocument()..remove(MealFields.day);

      expect(
        FirestoreCodec.mealFromFirestore('missing-day', missingDay),
        isNull,
      );
      expect(
        FirestoreCodec.mealFromFirestore(
          'invalid-day',
          _mealDocument(day: '2026-02-31'),
        ),
        isNull,
      );
    });

    test('unknown type and missing required fields are skipped safely', () {
      final missingName = _mealDocument()..remove(MealFields.foodName);
      final missingServings = _mealDocument()..remove(MealFields.servings);

      expect(
        FirestoreCodec.mealFromFirestore(
          'unknown-type',
          _mealDocument(type: 'brunch'),
        ),
        isNull,
      );
      expect(
        FirestoreCodec.mealFromFirestore('missing-name', missingName),
        isNull,
      );
      expect(
        FirestoreCodec.mealFromFirestore('missing-servings', missingServings),
        isNull,
      );
    });

    test('blank identity/name and unsafe numeric values are skipped', () {
      expect(FirestoreCodec.mealFromFirestore('', _mealDocument()), isNull);
      expect(
        FirestoreCodec.mealFromFirestore('blank-name', {
          ..._mealDocument(),
          MealFields.foodName: '   ',
        }),
        isNull,
      );
      for (final servings in [0, -1, 20.5, double.nan, double.infinity]) {
        expect(
          FirestoreCodec.mealFromFirestore(
            'bad-serving',
            _mealDocument(servings: servings),
          ),
          isNull,
        );
      }
      for (final kcal in [0, -1, 5001, double.nan, double.infinity]) {
        expect(
          FirestoreCodec.mealFromFirestore(
            'bad-kcal',
            _mealDocument(kcal: kcal),
          ),
          isNull,
        );
      }
    });
  });

  group('D1 user/day read and write contract', () {
    test(
      'day watcher emits only the requested user and calendar day',
      () async {
        final repository = FakeUserData();
        final day = DateTime(2026, 12, 8, 23, 30);
        final watched = expectLater(
          repository.watchMealsForDay('user-a', day),
          emits(
            predicate<List<MealEntry>>(
              (meals) =>
                  meals.length == 1 &&
                  meals.single.id == 'a-today' &&
                  meals.single.date == DateTime(2026, 12, 8, 8),
            ),
          ),
        );

        repository.emitMeals('user-b', [
          _meal('b-today', date: DateTime(2026, 12, 8)),
        ]);
        repository.emitMeals('user-a', [
          _meal('a-yesterday', date: DateTime(2026, 12, 7, 20)),
          _meal('a-today', date: DateTime(2026, 12, 8, 8)),
        ]);

        await watched;
      },
    );

    test('same document id is an edit, then delete uses that id', () async {
      final repository = FakeUserData();
      await repository.saveMeal('user-a', _meal('meal-1'), isNew: true);
      await repository.saveMeal(
        'user-a',
        _meal('meal-1', servings: 0.5),
        isNew: false,
      );
      await repository.deleteMeal('user-a', 'meal-1');

      expect(repository.writes, [
        'saveMeal user-a meal-1 new',
        'saveMeal user-a meal-1 edit',
        'deleteMeal user-a meal-1',
      ]);
    });

    test('shared state replaces, rather than duplicates, the same id', () {
      final state = InOutState(
        clock: () => DateTime(2026, 12, 8),
        loggedIn: true,
        seedDemoData: false,
      );
      state
        ..saveMeal(_meal('meal-1'))
        ..saveMeal(_meal('meal-1', servings: 0.5));

      expect(state.meals, hasLength(1));
      expect(state.meals.single.servings, 0.5);
    });
  });
}
