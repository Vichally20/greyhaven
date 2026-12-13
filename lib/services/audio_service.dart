import 'package:flutter/foundation.dart';
import 'package:flutter_soloud/flutter_soloud.dart';

/// Sound effects and music through flutter_soloud.
///
/// Sound names match the web game's `sfx()` types: shot, eshot, crash, hit, arrest, ping,
/// zap, swish, alarm. The files keep the web game's gains, so the balance between sounds is
/// the web's; [masterGain] lifts them all together for phone speakers.
class AudioService {
  /// About +9.5 dB on every sound: the loudest file (shot) peaks near -13 dB, which is quiet
  /// on a phone speaker. SoLoud's clipper catches the rare peaks when many sounds stack.
  static const double masterGain = 3.0;

  /// At most this many copies of one sound at once, so a firefight's enemy shots do not
  /// pile into a roar (the web game has no limit, but a desktop's speakers hide it).
  static const int maxPerSound = 4;

  final SoLoud _soloud = SoLoud.instance;
  final Map<String, AudioSource> _sounds = {};
  bool _ready = false;

  /// Muted from the menu or the HUD sound button.
  bool muted = false;

  bool get ready => _ready;

  Future<void> init() async {
    try {
      await _soloud.init();
      _ready = true;
    } catch (e) {
      // Audio must never stop the game from starting.
      debugPrint('AudioService: init failed, running silent ($e)');
      _ready = false;
    }
  }

  /// Loads sounds by name, for example {'shot': 'assets/audio/sfx/shot.ogg'}.
  Future<void> preload(Map<String, String> files) async {
    if (!_ready) return;
    for (final entry in files.entries) {
      try {
        _sounds[entry.key] = await _soloud.loadAsset(entry.value);
      } catch (e) {
        debugPrint('AudioService: could not load ${entry.value} ($e)');
      }
    }
  }

  void play(String name, {double volume = 1}) {
    if (!_ready || muted) return;
    final source = _sounds[name];
    if (source == null || source.handles.length >= maxPerSound) return;
    _soloud.play(source, volume: volume * masterGain);
  }

  void dispose() {
    if (_ready) _soloud.deinit();
    _ready = false;
  }
}
