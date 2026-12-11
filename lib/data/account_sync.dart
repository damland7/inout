import 'dart:async';

import 'package:flutter/foundation.dart';

import '../shared/models.dart';
import 'account_binding.dart';
import 'auth_session.dart';
import 'user_data_repository.dart';

/// Keeps the shared state on the signed-in account's `users/{uid}` data.
///
/// When the uid changes (sign in, sign out, or account A → B) it cancels the
/// previous account's streams, empties the state, and listens to the new
/// account. [isReadyFor] stays false until the new account's profile, meals
/// and workouts have each arrived once, so screens wait for B's data and
/// never show A's.
class AccountSync extends ChangeNotifier implements AccountBackend {
  AccountSync({
    required this._session,
    required this._repository,
    required this._state,
  }) {
    _session.addListener(_onAuthChanged);
    _onAuthChanged();
  }

  final AuthSession _session;
  final UserDataRepository _repository;
  final AccountBoundState _state;

  final List<StreamSubscription<Object?>> _subscriptions = [];
  StreamSubscription<List<WorkoutEntry>>? _workoutSubscription;
  final _workoutCancellations = <String, Future<void>>{};
  String? _uid;
  int _generation = 0;
  int _workoutAttempt = 0;
  bool _profileLoaded = false;
  bool _hasProfile = false;
  bool _mealsLoaded = false;
  bool _workoutsLoaded = false;
  Object? _loadError;
  Object? _workoutReadError;
  bool _retryingWorkouts = false;
  Object? _writeError;
  bool _disposed = false;

  /// uid whose data the state currently holds (or is loading).
  String? get boundUid => _uid;

  /// True once [uid]'s profile, meals and workouts have all arrived.
  bool isReadyFor(String uid) =>
      _uid == uid && _profileLoaded && _mealsLoaded && _workoutsLoaded;

  /// True once [uid]'s data is ready and `users/{uid}` exists. A signed-in
  /// account without it has not finished goal setup (S04) yet.
  bool hasProfileFor(String uid) => isReadyFor(uid) && _hasProfile;

  /// A read stream failed (for example permission denied). The gate shows
  /// an error with a sign-out action instead of waiting forever.
  Object? get loadError => _loadError;

  Object? get workoutReadError => _workoutReadError;

  bool isLoadingWorkoutsFor(String uid) =>
      _uid == uid && _profileLoaded && _mealsLoaded && !_workoutsLoaded;

  /// Last failed meal write or sign-out.
  Object? get writeError => _writeError;

  // -------------------------------------------------------------- reading

  void _onAuthChanged() {
    final next = _session.uid;
    if (next == _uid) return;
    final previous = _uid;
    _cancelSubscriptions();
    _uid = next;
    _profileLoaded = _mealsLoaded = _workoutsLoaded = _hasProfile = false;
    _loadError = null;
    _workoutReadError = null;
    _retryingWorkouts = false;

    if (next == null) {
      if (previous != null) _state.unbindAccount();
    } else {
      _state.bindAccount(next, this);
      _listen(next);
    }
    notifyListeners();
  }

  void _listen(String uid) {
    final generation = _generation;
    bool current() => generation == _generation && uid == _uid;

    void failed(Object error, StackTrace stackTrace) {
      if (!current()) return;
      _loadError = error;
      notifyListeners();
    }

    _subscriptions
      ..add(
        _repository.watchProfile(uid).listen((profile) {
          if (!current()) return;
          _state.applyRemoteProfile(profile);
          final hadProfile = _hasProfile;
          _hasProfile = profile != null;
          if (_profileLoaded && hadProfile == _hasProfile) return;
          _profileLoaded = true;
          notifyListeners();
        }, onError: failed),
      )
      ..add(
        _repository.watchMeals(uid).listen((meals) {
          if (!current()) return;
          _state.applyRemoteMeals(meals);
          if (_mealsLoaded) return;
          _mealsLoaded = true;
          notifyListeners();
        }, onError: failed),
      );
    unawaited(_listenWorkoutsAfterCleanup(uid, _workoutAttempt));
  }

  bool _isCurrentWorkoutAttempt(String uid, int attempt) =>
      !_disposed && _uid == uid && _workoutAttempt == attempt;

  Future<void> _listenWorkoutsAfterCleanup(String uid, int attempt) async {
    final cleanup = _workoutCancellations[uid];
    if (cleanup != null) await cleanup;
    if (_isCurrentWorkoutAttempt(uid, attempt)) {
      _listenWorkouts(uid, attempt);
    }
  }

  void _listenWorkouts(String uid, int attempt) {
    void failed(Object error) {
      if (!_isCurrentWorkoutAttempt(uid, attempt)) return;
      _workoutReadError = error;
      _workoutsLoaded = false;
      notifyListeners();
    }

    try {
      _workoutSubscription = _repository
          .watchWorkouts(uid)
          .listen(
            (workouts) {
              if (!_isCurrentWorkoutAttempt(uid, attempt)) return;
              _state.applyRemoteWorkouts(workouts);
              if (_workoutsLoaded) return;
              _workoutsLoaded = true;
              _workoutReadError = null;
              notifyListeners();
            },
            onError: failed,
            onDone: () {
              if (_workoutReadError == null) {
                failed(StateError('Workout stream closed'));
              }
            },
          );
    } catch (error) {
      failed(error);
    }
  }

  /// Replaces only the failed workout listener. Other account data and
  /// in-flight writes keep their current session.
  Future<void> retryWorkouts() async {
    final uid = _uid;
    if (_disposed ||
        uid == null ||
        _retryingWorkouts ||
        _workoutReadError == null) {
      return;
    }
    final attempt = ++_workoutAttempt;
    _cancelWorkoutSubscription(uid);
    _retryingWorkouts = true;
    _workoutReadError = null;
    notifyListeners();
    try {
      await _listenWorkoutsAfterCleanup(uid, attempt);
    } finally {
      if (_isCurrentWorkoutAttempt(uid, attempt)) {
        _retryingWorkouts = false;
        notifyListeners();
      }
    }
  }

  void _cancelWorkoutSubscription(String uid) {
    final subscription = _workoutSubscription;
    if (subscription == null) return;
    _workoutSubscription = null;
    _workoutCancellations[uid] = Future<void>.sync(subscription.cancel)
        .catchError((Object error) {
          debugPrint('Could not clean up the workout listener: $error');
        })
        .whenComplete(() {
          _workoutCancellations.remove(uid);
        });
  }

  void _cancelSubscriptions() {
    // Bumping the generation drops any event already queued for the old uid.
    _generation++;
    _workoutAttempt++;
    if (_uid case final uid?) _cancelWorkoutSubscription(uid);
    for (final subscription in _subscriptions) {
      subscription.cancel();
    }
    _subscriptions.clear();
  }

  // -------------------------------------------------------------- writing

  @override
  Future<void> saveMeal(MealEntry entry, {required bool isNew}) =>
      _writeMeal((uid) => _repository.saveMeal(uid, entry, isNew: isNew));

  @override
  Future<void> updateProfile({
    required String name,
    required int dailyGoalKcal,
  }) => _writeForCurrentSession(
    (uid) => _repository.updateProfile(
      uid,
      name: name,
      dailyGoalKcal: dailyGoalKcal,
    ),
  );

  @override
  Future<void> saveWorkout(WorkoutEntry entry, {required bool isNew}) =>
      _writeForCurrentSession(
        (uid) => _repository.saveWorkout(uid, entry, isNew: isNew),
      );

  @override
  Future<void> deleteMeal(String id) =>
      _writeMeal((uid) => _repository.deleteMeal(uid, id));

  @override
  Future<void> deleteWorkout(String id) =>
      _writeForCurrentSession((uid) => _repository.deleteWorkout(uid, id));

  @override
  void signOut() => unawaited(_run(_session.signOut));

  Future<void> _writeForCurrentSession(
    Future<void> Function(String uid) operation,
  ) async {
    final uid = _uid;
    final generation = _generation;
    if (uid == null || _disposed) {
      throw StateError('No signed-in account for account write');
    }
    await operation(uid);
    if (generation != _generation) {
      throw StateError('The account session has ended');
    }
  }

  Future<void> _writeMeal(Future<void> Function(String uid) operation) async {
    final uid = _uid;
    if (uid == null) throw StateError('No signed-in account for meal write');
    try {
      await operation(uid);
      if (_disposed || uid != _uid) return;
      if (_writeError != null) {
        _writeError = null;
        notifyListeners();
      }
    } catch (error) {
      if (!_disposed && uid == _uid) {
        _writeError = error;
        notifyListeners();
      }
      rethrow;
    }
  }

  Future<void> _run(Future<void> Function() operation) async {
    try {
      await operation();
    } catch (error) {
      if (_disposed) return;
      _writeError = error;
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _session.removeListener(_onAuthChanged);
    _cancelSubscriptions();
    super.dispose();
  }
}
