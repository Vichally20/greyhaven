import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:grayhaven/sim/ai/crew_robber.dart';
import 'package:grayhaven/sim/combat/weapons.dart';
import 'package:grayhaven/sim/config/difficulty.dart';
import 'package:grayhaven/sim/core/angles.dart';
import 'package:grayhaven/sim/core/fixed_step.dart';
import 'package:grayhaven/sim/events.dart';
import 'package:grayhaven/sim/missions/bank.dart';
import 'package:grayhaven/sim/missions/crew_sim.dart';

/// Bots for the bank heist, driving the sim directly with no screen, the way the web
/// game's Playwright bots drive the page.
void main() {
  final json = jsonDecode(File('assets/maps/bank.json').readAsStringSync()) as Map<String, dynamic>;

  BankSim bank({Difficulty d = Difficulty.mid, Firearm f = Firearm.pistol, int seed = 7}) =>
      BankSim.fromJson(json, difficulty: d, firearm: f, seed: seed);

  void run(BankSim sim, double seconds, [void Function()? each]) {
    final clock = FixedStep();
    for (var i = 0; i < (seconds * 60).round(); i++) {
      each?.call();
      clock.advance(1 / 60, sim.step);
    }
  }

  /// Points the aim stick at (x, y), pushed far enough to fire.
  void aimAt(BankSim sim, double x, double y) {
    final a = angTo(sim.player.x, sim.player.y, x, y);
    sim.input
      ..aimX = dirX(a)
      ..aimY = dirY(a)
      ..aimM = 1
      ..touchUsed = true;
  }

  test('the bank loads with its crew and hostages, and an idle minute keeps everyone on the map', () {
    final sim = bank();
    expect(sim.map.walls.length, 26);
    expect(sim.robbers.length, 6);
    expect(sim.robbers.where((r) => r.vault).length, 2);
    expect(sim.hostages.map((h) => h.type), ['civ1', 'civ2', 'civ3', 'civ1', 'civ2', 'civ3']);
    expect(sim.hostages.every((h) => h.state == HostageState.kneel), isTrue);
    run(sim, 60);
    for (final c in [sim.player, ...sim.robbers, ...sim.hostages]) {
      expect(c.x.isFinite && c.y.isFinite, isTrue);
      expect(c.x, inInclusiveRange(0, sim.map.width));
      expect(c.y, inInclusiveRange(0, sim.map.worldHeight));
    }
    expect(sim.vaultT, closeTo(vaultTime - 60, 0.01));
  });

  test('walking up behind an unaware guard is a silent arrest and keeps the alarm off', () {
    final sim = bank();
    final guard = sim.robbers[1]; // at (860, 560), looking south
    sim.player.set(guard.x, guard.y - 30);
    run(sim, 0.1);
    expect(guard.out && !guard.dead, isTrue);
    expect(sim.silent, 1);
    expect(sim.msg?.text, 'Silent arrest');
    expect(sim.alarm, isFalse);
  });

  test('a gunshot is lethal, sets off the alarm and brings the floor crew', () {
    final sim = bank(f: Firearm.sniper);
    final driller = sim.robbers[4]; // (900, 150)
    sim.player.set(1000, 200); // inside the vault, through its door
    aimAt(sim, driller.x, driller.y);
    run(sim, 0.5);
    expect(driller.dead, isTrue);
    expect(sim.killed, 1);
    expect(sim.alarm, isTrue);
    expect(sim.robbers[5].alert, isTrue); // the other driller heard it
    expect(sim.robbers[2].mode, RobberMode.combat); // and the far guard got the alarm
    expect(sim.sounds, contains(Sfx.alarm));
  });

  test('the alarm rings every 1.2 s and leaves the vault crew at the vault', () {
    final sim = bank();
    sim.player.set(1000, 120);
    sim.raiseAlarm('test');
    run(sim, 3);
    expect(sim.sounds.where((s) => s == Sfx.alarm).length, 3);
    expect(sim.robbers[0].alert, isTrue);
    expect(sim.robbers[4].alert || sim.robbers[5].alert, isFalse);
  });

  test('a taser hit stuns, and the player cuffs them before they recover', () {
    final sim = bank();
    sim.player.weapon = Weapon.taser;
    final driller = sim.robbers[5]; // (1100, 150)
    sim.player.set(1000, 200);
    aimAt(sim, driller.x, driller.y);
    run(sim, 0.4);
    expect(driller.stun, greaterThan(2));
    expect(sim.alarm, isFalse); // the taser is silent
    sim.input.aimM = 0;
    run(sim, 3, () {
      final a = angTo(sim.player.x, sim.player.y, driller.x, driller.y);
      sim.input
        ..moveX = dirX(a)
        ..moveY = dirY(a);
    });
    expect(driller.out && !driller.dead, isTrue);
    expect(sim.takenAlive, 1);
  });

  test('reaching a hostage frees them and they walk out of the front door', () {
    final sim = bank();
    final h = sim.hostages[3]; // (240, 640), west wing office
    sim.player.set(h.x, h.y + 30);
    run(sim, 0.1);
    expect(h.state, HostageState.flee);
    expect(sim.msg?.text, 'Hostage freed. They are heading for the door');
    run(sim, 30);
    expect(h.state, HostageState.safe);
    expect(h.y, greaterThan(sim.map.height + 10));
    expect(sim.rescued, 1);
    expect(sim.freed, 1);
  });

  test('tasing a hostage is a warning; shooting one fails the mission', () {
    final tased = bank();
    tased.player
      ..weapon = Weapon.taser
      ..set(1000, 1000);
    aimAt(tased, 1000, 930); // hostage 1
    run(tased, 0.3);
    expect(tased.hostageHits, 1);
    expect(tased.hostages[1].dead, isFalse);
    expect(tased.over, isFalse);

    final shot = bank();
    shot.player.set(1000, 1000);
    aimAt(shot, 1000, 930);
    run(shot, 0.3);
    shot.input.aimM = 0;
    run(shot, 0.1);
    expect(shot.hostages[1].dead, isTrue);
    expect(shot.result?.result, MissionResult.civilian);
    expect(shot.result?.eyebrow, 'MISSION FAILED');
    expect(shot.result?.title, 'A hostage was killed by police fire');
  });

  test('the vault crew cracks the vault when the timer runs out', () {
    final sim = bank();
    sim.player.set(1000, 120);
    sim.vaultT = 1;
    run(sim, 1.5);
    expect(sim.result?.result, MissionResult.timeout);
    expect(sim.result?.eyebrow, 'VAULT CRACKED');
  });

  test('taking the vault crew stops the timer, with a message 1.5 s later', () {
    final sim = bank();
    sim.player.set(1000, 120);
    sim
      ..arrest(sim.robbers[4])
      ..arrest(sim.robbers[5]);
    expect(sim.vaultSecured, isTrue);
    final t = sim.vaultT;
    run(sim, 1.4);
    expect(sim.msg?.text, isNot('Vault secured! The timer has stopped'));
    run(sim, 0.2);
    expect(sim.msg?.text, 'Vault secured! The timer has stopped');
    expect(sim.vaultT, t);
  });

  test('a player who stands still after firing gets hunted down on Hard', () {
    final sim = bank(d: Difficulty.hard, seed: 3);
    sim.player.set(1000, 700);
    aimAt(sim, 1000, 0); // into the counter
    run(sim, 0.1);
    sim.input.aimM = 0;
    run(sim, 120);
    expect(sim.over, isTrue);
    expect(sim.result?.result, MissionResult.down);
    expect(sim.result?.eyebrow, 'OFFICER DOWN');
    expect(sim.robbers.where((r) => r.mode == RobberMode.combat), isNotEmpty);
  });

  test('the end screen says how the bank was won', () {
    final dead = bank();
    for (final r in dead.robbers) {
      dead.killPerson(r);
    }
    run(dead, 0.05);
    expect(dead.result?.result, MissionResult.win);
    expect(dead.result?.title, 'Bank secured: 0 arrested, 6 dead');
    expect(dead.result?.rows.first, ('Time', '0s'));
    expect(dead.result?.rows.last, ('Hostages in your line of fire', '0'));

    final clean = bank();
    for (final h in clean.hostages) {
      h.state = HostageState.safe;
    }
    for (final r in clean.robbers) {
      clean.arrest(r);
    }
    run(clean, 0.05);
    expect(clean.result?.title, 'Every robber arrested, every hostage safe');
    expect(clean.result?.rows, contains(('Taken alive', '6 / 6')));
    expect(clean.result?.rows, contains(('Hostages freed', '6 / 6')));
  });
}
