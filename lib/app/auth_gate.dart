import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../data/account_sync.dart';
import '../data/auth_session.dart';
import '../shared/contracts.dart';
import 'app_routes.dart';

/// Builds the real app for one session. [key] changes with the account, so
/// every account gets a fresh navigator and fresh screens.
typedef SessionAppBuilder = Widget Function(Key key, String initialRoute);

/// Chooses what the app shows from the auth state:
///
/// * loading: [SessionSplash], no protected screen;
/// * signed out: the app at Log In;
/// * signed in: [SessionSplash] until that uid's data has arrived, then the
///   app at Home. An account switch A → B goes back to the splash first;
/// * signed in without `users/{uid}`: goal setup (S04) was never finished,
///   so the app opens there, also after a restart (H2).
class AuthGate extends StatelessWidget {
  const AuthGate({super.key, required this.appBuilder, this.themeBuilder});

  final SessionAppBuilder appBuilder;
  final SharedThemeBuilder? themeBuilder;

  @override
  Widget build(BuildContext context) {
    final session = context.watch<AuthSession>();
    final sync = context.watch<AccountSync>();
    final (themeMode, accent) = context.select<AppState, (ThemeMode, Color)>(
      (state) => (state.profile.themeMode, state.profile.accentColor),
    );

    Widget splash(
      String message, {
      String? actionLabel,
      VoidCallback? onAction,
      VoidCallback? onSignOut,
    }) => SessionSplash(
      message: message,
      showProgress: onAction == null,
      actionLabel: actionLabel,
      onAction: onAction,
      onSignOut: onSignOut,
      themeMode: themeMode,
      accent: accent,
      themeBuilder: themeBuilder,
    );

    return switch (session.state) {
      AuthLoading() => splash('Checking your session…'),
      SignedOut() => appBuilder(
        const ValueKey('session-signed-out'),
        AppRoutes.login,
      ),
      SignedIn() when sync.loadError != null => splash(
        'Could not load your data. Check your connection and sign in again.',
        actionLabel: 'Sign out',
        onAction: session.signOut,
      ),
      SignedIn(:final uid)
          when sync.workoutReadError != null && !sync.isReadyFor(uid) =>
        splash(
          'Could not load your workouts.',
          actionLabel: 'Retry',
          onAction: sync.retryWorkouts,
          onSignOut: session.signOut,
        ),
      SignedIn(:final uid) when sync.isLoadingWorkoutsFor(uid) => splash(
        'Loading your workouts…',
        onSignOut: session.signOut,
      ),
      SignedIn(:final uid) when !sync.isReadyFor(uid) => splash(
        'Loading your data…',
      ),
      SignedIn(:final uid) when !sync.hasProfileFor(uid) => appBuilder(
        ValueKey('session-$uid-setup'),
        AppRoutes.goalSetup,
      ),
      SignedIn(:final uid) => appBuilder(
        ValueKey('session-$uid'),
        AppRoutes.home,
      ),
    };
  }
}

/// Full-screen wait / notice shown outside the app's navigator, so nothing
/// protected is on screen behind it.
class SessionSplash extends StatelessWidget {
  const SessionSplash({
    super.key,
    required this.message,
    this.showProgress = true,
    this.actionLabel,
    this.onAction,
    this.onSignOut,
    this.themeMode = ThemeMode.system,
    this.accent = const Color(0xFFB42332),
    this.themeBuilder,
  });

  final String message;
  final bool showProgress;
  final String? actionLabel;
  final VoidCallback? onAction;
  final VoidCallback? onSignOut;
  final ThemeMode themeMode;
  final Color accent;
  final SharedThemeBuilder? themeBuilder;

  @override
  Widget build(BuildContext context) {
    ThemeData theme(Brightness brightness) =>
        themeBuilder?.call(brightness, accent) ??
        ThemeData(
          useMaterial3: true,
          brightness: brightness,
          colorSchemeSeed: accent,
        );
    return MaterialApp(
      title: 'InOut',
      debugShowCheckedModeBanner: false,
      theme: theme(Brightness.light),
      darkTheme: theme(Brightness.dark),
      themeMode: themeMode,
      home: Scaffold(
        key: const ValueKey('session-splash'),
        body: SafeArea(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (showProgress) ...[
                    const CircularProgressIndicator(),
                    const SizedBox(height: 16),
                  ],
                  Text(message, textAlign: TextAlign.center),
                  if (actionLabel != null && onAction != null) ...[
                    const SizedBox(height: 16),
                    FilledButton(
                      onPressed: onAction,
                      child: Text(actionLabel!),
                    ),
                  ],
                  if (onSignOut != null)
                    TextButton(
                      onPressed: onSignOut,
                      child: const Text('Sign out'),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
