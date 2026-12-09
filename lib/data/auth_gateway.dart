/// The only door to the auth backend. The app publishes the signed-in user's
/// uid from here; screens never call Firebase Auth themselves.
abstract interface class AuthGateway {
  /// Emits the current uid, or null when signed out, and again on every
  /// change. The first event means "the backend knows the session now"; until
  /// then the app shows no protected screen.
  Stream<String?> uidChanges();

  /// The signed-in user right now, or null.
  AuthUser? get currentUser;

  /// Throws [AuthFailure] when the backend refuses.
  Future<void> signIn({required String email, required String password});

  /// Creates the account and signs it in. Stores [name] on the auth user so
  /// goal setup can still find it after the app was closed. Throws
  /// [AuthFailure].
  Future<AuthUser> signUp({
    required String name,
    required String email,
    required String password,
  });

  /// Throws [AuthFailure]. An unknown email is not an error, so the app never
  /// reveals whether an account exists.
  Future<void> sendPasswordReset(String email);

  Future<void> signOut();
}

/// What the app needs to know about the signed-in user.
class AuthUser {
  const AuthUser({required this.uid, required this.email, this.displayName});

  final String uid;
  final String email;
  final String? displayName;
}

/// Why the auth backend refused a request.
enum AuthFailureReason {
  wrongCredentials,
  emailInUse,
  weakPassword,
  invalidEmail,
  network,
  tooManyRequests,
  userDisabled,
  notAllowed,
  unknown,
}

/// Thrown by [AuthGateway]. Screens turn it into form feedback through
/// `AccountService`; they never see backend error codes.
class AuthFailure implements Exception {
  const AuthFailure(this.reason, [this.code]);

  final AuthFailureReason reason;

  /// Backend error code, for logs only.
  final String? code;

  @override
  String toString() => 'AuthFailure($reason, $code)';
}
