import 'package:flutter/material.dart';

import '../data/account_binding.dart';
import '../data/firestore_schema.dart';
import '../data/tab_preferences.dart';
import 'contracts.dart';
import 'formatters.dart';
import 'models.dart';
import 'placeholder_data.dart';
import 'theme/app_colors.dart';

/// The app's single source of truth for Step 2.2.
///
/// Every screen reads this through `AppScope.of(context).state` and rebuilds
/// when it calls [notifyListeners]. Data lives in memory and starts from
/// [PlaceholderData]; Firebase replaces it in Step 3.
///
/// Step 3 (H1): while a Firebase account is bound through [bindAccount],
/// meals, workouts and the profile come from `users/{uid}` and every change
/// is also sent to the [AccountBackend]. Without a bound account (demo,
/// previews, tests) the state works in memory exactly as before.
class InOutState extends AppState implements AccountBoundState {
  InOutState({
    DateTime Function()? clock,
    bool loggedIn = false,
    this.seedDemoData = true,
    this.onAppearanceChanged,
    this.tabPreferences,
    ThemeMode initialThemeMode = ThemeMode.system,
    Color initialAccent = AppColors.primary,
  }) : _clock = clock ?? DateTime.now {
    _selectedDate = today;
    _profile = _signedOutProfile(initialThemeMode, initialAccent);
    if (loggedIn) _startDemoSession();
  }

  final DateTime Function() _clock;

  /// When false, logging in starts with an empty account (used in tests).
  final bool seedDemoData;
  final TabPreferences? tabPreferences;

  /// Called when the user changes theme or accent on S12, so the theme
  /// package can store the choice on the phone.
  final void Function(ThemeMode mode, Color accent)? onAppearanceChanged;

  late UserProfile _profile;
  late DateTime _selectedDate;
  MainTab _activeTab = MainTab.home;
  bool _loggedIn = false;
  final List<MealEntry> _meals = [];
  final List<WorkoutEntry> _workouts = [];
  String? _accountUid;
  AccountBackend? _backend;
  Object _sessionKey = Object();
  Set<String> _pendingWorkouts = {};

  // ---------------------------------------------------------------- reading

  @override
  UserProfile get profile => _profile;

  @override
  List<MealEntry> get meals => List.unmodifiable(_meals);

  @override
  List<WorkoutEntry> get workouts => List.unmodifiable(_workouts);

  @override
  DateTime get today => calendarDate(_clock());

  @override
  DateTime get selectedDate => _selectedDate;

  @override
  MainTab get activeTab => _activeTab;

  @override
  bool get loggedIn => _loggedIn;

  @override
  Object get sessionKey => _sessionKey;

  /// uid of the bound Firebase account, or null for demo/in-memory sessions.
  String? get accountUid => _accountUid;

  /// Meals logged on [date], in the order they were added.
  List<MealEntry> mealsOn(DateTime date) {
    final day = calendarDate(date);
    return List.unmodifiable(_meals.where((m) => calendarDate(m.date) == day));
  }

  /// Workouts logged on [date], in the order they were added.
  List<WorkoutEntry> workoutsOn(DateTime date) {
    final day = calendarDate(date);
    return List.unmodifiable(
      _workouts.where((w) => calendarDate(w.date) == day),
    );
  }

  // ------------------------------------------------------------- navigation

  @override
  void selectDate(DateTime date) {
    var day = calendarDate(date);
    // Home's "next day" arrow stops at today: no logging in the future.
    if (day.isAfter(today)) day = today;
    if (day == _selectedDate) return;
    _selectedDate = day;
    notifyListeners();
  }

  @override
  void selectTab(MainTab tab) {
    if (tab == _activeTab) return;
    _activeTab = tab;
    final uid = _accountUid;
    if (uid != null) tabPreferences?.save(uid, tab);
    notifyListeners();
  }

  // ---------------------------------------------------------------- profile

  @override
  Future<void> updateProfile({
    required String name,
    required int dailyGoalKcal,
  }) async {
    final backend = _backend;
    if (backend != null) {
      // The profile subscription publishes the canonical document to all tabs.
      await backend.updateProfile(name: name, dailyGoalKcal: dailyGoalKcal);
      return;
    }
    _profile = _profile.copyWith(
      name: name.trim(),
      dailyGoalKcal: dailyGoalKcal,
    );
    notifyListeners();
  }

  @override
  void updateAppearance({required ThemeMode mode, required Color accent}) {
    if (mode == _profile.themeMode && accent == _profile.accentColor) return;
    _profile = _profile.copyWith(themeMode: mode, accentColor: accent);
    onAppearanceChanged?.call(mode, accent);
    notifyListeners();
  }

  // ------------------------------------------------------------------- logs

  /// Adds a new meal, or replaces the meal with the same id (edit).
  @override
  Future<void> saveMeal(MealEntry entry) async {
    final isNew = !_meals.any((meal) => meal.id == entry.id);
    final backend = _backend;
    if (backend == null) {
      _upsert(_meals, entry, (meal) => meal.id == entry.id);
      notifyListeners();
      return;
    }

    // A bound account changes only after Firestore accepts the write, so a
    // rejected create/edit cannot look successful in Home or History.
    await backend.saveMeal(entry, isNew: isNew);
    if (_backend != backend) return;
    _upsert(_meals, entry, (meal) => meal.id == entry.id);
    notifyListeners();
  }

  @override
  Future<void> deleteMeal(String id) async {
    final index = _meals.indexWhere((meal) => meal.id == id);
    if (index == -1) return;
    final backend = _backend;
    if (backend != null) {
      await backend.deleteMeal(id);
      if (_backend != backend) return;
    }
    _meals.removeWhere((meal) => meal.id == id);
    notifyListeners();
  }

  /// Adds a workout or updates the document with the same ID.
  @override
  Future<void> saveWorkout(WorkoutEntry entry) {
    final isNew = !_workouts.any((workout) => workout.id == entry.id);
    return _writeWorkout(
      entry.id,
      (backend) => backend.saveWorkout(entry, isNew: isNew),
      () => _upsert(_workouts, entry, (workout) => workout.id == entry.id),
    );
  }

  @override
  Future<WorkoutEntry?> deleteWorkout(String id) async {
    final index = _workouts.indexWhere((workout) => workout.id == id);
    if (index == -1) return null;
    final deleted = _workouts[index];
    await _writeWorkout(
      id,
      (backend) => backend.deleteWorkout(id),
      () => _workouts.removeWhere((workout) => workout.id == id),
    );
    return deleted;
  }

  /// Removes any matching entries through their respective write paths.
  @override
  Future<void> removeEntry(String id) async {
    await Future.wait([deleteMeal(id), deleteWorkout(id)]);
  }

  Future<void> _writeWorkout(
    String id,
    Future<void> Function(AccountBackend) write,
    VoidCallback apply,
  ) async {
    final backend = _backend;
    if (backend != null) {
      final pending = _pendingWorkouts;
      if (!pending.add(id)) {
        throw StateError('Workout write already in progress');
      }
      try {
        await write(backend);
        if (pending != _pendingWorkouts) {
          throw StateError('The workout session has ended');
        }
      } finally {
        pending.remove(id);
      }
    }
    apply();
    notifyListeners();
  }

  /// Puts a deleted meal back. Restoring twice never creates a duplicate.
  @override
  Future<void> restoreMeal(MealEntry entry) => saveMeal(entry);

  /// Restores a deleted workout without replacing an entry already present.
  @override
  Future<void> restoreWorkout(WorkoutEntry entry) async {
    if (_workouts.any((workout) => workout.id == entry.id)) return;
    await saveWorkout(entry);
  }

  // ---------------------------------------------------------------- session

  /// UI-only login for Step 2.2: opens the demo account with sample data.
  /// Firebase Authentication replaces this in Step 3.
  @override
  void logIn() {
    if (!_loggedIn || _profile.email.isEmpty) _startDemoSession();
    _loggedIn = true;
    _activeTab = MainTab.home;
    _selectedDate = today;
    notifyListeners();
  }

  /// Creates a new, empty account after Sign Up. The goal is set on S04.
  /// The password is never stored.
  @override
  void registerProfile({required String name, required String email}) {
    _meals.clear();
    _workouts.clear();
    _profile = UserProfile(
      name: name.trim(),
      email: email.trim(),
      dailyGoalKcal: PlaceholderData.defaultGoalKcal,
      createdAt: today,
      themeMode: _profile.themeMode,
      accentColor: _profile.accentColor,
    );
    _loggedIn = true;
    _activeTab = MainTab.home;
    _selectedDate = today;
    notifyListeners();
  }

  /// Clears the account and its entries. Theme and accent stay, because
  /// they are a setting of the phone, not of the account. With a bound
  /// Firebase account this also signs out of Firebase.
  @override
  void logOut() {
    final backend = _backend;
    _clearSession();
    backend?.signOut();
  }

  // ------------------------------------------------- Firebase account (H1)

  @override
  void bindAccount(String uid, AccountBackend backend) {
    _clearSession(notify: false);
    _accountUid = uid;
    // Read the new owner's tab after the reset, before Home first builds.
    _activeTab = tabPreferences?.read(uid) ?? MainTab.home;
    _backend = backend;
    _loggedIn = true;
    notifyListeners();
  }

  @override
  void applyRemoteProfile(AccountProfile? profile) {
    if (_backend == null) return;
    _profile = UserProfile(
      name: profile?.name ?? '',
      email: profile?.email ?? '',
      dailyGoalKcal: profile?.dailyGoalKcal ?? PlaceholderData.defaultGoalKcal,
      createdAt: profile?.createdAt ?? today,
      themeMode: _profile.themeMode,
      accentColor: _profile.accentColor,
    );
    notifyListeners();
  }

  @override
  void applyRemoteMeals(List<MealEntry> meals) {
    if (_backend == null) return;
    _meals
      ..clear()
      ..addAll(meals);
    notifyListeners();
  }

  @override
  void applyRemoteWorkouts(List<WorkoutEntry> workouts) {
    if (_backend == null) return;
    // A Firestore snapshot can reflect a local write before its Future
    // succeeds. Keep the last confirmed value for each in-flight ID.
    final next = workouts
        .where((workout) => !_pendingWorkouts.contains(workout.id))
        .toList();
    for (var index = 0; index < _workouts.length; index++) {
      final workout = _workouts[index];
      if (_pendingWorkouts.contains(workout.id)) {
        next.insert(index.clamp(0, next.length), workout);
      }
    }
    _workouts
      ..clear()
      ..addAll(next);
    notifyListeners();
  }

  @override
  void unbindAccount() {
    if (_backend == null && _accountUid == null) return;
    _clearSession();
  }

  // ---------------------------------------------------------------- helpers

  void _startDemoSession() {
    final day = today;
    final demo = PlaceholderData.demoProfile(day);
    _profile = UserProfile(
      name: demo.name,
      email: demo.email,
      dailyGoalKcal: demo.dailyGoalKcal,
      createdAt: demo.createdAt,
      themeMode: _profile.themeMode,
      accentColor: _profile.accentColor,
    );
    _meals
      ..clear()
      ..addAll(seedDemoData ? PlaceholderData.demoMeals(day) : const []);
    _workouts
      ..clear()
      ..addAll(seedDemoData ? PlaceholderData.demoWorkouts(day) : const []);
    _loggedIn = true;
  }

  void _clearSession({bool notify = true}) {
    _sessionKey = Object();
    _pendingWorkouts = {};
    _meals.clear();
    _workouts.clear();
    _profile = _signedOutProfile(_profile.themeMode, _profile.accentColor);
    _loggedIn = false;
    _accountUid = null;
    _backend = null;
    _activeTab = MainTab.home;
    _selectedDate = today;
    if (notify) notifyListeners();
  }

  UserProfile _signedOutProfile(ThemeMode mode, Color accent) => UserProfile(
    name: '',
    email: '',
    dailyGoalKcal: PlaceholderData.defaultGoalKcal,
    createdAt: today,
    themeMode: mode,
    accentColor: accent,
  );

  /// Returns true when [entry] was added, false when it replaced one.
  static bool _upsert<T>(List<T> list, T entry, bool Function(T) sameId) {
    final index = list.indexWhere(sameId);
    if (index == -1) {
      list.add(entry);
      return true;
    }
    list[index] = entry;
    return false;
  }
}
