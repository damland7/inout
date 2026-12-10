import 'dart:async';

import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inout_app/app/app_routes.dart';
import 'package:inout_app/app/inout_app.dart';
import 'package:inout_app/data/firestore_food_catalog_repository.dart';
import 'package:inout_app/data/food_catalog_repository.dart';
import 'package:inout_app/features/food/food_list_screen.dart';
import 'package:inout_app/features/home_meal_routes.dart';
import 'package:inout_app/shared/app_services.dart';
import 'package:inout_app/shared/app_state.dart';
import 'package:inout_app/shared/models.dart';

class _Catalog implements FoodCatalogRepository {
  Completer<List<FoodItem>> request = Completer<List<FoodItem>>();
  int calls = 0;

  @override
  Future<List<FoodItem>> fetchFoods() {
    calls++;
    return request.future;
  }
}

Future<void> _open(WidgetTester tester, _Catalog repository) async {
  await tester.pumpWidget(
    InOutApp(
      services: createAppServices(state: InOutState(loggedIn: true)),
      initialRoute: AppRoutes.foodList,
      featureRoutes: {
        ...homeMealRoutes,
        AppRoutes.foodList: (_) => FoodListScreen(repository: repository),
      },
    ),
  );
}

String _fieldValue(WidgetTester tester, String field) => tester
    .widget<EditableText>(
      find.descendant(
        of: find.byKey(ValueKey(field)),
        matching: find.byType(EditableText),
      ),
    )
    .controller
    .text;

void main() {
  test('Firestore catalog adapter decodes valid documents only', () async {
    final db = FakeFirebaseFirestore();
    final repository = FirestoreFoodCatalogRepository(db);
    expect(await repository.fetchFoods(), isEmpty);
    await db.collection('foodCatalog').doc('yogurt').set({
      'name': 'Plain yogurt',
      'servingLabel': '100 g',
      'kcalPerServing': 64.125,
    });
    await db.collection('foodCatalog').doc('invalid').set({'name': 'Invalid'});

    final item = (await repository.fetchFoods()).single;
    expect(item.id, 'yogurt');
    expect(item.kcalPerServing, 64.125);
    expect(item.imageUrl, isEmpty);
  });

  testWidgets('catalog selection supplies the exact name and decimal kcal', (
    tester,
  ) async {
    final repository = _Catalog();
    await _open(tester, repository);
    expect(find.text('Loading foods…'), findsOneWidget);
    repository.request.complete([
      const FoodItem(
        id: 'yogurt',
        name: 'Plain yogurt',
        kcalPerServing: 64.125,
        servingLabel: '100 g',
        imageUrl: '',
      ),
    ]);
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.no_food_outlined), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('food-search')), 'YOG');
    await tester.pumpAndSettle();
    expect(repository.calls, 1);
    await tester.tap(find.byKey(const ValueKey('food-Plain yogurt')));
    await tester.pumpAndSettle();

    expect(_fieldValue(tester, 'meal-name'), 'Plain yogurt');
    expect(_fieldValue(tester, 'meal-kcal'), '64.125');
  });

  testWidgets(
    'failed requests can retry and an empty catalog allows custom food',
    (tester) async {
      final repository = _Catalog();
      await _open(tester, repository);
      repository.request.completeError(StateError('offline'));
      await tester.pumpAndSettle();
      expect(find.text('Could not load foods'), findsOneWidget);
      expect(find.byKey(const ValueKey('add-custom-food')), findsOneWidget);

      repository.request = Completer<List<FoodItem>>();
      await tester.tap(find.text('Retry'));
      await tester.pump();
      expect(find.text('Loading foods…'), findsOneWidget);
      expect(repository.calls, 2);
      repository.request.complete([]);
      await tester.pumpAndSettle();
      expect(find.text('No foods available'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('add-custom-food')));
      await tester.pumpAndSettle();
      expect(_fieldValue(tester, 'meal-name'), isEmpty);
      expect(_fieldValue(tester, 'meal-kcal'), isEmpty);
    },
  );
}
