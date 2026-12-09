import 'package:firebase_auth/firebase_auth.dart';

import 'auth_gateway.dart';

/// [AuthGateway] backed by Firebase Authentication.
class FirebaseAuthGateway implements AuthGateway {
  FirebaseAuthGateway(this._auth);

  final FirebaseAuth _auth;

  /// `authStateChanges` emits the persisted user (or null) once the plugin has
  /// restored the session, then on every sign in / sign out.
  @override
  Stream<String?> uidChanges() =>
      _auth.authStateChanges().map((user) => user?.uid);

  @override
  AuthUser? get currentUser => _toAuthUser(_auth.currentUser);

  @override
  Future<void> signIn({required String email, required String password}) =>
      _guard(
        () =>
            _auth.signInWithEmailAndPassword(email: email, password: password),
      );

  @override
  Future<AuthUser> signUp({
    required String name,
    required String email,
    required String password,
  }) => _guard(() async {
    final credential = await _auth.createUserWithEmailAndPassword(
      email: email,
      password: password,
    );
    final user = credential.user!;
    try {
      await user.updateDisplayName(name);
    } on FirebaseException {
      // The account exists either way; goal setup falls back to the email.
    }
    return AuthUser(
      uid: user.uid,
      email: user.email ?? email,
      displayName: name,
    );
  });

  @override
  Future<void> sendPasswordReset(String email) async {
    try {
      await _guard(() => _auth.sendPasswordResetEmail(email: email));
    } on AuthFailure catch (failure) {
      // Older projects without email enumeration protection still report
      // unknown emails; treat them like a sent link.
      if (failure.code != 'user-not-found') rethrow;
    }
  }

  @override
  Future<void> signOut() => _auth.signOut();

  static AuthUser? _toAuthUser(User? user) => user == null
      ? null
      : AuthUser(
          uid: user.uid,
          email: user.email ?? '',
          displayName: user.displayName,
        );

  static Future<T> _guard<T>(Future<T> Function() call) async {
    try {
      return await call();
    } on FirebaseAuthException catch (error) {
      throw AuthFailure(reasonFor(error.code), error.code);
    } on FirebaseException catch (error) {
      throw AuthFailure(reasonFor(error.code), error.code);
    }
  }

  /// Firebase Auth error code -> app reason. Public for tests.
  static AuthFailureReason reasonFor(String code) => switch (code) {
    'invalid-credential' ||
    'invalid-login-credentials' ||
    'wrong-password' ||
    'user-not-found' => AuthFailureReason.wrongCredentials,
    'email-already-in-use' => AuthFailureReason.emailInUse,
    'weak-password' => AuthFailureReason.weakPassword,
    'invalid-email' => AuthFailureReason.invalidEmail,
    'network-request-failed' ||
    'unavailable' ||
    'deadline-exceeded' => AuthFailureReason.network,
    'too-many-requests' => AuthFailureReason.tooManyRequests,
    'user-disabled' => AuthFailureReason.userDisabled,
    'operation-not-allowed' => AuthFailureReason.notAllowed,
    _ => AuthFailureReason.unknown,
  };
}
