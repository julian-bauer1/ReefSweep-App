import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reefsweep/src/arc.dart';
import 'package:reefsweep/src/models.dart';

void main() {
  for (final span in [180.0, 325.0, 360.0]) {
    testWidgets('Vertical drag locks the original point on a $span degree arc',
        (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(360, 650);
      addTearDown(t.view.reset);
      final scroll = ScrollController();
      addTearDown(scroll.dispose);
      final handles = [-span / 2, 65.0, span / 2];
      final calls = <int>[];
      await t.pumpWidget(MaterialApp(
          home: Scaffold(
              body: ListView(controller: scroll, children: [
        const SizedBox(height: 100),
        StatefulBuilder(
            builder: (context, change) => ReefArcEditor(
                zones: ReefZones(
                    left: -span / 2,
                    right: span / 2,
                    count: 2,
                    boundaries: [handles[1]],
                    speeds: const [3, 5],
                    pauses: const [0],
                    minSafety: -span / 2,
                    maxSafety: span / 2),
                position: 0,
                handles: [...handles],
                onHandleChanged: (i, value) => change(() {
                      calls.add(i);
                      handles[i] = value;
                    }))),
        const SizedBox(height: 800),
      ]))));
      final rect = t.getRect(find.byType(ReefArcEditor));
      final center = span > 200
          ? rect.center
          : rect.topLeft + Offset(rect.width / 2, rect.height * .78);
      final r = span > 200 ? rect.width * .34 : rect.height * .6;
      final point = center + Offset.fromDirection(-25 * math.pi / 180, r);
      final touch = point + const Offset(-17, 5);
      await t.tapAt(touch);
      await t.pump();
      expect(calls, isEmpty);
      final g = await t.startGesture(touch);
      await g.moveBy(const Offset(0, -2));
      await t.pump();
      expect(find.text('Punkt 1'), findsOneWidget);
      expect(calls, isEmpty);
      final extra = await t.startGesture(center);
      await extra.moveBy(const Offset(0, -40));
      await extra.up();
      for (var i = 0; i < 6; i++) {
        await g.moveBy(const Offset(0, -6));
        await t.pump();
      }
      expect(scroll.offset, 0);
      expect(calls, isNotEmpty);
      expect(calls, everyElement(1));
      final diff = point - center - const Offset(0, 38);
      expect(handles[1], closeTo(90 + diff.direction * 180 / math.pi, 0.01));
      await g.cancel();
      await t.pump();
      expect(find.text('Punkt 1'), findsNothing);
      if (span == 360) {
        for (final index in [0, 2]) {
          calls.clear();
          final seam = await t
              .startGesture(center + Offset(0, r + (index == 0 ? -10 : 10)));
          await seam.moveBy(Offset(index == 0 ? 8 : -8, 0));
          await seam.up();
          await t.pump();
          expect(calls, [index]);
          expect(
              handles[index], index == 0 ? lessThan(-180) : greaterThan(180));
        }
      }
      await t.dragFrom(center, const Offset(0, -80));
      await t.pumpAndSettle();
      expect(scroll.offset, greaterThan(0));
    });
  }
}
