/// The only door to the auth backend. The app publishes the signed-in user's
/// uid from here; screens never call Firebase Auth themselves.
///
/// H2 adds sign in / sign up / password reset to this interface.
abstract interface class AuthGateway {
  /// Emits the current uid, or null when signed out, and again on every
  /// change. The first event means "the backend knows the session now"; until
  /// then the app shows no protected screen.
  Stream<String?> uidChanges();

  Future<void> signOut();
}
