import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:reefsweep/src/api.dart';
import 'package:reefsweep/src/app_state.dart';
import 'package:reefsweep/src/device.dart';
import 'package:reefsweep/src/device_store.dart';
import 'package:reefsweep/src/models.dart';
import 'package:reefsweep/src/servo_model.dart';
import 'package:reefsweep/src/servo_editor.dart';
import 'package:reefsweep/src/servo_service.dart';

// Generated from the unmodified Servo dd0c447 native api and bridge tests.
final fixture =
    jsonDecode(File('test/fixtures/servo022.json').readAsStringSync())
        as Map<String, dynamic>;
Map<String, dynamic> doc(String field) =>
    Map<String, dynamic>.from(fixture[field] as Map);
final device = ReefDevice.fromJson(doc('device'), '192.168.1.40');
final initial = ServoSnapshot.parse(doc('state'));
final saved = ServoSnapshot.parse(doc('saved'));
const code = '0123456789abcdef';
http.Response reply(Object json, [int status = 200]) =>
    http.Response.bytes(utf8.encode(jsonEncode(json)), status);

class FakeController {
  Map<String, dynamic> state = doc('state'), identity = doc('device');
  final posts = <http.Request>[];
  int configStatus = 200;
  late final api = ReefApi(MockClient((req) async {
    if (req.method == 'POST') posts.add(req);
    switch (req.url.path) {
      case '/api/v1/device':
        return reply(identity);
      case '/api/v1/status':
        return reply(doc('status'));
      case '/api/v1/live':
        return reply({...doc('live'), 'm': 'STOPPED', 'f': 0});
      case '/state':
        return reply(state);
      case '/config':
        return reply(doc('saved'), configStatus);
      case '/api/v1/action':
        return reply({'ok': true});
      case '/info':
        return http.Response('Servo 0.2.2', 200);
      case '/api/v1/wifi/status':
        return reply({'ok': true, 'device_id': device.id, 'wifi_ssid': 'Riff'});
      case '/wifi':
        return reply({'ok': true}, 202);
      case '/update':
        return http.Response('Update abgeschlossen', 200);
      default:
        throw StateError('Unexpected endpoint: ${req.url}');
    }
  }));
}

class MemoryStore extends ReefDeviceStore {
  @override
  Future<void> save(List<ReefDevice> devices) async {}
}

void main() {
  late FakeController controller;
  setUp(() {
    controller = FakeController();
  });
  tearDown(() => controller.api.close());
  test('servo capabilities persist, legacy servo and stepper are isolated', () {
    expect(device.isServoController, isTrue);
    expect(device.zonesWritable, isFalse);
    expect(
        ReefDevice.fromStorage(device.copyWith(name: 'Riff').toStorage())
            .isServoController,
        isTrue);
    expect(device.copyWith(motorKind: ReefMotorKind.stepper).isServoController,
        isFalse);
    expect(
        ReefDevice.fromJson({
          ...doc('device'),
          'capabilities': {'calibration': true}
        }, 'reef.local')
            .isServoController,
        isFalse);
  });
  test(
      '38 entries round trip in firmware order, points sorted only for drawing',
      () {
    final c = initial.config;
    expect(c.csv, (doc('state')['v'] as List).join(','));
    expect(c.zones(0).boundaries, [-12, 0, 25]);
    expect(c.zones(0).pauses, [1000, 3000, 120000]);
    expect(c.edit({0: 0, 30: 1, 31: -15}).csv, saved.config.csv);
    expect(c.edit({0: 0, 30: 1, 31: -15}).zones(1).speeds, [1.0]);
    expect(
        () => ServoSnapshot.parse({
              ...doc('state'),
              'v': [1]
            }),
        throwsFormatException);
    expect(() => ServoSnapshot.parse({...doc('state'), 'id': -1}),
        throwsFormatException);
  });
  test('Servo 0.2.3 accepts full calibration and live PWM', () {
    final c = initial.config.edit({4: 500, 5: 1500, 6: 2500});
    expect(c.validate(), isNull);
    expect(c.edit({4: 499}).validate(), isNotNull);
    expect(c.edit({6: 2501}).validate(), isNotNull);
    ServoSnapshot read(int us) => ServoSnapshot.parse(
        {...doc('state'), 'v': c.values, 'pwm': us});
    for (final us in [0, 500, 1500, 2001, 2500]) {
      expect(read(us).pwm, us);
    }
    expect(() => read(2501), throwsFormatException);
  });
  testWidgets('enter both full travel endpoints with PWM off', (tester) async {
    await tester.pumpWidget(MaterialApp(
        home: ServoEditor(
            api: controller.api, device: device, calibration: true)));
    await tester.pumpAndSettle();
    for (final entry in {'Untergrenze': '500', 'Obergrenze': '2500'}.entries) {
      await tester.ensureVisible(find.text(entry.key));
      await tester.tap(find.text(entry.key));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), entry.value);
      await tester.tap(find.text('Übernehmen'));
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsNothing);
      expect(find.text('${entry.value} µs'), findsOneWidget);
    }
  });
  test('limits, duplicates, disabled slots, PWM margin and real speed units',
      () {
    final c = initial.config;
    for (final changes in <Map<int, int>>[
      {1: 1200},
      {4: 1450, 5: 1499},
      {12: 1},
      {12: 301},
      {13: 0},
      {14: 121},
      {16: 1},
      {18: -12},
      {20: -60},
      {24: 30},
      {31: 91}
    ]) {
      expect(c.edit(changes).validate(), isNotNull, reason: '$changes');
    }
    expect(
        c.edit({4: 1450, 5: 1500, 6: 1550, 12: 2, 18: -12, 19: 0}).validate(),
        isNull);
    expect(c.edit({12: 2}).zones(0).speeds.first, .2);
  });
  test('day and night include midnight and local clock fallback', () {
    final c = initial.config.edit({1: 1320, 2: 360, 3: 1});
    expect([-1, 0, 359, 360, 1319, 1320, 1439].map(c.planned),
        [1, 0, 0, 1, 1, 0, 0]);
    expect(initial.config.planned(480), 0);
    expect(initial.config.planned(1200), 1);
  });
  test('save uses web form, snapshot id and confirmed response', () async {
    final result =
        await controller.api.saveServo(device, initial, saved.config);
    expect(result.id, saved.id);
    final req = controller.posts.single;
    expect(req.url.path, '/config');
    expect(req.headers['X-Reef'], 'servo');
    expect(req.bodyFields, {'id': '${initial.id}', 'v': saved.config.csv});
  });
  test(
      'refuse wrong unit, changed browser state, invalid data and paused calibration before write',
      () async {
    Future<void> rejected(ServoConfig c) async {
      await expectLater(controller.api.saveServo(device, initial, c),
          throwsA(isA<ReefApiException>()));
      expect(controller.posts, isEmpty);
    }

    controller.identity['device_id'] = 'another';
    await rejected(saved.config);
    controller.identity = doc('device');
    controller.state = doc('saved');
    await rejected(saved.config);
    controller.state = doc('state')..['mode'] = 2;
    await rejected(initial.config.edit({4: 1100}));
    await rejected(initial.config.edit({18: 0}));
  });
  test('no blind retry on 409 or conflicting save response', () async {
    controller.configStatus = 409;
    await expectLater(controller.api.saveServo(device, initial, saved.config),
        throwsA(isA<ReefApiException>()));
    expect(controller.posts, hasLength(1));
    controller.configStatus = 200;
    await expectLater(
        controller.api.saveServo(device, initial, initial.config.edit({9: 1})),
        throwsA(isA<ReefApiException>()));
    expect(controller.posts, hasLength(2));
  });
  test('exact control fields for movement, pause, feeding and off', () async {
    for (final cmd in ['start', 'stop', 'manual', 'feed', 'off']) {
      await controller.api.servoAction(device, cmd,
          angle: cmd == 'manual' ? -32.5 : null,
          seconds: cmd == 'feed' ? 300 : null);
      expect(controller.posts.last.bodyFields, {
        'device_id': device.id,
        'cmd': cmd,
        if (cmd == 'manual') 'angle': '-32.50',
        if (cmd == 'feed') 'seconds': '300'
      });
    }
  });
  test('home Wi-Fi uses service code, UTF-8 and a separate route', () async {
    await controller.api.servoWifi(device, code, 'Riff & Küche', 'p&ss+word');
    expect(controller.posts.single.url.path, '/wifi');
    expect(controller.posts.single.bodyFields,
        {'ssid': 'Riff & Küche', 'password': 'p&ss+word', 'key': code});
  });
  test('update requires matching controller, OFF, plausible BIN and key',
      () async {
    final bytes = [
      0xe9,
      ...ascii.encode('reefsweep-servo-%06x'),
      ...List.filled(4096, 0)
    ];
    await expectLater(controller.api.servoUpdate(device, code, [0xe9]),
        throwsA(isA<ReefApiException>()));
    controller.state['mode'] = 2;
    await expectLater(controller.api.servoUpdate(device, code, bytes),
        throwsA(isA<ReefApiException>()));
    expect(controller.posts, isEmpty);
    controller.state = doc('state');
    await controller.api.servoUpdate(device, code, bytes);
    final req = controller.posts.single;
    expect(req.url.path, '/update');
    expect(req.headers['X-Service'], code);
    expect(latin1.decode(req.bodyBytes), contains('name="firmware"'));
  });
  testWidgets('edit night parking and schedule on a phone, save both together',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 740));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
        MaterialApp(home: ServoEditor(api: controller.api, device: device)));
    await tester.pumpAndSettle();
    expect(find.text('Schwenkbereich'), findsOneWidget);
    await tester.tap(find.text('Nacht'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Fest parken'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Parkposition'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '-15');
    await tester.tap(find.text('Übernehmen'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Zeitplan'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Automatisch wechseln'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Änderungen speichern'));
    await tester.pumpAndSettle();
    expect(controller.posts.single.bodyFields['v'], saved.config.csv);
    expect(find.text('Auf dem Servo gespeichert.'), findsOneWidget);
  });
  testWidgets('paused with detached PWM still requires off for calibration',
      (tester) async {
    controller.state['mode'] = 2;
    await tester.pumpWidget(MaterialApp(
        home: ServoEditor(
            api: controller.api, device: device, calibration: true)));
    await tester.pumpAndSettle();
    expect(find.text('Servo ausschalten'), findsOneWidget);
    await tester.tap(find.text('Mitte'), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNothing);
    expect(controller.posts, isEmpty);
  });
  testWidgets('manual drag is local until the user confirms the new target',
      (tester) async {
    PackageInfo.setMockInitialValues(
        appName: 'ReefSweep',
        packageName: 'io.reefsweep.reefsweep',
        version: '0.3.1',
        buildNumber: '28',
        buildSignature: '');
    final app = ReefAppState(controller.api, MemoryStore());
    app.devices[device.id] = device;
    await tester.pumpWidget(
        MaterialApp(home: ReefDevicePage(state: app, id: device.id)));
    await tester.pumpAndSettle();
    final arc = find.byKey(const Key('manual-angle'));
    await tester.scrollUntilVisible(arc, 250,
        scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    final rect = tester.getRect(arc);
    await tester.dragFrom(rect.topCenter + Offset(0, rect.height * .18),
        const Offset(45, 28));
    await tester.pumpAndSettle();
    expect(controller.posts, isEmpty);
    final submit = find.text('Position anfahren');
    await tester.ensureVisible(submit);
    await tester.pumpAndSettle();
    await tester.tap(submit);
    await tester.pumpAndSettle();
    final form = controller.posts.single.bodyFields;
    expect(form['cmd'], 'manual');
    expect(double.parse(form['angle']!), greaterThan(0));
    await tester.pumpWidget(const SizedBox());
    app.dispose();
  });

  testWidgets(
      'existing installation detects servo and routes settings to native service',
      (tester) async {
    PackageInfo.setMockInitialValues(
        appName: 'ReefSweep',
        packageName: 'io.reefsweep.reefsweep',
        version: '0.3.0',
        buildNumber: '27',
        buildSignature: '');
    final app = ReefAppState(controller.api, MemoryStore());
    app.devices[device.id] = device.copyWith(servoProfiles: false);
    await tester.pumpWidget(
        MaterialApp(home: ReefDevicePage(state: app, id: device.id)));
    await tester.pumpAndSettle();
    expect(find.text('Tag · Aus'), findsOneWidget);
    await tester.tap(find.byTooltip('Profile & Zeitplan'));
    await tester.pumpAndSettle();
    expect(find.byType(ServoEditor), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Geräteeinstellungen'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Servo-Service'), 250,
        scrollable: find.byType(Scrollable).first);
    expect(find.text('Nullpunkt & Anschläge'), findsNothing);
    await tester.tap(find.text('Servo-Service'));
    await tester.pumpAndSettle();
    expect(find.byType(ServoService), findsOneWidget);
    expect(find.text('Heim-WLAN ändern'), findsOneWidget);
    expect(controller.posts, isEmpty);
    await tester.pumpWidget(const SizedBox());
    app.dispose();
  });
}
