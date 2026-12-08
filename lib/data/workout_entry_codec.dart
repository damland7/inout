part of 'firestore_schema.dart';

/// Fields of `users/{uid}/workouts/{id}`.
abstract final class WorkoutFields {
  static const activity = 'activity';
  static const minutes = 'minutes';
  static const kcalBurned = 'kcalBurned';

  /// Local calendar day, as a [dayKey].
  static const day = 'day';

  /// See [MealFields.addedAt].
  static const addedAt = 'addedAt';
}

abstract final class _WorkoutEntryCodec {
  static const _validators = InOutValidators();

  static Map<String, Object?> encode(WorkoutEntry entry, {int? addedAtMs}) {
    final day = dayKey(entry.date);
    if (!_isValid(entry.id, entry.activity, entry.minutes, entry.kcalBurned) ||
        parseDayKey(day) == null) {
      throw ArgumentError('Invalid workout entry: ${entry.id}');
    }

    return {
      WorkoutFields.activity: entry.activity,
      WorkoutFields.minutes: entry.minutes,
      WorkoutFields.kcalBurned: entry.kcalBurned,
      WorkoutFields.day: day,
      WorkoutFields.addedAt: ?addedAtMs,
    };
  }

  static WorkoutEntry? decode(String id, Map<String, Object?> data) {
    final activity = data[WorkoutFields.activity];
    final minutes = data[WorkoutFields.minutes];
    final kcal = data[WorkoutFields.kcalBurned];
    final day = parseDayKey(data[WorkoutFields.day]);
    if (activity is! String || minutes is! num || kcal is! num || day == null) {
      return null;
    }
    if (!_isValid(id, activity, minutes, kcal)) return null;

    return WorkoutEntry(
      id: id,
      activity: activity,
      minutes: minutes.toInt(),
      kcalBurned: kcal.toDouble(),
      date: day,
    );
  }

  static bool _isValid(String id, String activity, num minutes, num kcal) =>
      _isDocumentId(id) &&
      _validators.activity(activity) == null &&
      minutes >= 1 &&
      minutes <= InOutValidators.maxDurationMinutes &&
      minutes == minutes.toInt() &&
      _validators.caloriesBurned(kcal.toString()) == null;
}
