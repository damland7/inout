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
///
/// Once meals or workouts have arrived, a later read error no longer closes
/// Home: it is reported through [mealReadError] / [workoutReadError] and
/// fixed in place with [retryMeals] / [retryWorkouts] (D3).
///
/// Step 5.2: Firestore keeps an on-device cache. [isShowingCachedData] tells
/// Home that the data on screen came from that cache (no connection), and a
/// save that the server has not confirmed within [writeConfirmTimeout] stops
/// waiting: the change is already on the device and Firestore sends it when
/// the connection is back.
class AccountSync extends ChangeNotifier implements AccountBackend {
  AccountSync({
    required this._session,
    required this._repository,
    required this._state,
    DateTime Function()? clock,
    this.writeConfirmTimeout = const Duration(seconds: 5),
  }) : _clock = clock ?? DateTime.now {
    _session.addListener(_onAuthChanged);
    _onAuthChanged();
  }

  final AuthSession _session;
  final UserDataRepository _repository;
  final AccountBoundState _state;
  final DateTime Function() _clock;

  /// How long a save waits for the server before the form may close. The
  /// change stays queued on the device and is sent later.
  final Duration writeConfirmTimeout;

  final List<StreamSubscription<Object?>> _subscriptions = [];
  StreamSubscription<List<MealEntry>>? _mealSubscription;
  StreamSubscription<List<WorkoutEntry>>? _workoutSubscription;
  final _workoutCancellations = <String, Future<void>>{};
  String? _uid;
  int _generation = 0;
  int _mealAttempt = 0;
  int _workoutAttempt = 0;
  bool _profileLoaded = false;
  bool _hasProfile = false;
  bool _mealsLoaded = false;
  bool _workoutsLoaded = false;

  /// Workouts reached the state at least once for the bound account.
  bool _workoutsSeen = false;
  Object? _loadError;
  Object? _mealReadError;
  bool _refreshingMeals = false;
  Object? _workoutReadError;
  bool _retryingWorkouts = false;
  bool _refreshingWorkouts = false;
  Object? _writeError;
  bool _disposed = false;
  SyncStatus _syncStatus = SyncStatus.synced;
  DateTime? _lastServerUpdate;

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

  /// A meal read failed after meals had loaded. Home keeps the last data
  /// and offers [retryMeals].
  Object? get mealReadError => _mealReadError;

  /// A meal retry is waiting for its first snapshot.
  bool get isRefreshingMeals => _refreshingMeals;

  /// A workout retry after loading is waiting for its first snapshot.
  bool get isRefreshingWorkouts => _refreshingWorkouts;

  bool isLoadingWorkoutsFor(String uid) =>
      _uid == uid && _profileLoaded && _mealsLoaded && !_workoutsLoaded;

  /// Last failed meal write or sign-out.
  Object? get writeError => _writeError;

  /// The account's data on screen came from the device cache, so it may be
  /// out of date (no connection).
  bool get isShowingCachedData => _syncStatus.fromCache;

  /// Some changes are saved on the device but not confirmed by the server.
  bool get hasPendingWrites => _syncStatus.hasPendingWrites;

  /// When the server last confirmed this account's data in this session.
  DateTime? get lastServerUpdate => _lastServerUpdate;

  // -------------------------------------------------------------- reading

  void _onAuthChanged() {
    final next = _session.uid;
    if (next == _uid) return;
    final previous = _uid;
    _cancelSubscriptions();
    _uid = next;
    _profileLoaded = _mealsLoaded = _workoutsLoaded = _hasProfile = false;
    _workoutsSeen = false;
    _loadError = null;
    _mealReadError = null;
    _refreshingMeals = false;
    _workoutReadError = null;
    _retryingWorkouts = false;
    _refreshingWorkouts = false;
    _syncStatus = SyncStatus.synced;
    _lastServerUpdate = null;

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

    _subscriptions.add(
      _repository.watchProfile(uid).listen((profile) {
        if (!current()) return;
        _state.applyRemoteProfile(profile);
        final hadProfile = _hasProfile;
        _hasProfile = profile != null;
        if (_profileLoaded && hadProfile == _hasProfile) return;
        _profileLoaded = true;
        notifyListeners();
      }, onError: failed),
    );
    _subscriptions.add(
      _repository
          .watchSyncStatus(uid)
          .listen(
            (status) {
              if (!current()) return;
              if (!status.fromCache) _lastServerUpdate = _clock();
              if (status == _syncStatus) return;
              _syncStatus = status;
              notifyListeners();
            },
            // The status only labels the data; a failure here must not
            // block Home, so it is ignored.
            onError: (Object _) {},
          ),
    );
    _listenMeals(uid, _mealAttempt);
    unawaited(_listenWorkoutsAfterCleanup(uid, _workoutAttempt));
  }

  bool _isCurrentMealAttempt(String uid, int attempt) =>
      !_disposed && _uid == uid && _mealAttempt == attempt;

  void _listenMeals(String uid, int attempt) {
    _mealSubscription = _repository
        .watchMeals(uid)
        .listen(
          (meals) {
            if (!_isCurrentMealAttempt(uid, attempt)) return;
            _state.applyRemoteMeals(meals);
            final changed =
                !_mealsLoaded || _refreshingMeals || _mealReadError != null;
            _mealsLoaded = true;
            _refreshingMeals = false;
            _mealReadError = null;
            if (changed) notifyListeners();
          },
          onError: (Object error, StackTrace stackTrace) {
            if (!_isCurrentMealAttempt(uid, attempt)) return;
            _refreshingMeals = false;
            // Before the first snapshot the account cannot open Home; after
            // it, Home keeps the last meals and shows a retry.
            if (_mealsLoaded) {
              _mealReadError = error;
            } else {
              _loadError = error;
            }
            notifyListeners();
          },
        );
  }

  /// Replaces only the failed meal listener; the profile, workouts and the
  /// meals already on screen stay.
  Future<void> retryMeals() async {
    final uid = _uid;
    if (_disposed ||
        uid == null ||
        _mealReadError == null ||
        _refreshingMeals) {
      return;
    }
    final attempt = ++_mealAttempt;
    final previous = _mealSubscription;
    _mealSubscription = null;
    _mealReadError = null;
    _refreshingMeals = true;
    notifyListeners();
    try {
      await previous?.cancel();
    } catch (error) {
      debugPrint('Could not clean up the meal listener: $error');
    }
    if (_isCurrentMealAttempt(uid, attempt)) _listenMeals(uid, attempt);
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
      _refreshingWorkouts = false;
      // Workouts that already reached Home stay there with a retry; before
      // that the gate shows the R3 loading/error screen.
      if (!_workoutsSeen) _workoutsLoaded = false;
      notifyListeners();
    }

    try {
      _workoutSubscription = _repository
          .watchWorkouts(uid)
          .listen(
            (workouts) {
              if (!_isCurrentWorkoutAttempt(uid, attempt)) return;
              _state.applyRemoteWorkouts(workouts);
              final changed =
                  !_workoutsLoaded ||
                  _refreshingWorkouts ||
                  _workoutReadError != null;
              _workoutsLoaded = true;
              _workoutsSeen = true;
              _refreshingWorkouts = false;
              _workoutReadError = null;
              if (changed) notifyListeners();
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
    _refreshingWorkouts = _workoutsSeen;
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
    _mealAttempt++;
    _workoutAttempt++;
    _mealSubscription?.cancel();
    _mealSubscription = null;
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
    await _awaitConfirmation(uid, operation(uid));
    if (generation != _generation) {
      throw StateError('The account session has ended');
    }
  }

  Future<void> _writeMeal(Future<void> Function(String uid) operation) async {
    final uid = _uid;
    if (uid == null) throw StateError('No signed-in account for meal write');
    try {
      await _awaitConfirmation(uid, operation(uid));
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

  /// Waits for [write] at most [writeConfirmTimeout]. Without a connection
  /// Firestore keeps the change in its device cache and confirms it only
  /// when the connection is back, so the caller stops waiting instead of
  /// loading forever. A failure that arrives after that is still reported
  /// through [writeError].
  Future<void> _awaitConfirmation(String uid, Future<void> write) async {
    var callerMovedOn = false;
    unawaited(
      write.then<void>(
        (_) {},
        onError: (Object error) {
          if (!callerMovedOn || _disposed || uid != _uid) return;
          _writeError = error;
          notifyListeners();
        },
      ),
    );
    try {
      await write.timeout(writeConfirmTimeout);
    } on TimeoutException {
      // Queued on the device; Firestore sends it when the connection is back.
    } finally {
      callerMovedOn = true;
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
