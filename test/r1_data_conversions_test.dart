import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inout_app/data/firestore_schema.dart';
import 'package:inout_app/data/firestore_user_data_repository.dart';
import 'package:inout_app/data/food_catalog_repository.dart';
import 'package:inout_app/shared/models.dart';

void main() {
  group('WorkoutEntry Firestore conversion', () {
    const data = {
      WorkoutFields.activity: 'Walking',
      WorkoutFields.minutes: 30,
      WorkoutFields.kcalBurned: 125.75,
      WorkoutFields.day: '2020-02-29',
    };

    test('keeps decimal calories and the historical local day', () {
      final entry = FirestoreCodec.workoutFromFirestore('workout-1', data)!;
      expect(entry.kcalBurned, 125.75);
      expect(entry.date, DateTime(2020, 2, 29));
      expect(FirestoreCodec.workoutToFirestore(entry), data);
      expect(FirestoreCodec.workoutToFirestore(entry, addedAtMs: 42), {
        ...data,
        WorkoutFields.addedAt: 42,
      });
    });

    test('accepts whole minutes stored as a double and integer calories', () {
      final entry = FirestoreCodec.workoutFromFirestore('workout-1', {
        ...data,
        WorkoutFields.minutes: 30.0,
        WorkoutFields.kcalBurned: 125,
      })!;
      expect(entry.minutes, 30);
      expect(entry.kcalBurned, 125.0);
    });

    test('rejects invalid durations without rounding or throwing', () {
      for (final minutes in [
        -1,
        0,
        1.5,
        601,
        double.nan,
        double.infinity,
        '30',
      ]) {
        expect(
          FirestoreCodec.workoutFromFirestore('workout-1', {
            ...data,
            WorkoutFields.minutes: minutes,
          }),
          isNull,
          reason: 'Duration: $minutes',
        );
      }

      final invalid = WorkoutEntry(
        id: 'workout-1',
        activity: 'Walking',
        minutes: 0,
        kcalBurned: 125,
        date: DateTime(2020, 2, 29),
      );
      expect(
        () => FirestoreCodec.workoutToFirestore(invalid),
        throwsArgumentError,
      );
    });

    test('rejects invalid IDs, activities, calories and dates', () {
      for (final id in ['', ' ', 'workouts/1', '..']) {
        expect(FirestoreCodec.workoutFromFirestore(id, data), isNull);
      }
      for (final fields in [
        {WorkoutFields.activity: ' '},
        {WorkoutFields.kcalBurned: double.infinity},
        {WorkoutFields.kcalBurned: 0},
        {WorkoutFields.kcalBurned: 3000.5},
        {WorkoutFields.day: '2021-02-29'},
        {WorkoutFields.day: '29/02/2020'},
      ]) {
        expect(
          FirestoreCodec.workoutFromFirestore('workout-1', {
            ...data,
            ...fields,
          }),
          isNull,
        );
      }
    });

    test('invalid workout saves fail through the repository future', () async {
      final repository = FirestoreUserDataRepository(_UnusedFirestore());
      final entry = WorkoutEntry(
        id: 'workouts/1',
        activity: 'Walking',
        minutes: 30,
        kcalBurned: 125.75,
        date: DateTime(2020, 2, 29),
      );
      final result = repository.saveWorkout('user-1', entry, isNew: true);
      await expectLater(result, throwsArgumentError);
    });

    test('keeps valid legacy documents and skips invalid workouts', () {
      final entries = FirestoreCodec.workoutsFromDocs([
        ('newer', {...data, WorkoutFields.addedAt: 42}),
        ('bad', {...data, WorkoutFields.minutes: 0}),
        ('invalid-order', {...data, WorkoutFields.addedAt: double.nan}),
        ('legacy', data),
      ]);
      expect(entries.map((entry) => entry.id), [
        'invalid-order',
        'legacy',
        'newer',
      ]);
    });
  });

  group('FoodItem Firestore conversion', () {
    const data = {
      FoodFields.name: 'Yogurt',
      FoodFields.servingLabel: '100 g',
      FoodFields.kcalPerServing: 64.25,
    };

    test('reads absent and null images as an empty URL', () {
      for (final fields in [
        data,
        {...data, FoodFields.imageUrl: null},
      ]) {
        final item = FirestoreCodec.foodFromFirestore('yogurt', fields)!;
        expect(item.imageUrl, isEmpty);
        expect(item.id, 'yogurt');
        expect(item.servingLabel, '100 g');
        expect(item.kcalPerServing, 64.25);
      }
    });

    test('round-trips the catalog fields and reads integer calories', () {
      const image = 'https://example.com/yogurt.png';
      final item = FirestoreCodec.foodFromFirestore('yogurt', {
        ...data,
        FoodFields.imageUrl: image,
      })!;
      expect(FirestoreCodec.foodToFirestore(item), {
        ...data,
        FoodFields.imageUrl: image,
      });
      expect(
        FirestoreCodec.foodFromFirestore('yogurt', {
          ...data,
          FoodFields.kcalPerServing: 64,
        })!.kcalPerServing,
        64.0,
      );
    });

    test('rejects invalid food IDs, serving labels and calories', () {
      expect(FirestoreCodec.foodFromFirestore('food/yogurt', data), isNull);
      for (final fields in [
        {FoodFields.name: ''},
        {FoodFields.servingLabel: ' '},
        {FoodFields.servingLabel: null},
        {FoodFields.kcalPerServing: -1},
        {FoodFields.kcalPerServing: double.nan},
        {FoodFields.imageUrl: 42},
      ]) {
        expect(
          FirestoreCodec.foodFromFirestore('yogurt', {...data, ...fields}),
          isNull,
        );
      }
      const invalid = FoodItem(
        id: 'yogurt',
        name: 'Yogurt',
        servingLabel: '',
        kcalPerServing: 64.25,
        imageUrl: '',
      );
      expect(
        () => FirestoreCodec.foodToFirestore(invalid),
        throwsArgumentError,
      );
    });

    test('empty and entirely invalid catalogs return an empty list', () async {
      final FoodCatalogRepository empty = _DocumentCatalog(const []);
      expect(await empty.fetchFoods(), isEmpty);

      final FoodCatalogRepository invalid = _DocumentCatalog([
        ('yogurt', {...data, FoodFields.servingLabel: ''}),
      ]);
      expect(await invalid.fetchFoods(), isEmpty);
    });

    test(
      'filters invalid catalog documents and preserves input order',
      () async {
        final FoodCatalogRepository catalog = _DocumentCatalog([
          ('yogurt', data),
          ('invalid', {...data, FoodFields.servingLabel: ''}),
          ('apple', {...data, FoodFields.name: 'Apple'}),
        ]);
        expect((await catalog.fetchFoods()).map((item) => item.id), [
          'yogurt',
          'apple',
        ]);
      },
    );
  });
}

class _UnusedFirestore implements FirebaseFirestore {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw StateError('Unexpected Firestore call: ${invocation.memberName}');
}

class _DocumentCatalog implements FoodCatalogRepository {
  const _DocumentCatalog(this.documents);

  final List<(String, Map<String, Object?>)> documents;

  @override
  Future<List<FoodItem>> fetchFoods() async =>
      FirestoreCodec.foodsFromDocs(documents);
}
