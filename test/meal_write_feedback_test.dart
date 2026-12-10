import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inout_app/app/app_routes.dart';
import 'package:inout_app/app/inout_app.dart';
import 'package:inout_app/features/home_meal_routes.dart';
import 'package:inout_app/shared/app_services.dart';
import 'package:inout_app/shared/app_state.dart';
import 'package:inout_app/shared/models.dart';

final _today = DateTime(2026, 12, 10);

class _ControlledMealState extends InOutState {
  _ControlledMealState()
    : super(clock: () => _today, loggedIn: true, seedDemoData: false);

  int saveCalls = 0;
  Object? saveFailure;
  Completer<void>? holdSave;

  @override
  Future<void> saveMeal(MealEntry entry) async {
    saveCalls++;
    final pending = holdSave;
    if (pending != null) await pending.future;
    final failure = saveFailure;
    saveFailure = null;
    if (failure != null) throw failure;
    await super.saveMeal(entry);
  }
}

Future<void> _open(WidgetTester tester, _ControlledMealState state) async {
  await tester.pumpWidget(
    InOutApp(
      services: createAppServices(state: state),
      initialRoute: AppRoutes.mealEditor,
      featureRoutes: homeMealRoutes,
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _enterManualMeal(WidgetTester tester) async {
  await tester.enterText(
    find.byKey(const ValueKey('meal-name')),
    'Lentil soup',
  );
  await tester.enterText(find.byKey(const ValueKey('meal-kcal')), '180');
}

void main() {
  testWidgets('rejected save shows an error and never shows success', (
    tester,
  ) async {
    final state = _ControlledMealState()
      ..saveFailure = StateError('permission denied');
    await _open(tester, state);
    await _enterManualMeal(tester);

    final save = find.byKey(const ValueKey('meal-save'));
    await tester.ensureVisible(save);
    await tester.pumpAndSettle();
    await tester.tap(save);
    await tester.pumpAndSettle();

    expect(state.saveCalls, 1);
    expect(state.meals, isEmpty);
    expect(find.byKey(const ValueKey('meal-write-error')), findsOneWidget);
    expect(find.text('Meal saved'), findsNothing);
  });

  testWidgets('double tap while saving creates one catalog meal', (
    tester,
  ) async {
    final state = _ControlledMealState()..holdSave = Completer<void>();
    await _open(tester, state);
    const food = FoodItem(
      id: 'catalog-soup',
      name: 'Catalog soup',
      servingLabel: '1 bowl',
      kcalPerServing: 180,
      imageUrl: '',
    );
    tester
        .state<NavigatorState>(find.byType(Navigator))
        .pushNamed(
          AppRoutes.mealEditor,
          arguments: MealEditorArguments(food: food, date: _today),
        );
    await tester.pumpAndSettle();

    final save = find.byKey(const ValueKey('meal-save'));
    await tester.ensureVisible(save);
    await tester.pumpAndSettle();
    await tester.tap(save);
    await tester.pump();
    await tester.tap(save);
    await tester.pump();

    expect(state.saveCalls, 1);
    expect(state.meals, isEmpty);
    state.holdSave!.complete();
    await tester.pumpAndSettle();

    expect(state.saveCalls, 1);
    expect(state.meals, hasLength(1));
    expect(state.meals.single.foodName, 'Catalog soup');
    expect(find.text('Meal saved'), findsOneWidget);
  });
}
