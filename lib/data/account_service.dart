import '../shared/contracts.dart';
import '../shared/formatters.dart';
import 'auth_gateway.dart';
import 'firestore_schema.dart';
import 'user_data_repository.dart';

/// Which part of a form an [AccountFailure] belongs to.
enum AccountField { email, password, form }

/// Feedback for the account forms (S01–S04). [message] is shown as is.
class AccountFailure {
  const AccountFailure(this.field, this.message);

  final AccountField field;
  final String message;

  static const connection = AccountFailure(
    AccountField.form,
    'No connection. Check your internet and try again.',
  );

  static AccountFailure fromAuth(AuthFailure failure) =>
      switch (failure.reason) {
        AuthFailureReason.wrongCredentials => const AccountFailure(
          AccountField.password,
          'Email or password is incorrect.',
        ),
        AuthFailureReason.emailInUse => const AccountFailure(
          AccountField.email,
          'An account already exists for this email. Log in instead.',
        ),
        AuthFailureReason.weakPassword => const AccountFailure(
          AccountField.password,
          'This password is too weak. Use at least 6 characters with '
          'letters and numbers.',
        ),
        AuthFailureReason.invalidEmail => const AccountFailure(
          AccountField.email,
          'Enter a valid email address',
        ),
        AuthFailureReason.network => connection,
        AuthFailureReason.tooManyRequests => const AccountFailure(
          AccountField.form,
          'Too many attempts. Wait a moment and try again.',
        ),
        AuthFailureReason.userDisabled => const AccountFailure(
          AccountField.form,
          'This account has been disabled.',
        ),
        AuthFailureReason.notAllowed => const AccountFailure(
          AccountField.form,
          'Email sign-in is not enabled for this app yet.',
        ),
        AuthFailureReason.unknown => const AccountFailure(
          AccountField.form,
          'Something went wrong. Try again.',
        ),
      };
}

/// What the account screens (S01–S04) ask for. Each call returns null on
/// success or the feedback to show in the form.
///
/// Registered with Provider by `InOutRoot`; the screens fall back to
/// [DemoAccountService] when no provider exists (previews, Step 2 tests).
abstract interface class AccountService {
  /// True when the auth session decides the next screen (the gate swaps the
  /// whole navigator), so the screen must not navigate itself on success.
  bool get sessionDriven;

  Future<AccountFailure?> logIn({
    required String email,
    required String password,
  });

  Future<AccountFailure?> signUp({
    required String name,
    required String email,
    required String password,
  });

  Future<AccountFailure?> sendPasswordReset(String email);

  /// S04: saves the first daily goal and creates `users/{uid}`.
  Future<AccountFailure?> completeGoalSetup(int dailyGoalKcal);
}

/// Firebase Auth + `users/{uid}` (H2).
///
/// The profile document is created on S04 with B1's
/// `createProfileIfAbsent`, so "signed in but no profile" means the goal was
/// never saved, and the gate reopens S04 on the next start. A retry never
/// overwrites an existing goal or creation day.
class SessionAccountService implements AccountService {
  SessionAccountService({
    required this._auth,
    required this._profiles,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  final AuthGateway _auth;
  final UserDataRepository _profiles;
  final DateTime Function() _clock;

  /// Names typed on S02 in this run, in case the auth user's display name
  /// has not been stored yet.
  final _namesTypedOnSignUp = <String, String>{};

  @override
  bool get sessionDriven => true;

  @override
  Future<AccountFailure?> logIn({
    required String email,
    required String password,
  }) => _attempt(() => _auth.signIn(email: email.trim(), password: password));

  @override
  Future<AccountFailure?> signUp({
    required String name,
    required String email,
    required String password,
  }) => _attempt(() async {
    final user = await _auth.signUp(
      name: name.trim(),
      email: email.trim(),
      password: password,
    );
    _namesTypedOnSignUp[user.uid] = name.trim();
  });

  @override
  Future<AccountFailure?> sendPasswordReset(String email) =>
      _attempt(() => _auth.sendPasswordReset(email.trim()));

  @override
  Future<AccountFailure?> completeGoalSetup(int dailyGoalKcal) async {
    final user = _auth.currentUser;
    if (user == null) {
      return const AccountFailure(
        AccountField.form,
        'Your session ended. Log in again.',
      );
    }
    final profile = AccountProfile(
      name: _nameFor(user),
      email: user.email,
      dailyGoalKcal: dailyGoalKcal,
      createdAt: calendarDate(_clock()),
    );
    try {
      await _profiles.createProfileIfAbsent(user.uid, profile);
      return null;
    } on ArgumentError {
      return const AccountFailure(
        AccountField.form,
        'Goal must be between 1,200 and 5,000 kcal',
      );
    } catch (_) {
      return AccountFailure.connection;
    }
  }

  String _nameFor(AuthUser user) {
    for (final candidate in [
      _namesTypedOnSignUp[user.uid],
      user.displayName,
      user.email.split('@').first,
    ]) {
      if (candidate != null && candidate.trim().isNotEmpty) {
        return candidate.trim();
      }
    }
    return 'InOut user';
  }

  static Future<AccountFailure?> _attempt(Future<void> Function() call) async {
    try {
      await call();
      return null;
    } on AuthFailure catch (failure) {
      return AccountFailure.fromAuth(failure);
    } catch (_) {
      return const AccountFailure(
        AccountField.form,
        'Something went wrong. Try again.',
      );
    }
  }
}

/// Step 2 behaviour without a backend: previews, `main_account.dart` and the
/// Step 2 screen tests. The screens navigate themselves.
class DemoAccountService implements AccountService {
  const DemoAccountService(this._state);

  final AppState _state;

  @override
  bool get sessionDriven => false;

  @override
  Future<AccountFailure?> logIn({
    required String email,
    required String password,
  }) async {
    _state.logIn();
    return null;
  }

  @override
  Future<AccountFailure?> signUp({
    required String name,
    required String email,
    required String password,
  }) async {
    _state.registerProfile(name: name, email: email);
    return null;
  }

  @override
  Future<AccountFailure?> sendPasswordReset(String email) async => null;

  @override
  Future<AccountFailure?> completeGoalSetup(int dailyGoalKcal) async {
    await _state.updateProfile(
      name: _state.profile.name,
      dailyGoalKcal: dailyGoalKcal,
    );
    return null;
  }
}
