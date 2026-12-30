import 'dart:async';

import 'package:inout_app/data/auth_gateway.dart';
import 'package:inout_app/data/firestore_schema.dart';
import 'package:inout_app/data/user_data_repository.dart';
import 'package:inout_app/shared/formatters.dart';
import 'package:inout_app/shared/models.dart';

/// Controlled auth session: the test decides when the backend reports a uid.
///
/// Accounts live in memory. [failNext] makes the next request fail with a
/// reason; [hold] keeps requests pending until the test completes it.
class FakeAuthGateway implements AuthGateway {
  final _uids = StreamController<String?>.broadcast();
  final _accounts = <String, ({String uid, String password, String name})>{};
  AuthUser? _current;
  int signOutCalls = 0;
  int signInCalls = 0;
  final resetEmails = <String>[];
  AuthFailureReason? failNext;
  Completer<void>? hold;

  /// Reports [uid] as the signed-in user (null: signed out), as Firebase does
  /// on start and after every change.
  void emit(String? uid) {
    _current = uid == null ? null : _userFor(uid);
    _uids.add(uid);
  }

  void addAccount({
    required String uid,
    required String email,
    required String password,
    String name = '',
  }) => _accounts[email] = (uid: uid, password: password, name: name);

  AuthUser _userFor(String uid) {
    for (final MapEntry(key: email, value: account) in _accounts.entries) {
      if (account.uid == uid) {
        return AuthUser(uid: uid, email: email, displayName: account.name);
      }
    }
    return AuthUser(uid: uid, email: '$uid@example.com');
  }

  Future<void> _request() async {
    final pending = hold;
    if (pending != null) await pending.future;
    final reason = failNext;
    failNext = null;
    if (reason != null) throw AuthFailure(reason);
  }

  @override
  Stream<String?> uidChanges() => _uids.stream;

  @override
  AuthUser? get currentUser => _current;

  @override
  Future<void> signIn({required String email, required String password}) async {
    signInCalls++;
    await _request();
    final account = _accounts[email];
    if (account == null || account.password != password) {
      throw const AuthFailure(AuthFailureReason.wrongCredentials);
    }
    emit(account.uid);
  }

  @override
  Future<AuthUser> signUp({
    required String name,
    required String email,
    required String password,
  }) async {
    await _request();
    if (_accounts.containsKey(email)) {
      throw const AuthFailure(AuthFailureReason.emailInUse);
    }
    if (password.length < 6) {
      throw const AuthFailure(AuthFailureReason.weakPassword);
    }
    final uid = 'uid-${_accounts.length + 1}';
    addAccount(uid: uid, email: email, password: password, name: name);
    emit(uid);
    return _current!;
  }

  @override
  Future<void> sendPasswordReset(String email) async {
    await _request();
    resetEmails.add(email);
  }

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
  final _syncStatus = <String, StreamController<SyncStatus>>{};

  /// Every write, as `"<op> <uid> <id> <new|edit>"`.
  final writes = <String>[];

  /// Persisted meal documents per account. Writes update this before emitting
  /// the next snapshot, like Firestore's local/remote snapshot stream.
  final meals = <String, List<MealEntry>>{};
  Object? failNextMealWrite;
  Completer<void>? holdMealWrite;
  int mealWriteAttempts = 0;

  final workouts = <String, List<WorkoutEntry>>{};
  Object? failNextWorkoutWrite;
  Completer<void>? holdWorkoutWrite;
  int workoutWriteAttempts = 0;

  /// `users/{uid}` documents, as Firestore would keep them.
  final profiles = <String, AccountProfile>{};

  StreamController<T> _of<T>(
    Map<String, StreamController<T>> map,
    String uid,
  ) => map.putIfAbsent(uid, StreamController<T>.broadcast);

  /// True while anything listens to [uid]'s documents.
  bool isListening(String uid) =>
      (_profiles[uid]?.hasListener ?? false) ||
      (_meals[uid]?.hasListener ?? false) ||
      (_workouts[uid]?.hasListener ?? false) ||
      (_syncStatus[uid]?.hasListener ?? false);

  void emitProfile(String uid, AccountProfile? profile) {
    if (profile != null) profiles[uid] = profile;
    _of(_profiles, uid).add(profile);
  }

  void emitMeals(String uid, List<MealEntry> entries) {
    meals[uid] = List.of(entries);
    _of(_meals, uid).add(List.unmodifiable(entries));
  }

  void emitWorkouts(String uid, List<WorkoutEntry> entries) {
    workouts[uid] = List.of(entries);
    _of(_workouts, uid).add(List.unmodifiable(entries));
  }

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

  /// Reports where [uid]'s snapshots come from, like Firestore's metadata
  /// with `includeMetadataChanges: true` (Step 5.2).
  void emitSyncStatus(
    String uid, {
    required bool fromCache,
    bool hasPendingWrites = false,
  }) => _of(_syncStatus, uid).add(
    SyncStatus(fromCache: fromCache, hasPendingWrites: hasPendingWrites),
  );

  void failMeals(String uid, Object error) => _of(_meals, uid).addError(error);

  void failWorkouts(String uid, Object error) =>
      _of(_workouts, uid).addError(error);

  @override
  Stream<AccountProfile?> watchProfile(String uid) =>
      _of(_profiles, uid).stream;

  /// Like B1's transaction: an existing document is never overwritten. The
  /// new document reaches listeners like a Firestore snapshot.
  @override
  Future<void> createProfileIfAbsent(String uid, AccountProfile profile) async {
    writes.add('createProfile $uid');
    if (profiles.containsKey(uid)) return;
    emitProfile(uid, profile);
  }

  @override
  Future<void> updateProfile(
    String uid, {
    required String name,
    required int dailyGoalKcal,
  }) async => writes.add('updateProfile $uid');

  @override
  Stream<List<MealEntry>> watchMeals(String uid) => _watch(_meals, uid);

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
      _watch(_workouts, uid);

  @override
  Stream<SyncStatus> watchSyncStatus(String uid) => _watch(_syncStatus, uid);

  /// A listener on [uid]'s documents whose `cancel()` completes in the
  /// listener's zone. A broadcast controller's own `cancel()` future belongs
  /// to the root zone, so a retry that awaits it would never resume inside a
  /// widget test's fake clock.
  Stream<T> _watch<T>(Map<String, StreamController<T>> map, String uid) =>
      Stream<T>.multi((listener) {
        final source = _of(map, uid).stream.listen(
          listener.addSync,
          onError: listener.addErrorSync,
          onDone: listener.closeSync,
        );
        listener.onCancel = () {
          source.cancel();
          return Future<void>.value();
        };
      }, isBroadcast: true);

  @override
  Future<void> saveMeal(
    String uid,
    MealEntry entry, {
    required bool isNew,
  }) async {
    await _beforeMealWrite();
    writes.add('saveMeal $uid ${entry.id} ${isNew ? 'new' : 'edit'}');
    final next = List<MealEntry>.of(meals[uid] ?? const []);
    final index = next.indexWhere((meal) => meal.id == entry.id);
    if (index == -1) {
      next.add(entry);
    } else {
      next[index] = entry;
    }
    emitMeals(uid, next);
  }

  @override
  Future<void> saveWorkout(
    String uid,
    WorkoutEntry entry, {
    required bool isNew,
  }) async {
    await _beforeWorkoutWrite();
    writes.add('saveWorkout $uid ${entry.id} ${isNew ? 'new' : 'edit'}');
    final next = List<WorkoutEntry>.of(workouts[uid] ?? const []);
    final index = next.indexWhere((workout) => workout.id == entry.id);
    if (index == -1) {
      next.add(entry);
    } else {
      next[index] = entry;
    }
    emitWorkouts(uid, next);
  }

  @override
  Future<void> deleteMeal(String uid, String id) async {
    await _beforeMealWrite();
    writes.add('deleteMeal $uid $id');
    emitMeals(
      uid,
      List<MealEntry>.of(meals[uid] ?? const [])
        ..removeWhere((meal) => meal.id == id),
    );
  }

  @override
  Future<void> deleteWorkout(String uid, String id) async {
    await _beforeWorkoutWrite();
    writes.add('deleteWorkout $uid $id');
    emitWorkouts(
      uid,
      List<WorkoutEntry>.of(workouts[uid] ?? const [])
        ..removeWhere((workout) => workout.id == id),
    );
  }

  Future<void> _beforeWorkoutWrite() async {
    workoutWriteAttempts++;
    final error = failNextWorkoutWrite;
    failNextWorkoutWrite = null;
    final pending = holdWorkoutWrite;
    if (pending != null) await pending.future;
    if (error != null) throw error;
  }

  Future<void> _beforeMealWrite() async {
    mealWriteAttempts++;
    final pending = holdMealWrite;
    if (pending != null) await pending.future;
    final error = failNextMealWrite;
    failNextMealWrite = null;
    if (error != null) throw error;
  }
}
