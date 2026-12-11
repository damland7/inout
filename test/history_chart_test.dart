import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inout_app/shared/models.dart';
import 'package:inout_app/shared/widgets/history_chart.dart';

void main() {
  testWidgets('chart compares eaten calories with the current goal', (
    tester,
  ) async {
    final days = [
      HistoryDay(
        date: DateTime(2026, 12, 10),
        eaten: 2100,
        burned: 300,
        remaining: 200,
        hasEntries: true,
        onTarget: true,
      ),
    ];
    Future<void> show(int goal) => tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: HistoryChart(days: days, goalKcal: goal),
        ),
      ),
    );
    await show(2000);
    expect(find.text('Goal 2,000'), findsOneWidget);
    expect(
      tester
          .widgetList<Semantics>(find.byType(Semantics))
          .any(
            (widget) =>
                widget.properties.label?.contains(
                  '1 of 1 days were over the 2000 kcal goal',
                ) ??
                false,
          ),
      isTrue,
    );
    await show(2200);
    expect(find.text('Goal 2,200'), findsOneWidget);
    expect(
      tester
          .widgetList<Semantics>(find.byType(Semantics))
          .any(
            (widget) =>
                widget.properties.label?.contains(
                  '0 of 1 days were over the 2200 kcal goal',
                ) ??
                false,
          ),
      isTrue,
    );
  });
}
