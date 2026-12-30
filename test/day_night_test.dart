import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:reefsweep/src/api.dart';
import 'package:reefsweep/src/app_state.dart';
import 'package:reefsweep/src/app_theme.dart';
import 'package:reefsweep/src/day_night.dart';
import 'package:reefsweep/src/device_store.dart';
import 'package:reefsweep/src/models.dart';
import 'package:reefsweep/src/profiles_page.dart';
import 'package:reefsweep/src/profiles_models.dart';
import 'shared_zone_plan_test.dart' as fixture;

Map<String, dynamic> twoProfiles() {
  final data = fixture.snapshotJson();
  final list = List<dynamic>.of(data['profiles'] as List);
  data['profiles'] = list;
  data['zone_plan'] = {
    ...data['zone_plan'] as Map,
    'count': 2,
    'boundaries': [10]
  };
  for (var i = 0; i < 2; i++) {
    list[i] = {
      ...list[0] as Map,
      'id': i + 1,
      'name': i == 0 ? 'Lagune' : 'Mond',
      'active_mask': i == 0 ? 3 : 1,
      'zones': {
        'count': 2,
        'boundaries': [10],
        'speeds': [7, 12],
        'pauses': [375]
      }
    };
  }
  return data;
}

ReefAppState stepper(Map<String, dynamic> data, List<http.Request> writes) {
  final api = ReefApi(MockClient((request) async {
    if (request.method == 'POST') writes.add(request);
    final json = request.url.path.endsWith('device')
        ? {'ok': true, 'api_version': 1, 'device_id': 'test', 'motor_kind': 2}
        : request.method == 'GET'
            ? data
            : {'ok': true};
    return http.Response.bytes(utf8.encode(jsonEncode(json)), 200);
  }));
  final app = ReefAppState(api, ReefDeviceStore());
  app.devices['test'] = const ReefDevice(
      id: 'test',
      name: 'Pumpe',
      host: '192.168.1.50',
      profilesSupported: true,
      motorKind: ReefMotorKind.stepper);
  return app;
}

void main() {
  final writes = <http.Request>[];
  Future<void> start(WidgetTester t, Map<String, dynamic> data) async {
    writes.clear();
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(340, 700);
    addTearDown(t.view.reset);
    final app = stepper(data, writes);
    await t.pumpWidget(MaterialApp(
        theme: ReefAppTheme.dark(),
        home: ReefProfilesPage(state: app, deviceId: 'test')));
    await t.pumpAndSettle();
    expect(find.text('Tag & Nacht'), findsOneWidget);
    expect(writes, isEmpty);
  }

  Future<void> tap(WidgetTester t, String label) async {
    final f = find.text(label);
    await t.ensureVisible(f);
    await t.pumpAndSettle();
    await t.tap(f);
    await t.pumpAndSettle();
  }

  testWidgets(
      'Only writes changed profile and preserves revision, name and millisecond pause',
      (t) async {
    await start(t, twoProfiles());
    await tap(t, 'Tag · aktiv');
    await t.enterText(find.byKey(const Key('speed-1')), '8,5');
    await tap(t, 'Tag speichern');
    final f = writes.single.bodyFields;
    expect(f['id'], '1');
    expect(f['name'], 'Lagune');
    expect(f['icon_id'], '6');
    expect(f['speed1'], '7.0');
    expect(f['speed2'], '8.5');
    expect(f['pause1'], '375');
    expect(f['plan_revision'], '7');
  });
  testWidgets(
      'Inactive segment requires explicit activation, zero pause allowed',
      (t) async {
    await start(t, twoProfiles());
    await tap(t, 'Nacht');
    expect(find.byKey(const Key('speed-1')), findsNothing);
    await tap(t, 'Alle Abschnitte aktivieren');
    await t.enterText(find.byKey(const Key('stop-0')), '0');
    await tap(t, 'Nacht speichern');
    final f = writes.single.bodyFields;
    expect(f['id'], '2');
    expect(f['active_mask'], '3');
    expect(f['pause1'], '0');
  });
  testWidgets('Appending a point preserves old angles and needs confirmation',
      (t) async {
    await start(t, twoProfiles());
    await tap(t, 'Punkte & Grenzen');
    await tap(t, 'Punkt hinzufügen');
    await tap(t, 'Punkte speichern');
    expect(writes, isEmpty);
    await tap(t, 'Für alle übernehmen');
    final request = writes.single;
    expect(request.url.path, '/api/v1/zone-plan');
    expect(request.bodyFields['boundary1'], '10.0');
    expect(request.bodyFields['boundary2'], '35.0');
    expect(request.bodyFields.containsKey('speed1'), false);
  });
  testWidgets('Empty night slot can be created without changing day',
      (t) async {
    await start(t, fixture.snapshotJson());
    await tap(t, 'Nacht');
    await tap(t, 'Nacht speichern');
    expect(writes.single.bodyFields['id'], '2');
    expect(writes.single.bodyFields['name'], 'Nacht');
    expect(writes.single.bodyFields['configured'], '1');
  });
  testWidgets('Creates complementary day and night only on confirmation',
      (t) async {
    await start(t, twoProfiles());
    await tap(t, 'Zeitplan aus');
    expect(writes, isEmpty);
    await tap(t, 'Zeitplan aktivieren');
    expect(writes.single.bodyFields, {
      'enabled': '1',
      'count': '2',
      'start0': '480',
      'end0': '1200',
      'profile0': '1',
      'start1': '1200',
      'end1': '480',
      'profile1': '2'
    });
  });
  testWidgets('Complex plan opens full editor with no writes', (t) async {
    final data = twoProfiles();
    data['schedule'] = {
      'enabled': true,
      'entries': [
        {'profile_id': 1, 'start_minute': 0, 'end_minute': 0}
      ]
    };
    await start(t, data);
    await tap(t, 'Zeitplan aktiv');
    expect(find.byType(NavigationBar), findsOneWidget);
    await t.pageBack();
    await t.pumpAndSettle();
    expect(find.text('Tag & Nacht'), findsOneWidget);
    expect(writes, isEmpty);
  });
  test('Recognizes reversed order and retains exact minutes', () {
    const schedule = ReefDailySchedule(enabled: false, entries: [
      ReefScheduleEntry(startMinute: 1234, endMinute: 405, profileId: 2),
      ReefScheduleEntry(startMinute: 405, endMinute: 1234, profileId: 1)
    ]);
    expect(dayNightTimes(schedule), (day: 405, night: 1234));
  });
}
