part of 'api.dart';

/// Native controller for the existing Servo 0.2.2 web forms. Use the same
/// per-host queue as the live view. A POST is never retried or redirected.
extension ServoApi on ReefApi {
  Future<http.Response> _servoRequest(http.BaseRequest request,
      {bool upload = false}) async {
    request.followRedirects = false;
    request.headers['Connection'] = 'close';
    if (request.method == 'POST') request.headers['X-Reef'] = 'servo';
    final r = await _client
        .send(request)
        .then(http.Response.fromStream)
        .timeout(Duration(seconds: upload ? 90 : 8));
    if (r.statusCode < 200 || r.statusCode >= 300) {
      if (r.statusCode == 409) {
        throw const ReefApiException(
            'Konflikt. Konfiguration neu laden und vor der Kalibrierung Servo ausschalten.');
      }
      if (r.statusCode == 403) {
        throw const ReefApiException(
            'Zugriff verweigert. Heimnetz, Setup-AP und ggf. Service-Code prüfen.');
      }
      throw ReefApiException(
          'Servo meldet HTTP ${r.statusCode}. Eingaben und Gerätestatus prüfen.');
    }
    return r;
  }

  Map<String, dynamic> _servoJson(http.Response r) {
    final decoded = jsonDecode(utf8.decode(r.bodyBytes));
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Ungültige Servo-Antwort');
    }
    return decoded;
  }

  Future<T> _verifiedServo<T>(
          ReefDevice device, Future<T> Function(Uri root) work) =>
      _onHost(device.host, () async {
        final uri = url(device.host, 'device');
        final actual = ReefDevice.fromJson(
            _servoJson(await _servoRequest(http.Request('GET', uri))),
            device.host);
        if (actual.id != device.id ||
            !actual.isServoController ||
            actual.apiVersion != 1) {
          throw const ReefApiException(
              'Geräte-ID oder Servo-Funktionen stimmen nicht überein.');
        }
        return work(uri.resolve('/'));
      });

  Future<ServoSnapshot> _readServo(Uri root) async =>
      ServoSnapshot.parse(_servoJson(
          await _servoRequest(http.Request('GET', root.resolve('state')))));

  Future<ServoSnapshot> servoState(ReefDevice d) =>
      _verifiedServo(d, _readServo);

  Future<String> servoInfo(ReefDevice d) => _verifiedServo(
      d,
      (root) async => utf8.decode(
          (await _servoRequest(http.Request('GET', root.resolve('info'))))
              .bodyBytes));

  Future<ServoSnapshot> saveServo(
          ReefDevice d, ServoSnapshot before, ServoConfig config) =>
      _verifiedServo(d, (root) async {
        final issue = config.validate();
        if (issue != null) throw ReefApiException(issue);
        final current = await _readServo(root);
        if (current.id != before.id ||
            current.config.csv != before.config.csv) {
          throw const ReefApiException(
              'Konfiguration zwischenzeitlich geändert. Bitte neu laden.');
        }
        if (config.calibrationChanged(current.config) &&
            current.mode != ServoMode.off) {
          throw const ReefApiException(
              'Vor der Kalibrierung Servo ausschalten. Pause reicht nicht.');
        }
        if (current.config.csv == config.csv) return current;
        final request = http.Request('POST', root.resolve('config'))
          ..bodyFields = {'id': '${before.id}', 'v': config.csv};
        final saved =
            ServoSnapshot.parse(_servoJson(await _servoRequest(request)));
        if (saved.config.csv != config.csv) {
          throw const ReefApiException(
              'Gespeicherte Werte weichen ab. Bitte neu laden.');
        }
        return saved;
      });

  Future<void> servoAction(ReefDevice d, String command,
          {double? angle, int? seconds}) =>
      _verifiedServo(d, (root) async {
        final request = http.Request('POST', root.resolve('api/v1/action'))
          ..bodyFields = {
            'cmd': command,
            'device_id': d.id,
            if (angle != null) 'angle': angle.toStringAsFixed(2),
            if (seconds != null) 'seconds': '$seconds'
          };
        final reply = _servoJson(await _servoRequest(request));
        if (reply['ok'] != true) {
          throw const ReefApiException('Steuerbefehl abgelehnt.');
        }
      });

  void _key(String key) {
    if (!RegExp(r'^[a-f0-9]{16}$').hasMatch(key)) {
      throw const ReefApiException(
          '16-stelligen Service-Code aus dem USB-Monitor eingeben.');
    }
  }

  Future<void> servoWifi(
          ReefDevice d, String key, String ssid, String password) =>
      _verifiedServo(d, (root) async {
        _key(key);
        final n = utf8.encode(password).length;
        if (ssid.isEmpty ||
            utf8.encode(ssid).length > 32 ||
            n < 8 ||
            n > 64 ||
            (n == 64 && !RegExp(r'^[0-9a-fA-F]{64}$').hasMatch(password))) {
          throw const ReefApiException(
              'SSID (1–32 Bytes) und Passwort (8–63 Bytes oder 64 Hexzeichen) prüfen.');
        }
        final request = http.Request('POST', root.resolve('wifi'))
          ..bodyFields = {'ssid': ssid, 'password': password, 'key': key};
        if (_servoJson(await _servoRequest(request))['ok'] != true) {
          throw const ReefApiException('WLAN-Wechsel abgelehnt.');
        }
      });

  Future<void> servoUpdate(ReefDevice d, String key, List<int> bytes) =>
      _verifiedServo(d, (root) async {
        _key(key);
        if (bytes.length < 4096 ||
            bytes.length > 0x100000 ||
            bytes.first != 0xe9 ||
            !latin1.decode(bytes).contains('reefsweep-servo-%06x')) {
          throw const ReefApiException(
              'Keine erkennbare ReefSweep-Servo-BIN für D1 mini.');
        }
        final snapshot = await _readServo(root);
        if (snapshot.mode != ServoMode.off || snapshot.pwm != 0) {
          throw const ReefApiException('Servo vor dem Update ausschalten.');
        }
        final request = http.MultipartRequest('POST', root.resolve('update'))
          ..headers['X-Service'] = key
          ..files.add(http.MultipartFile.fromBytes('firmware', bytes,
              filename: 'firmware.bin'));
        final reply = await _servoRequest(request, upload: true);
        if (!utf8.decode(reply.bodyBytes).contains('Update abgeschlossen')) {
          throw const ReefApiException(
              'Update nicht bestätigt. Firmware-Version nach Neustart prüfen.');
        }
      });
}
