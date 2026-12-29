import 'package:reefsweep/src/app_preferences.dart';

class TestPreferences implements ReefPreferenceStore {
  final values = <String, bool>{};
  @override
  Future<bool?> getBool(String key) async => values[key];
  @override
  Future<void> setBool(String key, bool value) async {
    values[key] = value;
  }
}
