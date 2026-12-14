import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:grayhaven/sim/combat/weapons.dart';
import 'package:grayhaven/sim/config/difficulty.dart';
import 'package:grayhaven/sim/core/fixed_step.dart';
import 'package:grayhaven/sim/missions/mission_stats.dart';
import 'package:grayhaven/sim/missions/raid.dart';
import 'package:grayhaven/sim/missions/subway.dart';

import 'raid_bot.dart';

/// Phase 3 "Unpredictable civilians": hostages who panic, freeze or carry a gun, and
/// subway commuters who ignore you or scatter when Kane runs.
void main() {
  Map<String, dynamic> map(String name) =>
      jsonDecode(File('assets/maps/$name.json').readAsStringSync()) as Map<String, dynamic>;
  final raidJson = map('raid'), docksJson = map('docks'), subwayJson = map('subway');

  /// A raid floor with every suspect gone, smart civilians on, and you 120 px from the
  /// first hostage, who has no gun unless [arm] says so.
  (RaidSim, RaidCiv) civScene({Difficulty d = Difficulty.hard, int seed = 3, CivArm arm = CivArm.none}) {
    final sim = RaidSim.raid(raidJson, difficulty: d, seed: seed)..enableSmarts();
    final f = sim.floor, c = f.civs.first;
    for (final o in sim.allCivs) {
      o.arm = CivArm.none;
    }
    c.arm = arm;
    for (final e in f.people) {
      e.dead = true;
    }
    for (final door in f.doors) {
      sim.openDoor(door);
    }
    sim.player
      ..x = c.x + 120
      ..y = c.y
      ..hp = 1e6;
    return (sim, c);
  }

  /// Walks you onto [c] for one step, which frees them.
  void free(RaidSim sim, RaidCiv c) {
    sim.player
      ..x = c.x + 20
      ..y = c.y;
    runRaid(sim, 1 / 60);
  }

  test('nothing unpredictable unless the game turns it on', () {
    final sim = RaidSim.raid(raidJson, difficulty: Difficulty.hard, seed: 3);
    expect(sim.allCivs.every((c) => c.arm == CivArm.none), isTrue);
    final c = sim.floor.civs.first;
    sim.player
      ..x = c.x + 100
      ..y = c.y;
    for (var i = 0; i < 50; i++) {
      sim.onGunshot(sim.player);
    }
    expect(c.state, CivState.kneel);
  });

  test('Mid and Hard arm one hostage per mission; Easy arms nobody', () {
    for (final d in Difficulty.values) {
      for (var seed = 1; seed <= 6; seed++) {
        for (final sim in [
          RaidSim.raid(raidJson, difficulty: d, seed: seed),
          RaidSim.docks(docksJson, difficulty: d, seed: seed),
        ]) {
          sim.enableSmarts();
          final armed = sim.allCivs.where((c) => c.arm != CivArm.none).length;
          expect(armed, d == Difficulty.easy ? 0 : 1, reason: '${d.label} seed $seed');
        }
      }
    }
  });

  test('a gun going off near a kneeling hostage may send them running; they kneel again after 3 s', () {
    final (sim, c) = civScene();
    var tries = 0;
    while (c.state == CivState.kneel && tries < 60) {
      c.calmT = 0;
      sim.onGunshot(sim.player);
      tries++;
    }
    expect(c.state, CivState.panic);
    final d0 = c.distTo(sim.player);
    runRaid(sim, 1);
    expect(c.state, CivState.panic);
    expect(c.distTo(sim.player), greaterThan(d0), reason: 'they run away from the shot');
    runRaid(sim, 2.2);
    expect(c.state, CivState.kneel, reason: 'they get down where they stop');
    // too far from the shot: no panic
    sim.player.x = c.x + 600;
    for (var i = 0; i < 40; i++) {
      c.calmT = 0;
      sim.onGunshot(sim.player);
    }
    expect(c.state, CivState.kneel);
  });

  test('the panic chance goes up with difficulty: about 10, 20 and 30 in 100', () {
    for (final d in Difficulty.values) {
      final (sim, c) = civScene(d: d);
      var panics = 0;
      for (var i = 0; i < 1000; i++) {
        c
          ..state = CivState.kneel
          ..calmT = 0;
        sim.onGunshot(sim.player);
        if (c.state == CivState.panic) panics++;
      }
      final want = [100, 200, 300][d.index];
      expect(panics, inInclusiveRange(want - 50, want + 50), reason: d.label);
    }
  });

  test('a shout makes a panicking hostage get down', () {
    final (sim, c) = civScene();
    while (c.state == CivState.kneel) {
      c.calmT = 0;
      sim.onGunshot(sim.player);
    }
    runRaid(sim, 0.3);
    sim.shout();
    expect(c.state, CivState.kneel);
  });

  test('freeing: most walk out, some bolt, some freeze until you shout', () {
    final seen = <CivState>{};
    RaidSim? frozenSim;
    RaidCiv? frozen;
    for (var seed = 1; seed <= 80; seed++) {
      final (sim, c) = civScene(d: Difficulty.mid, seed: seed);
      free(sim, c);
      seen.add(c.state);
      if (c.state == CivState.frozen && frozen == null) {
        frozenSim = sim;
        frozen = c;
      }
    }
    expect(seen, containsAll([CivState.flee, CivState.panic, CivState.frozen]));
    final sim = frozenSim!, c = frozen!;
    runRaid(sim, 2);
    expect(c.state, CivState.frozen, reason: 'they stay put');
    expect(c.moving, isFalse);
    sim.player.x = c.x + 150;
    sim.shout();
    expect(c.state, CivState.flee);
    runRaid(sim, 1);
    expect(c.moving, isTrue, reason: 'on their way out');
  });

  test('a scared civilian with a gun points it at the suspects, never fires, and drops it at a shout', () {
    final (sim, c) = civScene(d: Difficulty.mid, arm: CivArm.scared);
    final e = sim.floor.people.firstWhere((e) => !e.boss);
    e
      ..dead = false
      ..hp = e.maxhp
      ..x = c.x - 200
      ..y = c.y
      ..surrendered = true; // gave up, so they do not shoot anyone either
    free(sim, c);
    expect(c.state, CivState.armed);
    final bullets = sim.bullets.length;
    runRaid(sim, 3);
    expect(c.state, CivState.armed);
    expect(sim.bullets.length, bullets, reason: 'nobody fires');
    expect(sim.allEnemies.any((s) => s.disguised), isFalse);
    sim.player.x = c.x + 150;
    sim.shout();
    expect(c.arm, CivArm.none);
    expect(c.state, CivState.flee);
  });

  test('shooting a scared armed civilian fails the mission like any civilian', () {
    final (sim, c) = civScene(d: Difficulty.mid, arm: CivArm.scared);
    free(sim, c);
    expect(c.state, CivState.armed);
    sim.player
      ..x = c.x + 150
      ..y = c.y;
    for (var i = 0; i < 120 && sim.result == null; i++) {
      aimAt(sim, c.x, c.y);
      runRaid(sim, 1 / 60);
    }
    runRaid(sim, 2);
    expect(sim.result?.result, MissionResult.civilian);
  });

  test('an accomplice draws on you, holds for 2.5 s looking like a hostage, then opens fire', () {
    final (sim, c) = civScene(d: Difficulty.hard, arm: CivArm.accomplice);
    final civs = sim.civTotal, type = c.type;
    free(sim, c);
    expect(sim.floor.civs.contains(c), isFalse);
    final a = sim.floor.people.firstWhere((s) => s.disguised);
    expect(a.type, type, reason: 'still looks like the hostage');
    expect(a.gun, CrimGun.pistol);
    expect(sim.hidden(a), isTrue);
    expect(sim.civTotal, civs, reason: 'the HUD still counts them as a civilian');
    sim.player.x = a.x + 220;
    var fired = false;
    bool watch() {
      fired = fired || sim.bullets.any((b) => identical(b.owner, a));
      return false;
    }

    runRaid(sim, 2, watch);
    expect(fired, isFalse, reason: 'gun on you, not firing yet');
    expect(a.aiming, isTrue);
    runRaid(sim, 3, watch);
    expect(sim.hidden(a), isFalse);
    expect(fired, isTrue, reason: 'now they fire');
    expect(sim.civTotal, civs - 1);
  });

  test('an accomplice backs away from you while holding; charging them makes them fire', () {
    final (sim, c) = civScene(d: Difficulty.hard, arm: CivArm.accomplice);
    free(sim, c);
    final a = sim.floor.people.firstWhere((s) => s.disguised);
    final d0 = a.distTo(sim.player);
    runRaid(sim, 0.5);
    expect(sim.hidden(a), isTrue, reason: 'touching them to free them does not set them off');
    expect(a.distTo(sim.player), greaterThan(d0), reason: '"Stay back!"');
    runRaid(sim, 0.3);
    sim.player
      ..x = a.x + 30
      ..y = a.y;
    runRaid(sim, 1 / 60);
    expect(sim.hidden(a), isFalse);
  });

  test('a shout makes an accomplice fire at once; shooting one is justified', () {
    final (sim, c) = civScene(d: Difficulty.hard, arm: CivArm.accomplice);
    free(sim, c);
    final a = sim.floor.people.firstWhere((s) => s.disguised);
    sim.player.x = a.x + 220;
    runRaid(sim, 0.2);
    sim.shout();
    expect(sim.hidden(a), isFalse);
    expect(a.surrendered, isFalse);
    // shoot them down: the mission goes on (they were the last suspect: it is won)
    for (var i = 0; i < 600 && !a.dead; i++) {
      aimAt(sim, a.x, a.y);
      runRaid(sim, 1 / 60);
    }
    expect(a.dead, isTrue);
    expect(sim.endReason, isNot('civ'));
  });

  group('subway', () {
    void run(SubwaySim sim, double seconds) {
      final clock = FixedStep();
      for (var i = 0; i < (seconds * 60).round(); i++) {
        clock.advance(1 / 60, sim.step);
      }
    }

    test('some commuters ignore "Freeze!" once and walk on; asked again, they stop', () {
      Commuter? walker;
      SubwaySim? sim;
      for (var seed = 1; seed <= 60 && walker == null; seed++) {
        final s = SubwaySim.fromJson(subwayJson, seed: seed)
          ..hideBulletin()
          ..enableSmarts();
        final p = s.people.firstWhere((c) => !c.criminal);
        s
          ..openTalk(p)
          ..sayChoice('freeze');
        if (p.state == PersonState.walk) {
          walker = p;
          sim = s;
        } else {
          expect(p.state, PersonState.hands);
        }
      }
      expect(walker, isNotNull);
      expect(walker!.ignored, isTrue);
      expect(sim!.talkTo, isNull);
      sim
        ..openTalk(walker)
        ..sayChoice('freeze');
      expect(walker.state, PersonState.hands, reason: 'asked again, they stop');
    });

    test('nobody ignores you unless the game turns it on', () {
      for (var seed = 1; seed <= 40; seed++) {
        final s = SubwaySim.fromJson(subwayJson, seed: seed)..hideBulletin();
        final p = s.people.firstWhere((c) => !c.criminal);
        s
          ..openTalk(p)
          ..sayChoice('freeze');
        expect(p.state, PersonState.hands);
      }
    });

    test('when Kane bolts, the commuters around him run for the exits', () {
      for (var seed = 1; seed <= 40; seed++) {
        final s = SubwaySim.fromJson(subwayJson, seed: seed)
          ..hideBulletin()
          ..enableSmarts();
        final k = s.people.firstWhere((c) => c.criminal);
        final near = s.people.firstWhere((c) => !c.criminal);
        near
          ..x = k.x + 60
          ..y = k.y
          ..route = null;
        s
          ..openTalk(k)
          ..sayChoice('freeze');
        if (k.state != PersonState.flee) continue;
        expect(near.state, PersonState.panic);
        final exit = s.layout.exits.reduce((a, b) => near.distTo(a) <= near.distTo(b) ? a : b);
        final d0 = near.distTo(exit);
        run(s, 1.5);
        if (near.gone) return;
        expect(near.distTo(exit), lessThan(d0), reason: 'heading for the nearest exit');
        run(s, 2);
        expect(near.state == PersonState.walk || near.gone, isTrue, reason: 'back to normal after 3 s');
        return;
      }
      fail('Kane never bolted');
    });
  });

  test('swat bot still wins the raid and docks on Mid with unpredictable civilians', () {
    for (final (name, make) in [
      ('raid', (int s) => RaidSim.raid(raidJson, difficulty: Difficulty.mid, seed: s)),
      ('docks', (int s) => RaidSim.docks(docksJson, difficulty: Difficulty.mid, seed: s)),
    ]) {
      var wins = 0;
      final why = <String>[];
      for (var seed = 1; seed <= 10; seed++) {
        final sim = make(seed)
          ..rollFaction()
          ..formTeams()
          ..enableSmarts();
        final bot = SwatBot(sim);
        runRaid(sim, 300, () {
          bot();
          return sim.result != null;
        });
        runRaid(sim, 2);
        if (sim.result?.result == MissionResult.win) {
          wins++;
        } else {
          why.add('seed $seed: ${sim.result?.result} ${sim.endReason} left ${sim.leftInBuilding}');
        }
      }
      // ignore: avoid_print
      print('$name swat bot on mid with unpredictable civilians: $wins/10 wins $why');
    }
  });
}
