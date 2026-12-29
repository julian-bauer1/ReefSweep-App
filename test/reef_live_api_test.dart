
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:reefsweep/src/api.dart';
import 'package:reefsweep/src/models.dart';

void main() {
  test('retry only status GETs after early HTTP close, never a motor POST', () async {
    final calls = <String>[];
    final api = ReefApi(MockClient((request) async {
      calls.add(request.method);
      if (calls.length == 2) {
        expect(request.headers['Connection'], 'close');
        return http.Response('{"ok":true,"device_id":"test"}', 200);
      }
      throw http.ClientException('Connection closed before full header was received', request.url);
    }));
    expect((await api.service('test'))['device_id'], 'test');
    await expectLater(api.serviceCommand('test', 'hardstop'), throwsA(isA<http.ClientException>()));
    await expectLater(api.get('test', 'device'), throwsA(isA<ReefApiException>()));
    expect(calls, ['GET','GET','POST','GET','GET']);
    api.close();
  });
  test('driver fault remains distinct from missing reference', () {
    final state = ReefStatus.fromJson({'ok':true, 'position_deg':90,
      'motor_referenced':false, 'motor_fault':true, 'driver_state':'UART_HEALTH'});
    expect(state.driverState, 'UART_HEALTH');
    expect(state.fault, isTrue);
    expect(state.referenced, isFalse);
  });

  test('live endpoint transfers only a finite commanded angle', () async {
    final paths = <String>[];
    final api = ReefApi(MockClient((request) async {
      paths.add(request.url.path);
      return http.Response('{"ok":true,"position_deg":-25.875}', 200);
    }));
    expect(await api.livePosition('192.168.178.101'), closeTo(-25.875, 0.00001));
    expect(paths, ['/api/v1/live']);
    api.close();
  });

  test('invalid live payload does not poison next host request', () async {
    var count = 0;
    final api = ReefApi(MockClient((request) async {
      count++;
      return http.Response(count == 1
        ? '{"ok":true,"position_deg":"unknown"}'
        : '{"ok":true,"position_deg":0}', 200);
    }));
    await expectLater(api.livePosition('example.local'), throwsFormatException);
    expect(await api.livePosition('example.local'), 0);
    api.close();
  });

  test('separate app clients share a per-host single-flight queue', () async {
    var active = 0;
    var maximumActive = 0;
    final paths = <String>[];
    final api = ReefApi(MockClient((request) async {
      active++;
      if (active > maximumActive) maximumActive = active;
      paths.add(request.url.path);
      await Future<void>.delayed(const Duration(milliseconds: 8));
      active--;
      if (request.url.path.endsWith('/status')) {
        return http.Response('{"ok":true,"mode":"AUTO","position_deg":3}', 200);
      }
      return http.Response('{"ok":true,"position_deg":3}', 200);
    }));
    final results = await Future.wait<Object>([
      api.livePosition('192.168.178.101'),
      api.status('192.168.178.101'),
      api.livePosition('192.168.178.101'),
    ]);
    expect(maximumActive, 1);
    expect(paths, ['/api/v1/live', '/api/v1/status', '/api/v1/live']);
    expect(results[1], isA<ReefStatus>());
    api.close();
  });

  test('zone load reuses status/config without requesting status again', () async {
    final paths = <String>[];
    final api = ReefApi(MockClient((request) async {
      paths.add(request.url.path);
      return http.Response('''{"ok":true,"zones":{"count":1,
        "boundaries":[],"speeds":[12],"pauses":[]},
        "safety_min_deg":-90,"safety_max_deg":90}''', 200);
    }));
    final zones = await api.zones('192.168.178.101', statusDocument: {
      'config': <String, dynamic>{'left_deg': -45, 'right_deg': 45},
    });
    expect(zones.left, -45);
    expect(zones.right, 45);
    expect(paths, ['/api/v1/zones']);
    api.close();
  });
}
