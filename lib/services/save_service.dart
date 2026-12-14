import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// Local saves. Keys match the web game's localStorage keys so the data model stays the same.
class SaveService {
  SaveService(this._prefs);

  final SharedPreferences _prefs;

  static const progressKey = 'grayhaven-progress';
  static const difficultyKey = 'grayhaven-diff';
  static const gunKey = 'grayhaven-gun';
  static const settingsKey = 'grayhaven-settings';

  /// Where the player moved the on-screen controls (not in the web game).
  static const controlsKey = 'grayhaven-controls';

  /// The armour picked in the loadout (not in the web game).
  static const armourKey = 'grayhaven-armour';

  static Future<SaveService> open() async => SaveService(await SharedPreferences.getInstance());

  String? readString(String key) => _prefs.getString(key);

  Future<void> writeString(String key, String value) => _prefs.setString(key, value);

  /// Reads a JSON object; returns an empty map if missing or unreadable.
  Map<String, dynamic> readJson(String key) {
    final raw = _prefs.getString(key);
    if (raw == null) return {};
    try {
      final v = jsonDecode(raw);
      return v is Map<String, dynamic> ? v : {};
    } on FormatException {
      return {};
    }
  }

  Future<void> writeJson(String key, Map<String, dynamic> value) => _prefs.setString(key, jsonEncode(value));
}
