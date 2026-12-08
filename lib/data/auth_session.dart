import 'dart:async';

import 'package:flutter/foundation.dart';

import 'auth_gateway.dart';

/// The three auth states the app distinguishes.
sealed class AuthState {
  const AuthState();
}

/// The backend has not reported the session yet (cold start).
final class AuthLoading extends AuthState {
  const AuthLoading();
}

final class SignedOut extends AuthState {
  const SignedOut();
}

final class SignedIn extends AuthState {
  const SignedIn(this.uid);

  final String uid;

  @override
  bool operator ==(Object other) => other is SignedIn && other.uid == uid;

  @override
  int get hashCode => uid.hashCode;

  @override
  String toString() => 'SignedIn($uid)';
}

/// Publishes the signed-in uid from [AuthGateway] to the widget tree.
///
/// Registered with Provider as `ChangeNotifierProvider<AuthSession>`. Read
/// [state] (or [uid]) with `context.watch<AuthSession>()`.
class AuthSession extends ChangeNotifier {
  AuthSession(this._gateway) {
    _subscription = _gateway.uidChanges().listen(_onUid, onError: _onError);
  }

  final AuthGateway _gateway;
  late final StreamSubscription<String?> _subscription;

  AuthState _state = const AuthLoading();
  Object? _error;

  AuthState get state => _state;

  /// The signed-in uid, or null while loading or signed out.
  String? get uid => switch (_state) {
    SignedIn(:final uid) => uid,
    _ => null,
  };

  /// Last error from the auth stream. The session counts as signed out then,
  /// so no protected screen opens on an unknown session.
  Object? get error => _error;

  Future<void> signOut() => _gateway.signOut();

  void _onUid(String? uid) {
    _error = null;
    _set(uid == null ? const SignedOut() : SignedIn(uid));
  }

  void _onError(Object error, StackTrace stackTrace) {
    _error = error;
    _set(const SignedOut());
  }

  void _set(AuthState next) {
    if (next == _state) return;
    _state = next;
    notifyListeners();
  }

  @override
  void dispose() {
    _subscription.cancel();
    super.dispose();
  }
}
