import 'package:flutter_test/flutter_test.dart';
import 'package:inout_app/data/firestore_schema.dart';
import 'package:inout_app/shared/models.dart';

void main() {
  group('Firestore paths', () {
    test('users/{uid} with meals and workouts subcollections', () {
      expect(FirestorePaths.user('u1'), 'users/u1');
      expect(FirestorePaths.mealsOf('u1'), 'users/u1/meals');
      expect(FirestorePaths.workoutsOf('u1'), 'users/u1/workouts');
    });
  });

  group('day key keeps the local calendar day', () {
    test('formats yyyy-MM-dd from the local date, ignoring the time', () {
      expect(dayKey(DateTime(2026, 3, 5)), '2026-03-05');
      expect(dayKey(DateTime(2026, 3, 5, 23, 59, 59)), '2026-03-05');
      expect(dayKey(DateTime(2026, 12, 8, 0, 0, 1)), '2026-12-08');
    });

    test('a UTC instant is stored as the day the device shows', () {
      final instant = DateTime.utc(2026, 12, 8, 23, 30);
      final local = instant.toLocal();
      expect(
        dayKey(instant),
        dayKey(DateTime(local.year, local.month, local.day)),
      );
    });

    test('parses back to local midnight and rejects bad keys', () {
      final day = parseDayKey('2026-12-08');
      expect(day, DateTime(2026, 12, 8));
      expect(day!.isUtc, isFalse);
      expect(parseDayKey(dayKey(DateTime(2027, 1, 1, 22))), DateTime(2027));
      expect(parseDayKey('2026-02-31'), isNull);
      expect(parseDayKey('8/12/2026'), isNull);
      expect(parseDayKey('2026-12-8'), isNull);
      expect(parseDayKey(20261208), isNull);
      expect(parseDayKey(null), isNull);
    });
  });

  group('meal and workout documents', () {
    final meal = MealEntry(
      id: 'meal-1',
      foodName: 'Oatmeal',
      kcalPerServing: 150.5,
      servings: 1.5,
      mealType: MealType.breakfast,
      date: DateTime(2026, 12, 8, 21, 15),
    );

    test('a meal round-trips with its day and type', () {
      final data = FirestoreCodec.mealToFirestore(meal, addedAtMs: 42);
      expect(data, {
        MealFields.foodName: 'Oatmeal',
        MealFields.kcalPerServing: 150.5,
        MealFields.servings: 1.5,
        MealFields.mealType: 'breakfast',
        MealFields.day: '2026-12-08',
        MealFields.addedAt: 42,
      });
      final back = FirestoreCodec.mealFromFirestore('meal-1', data)!;
      expect(back.id, 'meal-1');
      expect(back.foodName, 'Oatmeal');
      expect(back.kcalPerServing, 150.5);
      expect(back.servings, 1.5);
      expect(back.mealType, MealType.breakfast);
      expect(back.date, DateTime(2026, 12, 8));
    });

    test('an edit does not overwrite addedAt', () {
      final data = FirestoreCodec.mealToFirestore(meal);
      expect(data.containsKey(MealFields.addedAt), isFalse);
    });

    test('a workout round-trips; whole numbers from Firestore are fine', () {
      final entry = WorkoutEntry(
        id: 'workout-1',
        activity: 'Running',
        minutes: 30,
        kcalBurned: 300,
        date: DateTime(2026, 12, 7),
      );
      final data = FirestoreCodec.workoutToFirestore(entry, addedAtMs: 7);
      expect(data[WorkoutFields.day], '2026-12-07');

      final back = FirestoreCodec.workoutFromFirestore('workout-1', {
        ...data,
        WorkoutFields.kcalBurned: 300, // int, as the console would store it
      })!;
      expect(back.activity, 'Running');
      expect(back.minutes, 30);
      expect(back.kcalBurned, 300.0);
      expect(back.date, DateTime(2026, 12, 7));
    });

    test('unreadable documents are skipped, the rest keep their order', () {
      Map<String, Object?> doc(String food, int? addedAt) => {
        ...FirestoreCodec.mealToFirestore(meal, addedAtMs: addedAt),
        MealFields.foodName: food,
      };
      final meals = FirestoreCodec.mealsFromDocs([
        ('c', doc('Third', 30)),
        ('a', doc('First', 10)),
        ('bad-type', {...doc('Broken', 5), MealFields.mealType: 'brunch'}),
        ('bad-day', {...doc('Broken', 5), MealFields.day: '08.12.2026'}),
        ('bad-kcal', {...doc('Broken', 5), MealFields.kcalPerServing: '150'}),
        ('b', doc('Second', 20)),
        ('legacy', doc('No addedAt', null)),
      ]);
      expect(meals.map((m) => m.foodName), [
        'No addedAt',
        'First',
        'Second',
        'Third',
      ]);
    });
  });

  group('profile document (written by H2)', () {
    final fallback = DateTime(2026, 12, 8);

    test('round-trips name, email, goal and created day', () {
      final profile = AccountProfile(
        name: 'Ayse',
        email: 'ayse@example.com',
        dailyGoalKcal: 2200,
        createdAt: DateTime(2026, 11, 30),
      );
      final data = FirestoreCodec.profileToFirestore(profile);
      expect(data, {
        ProfileFields.name: 'Ayse',
        ProfileFields.email: 'ayse@example.com',
        ProfileFields.dailyGoalKcal: 2200,
        ProfileFields.createdDay: '2026-11-30',
      });
      final back = FirestoreCodec.profileFromFirestore(
        data,
        fallbackCreatedAt: fallback,
      )!;
      expect(back.name, 'Ayse');
      expect(back.email, 'ayse@example.com');
      expect(back.dailyGoalKcal, 2200);
      expect(back.createdAt, DateTime(2026, 11, 30));
    });

    test('missing goal and day fall back; missing name is unreadable', () {
      final back = FirestoreCodec.profileFromFirestore({
        ProfileFields.name: 'Ayse',
        ProfileFields.email: 'ayse@example.com',
      }, fallbackCreatedAt: fallback)!;
      expect(back.dailyGoalKcal, 2000);
      expect(back.createdAt, fallback);
      expect(
        FirestoreCodec.profileFromFirestore({
          ProfileFields.email: 'x@example.com',
        }, fallbackCreatedAt: fallback),
        isNull,
      );
    });
  });
}
