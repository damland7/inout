import 'dart:async';

import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inout_app/app/inout_app.dart';
import 'package:inout_app/app/app_routes.dart';
import 'package:inout_app/features/home/home_screen.dart';
import 'package:inout_app/data/account_sync.dart';
import 'package:inout_app/data/auth_session.dart';
import 'package:inout_app/data/firestore_schema.dart';
import 'package:inout_app/data/firestore_user_data_repository.dart';
import 'package:inout_app/shared/app_state.dart';
import 'package:inout_app/shared/app_services.dart';

import 'support/fake_backend.dart';

class _PendingSaveState extends InOutState {
  final save = Completer<void>();
  int calls = 0;
  @override
  Future<void> updateProfile({
    required String name,
    required int dailyGoalKcal,
  }) {
    calls++;
    return save.future;
  }
}

void main() {
  testWidgets('Home and History rebuild from the same edited goal', (
    tester,
  ) async {
    final state = InOutState(loggedIn: true);
    await tester.pumpWidget(
      InOutApp(
        services: createAppServices(state: state),
        homeBuilder: (_) => const HomeScreen(),
      ),
    );
    await state.updateProfile(name: 'Ada', dailyGoalKcal: 1900);
    await tester.pumpAndSettle();
    expect(find.textContaining('1,900 goal'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('nav-history')));
    await tester.pumpAndSettle();
    expect(find.text('Goal 1,900'), findsOneWidget);
  });
  test(
    'signed-in profile edit persists across a fresh state and session',
    () async {
      final db = FakeFirebaseFirestore();
      final repo = FirestoreUserDataRepository(db);
      await repo.createProfileIfAbsent(
        'a',
        AccountProfile(
          name: 'Ada',
          email: 'a@example.com',
          dailyGoalKcal: 2000,
          createdAt: DateTime(2026, 12, 8),
        ),
      );
      for (final first in [true, false]) {
        final state = InOutState();
        final auth = FakeAuthGateway();
        final session = AuthSession(auth);
        final sync = AccountSync(
          session: session,
          repository: repo,
          state: state,
        );
        final ready = Completer<void>();
        sync.addListener(() {
          if (sync.hasProfileFor('a') && !ready.isCompleted) ready.complete();
        });
        auth.emit('a');
        await ready.future.timeout(const Duration(seconds: 5));
        if (first) {
          expect(state.profile.dailyGoalKcal, 2000);
          final updated = Completer<void>();
          state.addListener(() {
            if (state.profile.dailyGoalKcal == 1900 && !updated.isCompleted) {
              updated.complete();
            }
          });
          await state.updateProfile(name: 'Ada K', dailyGoalKcal: 1900);
          await updated.future.timeout(const Duration(seconds: 5));
        }
        expect(state.profile.name, 'Ada K');
        expect(state.profile.dailyGoalKcal, 1900);
        expect(state.profile.email, 'a@example.com');
        sync.dispose();
        session.dispose();
        state.dispose();
      }
    },
  );
  testWidgets('pending write locks form and rejected write preserves edits', (
    tester,
  ) async {
    final state = _PendingSaveState()..logIn();
    await tester.pumpWidget(
      InOutApp(
        services: createAppServices(state: state),
        initialRoute: AppRoutes.editProfile,
      ),
    );
    final goal = find.byKey(const ValueKey('profile-goal'));
    await tester.enterText(goal, '1900');
    final save = find.text('Save Changes');
    await tester.ensureVisible(save);
    await tester.tap(save);
    await tester.tap(save);
    await tester.pump();
    expect(state.calls, 1);
    expect(
      tester
          .widget<EditableText>(
            find.descendant(of: goal, matching: find.byType(EditableText)),
          )
          .readOnly,
      isTrue,
    );
    state.save.completeError(StateError('permission-denied'));
    await tester.pumpAndSettle();
    expect(
      find.text('Could not save your profile. Please try again.'),
      findsOneWidget,
    );
    expect(tester.widget<TextFormField>(goal).controller!.text, '1900');
    expect(
      tester
          .widget<EditableText>(
            find.descendant(of: goal, matching: find.byType(EditableText)),
          )
          .readOnly,
      isFalse,
    );
    expect(find.text('Save Changes'), findsOneWidget);
  });
}
