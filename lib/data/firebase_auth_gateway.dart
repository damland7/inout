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
  Future<void> signOut() => _auth.signOut();
}
