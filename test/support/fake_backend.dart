import 'dart:async';

import 'package:inout_app/data/auth_gateway.dart';
import 'package:inout_app/data/firestore_schema.dart';
import 'package:inout_app/data/user_data_repository.dart';
import 'package:inout_app/shared/formatters.dart';
import 'package:inout_app/shared/models.dart';

/// Controlled auth session: the test decides when the backend reports a uid.
class FakeAuthGateway implements AuthGateway {
  final _uids = StreamController<String?>.broadcast();
  int signOutCalls = 0;

  void emit(String? uid) => _uids.add(uid);

  @override
  Stream<String?> uidChanges() => _uids.stream;

  @override
  Future<void> signOut() async {
    signOutCalls++;
    emit(null);
  }
}

/// In-memory `users/{uid}` with one stream per account, so a test can see
/// which account is still being listened to and push data per account.
class FakeUserData implements UserDataRepository {
  final _profiles = <String, StreamController<AccountProfile?>>{};
  final _meals = <String, StreamController<List<MealEntry>>>{};
  final _workouts = <String, StreamController<List<WorkoutEntry>>>{};

  /// Every write, as `"<op> <uid> <id> <new|edit>"`.
  final writes = <String>[];

  StreamController<T> _of<T>(
    Map<String, StreamController<T>> map,
    String uid,
  ) => map.putIfAbsent(uid, StreamController<T>.broadcast);

  /// True while anything listens to [uid]'s documents.
  bool isListening(String uid) =>
      (_profiles[uid]?.hasListener ?? false) ||
      (_meals[uid]?.hasListener ?? false) ||
      (_workouts[uid]?.hasListener ?? false);

  void emitProfile(String uid, AccountProfile? profile) =>
      _of(_profiles, uid).add(profile);

  void emitMeals(String uid, List<MealEntry> meals) =>
      _of(_meals, uid).add(meals);

  void emitWorkouts(String uid, List<WorkoutEntry> workouts) =>
      _of(_workouts, uid).add(workouts);

  void emitAll(
    String uid, {
    AccountProfile? profile,
    List<MealEntry> meals = const [],
    List<WorkoutEntry> workouts = const [],
  }) {
    emitProfile(uid, profile);
    emitMeals(uid, meals);
    emitWorkouts(uid, workouts);
  }

  void failMeals(String uid, Object error) => _of(_meals, uid).addError(error);

  @override
  Stream<AccountProfile?> watchProfile(String uid) =>
      _of(_profiles, uid).stream;

  @override
  Stream<List<MealEntry>> watchMeals(String uid) => _of(_meals, uid).stream;

  @override
  Stream<List<MealEntry>> watchMealsForDay(String uid, DateTime day) {
    final selectedDay = calendarDate(day);
    return watchMeals(uid).map(
      (meals) => List.unmodifiable(
        meals.where((meal) => calendarDate(meal.date) == selectedDay),
      ),
    );
  }

  @override
  Stream<List<WorkoutEntry>> watchWorkouts(String uid) =>
      _of(_workouts, uid).stream;

  @override
  Future<void> saveMeal(
    String uid,
    MealEntry entry, {
    required bool isNew,
  }) async => writes.add('saveMeal $uid ${entry.id} ${isNew ? 'new' : 'edit'}');

  @override
  Future<void> saveWorkout(
    String uid,
    WorkoutEntry entry, {
    required bool isNew,
  }) async =>
      writes.add('saveWorkout $uid ${entry.id} ${isNew ? 'new' : 'edit'}');

  @override
  Future<void> deleteMeal(String uid, String id) async =>
      writes.add('deleteMeal $uid $id');

  @override
  Future<void> deleteWorkout(String uid, String id) async =>
      writes.add('deleteWorkout $uid $id');
}
