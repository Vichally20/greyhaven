import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The simulation must stay pure Dart, so it can run in tests without a screen
/// and never depends on how the game is drawn.
void main() {
  test('lib/sim imports neither Flutter nor Flame', () {
    final banned = RegExp(r'''import\s+['"](package:flutter|package:flame|dart:ui)''');
    final offenders = <String>[];
    for (final f in Directory('lib/sim').listSync(recursive: true).whereType<File>()) {
      if (!f.path.endsWith('.dart')) continue;
      if (banned.hasMatch(f.readAsStringSync())) offenders.add(f.path);
    }
    expect(offenders, isEmpty, reason: 'These sim files import Flutter or Flame: $offenders');
  });
}
