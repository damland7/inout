import 'dart:async';

import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inout_app/app/app_routes.dart';
import 'package:inout_app/app/inout_app.dart';
import 'package:inout_app/data/account_sync.dart';
import 'package:inout_app/data/auth_session.dart';
import 'package:inout_app/data/firestore_user_data_repository.dart';
import 'package:inout_app/features/food_workout_appearance_routes.dart';
import 'package:inout_app/features/home/home_screen.dart';
import 'package:inout_app/shared/app_services.dart';
import 'package:inout_app/shared/app_state.dart';
import 'package:inout_app/shared/calculations.dart';
import 'package:inout_app/shared/models.dart';

import 'support/fake_backend.dart';

final _today = DateTime(2026, 12, 10);
final _yesterday = DateTime(2026, 12, 9);
const _save = ValueKey('workout-save');

class _Session {
  final auth = FakeAuthGateway();
  final data = FakeUserData();
  final state = InOutState(clock: () => _today, seedDemoData: false);
  late final session = AuthSession(auth);
  late final AccountSync sync;

  _Session() {
    sync = AccountSync(session: session, repository: data, state: state);
    addTearDown(state.dispose);
    addTearDown(session.dispose);
    addTearDown(sync.dispose);
  }

  void signIn(String uid) => auth.emit(uid);
}

WorkoutEntry _workout({double kcal = 500}) => WorkoutEntry(
  id: 'run-1',
  activity: 'Running',
  minutes: 30,
  kcalBurned: kcal,
  date: _yesterday,
);

Future<void> _flush() => Future<void>.delayed(Duration.zero);

Future<void> _openHome(WidgetTester tester, _Session session) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(800, 1000);
  addTearDown(tester.view.reset);
  session.signIn('A');
  await tester.pump();
  session.state.selectDate(_yesterday);
  await tester.pumpWidget(
    InOutApp(
      services: createAppServices(state: session.state),
      initialRoute: AppRoutes.home,
      homeBuilder: (_) => const HomeScreen(),
      featureRoutes: foodWorkoutAppearanceRoutes,
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<void> _openCreate(WidgetTester tester) async {
  tester
      .state<NavigatorState>(find.byType(Navigator))
      .pushNamed(
        AppRoutes.workoutEditor,
        arguments: WorkoutEditorArguments(date: _yesterday),
      );
  await tester.pumpAndSettle();
  await _tap(tester, find.byKey(const ValueKey('workout-activity')));
  await _tap(tester, find.text('Running').last);
  await tester.enterText(find.byKey(const ValueKey('workout-duration')), '30');
  await tester.enterText(find.byKey(const ValueKey('workout-kcal')), '500');
}

void main() {
  test(
    'Firestore adapter round-trips workouts under the account path',
    () async {
      final db = FakeFirebaseFirestore();
      final repository = FirestoreUserDataRepository(db);
      final date = DateTime(2020, 2, 29);
      WorkoutEntry entry(double kcal) => WorkoutEntry(
        id: 'run-1',
        activity: 'Running',
        minutes: 30,
        kcalBurned: kcal,
        date: date,
      );
      final document = db.doc('users/A/workouts/run-1');

      await repository.saveWorkout('A', entry(500), isNew: true);
      final original = (await document.get()).data()!;
      expect(original['day'], '2020-02-29');
      expect(original['addedAt'], isA<int>());
      await repository.saveWorkout('A', entry(500.25), isNew: false);
      expect((await document.get()).data()!['addedAt'], original['addedAt']);
      final edited = (await repository.watchWorkouts('A').first).single;
      expect(edited.id, 'run-1');
      expect(edited.date, date);
      expect(edited.kcalBurned, 500.25);
      expect(await repository.watchWorkouts('B').first, isEmpty);

      await repository.deleteWorkout('A', edited.id);
      expect((await document.get()).exists, isFalse);
      await repository.saveWorkout('A', edited, isNew: true);
      expect((await repository.watchWorkouts('A').first).single.date, date);
    },
  );

  testWidgets(
    'awaits a single create and updates yesterday in Home and History',
    (tester) async {
      final flow = _Session();
      await _openHome(tester, flow);
      await _openCreate(tester);

      final pending = Completer<void>();
      flow.data.holdWorkoutWrite = pending;
      final save = find.byKey(_save);
      await tester.ensureVisible(save);
      await tester.tap(save);
      await tester.tap(save);
      await tester.pump();
      expect(flow.data.workoutWriteAttempts, 1);
      expect(flow.state.workouts, isEmpty);
      expect(find.text('Workout saved'), findsNothing);

      pending.complete();
      await tester.pumpAndSettle();
      expect(find.text('Workout saved'), findsOneWidget);
      await _tap(tester, find.byKey(const ValueKey('workout-saved-ok')));

      final saved = flow.data.workouts['A']!.single;
      expect(saved.minutes, 30);
      expect(saved.kcalBurned, 500);
      expect(saved.date, _yesterday);
      expect(flow.state.selectedDate, _yesterday);
      expect(find.byKey(ValueKey('home-workout-${saved.id}')), findsOneWidget);
      const calculations = InOutCalculations();
      final yesterday = calculations
          .history(
            endingOn: _today,
            profile: flow.state.profile,
            meals: flow.state.meals,
            workouts: flow.state.workouts,
          )
          .days
          .firstWhere((day) => day.date == _yesterday);
      expect(yesterday.burned, 500);
      expect(yesterday.remaining, 2500);
      await _tap(tester, find.byKey(const ValueKey('nav-history')));
      expect(
        find.byKey(const ValueKey('history-day-2026-12-9')),
        findsOneWidget,
      );
    },
  );

  testWidgets('rejection leaves the workout form open without success', (
    tester,
  ) async {
    final flow = _Session();
    await _openHome(tester, flow);
    await _openCreate(tester);
    flow.data.failNextWorkoutWrite = StateError('permission denied');
    await _tap(tester, find.byKey(_save));

    expect(find.byKey(const ValueKey('workout-write-error')), findsOneWidget);
    expect(find.text('Workout saved'), findsNothing);
    expect(find.text('Add Workout'), findsOneWidget);
    expect(flow.state.workouts, isEmpty);
    expect(flow.data.writes, isEmpty);
  });

  testWidgets(
    'edit preserves ID, date and decimal calories, then Home undo restores',
    (tester) async {
      final flow = _Session();
      await _openHome(tester, flow);
      flow.data.emitWorkouts('A', [_workout(kcal: 500.25)]);
      await tester.pumpAndSettle();

      final card = find.byKey(const ValueKey('home-workout-run-1'));
      await _tap(tester, card);
      final field = find.descendant(
        of: find.byKey(const ValueKey('workout-kcal')),
        matching: find.byType(EditableText),
      );
      expect(tester.widget<EditableText>(field).controller.text, '500.25');
      await tester.enterText(
        find.byKey(const ValueKey('workout-duration')),
        '35',
      );
      await _tap(tester, find.byKey(_save));
      await _tap(tester, find.byKey(const ValueKey('workout-saved-ok')));

      await _tap(tester, find.byKey(const ValueKey('home-delete-run-1')));
      await _tap(tester, find.byKey(const ValueKey('home-delete-confirm')));
      expect(card, findsNothing);
      expect(flow.data.workouts['A'], isEmpty);
      await _tap(tester, find.text('UNDO'));
      final restored = flow.data.workouts['A']!.single;
      expect(restored.id, 'run-1');
      expect(restored.date, _yesterday);
      expect(restored.minutes, 35);
      expect(restored.kcalBurned, 500.25);
      expect(card, findsOneWidget);
      expect(flow.data.writes, [
        'saveWorkout A run-1 edit',
        'deleteWorkout A run-1',
        'saveWorkout A run-1 new',
      ]);
    },
  );

  testWidgets('a stale undo cannot restore a workout into another session', (
    tester,
  ) async {
    final flow = _Session();
    await _openHome(tester, flow);
    flow.data.emitWorkouts('A', [_workout()]);
    await tester.pumpAndSettle();
    await _tap(tester, find.byKey(const ValueKey('home-delete-run-1')));
    await _tap(tester, find.byKey(const ValueKey('home-delete-confirm')));
    flow.signIn('B');
    await tester.pumpAndSettle();
    await _tap(tester, find.text('UNDO'));
    expect(flow.state.workouts, isEmpty);
    expect(flow.data.workouts['B'], isNull);
    expect(flow.data.writes, ['deleteWorkout A run-1']);
  });

  testWidgets('editor delete and undo report rejected writes', (tester) async {
    final flow = _Session();
    await _openHome(tester, flow);
    flow.data.emitWorkouts('A', [_workout()]);
    await tester.pumpAndSettle();
    await _tap(tester, find.byKey(const ValueKey('home-workout-run-1')));
    final delete = find.byKey(const ValueKey('workout-delete'));
    final confirm = find.byKey(const ValueKey('workout-delete-confirm'));

    flow.data.failNextWorkoutWrite = StateError('delete denied');
    await _tap(tester, delete);
    await _tap(tester, confirm);
    expect(
      find.text('Workout could not be deleted. Try again.'),
      findsOneWidget,
    );
    expect(find.text('Workout deleted'), findsNothing);
    expect(flow.state.workouts.single.id, 'run-1');

    await _tap(tester, delete);
    await _tap(tester, confirm);
    expect(flow.state.workouts, isEmpty);
    expect(find.text('Workout deleted'), findsOneWidget);

    flow.data.failNextWorkoutWrite = StateError('restore denied');
    await _tap(tester, find.text('UNDO'));
    expect(
      find.text('Workout could not be restored. Try again.'),
      findsOneWidget,
    );
    expect(flow.state.workouts, isEmpty);
    expect(flow.data.workouts['A'], isEmpty);
  });

  test(
    'undo uses the deleted version and preserves an existing replacement',
    () async {
      final flow = _Session();
      flow.signIn('A');
      await _flush();
      flow.data.emitWorkouts('A', [_workout(kcal: 525)]);
      await _flush();

      final deleted = (await flow.state.deleteWorkout('run-1'))!;
      expect(deleted.kcalBurned, 525);
      expect(await flow.state.deleteWorkout('run-1'), isNull);

      flow.data.emitWorkouts('A', [_workout(kcal: 600)]);
      await _flush();
      await flow.state.restoreWorkout(deleted);
      expect(flow.state.workouts.single.kcalBurned, 600);
      expect(flow.data.workouts['A']!.single.kcalBurned, 600);
      expect(flow.data.writes, ['deleteWorkout A run-1']);
    },
  );

  test(
    'pending edits and old snapshots stay scoped across A → B → A',
    () async {
      final flow = _Session();
      flow.signIn('A');
      await _flush();
      flow.data.emitWorkouts('A', [_workout()]);
      await _flush();
      final pending = Completer<void>();
      flow.data.holdWorkoutWrite = pending;
      final save = flow.state.saveWorkout(_workout(kcal: 550));
      final failure = expectLater(save, throwsStateError);
      flow.data.emitWorkouts('A', [_workout(kcal: 550)]);
      await _flush();
      expect(flow.state.workouts.single.kcalBurned, 500);

      flow.signIn('B');
      await _flush();
      flow.data.emitWorkouts('A', [_workout(kcal: 600)]);
      flow.data.emitWorkouts('B', [_workout(kcal: 200)]);
      await _flush();
      expect(flow.state.workouts.single.kcalBurned, 200);

      flow.signIn('A');
      await _flush();
      expect(flow.state.workouts, isEmpty);
      pending.complete();
      await failure;
      await _flush();
      expect(flow.data.writes, ['saveWorkout A run-1 edit']);
      expect(flow.data.workouts['B']!.single.kcalBurned, 200);
      // A's new subscription can independently receive its own saved document.
      expect(flow.state.workouts.single.kcalBurned, 550);
    },
  );
}
