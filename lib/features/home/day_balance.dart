import '../../shared/contracts.dart';
import '../../shared/formatters.dart';
import '../../shared/models.dart';

/// S05's numbers for one local calendar day, built only from shared data:
///
///     remaining = goal − eaten + burned
///
/// [DayBalance.of] keeps the entries whose local calendar day equals [day],
/// so yesterday's records never move into today, and computes the totals
/// with the shared [AppCalculations] (the same service History uses).
class DayBalance {
  const DayBalance._({
    required this.day,
    required this.goal,
    required this.eaten,
    required this.burned,
    required this.remaining,
    required this.meals,
    required this.workouts,
  });

  factory DayBalance.of({
    required DateTime day,
    required int dailyGoalKcal,
    required Iterable<MealEntry> meals,
    required Iterable<WorkoutEntry> workouts,
    required AppCalculations calculations,
  }) {
    final date = calendarDate(day);
    final dayMeals = List<MealEntry>.unmodifiable(
      meals.where((meal) => calendarDate(meal.date) == date),
    );
    final dayWorkouts = List<WorkoutEntry>.unmodifiable(
      workouts.where((workout) => calendarDate(workout.date) == date),
    );
    final goal = dailyGoalKcal.toDouble();
    final eaten = calculations.eatenOn(date, dayMeals);
    final burned = calculations.burnedOn(date, dayWorkouts);
    return DayBalance._(
      day: date,
      goal: goal,
      eaten: eaten,
      burned: burned,
      remaining: calculations.remaining(
        goal: goal,
        eaten: eaten,
        burned: burned,
      ),
      meals: dayMeals,
      workouts: dayWorkouts,
    );
  }

  /// The day Home shows: the selected date, the profile's daily goal (B2)
  /// and the signed-in account's meals and workouts.
  factory DayBalance.selected(AppServices services) {
    final state = services.state;
    return DayBalance.of(
      day: state.selectedDate,
      dailyGoalKcal: state.profile.dailyGoalKcal,
      meals: state.meals,
      workouts: state.workouts,
      calculations: services.calculations,
    );
  }

  /// Local midnight of the day.
  final DateTime day;
  final double goal;
  final double eaten;
  final double burned;
  final double remaining;

  /// The day's meals and workouts, in the order they were added.
  final List<MealEntry> meals;
  final List<WorkoutEntry> workouts;

  bool get isEmpty => meals.isEmpty && workouts.isEmpty;

  bool get isOverGoal => remaining < 0;

  /// Eaten share of the goal for the progress bar, clamped to 0..1.
  double get progress => goal <= 0 ? 0 : (eaten / goal).clamp(0.0, 1.0);

  List<MealEntry> mealsOf(MealType type) => [
    for (final meal in meals)
      if (meal.mealType == type) meal,
  ];
}
