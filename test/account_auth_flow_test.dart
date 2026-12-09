import 'dart:async';

import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inout_app/app/inout_app.dart';
import 'package:inout_app/app/inout_root.dart';
import 'package:inout_app/data/account_service.dart';
import 'package:inout_app/data/auth_gateway.dart';
import 'package:inout_app/data/firebase_auth_gateway.dart';
import 'package:inout_app/data/firestore_schema.dart';
import 'package:inout_app/data/firestore_user_data_repository.dart';
import 'package:inout_app/features/account/account_routes.dart';
import 'package:inout_app/features/account/goal_setup_screen.dart';
import 'package:inout_app/features/account/login_screen.dart';
import 'package:inout_app/features/food_workout_appearance_routes.dart';
import 'package:inout_app/features/home/home_screen.dart';
import 'package:inout_app/features/home_meal_routes.dart';
import 'package:inout_app/shared/app_services.dart';
import 'package:inout_app/shared/app_state.dart';
import 'package:inout_app/shared/theme/app_theme.dart';

import 'support/fake_backend.dart';

final _today = DateTime(2026, 12, 9);

/// One app start on a shared fake backend. A second [_App] on the same
/// [auth] and [data] is a restart: new state, same account and documents.
class _App {
  _App(this.auth, this.data)
    : state = InOutState(clock: () => _today, seedDemoData: false);

  final FakeAuthGateway auth;
  final FakeUserData data;
  final InOutState state;

  Future<void> start(WidgetTester tester) async {
    final services = createAppServices(state: state);
    await tester.pumpWidget(
      InOutRoot(
        services: services,
        auth: auth,
        userData: data,
        themeBuilder: buildAppTheme,
        appBuilder: (key, initialRoute) => InOutApp(
          key: key,
          services: services,
          initialRoute: initialRoute,
          themeBuilder: buildAppTheme,
          homeBuilder: (_) => const HomeScreen(),
          featureRoutes: {
            ...accountRoutes,
            ...foodWorkoutAppearanceRoutes,
            ...homeMealRoutes,
          },
        ),
      ),
    );
  }
}

/// Delivers stream events and draws the result. The splash spinner never
/// settles, so this does not use pumpAndSettle.
Future<void> _flush(WidgetTester tester) async {
  await tester.pump();
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50));
}

/// Firestore answers the first read of a signed-in account.
Future<void> _firstSnapshot(WidgetTester tester, _App app, String uid) async {
  app.data.emitAll(uid, profile: app.data.profiles[uid]);
  await _flush(tester);
  await tester.pumpAndSettle();
}

Future<void> _type(WidgetTester tester, String key, String text) async {
  final field = find.byKey(ValueKey(key));
  await tester.ensureVisible(field);
  await tester.enterText(field, text);
}

/// Taps a primary button without waiting for animations to end.
Future<void> _press(WidgetTester tester, String label) async {
  final button = find.widgetWithText(FilledButton, label);
  await tester.ensureVisible(button);
  await tester.tap(button);
  await _flush(tester);
}

Future<_App> _signedOut(WidgetTester tester, FakeAuthGateway auth) async {
  final app = _App(auth, FakeUserData());
  await app.start(tester);
  auth.emit(null);
  await _flush(tester);
  await tester.pumpAndSettle();
  expect(find.byType(LoginScreen), findsOneWidget);
  return app;
}

bool _canPop(WidgetTester tester, Finder screen) =>
    Navigator.of(tester.element(screen)).canPop();

void main() {
  group('H2 account flow (controlled fake auth)', () {
    testWidgets('new account -> goal -> Home -> restart -> Home -> log out -> '
        'Back stays on Log In', (tester) async {
      final auth = FakeAuthGateway();
      final app = await _signedOut(tester, auth);

      await tester.tap(find.text('Sign Up'));
      await tester.pumpAndSettle();
      await _type(tester, 'signup-name', 'Ada Lovelace');
      await _type(tester, 'signup-email', 'ada@example.com');
      await _type(tester, 'signup-password', 'secret1');
      await _type(tester, 'signup-confirm', 'secret1');
      await _press(tester, 'Create Account');

      // Signed in, no profile yet: goal setup, with no way back.
      await _firstSnapshot(tester, app, 'uid-1');
      expect(find.byType(GoalSetupScreen), findsOneWidget);
      expect(find.byType(HomeScreen), findsNothing);
      expect(_canPop(tester, find.byType(GoalSetupScreen)), isFalse);

      await tester.tap(find.byKey(const ValueKey('goal-chip-2500')));
      await tester.pump();
      await _press(tester, 'Start Tracking');
      await tester.pumpAndSettle();
      expect(find.byType(HomeScreen), findsOneWidget);
      expect(app.data.profiles['uid-1']!.name, 'Ada Lovelace');
      expect(app.data.profiles['uid-1']!.email, 'ada@example.com');
      expect(app.state.profile.dailyGoalKcal, 2500);

      // Restart: the persisted session opens Home again.
      await tester.pumpWidget(const SizedBox());
      final restarted = _App(auth, app.data);
      await restarted.start(tester);
      await tester.pump();
      expect(find.byKey(const ValueKey('session-splash')), findsOneWidget);
      auth.emit('uid-1');
      await _flush(tester);
      await _firstSnapshot(tester, restarted, 'uid-1');
      expect(find.byType(HomeScreen), findsOneWidget);
      expect(restarted.state.profile.name, 'Ada Lovelace');

      // Log out: listeners stop, Log In is the only route, Back cannot
      // return to Home.
      restarted.state.logOut();
      await _flush(tester);
      await tester.pumpAndSettle();
      expect(auth.signOutCalls, 1);
      expect(app.data.isListening('uid-1'), isFalse);
      expect(find.byType(LoginScreen), findsOneWidget);
      expect(_canPop(tester, find.byType(LoginScreen)), isFalse);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(HomeScreen), findsNothing);
      expect(find.byType(LoginScreen), findsOneWidget);
    });

    testWidgets('unfinished goal setup continues after a restart', (
      tester,
    ) async {
      final auth = FakeAuthGateway()
        ..addAccount(
          uid: 'u-half',
          email: 'half@example.com',
          password: 'secret1',
          name: 'Half Done',
        );
      final app = _App(auth, FakeUserData());
      await app.start(tester);
      auth.emit('u-half');
      await _flush(tester);
      await _firstSnapshot(tester, app, 'u-half');

      expect(find.byType(GoalSetupScreen), findsOneWidget);
      expect(find.byType(HomeScreen), findsNothing);

      await _type(tester, 'goal-field', '1800');
      await _press(tester, 'Start Tracking');
      await tester.pumpAndSettle();
      expect(find.byType(HomeScreen), findsOneWidget);
      expect(app.data.profiles['u-half']!.name, 'Half Done');
      expect(app.data.profiles['u-half']!.dailyGoalKcal, 1800);
    });

    testWidgets('wrong password is shown in the form and clears on typing', (
      tester,
    ) async {
      final auth = FakeAuthGateway()
        ..addAccount(uid: 'u1', email: 'ada@example.com', password: 'secret1');
      await _signedOut(tester, auth);

      await _type(tester, 'login-email', 'ada@example.com');
      await _type(tester, 'login-password', 'wrong-1');
      await _press(tester, 'Log In');
      await tester.pumpAndSettle();
      expect(find.text('Email or password is incorrect.'), findsOneWidget);
      expect(find.byType(LoginScreen), findsOneWidget);
      expect(find.widgetWithText(FilledButton, 'Log In'), findsOneWidget);

      await _type(tester, 'login-password', 'secret1');
      await tester.pump();
      expect(find.text('Email or password is incorrect.'), findsNothing);
      await _press(tester, 'Log In');
      expect(auth.currentUser?.uid, 'u1');
    });

    testWidgets('email in use, weak password and no connection on Sign Up', (
      tester,
    ) async {
      final auth = FakeAuthGateway()
        ..addAccount(uid: 'u1', email: 'ada@example.com', password: 'secret1');
      await _signedOut(tester, auth);
      await tester.tap(find.text('Sign Up'));
      await tester.pumpAndSettle();
      await _type(tester, 'signup-name', 'Ada Lovelace');
      await _type(tester, 'signup-email', 'ada@example.com');
      await _type(tester, 'signup-password', 'secret1');
      await _type(tester, 'signup-confirm', 'secret1');

      await _press(tester, 'Create Account');
      await tester.pumpAndSettle();
      expect(
        find.text('An account already exists for this email. Log in instead.'),
        findsOneWidget,
      );

      await _type(tester, 'signup-email', 'new@example.com');
      await tester.pump();
      expect(
        find.text('An account already exists for this email. Log in instead.'),
        findsNothing,
      );
      auth.failNext = AuthFailureReason.weakPassword;
      await _press(tester, 'Create Account');
      await tester.pumpAndSettle();
      expect(auth.failNext, isNull, reason: 'the request reached the backend');
      expect(auth.currentUser, isNull);
      expect(find.textContaining('This password is too weak'), findsOneWidget);

      auth.failNext = AuthFailureReason.network;
      await _type(tester, 'signup-password', 'secret2');
      await _type(tester, 'signup-confirm', 'secret2');
      await _press(tester, 'Create Account');
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('account-form-error')), findsOneWidget);
      expect(
        find.text('No connection. Check your internet and try again.'),
        findsOneWidget,
      );
      expect(auth.currentUser, isNull);
    });

    testWidgets('a second submit while logging in is ignored', (tester) async {
      final auth = FakeAuthGateway()
        ..addAccount(uid: 'u1', email: 'ada@example.com', password: 'secret1');
      await _signedOut(tester, auth);
      auth.hold = Completer<void>();

      await _type(tester, 'login-email', 'ada@example.com');
      await _type(tester, 'login-password', 'secret1');
      await _press(tester, 'Log In');
      // The button shows a spinner now; submitting from the keyboard again
      // must not send a second request.
      await tester.showKeyboard(find.byKey(const ValueKey('login-password')));
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      expect(auth.signInCalls, 1);

      auth.hold!.complete();
      await _flush(tester);
      expect(auth.currentUser?.uid, 'u1');
    });

    testWidgets('password reset sends the link; a connection error stays in '
        'the form', (tester) async {
      final auth = FakeAuthGateway();
      await _signedOut(tester, auth);
      await _type(tester, 'login-email', 'ada@example.com');
      await tester.tap(find.text('Forgot password?'));
      await tester.pumpAndSettle();

      auth.failNext = AuthFailureReason.network;
      await _press(tester, 'Send Reset Link');
      expect(
        find.text('No connection. Check your internet and try again.'),
        findsOneWidget,
      );
      expect(find.text('Check your email'), findsNothing);

      await _press(tester, 'Send Reset Link');
      await tester.pump(const Duration(milliseconds: 300));
      expect(auth.resetEmails, ['ada@example.com']);
      expect(find.text('Check your email'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Back to Log In'));
      await tester.pumpAndSettle();
      expect(find.byType(LoginScreen), findsOneWidget);
    });
  });

  group('H2 SessionAccountService with the B1 profile contract', () {
    late FakeFirebaseFirestore db;
    late FirestoreUserDataRepository repository;
    late FakeAuthGateway auth;

    setUp(() {
      db = FakeFirebaseFirestore();
      repository = FirestoreUserDataRepository(db);
      auth = FakeAuthGateway()
        ..addAccount(
          uid: 'u1',
          email: 'ada@example.com',
          password: 'secret1',
          name: 'Ada',
        );
    });

    SessionAccountService service(DateTime now) => SessionAccountService(
      auth: auth,
      profiles: repository,
      clock: () => now,
    );

    test(
      'first goal creates users/{uid}; a retry overwrites nothing',
      () async {
        auth.emit('u1');
        expect(
          await service(DateTime(2026, 12, 9, 23, 30)).completeGoalSetup(2200),
          isNull,
        );
        final created = (await db.doc('users/u1').get()).data();
        expect(created, {
          ProfileFields.name: 'Ada',
          ProfileFields.email: 'ada@example.com',
          ProfileFields.dailyGoalKcal: 2200,
          ProfileFields.createdDay: '2026-12-09',
        });

        expect(
          await service(DateTime(2026, 12, 11)).completeGoalSetup(3000),
          isNull,
        );
        expect((await db.doc('users/u1').get()).data(), created);
      },
    );

    test('name typed on Sign Up is stored on the profile', () async {
      final accounts = service(DateTime(2026, 12, 9));
      await accounts.signUp(
        name: '  Grace Hopper ',
        email: 'grace@example.com',
        password: 'secret1',
      );
      await accounts.completeGoalSetup(2000);
      final uid = auth.currentUser!.uid;
      final data = (await db.doc('users/$uid').get()).data()!;
      expect(data[ProfileFields.name], 'Grace Hopper');
      expect(data[ProfileFields.email], 'grace@example.com');
    });

    test(
      'goal setup without a session or with a bad goal writes nothing',
      () async {
        final accounts = service(DateTime(2026, 12, 9));
        expect(
          (await accounts.completeGoalSetup(2000))?.message,
          'Your session ended. Log in again.',
        );
        auth.emit('u1');
        expect(
          (await accounts.completeGoalSetup(900))?.field,
          AccountField.form,
        );
        expect((await db.doc('users/u1').get()).exists, isFalse);
      },
    );
  });

  group('H2 error mapping', () {
    test('Firebase Auth codes map to form feedback', () {
      AccountFailure map(String code) => AccountFailure.fromAuth(
        AuthFailure(FirebaseAuthGateway.reasonFor(code), code),
      );
      for (final code in [
        'invalid-credential',
        'invalid-login-credentials',
        'wrong-password',
        'user-not-found',
      ]) {
        expect(map(code).field, AccountField.password, reason: code);
        expect(map(code).message, 'Email or password is incorrect.');
      }
      expect(map('email-already-in-use').field, AccountField.email);
      expect(map('weak-password').field, AccountField.password);
      expect(map('invalid-email').field, AccountField.email);
      expect(map('network-request-failed'), AccountFailure.connection);
      expect(map('too-many-requests').field, AccountField.form);
      expect(map('something-new').message, 'Something went wrong. Try again.');
    });
  });
}
