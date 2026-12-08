import '../shared/models.dart';
import 'firestore_schema.dart';

/// Where the shared state sends a change while a backend account is bound.
///
/// Calls are fire-and-forget: the state updates the screen at once, and the
/// next snapshot from the backend confirms (or reverts) the change.
abstract interface class AccountBackend {
  void saveMeal(MealEntry entry, {required bool isNew});
  void saveWorkout(WorkoutEntry entry, {required bool isNew});
  void deleteMeal(String id);
  void deleteWorkout(String id);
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
