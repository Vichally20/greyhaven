import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:grayhaven/game/input/control_layout.dart';

/// Movable buttons (phase 1 of the Future features plan): the player's control layout.
void main() {
  const w = 873.0, h = 393.0; // the test phone in logical px

  test('the defaults are where the game always put them', () {
    const l = ControlLayout();
    expect(l.isDefault, isTrue);
    expect(l.center(ControlId.move, w, h), (x: 96.0, y: h - 96));
    expect(l.center(ControlId.aim, w, h), (x: w - 96, y: h - 96));
    expect(l.center(ControlId.shout, w, h), (x: 96.0, y: h - 238));
    expect(l.center(ControlId.brake, w, h), (x: w - 84, y: h - 84));
    expect(l.radius(ControlId.brake), 46);
  });

  test('nothing can be smaller than 44 px across, or bigger than 160%', () {
    var l = const ControlLayout();
    for (final id in ControlId.values) {
      l = l.resize(id, 0.1, w, h);
      final half = ControlLayout.halfSize(id, l.scale(id));
      expect(2 * half.hh, greaterThanOrEqualTo(ControlLayout.minSize - 1e-9), reason: id.name);
      expect(2 * half.hw, greaterThanOrEqualTo(ControlLayout.minSize - 1e-9), reason: id.name);
      l = l.resize(id, 9, w, h);
      expect(l.scale(id), ControlLayout.maxScale);
    }
  });

  test('a moved control stays fully on screen, and keeps its share of the screen', () {
    var l = const ControlLayout().moveTo(ControlId.shout, -50, 9999, w, h);
    final c = l.center(ControlId.shout, w, h), r = l.radius(ControlId.shout);
    expect(c.x, r);
    expect(c.y, h - r);
    l = l.moveTo(ControlId.shout, 400, 200, w, h);
    expect(l.center(ControlId.shout, w, h), (x: 400.0, y: 200.0));
    // a bigger screen: the same share across and down
    final big = l.center(ControlId.shout, w * 2, h * 2);
    expect(big.x, closeTo(800, 1e-9));
    expect(big.y, closeTo(400, 1e-9));
  });

  test('growing a control at the edge pulls it back on screen', () {
    var l = const ControlLayout().moveTo(ControlId.weapon, w, 0, w, h);
    l = l.resize(ControlId.weapon, ControlLayout.maxScale, w, h);
    final c = l.center(ControlId.weapon, w, h), half = ControlLayout.halfSize(ControlId.weapon, l.scale(ControlId.weapon));
    expect(c.x + half.hw, lessThanOrEqualTo(w + 1e-9));
    expect(c.y - half.hh, greaterThanOrEqualTo(-1e-9));
  });

  test('reset puts one control back, and only that one', () {
    final l = const ControlLayout().moveTo(ControlId.aim, 500, 200, w, h).resize(ControlId.move, 1.3, w, h);
    final r = l.reset(ControlId.aim);
    expect(r.moved(ControlId.aim), isFalse);
    expect(r.center(ControlId.aim, w, h), ControlLayout.defaultCenter(ControlId.aim, w, h));
    expect(r.scale(ControlId.move), 1.3);
  });

  test('saves and loads; a broken save is ignored', () {
    final l = const ControlLayout().moveTo(ControlId.breath, 300, 150, w, h).resize(ControlId.aim, 1.4, w, h);
    final back = ControlLayout.fromJson(jsonDecode(jsonEncode(l.toJson())) as Map<String, dynamic>);
    expect(back.center(ControlId.breath, w, h).x, closeTo(300, 1e-9));
    expect(back.scale(ControlId.aim), 1.4);
    final bad = ControlLayout.fromJson({
      'nope': {'x': 0.5, 'y': 0.5, 's': 1},
      'aim': 'junk',
      'move': {'x': 0.5},
      'shout': {'x': 2, 'y': -1, 's': 0.01},
    });
    expect(bad.spots.keys, [ControlId.shout]);
    expect(bad.scale(ControlId.shout), ControlId.shout.minScale);
    final c = bad.center(ControlId.shout, w, h);
    expect(c.x, w - bad.radius(ControlId.shout));
    expect(c.y, bad.radius(ControlId.shout));
  });
}
