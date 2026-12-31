import 'models.dart';

/// Firmware 0.2.2 / 0.2.3, Config::v. Keep slot order, even for inactive stops.
class ServoConfig {
  final List<int> values;
  ServoConfig(Iterable<int> source) : values = List<int>.unmodifiable(source) {
    if (values.length != 38) {
      throw const FormatException('Unbekanntes Servo-Profilformat');
    }
  }
  static const minPulseUs = 500, maxPulseUs = 2500;
  static const schedule = 0,
      day = 1,
      night = 2,
      fallback = 3,
      low = 4,
      center = 5,
      high = 6,
      reverse = 7,
      restart = 8,
      detach = 9;
  static int base(int profile) => 10 + 14 * profile;
  int operator [](int i) => values[i];
  String get csv => values.join(',');
  ServoConfig edit(Map<int, int> changes) {
    final copy = values.toList();
    changes.forEach((index, value) => copy[index] = value);
    return ServoConfig(copy);
  }

  bool calibrationChanged(ServoConfig other) =>
      [low, center, high, reverse].any((i) => this[i] != other[i]);
  List<int> stops(int profile) {
    final p = base(profile);
    return [p + 8, p + 10, p + 12].where((i) => values[i + 1] > 0).toList()
      ..sort((a, b) => values[a].compareTo(values[b]));
  }

  ReefZones zones(int profile) {
    final p = base(profile);
    final slots = stops(profile);
    return ReefZones(
        left: this[p].toDouble(),
        right: this[p + 1].toDouble(),
        count: slots.length + 1,
        boundaries: [for (final i in slots) this[i].toDouble()],
        pauses: [for (final i in slots) this[i + 1] * 1000],
        speeds: List.filled(slots.length + 1, this[p + 2] / 10),
        minSafety: -90,
        maxSafety: 90);
  }

  int planned(int minute) {
    if (this[schedule] == 0 || minute < 0) return this[fallback];
    final d = this[day], n = this[night];
    return (d < n ? minute >= d && minute < n : minute >= d || minute < n)
        ? 0
        : 1;
  }

  String? validate() {
    bool within(int index, int min, int max) =>
        this[index] >= min && this[index] <= max;
    if ([schedule, fallback, reverse, restart, detach]
        .any((i) => !within(i, 0, 1))) {
      return 'Ungültige Servo-Option';
    }
    if (!within(day, 0, 1439) ||
        !within(night, 0, 1439) ||
        this[day] == this[night]) {
      return 'Tag und Nacht brauchen unterschiedliche Startzeiten.';
    }
    if (!within(low, minPulseUs, 1450) ||
        !within(center, 1100, 1900) ||
        !within(high, 1550, maxPulseUs)) {
      return 'PWM-Grenzen oder Mitte außerhalb des zulässigen Bereichs.';
    }
    if (this[low] + 50 > this[center] ||
        this[center] + 50 > this[high]) {
      return 'PWM-Mitte muss mindestens 50 µs Abstand zu beiden Grenzen haben.';
    }
    for (var profile = 0; profile < 2; profile++) {
      final title = profile == 0 ? 'Tag' : 'Nacht';
      final p = base(profile);
      if (!within(p, -90, 89) || !within(p + 1, this[p] + 1, 90)) {
        return '$title · Linke Grenze muss kleiner sein als die rechte.';
      }
      if (!within(p + 2, 2, 300) ||
          !within(p + 3, 1, 100) ||
          !within(p + 4, 0, 120) ||
          !within(p + 5, 0, 120) ||
          !within(p + 6, 0, profile) ||
          !within(p + 7, -90, 90)) {
        return '$title · Bewegungswerte prüfen.';
      }
      final used = <int>{};
      for (var i = p + 8; i < p + 14; i += 2) {
        if (!within(i, -90, 90) || !within(i + 1, 0, 120)) {
          return '$title · Haltepunkt oder Pause außerhalb des Bereichs.';
        }
        if (this[i + 1] == 0) continue;
        if (!within(i, this[p] + 1, this[p + 1] - 1) || !used.add(this[i])) {
          return '$title · Haltepunkte müssen verschieden sein und innerhalb der Grenzen liegen.';
        }
      }
    }
    return null;
  }
}

enum ServoMode { off, auto, paused, manual, feed }

class ServoSnapshot {
  final ServoConfig config;
  final int id, active, minute, pwm, remaining;
  final double position, target;
  final ServoMode mode;
  final bool park;
  ServoSnapshot._(this.config, this.id, this.active, this.minute, this.pwm,
      this.remaining, this.position, this.target, this.mode, this.park);
  factory ServoSnapshot.parse(Map<String, dynamic> j) {
    final raw = j['v'];
    if (raw is! List || raw.length != 38 || raw.any((v) => v is! int)) {
      throw const FormatException('Servo-Konfiguration unvollständig');
    }
    final c = ServoConfig(raw.cast<int>());
    final issue = c.validate();
    if (issue != null) throw FormatException(issue);
    int integer(String key, int min, int max) {
      final v = j[key];
      if (v is! int || v < min || v > max) {
        throw FormatException('Servo-Feld $key ungültig');
      }
      return v;
    }

    double angle(String key) {
      final v = j[key];
      if (v is! num || !v.isFinite || v.abs() > 90) {
        throw FormatException('Servo-Winkel $key ungültig');
      }
      return v.toDouble();
    }

    return ServoSnapshot._(
        c,
        integer('id', 0, 0xffffffff),
        integer('active', 0, 1),
        integer('minute', -1, 1439),
        integer('pwm', 0, ServoConfig.maxPulseUs),
        integer('remaining', 0, 1800000),
        angle('pos'),
        angle('target'),
        ServoMode.values[integer('mode', 0, 4)],
        integer('park', 0, 1) == 1);
  }
  String get profileName => active == 0 ? 'Tag' : 'Nacht';
  String get label => switch (mode) {
        ServoMode.off => 'Aus',
        ServoMode.paused => 'Pausiert',
        ServoMode.manual => 'Manuell · Ziel ${target.toStringAsFixed(1)}°',
        ServoMode.feed => 'Fütterung · ${(remaining / 1000).ceil()} s',
        ServoMode.auto => park
            ? 'Nachtparkposition · ${target.round()}°'
            : remaining > 0
                ? 'Halt · ${(remaining / 1000).ceil()} s'
                : 'Automatik',
      };
}

String servoTime(int minute) => minute < 0
    ? 'Warte auf Uhrzeit'
    : '${(minute ~/ 60).toString().padLeft(2, '0')}:${(minute % 60).toString().padLeft(2, '0')}';
