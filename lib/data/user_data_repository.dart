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

  /// Where [uid]'s latest profile, meal and workout snapshots came from
  /// (Step 5.2). Firestore answers from its on-device cache while there is
  /// no connection; this lets Home say that the data may be out of date.
  Stream<SyncStatus> watchSyncStatus(String uid);
}

/// Whether an account's data is served from the device cache and whether
/// some of its changes are still waiting to reach the server.
class SyncStatus {
  const SyncStatus({required this.fromCache, required this.hasPendingWrites});

  /// Data confirmed by the server, nothing waiting to be sent.
  static const synced = SyncStatus(fromCache: false, hasPendingWrites: false);

  /// True while at least one of the account's snapshots came from the cache.
  final bool fromCache;

  /// True while a local change has not been confirmed by the server yet.
  final bool hasPendingWrites;

  @override
  bool operator ==(Object other) =>
      other is SyncStatus &&
      other.fromCache == fromCache &&
      other.hasPendingWrites == hasPendingWrites;

  @override
  int get hashCode => Object.hash(fromCache, hasPendingWrites);

  @override
  String toString() =>
      'SyncStatus(fromCache: $fromCache, hasPendingWrites: $hasPendingWrites)';
}
