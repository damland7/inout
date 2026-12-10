import '../shared/models.dart';
import 'firestore_schema.dart';

/// Where the shared state sends a change while a backend account is bound.
///
/// Entry writes complete after Firestore accepts the change.
abstract interface class AccountBackend {
  Future<void> updateProfile({
    required String name,
    required int dailyGoalKcal,
  });
  Future<void> saveMeal(MealEntry entry, {required bool isNew});
  Future<void> saveWorkout(WorkoutEntry entry, {required bool isNew});
  Future<void> deleteMeal(String id);
  Future<void> deleteWorkout(String id);
  void signOut();
}

/// What `AccountSync` needs from the shared state. `InOutState` implements
/// it, so screens keep reading the same typed state they read today.
abstract interface class AccountBoundState {
  /// Starts an empty session for [uid]. Nothing of the previous account
  /// stays visible.
  void bindAccount(String uid, AccountBackend backend);

  void applyRemoteProfile(AccountProfile? profile);
  void applyRemoteMeals(List<MealEntry> meals);
  void applyRemoteWorkouts(List<WorkoutEntry> workouts);

  /// Clears the account after the backend signed out.
  void unbindAccount();
}
