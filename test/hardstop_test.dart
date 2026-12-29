import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reefsweep/src/sg_debug.dart';

void main() {
  testWidgets('Boot history distinguishes RTC samples and older flash data', (tester) async {
    Widget view(String source, int boot) => MaterialApp(home: Scaffold(
      body: SingleChildScrollView(child: BootDiagnostics({
        'boot': 4, 'reset': 'External System', 'source': source, 'rtc': 1,
        'flash': 1, 'fault_boot': boot, 'cause': 'HOLD_LOST', 'phase': 'READY_HOLD',
        'prev_mode': 'AUTO', 'prev_state': 'READY_HOLD', 'prev_ms': 75060886,
        'boot_epoch': 0, 'ms': 5000, 'min_heap': 12000,
      })),
    ));
    await tester.pumpWidget(view('RTC', 3));
    expect(find.textContaining('RTC-Probe'), findsOneWidget);
    expect(find.textContaining('HOLD_LOST'), findsOneWidget);
    expect(find.textContaining('20:51:00'), findsOneWidget);
    await tester.pumpWidget(view('FLASH', 0));
    expect(find.textContaining('letzter Modus vor Reset unbekannt'), findsOneWidget);
    expect(find.text('Kein Motorfehler gespeichert'), findsOneWidget);
    expect(find.textContaining('1970'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Only manual start and a separate center check', (tester) async {
    final sides = <int>[];
    int checks = 0;
    Widget view(Map<String, dynamic> state) => MaterialApp(home: Scaffold(
      body: HardStopControls(
        data: {'steps_per_rev': 3200, 'travel_deg': 325, ...state},
        busy: false,
        start: sides.add,
        across: (v) => sides.add(2*v),
        confirm: () => checks++,
      ),
    ));
    const full = {'hard_auto_path':true};
    await tester.pumpWidget(view(full));
    expect(find.byType(FilledButton), findsNWidgets(2));
    expect(find.text('Zum linken Anschlag'), findsNothing);
    await tester.tap(find.text('Links referenzieren'));
    await tester.tap(find.text('Rechts referenzieren'));
    expect(sides, [-1,1]);
    sides.clear();
    for (final phase in ['HARD_LEFT','HARD_RIGHT','HARD_CENTER']) {
      await tester.pumpWidget(view({...full, 'referencing':true, 'driver_state':phase}));
      expect(find.byType(FilledButton), findsNothing);
      expect(find.text('Anschlag erreicht'), findsNothing);
      expect(checks, 0);
    }
    expect(find.text('Automatische Rückfahrt zur Mitte'), findsOneWidget);
    await tester.pumpWidget(view({}));
    expect(sides, isEmpty);
    await tester.tap(find.text('Zum linken Anschlag'));
    await tester.tap(find.text('Zum rechten Anschlag'));
    expect(sides, [-1, 1]);
    expect(find.text('Von links nach rechts'), findsNothing);
    await tester.pumpWidget(view({'hard_full':true}));
    await tester.tap(find.text('Von links nach rechts'));
    await tester.tap(find.text('Von rechts nach links'));
    expect(sides, [-1, 1, 2, -2]);
    await tester.pumpWidget(view({'referencing': true}));
    expect(find.byType(FilledButton), findsNothing);
    await tester.pumpWidget(view({'referencing': true, 'verify_center': true}));
    expect(find.byType(FilledButton), findsOneWidget);
    await tester.tap(find.text('Mitte bestätigen'));
    expect(checks, 1);
    await tester.pumpWidget(view({'referenced': true}));
    expect(find.byType(FilledButton), findsNothing);
    await tester.pumpWidget(view({'travel_deg': 180}));
    expect(find.byType(FilledButton), findsNothing);
  });
}
