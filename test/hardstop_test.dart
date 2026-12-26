import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reefsweep/src/sg_debug.dart';

void main() {
  testWidgets('Only manual start and a separate center check', (tester) async {
    final sides = <int>[];
    int checks = 0;
    Widget view(Map<String, dynamic> state) => MaterialApp(home: Scaffold(
      body: HardStopControls(
        data: {'steps_per_rev': 3200, 'travel_deg': 325, ...state},
        busy: false,
        start: sides.add,
        confirm: () => checks++,
      ),
    ));
    await tester.pumpWidget(view({}));
    expect(sides, isEmpty);
    await tester.tap(find.text('Zum linken Anschlag'));
    await tester.tap(find.text('Zum rechten Anschlag'));
    expect(sides, [-1, 1]);
    await tester.pumpWidget(view({'referencing': true}));
    expect(find.byType(FilledButton), findsNothing);
    await tester.pumpWidget(view({'referencing': true, 'verify_center': true}));
    expect(find.byType(FilledButton), findsOneWidget);
    await tester.tap(find.text('Kontakt und Mitte bestätigen'));
    expect(checks, 1);
    await tester.pumpWidget(view({'referenced': true}));
    expect(find.byType(FilledButton), findsNothing);
    await tester.pumpWidget(view({'travel_deg': 180}));
    expect(find.byType(FilledButton), findsNothing);
  });
}
