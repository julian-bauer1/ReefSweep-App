import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reefsweep/src/drive_current.dart';

void main() {
  test('SG_TOUCH diagnosis distinguishes per-run counters', () {
    final text = formatLastFault({
      'type': 'CYCLIC', 'phase': 'SG_TOUCH', 'cause': 'WATCHDOG_OR_MISSED_SG',
      'run': 6, 'ms': 750438, 'trip': 5, 'pulses': 288, 'sg_n': 33,
      'min_sg': 4, 'last_sg': 50, 'gap_steps': 8, 'timeout': 0,
      'failed': 0, 'irun_ma': 250,
    });
    expect(text, contains('0:12:30'));
    expect(text, contains('288 Pulse'));
    expect(text, contains('SG min. 4'));
    expect(text, contains('0 Timeouts'));
    expect(text, contains('Kein gültiger Anschlag'));
  });

  testWidgets('800 mA requires explicit RMS confirmation', (tester) async {
    final writes = <String>[];
    await tester.pumpWidget(MaterialApp(home: Scaffold(body:
      SingleChildScrollView(child: DriveCurrentPanel(
        maxMa: 800, automatic: 400, manual: 250, editable: true, busy: false,
        onSave: (a, m) async { writes.add('$a/$m'); },
      )),
    )));
    final field = find.byType(DropdownButtonFormField<int>).first;
    await tester.tap(field);
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView).last, const Offset(0, -420));
    await tester.pumpAndSettle();
    await tester.tap(find.text('800 mA').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Fahrströme speichern'));
    await tester.pumpAndSettle();
    expect(find.textContaining('1,13 A Spitze'), findsOneWidget);
    expect(writes, isEmpty);
    await tester.tap(find.text('Werte speichern'));
    await tester.pumpAndSettle();
    expect(writes, ['800/250']);
  });

  testWidgets('drive current requires stop and explicit confirmation', (tester) async {
    final writes = <String>[];
    Widget view(bool idle) => MaterialApp(home: Scaffold(body:
      SingleChildScrollView(child: DriveCurrentPanel(
        automatic: 250, manual: 250, editable: idle, busy: false,
        onSave: (a, m) async { writes.add('$a/$m'); },
      )),
    ));
    await tester.pumpWidget(view(false));
    final fields = find.byType(DropdownButtonFormField<int>);
    expect(tester.widget<DropdownButtonFormField<int>>(fields.first).onChanged, isNull);
    await tester.pumpWidget(view(true));
    await tester.tap(fields.first);
    await tester.pumpAndSettle();
    expect(find.text('800 mA'), findsNothing);
    await tester.tap(find.text('300 mA').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Fahrströme speichern'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Abbrechen'));
    await tester.pumpAndSettle();
    expect(writes, isEmpty);
    await tester.tap(find.text('Fahrströme speichern'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Werte speichern'));
    await tester.pumpAndSettle();
    expect(writes, ['300/250']);
  });
}
