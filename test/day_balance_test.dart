import 'package:flutter_test/flutter_test.dart';
import 'package:inout_app/features/home/day_balance.dart';
import 'package:inout_app/shared/calculations.dart';
import 'package:inout_app/shared/models.dart';

final _today = DateTime(2026, 12, 11);
final _yesterday = DateTime(2026, 12, 10);

MealEntry _meal(
  String id, {
  double kcal = 180,
  double servings = 2,
  MealType type = MealType.breakfast,
  DateTime? date,
}) => MealEntry(
  id: id,
  foodName: 'Meal $id',
  kcalPerServing: kcal,
  servings: servings,
  mealType: type,
  date: date ?? DateTime(2026, 12, 11, 8, 30),
);

WorkoutEntry _workout(String id, {double kcal = 100, DateTime? date}) =>
    WorkoutEntry(
      id: id,
      activity: 'Walk $id',
      minutes: 30,
      kcalBurned: kcal,
      date: date ?? DateTime(2026, 12, 11, 18),
    );

DayBalance _balance({
  DateTime? day,
  int goal = 2000,
  List<MealEntry> meals = const [],
  List<WorkoutEntry> workouts = const [],
}) => DayBalance.of(
  day: day ?? _today,
  dailyGoalKcal: goal,
  meals: meals,
  workouts: workouts,
  calculations: const InOutCalculations(),
);

void main() {
  group('D3 day balance from shared data', () {
    test('2000 goal, 360 eaten, 100 burned leaves 1740', () {
      final balance = _balance(
        meals: [_meal('oats')],
        workouts: [_workout('walk')],
      );
      expect(balance.goal, 2000);
      expect(balance.eaten, 360);
      expect(balance.burned, 100);
      expect(balance.remaining, 1740);
      expect(balance.isOverGoal, isFalse);
    });

    test('dropping the serving to one leaves 1920', () {
      final balance = _balance(
        meals: [_meal('oats', servings: 1)],
        workouts: [_workout('walk')],
      );
      expect(balance.eaten, 180);
      expect(balance.remaining, 1920);
    });

    test('yesterday\'s records stay on yesterday', () {
      final meals = [
        _meal('late-dinner', date: DateTime(2026, 12, 10, 23, 45)),
        _meal('oats'),
      ];
      final workouts = [
        _workout('yesterday-run', kcal: 400, date: DateTime(2026, 12, 10, 7)),
        _workout('walk'),
      ];

      final today = _balance(meals: meals, workouts: workouts);
      expect(today.meals.map((meal) => meal.id), ['oats']);
      expect(today.workouts.map((workout) => workout.id), ['walk']);
      expect(today.remaining, 1740);

      final yesterday = _balance(
        day: _yesterday,
        meals: meals,
        workouts: workouts,
      );
      expect(yesterday.meals.map((meal) => meal.id), ['late-dinner']);
      expect(yesterday.eaten, 360);
      expect(yesterday.burned, 400);
      expect(yesterday.remaining, 2040);
    });

    test('an empty day shows the goal as remaining', () {
      final balance = _balance(meals: [_meal('other-day', date: _yesterday)]);
      expect(balance.isEmpty, isTrue);
      expect(balance.eaten, 0);
      expect(balance.burned, 0);
      expect(balance.remaining, 2000);
      expect(balance.progress, 0);
    });

    test('a later goal from the profile changes only the remaining', () {
      final meals = [_meal('oats')];
      final workouts = [_workout('walk')];
      expect(_balance(meals: meals, workouts: workouts).remaining, 1740);
      final edited = _balance(goal: 2500, meals: meals, workouts: workouts);
      expect(edited.eaten, 360);
      expect(edited.remaining, 2240);
    });

    test('over the goal and progress are clamped for the card', () {
      final balance = _balance(
        goal: 1200,
        meals: [_meal('big', kcal: 900, servings: 2)],
      );
      expect(balance.remaining, -600);
      expect(balance.isOverGoal, isTrue);
      expect(balance.progress, 1);
    });

    test('meal groups keep the order the meals were added in', () {
      final balance = _balance(
        meals: [
          _meal('a', type: MealType.lunch),
          _meal('b'),
          _meal('c', type: MealType.lunch),
        ],
      );
      expect(balance.mealsOf(MealType.lunch).map((meal) => meal.id), [
        'a',
        'c',
      ]);
      expect(balance.mealsOf(MealType.breakfast).single.id, 'b');
      expect(balance.mealsOf(MealType.dinner), isEmpty);
    });
  });
}
