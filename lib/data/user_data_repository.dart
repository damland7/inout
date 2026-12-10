import '../shared/models.dart';
import 'firestore_schema.dart';

/// Reads and writes one account's data under `users/{uid}`.
///
/// Every method takes the uid explicitly, so a call made for account A can
/// never land in account B after a switch.
abstract interface class UserDataRepository {
  /// `users/{uid}`; null while the profile document does not exist yet.
  Stream<AccountProfile?> watchProfile(String uid);

  /// H2: initialize a missing profile; retries preserve the existing document.
  Future<void> createProfileIfAbsent(String uid, AccountProfile profile);

  /// B2: edit an existing document. Fails when the profile is missing.
  Future<void> updateProfile(
    String uid, {
    required String name,
    required int dailyGoalKcal,
  });

  /// `users/{uid}/meals`, in the order the meals were added.
  Stream<List<MealEntry>> watchMeals(String uid);

  /// Only meals whose serialized local calendar day equals [day]. This is
  /// the user-and-day query contract shared by Home and future history/data
  /// consumers; invalid documents are omitted by the repository codec.
  Stream<List<MealEntry>> watchMealsForDay(String uid, DateTime day);

  /// `users/{uid}/workouts`, in the order the workouts were added.
  Stream<List<WorkoutEntry>> watchWorkouts(String uid);

  /// Creates or replaces `users/{uid}/meals/{entry.id}`. [isNew] stamps
  /// `addedAt`; an edit keeps the original one.
  Future<void> saveMeal(String uid, MealEntry entry, {required bool isNew});

  Future<void> saveWorkout(
    String uid,
    WorkoutEntry entry, {
    required bool isNew,
  });

  Future<void> deleteMeal(String uid, String id);

  Future<void> deleteWorkout(String uid, String id);
}
