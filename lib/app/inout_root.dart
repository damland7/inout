import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../data/account_binding.dart';
import '../data/account_service.dart';
import '../data/account_sync.dart';
import '../data/auth_gateway.dart';
import '../data/auth_session.dart';
import '../data/user_data_repository.dart';
import '../shared/contracts.dart';
import 'auth_gate.dart';

/// Registers the session providers and puts [AuthGate] on top of the app.
///
/// `main.dart` passes the Firebase implementations; tests pass fakes, so no
/// test needs a Firebase project.
///
/// Providers registered here:
/// * `AuthGateway`, `UserDataRepository` (plain `Provider`);
/// * `AppState` (the same object screens read through `AppScope`);
/// * `AuthSession`: loading / signed out / signed in (uid);
/// * `AccountSync`: binds `users/{uid}` to the state and tells the gate when
///   the account's data is ready;
/// * `AccountService`: sign up, log in, password reset and first goal for the
///   account screens (H2).
class InOutRoot extends StatelessWidget {
  const InOutRoot({
    super.key,
    required this.services,
    required this.auth,
    required this.userData,
    required this.appBuilder,
    this.themeBuilder,
  });

  /// `services.state` must implement [AccountBoundState] (`InOutState` does).
  final AppServices services;
  final AuthGateway auth;
  final UserDataRepository userData;
  final SessionAppBuilder appBuilder;
  final SharedThemeBuilder? themeBuilder;

  @override
  Widget build(BuildContext context) {
    final boundState = switch (services.state) {
      final AccountBoundState bound => bound,
      final other => throw ArgumentError.value(
        other,
        'services.state',
        'must implement AccountBoundState to follow the signed-in account',
      ),
    };
    return MultiProvider(
      providers: [
        Provider<AuthGateway>.value(value: auth),
        Provider<UserDataRepository>.value(value: userData),
        ChangeNotifierProvider<AppState>.value(value: services.state),
        ChangeNotifierProvider<AuthSession>(
          lazy: false,
          create: (_) => AuthSession(auth),
        ),
        Provider<AccountService>(
          create: (_) => SessionAccountService(auth: auth, profiles: userData),
        ),
        ChangeNotifierProvider<AccountSync>(
          lazy: false,
          create: (context) => AccountSync(
            session: context.read<AuthSession>(),
            repository: userData,
            state: boundState,
          ),
        ),
      ],
      child: AuthGate(appBuilder: appBuilder, themeBuilder: themeBuilder),
    );
  }
}
