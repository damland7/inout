import 'dart:convert';

import '../shared/models.dart';
import '../shared/placeholder_data.dart';
import '../shared/validators.dart';

part 'food_item_codec.dart';
part 'workout_entry_codec.dart';

/// The shared Firestore contract for every signed-in account.
///
/// ```text
/// users/{uid}                  profile document (created by H2 on sign up)
/// users/{uid}/meals/{id}       one document per MealEntry, id == entry.id
/// users/{uid}/workouts/{id}    one document per WorkoutEntry, id == entry.id
/// ```
///
/// Screens never touch these names. They go through `UserDataRepository`
/// and read typed models from the shared state.
abstract final class FirestorePaths {
  static const users = 'users';
  static const meals = 'meals';
  static const workouts = 'workouts';

  static String user(String uid) => '$users/$uid';
  static String mealsOf(String uid) => '${user(uid)}/$meals';
  static String workoutsOf(String uid) => '${user(uid)}/$workouts';
}

/// Fields of `users/{uid}`. Theme and accent are phone settings, so they are
/// not stored on the account.
abstract final class ProfileFields {
  static const name = 'name';
  static const email = 'email';
  static const dailyGoalKcal = 'dailyGoalKcal';

  /// Local calendar day the account was created, as a [dayKey].
  static const createdDay = 'createdDay';
}

/// Fields of `users/{uid}/meals/{id}`.
abstract final class MealFields {
  static const foodName = 'foodName';
  static const kcalPerServing = 'kcalPerServing';
  static const servings = 'servings';

  /// [MealType.name]: breakfast, lunch, dinner or snack.
  static const mealType = 'mealType';

  /// Local calendar day, as a [dayKey].
  static const day = 'day';

  /// Milliseconds since epoch of the first save. Keeps the order entries
  /// were added in. Edits do not change it.
  static const addedAt = 'addedAt';
}

/// Team-wide day format: `yyyy-MM-dd` of the calendar day the device shows.
///
/// A plain string keeps the day the user picked. A Timestamp would store an
/// instant in UTC, and the same entry could move to another day when the
/// phone's time zone changes.
String dayKey(DateTime date) {
  final local = date.isUtc ? date.toLocal() : date;
  String two(int value) => value.toString().padLeft(2, '0');
  return '${local.year.toString().padLeft(4, '0')}-'
      '${two(local.month)}-${two(local.day)}';
}

final _dayKeyPattern = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$');

/// Reads a [dayKey] back as local midnight of that day, or null when [value]
/// is not a valid `yyyy-MM-dd` date.
DateTime? parseDayKey(Object? value) {
  if (value is! String) return null;
  final match = _dayKeyPattern.firstMatch(value);
  if (match == null) return null;
  final year = int.parse(match.group(1)!);
  final month = int.parse(match.group(2)!);
  final day = int.parse(match.group(3)!);
  final date = DateTime(year, month, day);
  // DateTime(2026, 2, 31) rolls over to March; reject such keys.
  if (date.year != year || date.month != month || date.day != day) {
    return null;
  }
  return date;
}

/// What `users/{uid}` holds. [UserProfile] adds the phone's theme and
/// accent on top of this.
class AccountProfile {
  const AccountProfile({
    required this.name,
    required this.email,
    required this.dailyGoalKcal,
    required this.createdAt,
  });

  final String name;
  final String email;
  final int dailyGoalKcal;

  /// Local calendar day.
  final DateTime createdAt;
}

/// Converts typed models to Firestore maps and back.
///
/// Readers return null for a document they cannot read, so one malformed
/// document never breaks the whole list.
abstract final class FirestoreCodec {
  // ------------------------------------------------------------ profile

  static Map<String, Object?> profileToFirestore(AccountProfile profile) => {
    ProfileFields.name: profile.name,
    ProfileFields.email: profile.email,
    ProfileFields.dailyGoalKcal: profile.dailyGoalKcal,
    ProfileFields.createdDay: dayKey(profile.createdAt),
  };

  static Map<String, Object?> profileEdit(String name, int dailyGoalKcal) {
    const validators = InOutValidators();
    if (validators.fullName(name) != null ||
        validators.dailyGoal(dailyGoalKcal.toString()) != null) {
      throw ArgumentError('Invalid profile name or daily goal');
    }
    return {
      ProfileFields.name: name.trim(),
      ProfileFields.dailyGoalKcal: dailyGoalKcal,
    };
  }

  static AccountProfile? profileFromFirestore(
    Map<String, Object?> data, {
    required DateTime fallbackCreatedAt,
  }) {
    final name = data[ProfileFields.name];
    final email = data[ProfileFields.email];
    final goal = data[ProfileFields.dailyGoalKcal];
    if (name is! String || email is! String) return null;
    if (goal != null &&
        (goal is! num ||
            !goal.isFinite ||
            goal < InOutValidators.minGoal ||
            goal > InOutValidators.maxGoal ||
            goal != goal.truncate())) {
      return null;
    }
    return AccountProfile(
      name: name,
      email: email,
      dailyGoalKcal: (goal as num?)?.round() ?? PlaceholderData.defaultGoalKcal,
      createdAt:
          parseDayKey(data[ProfileFields.createdDay]) ?? fallbackCreatedAt,
    );
  }

  // -------------------------------------------------------------- meals

  /// [addedAtMs] is written only when the entry is new, so an edit keeps the
  /// entry's place in the list.
  static Map<String, Object?> mealToFirestore(
    MealEntry entry, {
    int? addedAtMs,
  }) => {
    MealFields.foodName: entry.foodName,
    MealFields.kcalPerServing: entry.kcalPerServing,
    MealFields.servings: entry.servings,
    MealFields.mealType: entry.mealType.name,
    MealFields.day: dayKey(entry.date),
    MealFields.addedAt: ?addedAtMs,
  };

  static MealEntry? mealFromFirestore(String id, Map<String, Object?> data) {
    final foodName = data[MealFields.foodName];
    final kcal = data[MealFields.kcalPerServing];
    final servings = data[MealFields.servings];
    final type = _mealType(data[MealFields.mealType]);
    final day = parseDayKey(data[MealFields.day]);
    if (id.trim().isEmpty || foodName is! String || foodName.trim().isEmpty) {
      return null;
    }
    if (kcal is! num || servings is! num) return null;
    if (!InOutValidators.isValidKcalPerServing(kcal) ||
        !InOutValidators.isValidMealServings(servings)) {
      return null;
    }
    if (type == null || day == null) return null;
    return MealEntry(
      id: id,
      foodName: foodName.trim(),
      kcalPerServing: kcal.toDouble(),
      servings: servings.toDouble(),
      mealType: type,
      date: day,
    );
  }

  /// Decodes `(documentId, data)` pairs, drops unreadable documents and
  /// returns meals in the order they were added.
  static List<MealEntry> mealsFromDocs(
    Iterable<(String, Map<String, Object?>)> docs,
  ) => _decodeSorted(docs, mealFromFirestore, MealFields.addedAt);

  // ----------------------------------------------------------- workouts

  /// See [mealToFirestore] for [addedAtMs].
  static Map<String, Object?> workoutToFirestore(
    WorkoutEntry entry, {
    int? addedAtMs,
  }) => _WorkoutEntryCodec.encode(entry, addedAtMs: addedAtMs);

  static WorkoutEntry? workoutFromFirestore(
    String id,
    Map<String, Object?> data,
  ) => _WorkoutEntryCodec.decode(id, data);

  /// Same as [mealsFromDocs], for workouts.
  static List<WorkoutEntry> workoutsFromDocs(
    Iterable<(String, Map<String, Object?>)> docs,
  ) => _decodeSorted(docs, workoutFromFirestore, WorkoutFields.addedAt);

  static Map<String, Object?> foodToFirestore(FoodItem item) =>
      _FoodItemCodec.encode(item);

  static FoodItem? foodFromFirestore(String id, Map<String, Object?> data) =>
      _FoodItemCodec.decode(id, data);

  /// Returns valid catalog entries in the order supplied by the repository.
  static List<FoodItem> foodsFromDocs(
    Iterable<(String, Map<String, Object?>)> docs,
  ) => [
    for (final (id, data) in docs)
      if (foodFromFirestore(id, data) case final FoodItem item) item,
  ];

  // ------------------------------------------------------------ helpers

  static MealType? _mealType(Object? value) {
    for (final type in MealType.values) {
      if (type.name == value) return type;
    }
    return null;
  }

  static List<T> _decodeSorted<T>(
    Iterable<(String, Map<String, Object?>)> docs,
    T? Function(String id, Map<String, Object?> data) decode,
    String addedAtField,
  ) {
    final rows = <(int, String, T)>[];
    for (final (id, data) in docs) {
      final entry = decode(id, data);
      if (entry == null) continue;
      final addedAt = data[addedAtField];
      final order = addedAt is num && addedAt.isFinite ? addedAt.toInt() : 0;
      rows.add((order, id, entry));
    }
    rows.sort((a, b) {
      final byTime = a.$1.compareTo(b.$1);
      return byTime != 0 ? byTime : a.$2.compareTo(b.$2);
    });
    return [for (final row in rows) row.$3];
  }
}

bool _isDocumentId(String id) =>
    id.trim().isNotEmpty &&
    !id.contains('/') &&
    id != '.' &&
    id != '..' &&
    !(id.length >= 4 && id.startsWith('__') && id.endsWith('__')) &&
    utf8.encode(id).length <= 1500;
