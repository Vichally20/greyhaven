import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:grayhaven/sim/combat/weapons.dart';
import 'package:grayhaven/sim/core/fixed_step.dart';
import 'package:grayhaven/sim/entities/character.dart';
import 'package:grayhaven/sim/events.dart';
import 'package:grayhaven/sim/missions/standoff.dart';

/// Feedback (phase 1 of the Future features plan): the sim records the hits the player
/// lands and the hits they take, for hit markers, damage arcs and vibration.
void main() {
  final json = jsonDecode(File('assets/maps/standoff.json').readAsStringSync()) as Map<String, dynamic>;

  StandoffSim standoff() => StandoffSim.fromJson(json, seed: 7);

  void run(StandoffSim sim, double seconds) {
    final clock = FixedStep();
    for (var i = 0; i < (seconds * 60).round(); i++) {
      clock.advance(1 / 60, sim.step);
    }
  }

  test('a gun hit marks white, a killing hit red, and the mark lasts 0.15 s', () {
    final sim = standoff();
    final r = sim.robbers.first;
    sim.damage(r, 1, sim.player);
    expect(sim.marks.length, 1);
    final m = sim.marks.single;
    expect((m.x, m.y, m.stun, m.kill), (r.x, r.y, false, false));
    sim.damage(r, 5, sim.player);
    expect(sim.marks.last.kill, isTrue);
    sim.stepEffects(0.1);
    expect(sim.marks.length, 2);
    sim.stepEffects(0.06);
    expect(sim.marks, isEmpty);
  });

  test('the baton marks a stun; robbers hurting each other leave no mark', () {
    final sim = standoff();
    final p = sim.player, r = sim.robbers.first;
    r
      ..x = p.x
      ..y = p.y - 40;
    p
      ..ang = 0
      ..weapon = Weapon.baton;
    sim.useWeapon(p);
    sim.batonTick(p, [r], (_) {}, 0.14);
    expect(sim.marks.single.stun, isTrue);
    expect(sim.marks.single.kill, isFalse);
    sim.damage(r, 1, sim.robbers.last);
    expect(sim.marks.length, 1);
  });

  test('a hit on the player points back at the shooter; a car hit has no direction', () {
    final sim = standoff();
    final r = sim.robbers[1];
    sim.damage(sim.player, 5, r);
    expect(sim.pains, 1);
    expect((sim.pain.single.fromX, sim.pain.single.fromY), (r.x, r.y));
    sim.damage(sim.player, 12, null);
    expect(sim.pains, 2);
    expect(sim.pain.last.fromX, isNull);
    sim.stepEffects(Pain.life + 0.01);
    expect(sim.pain, isEmpty);
    expect(sim.pains, 2, reason: 'the count keeps every hit, for one buzz each');
  });

  test('in play, the robbers firing on the player leave damage arcs', () {
    final sim = standoff();
    // walk out north of the cars, into the robbers' fire
    sim.player.y = 520;
    run(sim, 12);
    expect(sim.pains, greaterThan(0));
    expect(sim.pain.every((p) => p.fromY != null && p.fromY! < 360), isTrue, reason: 'shots come from the bank side');
    expect(sim.player.team, Team.cop);
  });
}
