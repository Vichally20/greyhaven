import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:grayhaven/sim/combat/weapons.dart';
import 'package:grayhaven/sim/config/difficulty.dart';
import 'package:grayhaven/sim/core/v2.dart';
import 'package:grayhaven/sim/missions/mission_stats.dart';
import 'package:grayhaven/sim/missions/raid.dart';

import 'raid_bot.dart';

/// Bots for the raid, driving the sim directly with no screen.
void main() {
  final json = jsonDecode(File('assets/maps/raid.json').readAsStringSync()) as Map<String, dynamic>;

  RaidSim raid({Difficulty d = Difficulty.mid, Firearm f = Firearm.pistol, int seed = 3}) =>
      RaidSim.raid(json, difficulty: d, firearm: f, seed: seed);

  /// Puts the player at (x, y) on the current floor.
  void place(RaidSim sim, double x, double y) => sim.player
    ..x = x
    ..y = y;

  test('the building: three floors, twelve suspects, Rico Valdez upstairs, four hostages, Bravo at the door', () {
    final sim = raid();
    expect(sim.floors.map((f) => f.name), ['Ground floor', 'Second floor', 'Top floor']);
    expect(sim.allEnemies.length, 12);
    final rico = sim.allEnemies.singleWhere((e) => e.boss);
    expect(rico.name, 'Rico Valdez');
    expect(rico.maxhp, 8);
    expect(rico.gun, CrimGun.rifle);
    expect(sim.floors[2].people.contains(rico), isTrue);
    expect(sim.allCivs.length, 4);
    expect(sim.squad.map((s) => s.name), ['Lt. Hale', 'Ofc. Diaz', 'Ofc. Kim']);
    expect((sim.player.x, sim.player.y), (70, 450));
    expect(sim.cur, 0);
    expect(sim.floors[0].doors.every((d) => !d.open), isTrue);
  });

  test('an idle minute in the corridor: the guards stay home and nobody spots you', () {
    final sim = raid(seed: 5);
    runRaid(sim, 60);
    expect(sim.over, isFalse);
    expect(sim.floor.people.where((e) => e.alert), isEmpty);
    for (final e in sim.floor.people.where((e) => e.mode == SuspectMode.guard)) {
      expect(e.distTo(e.home), lessThan(1));
    }
    final pat = sim.floor.people.singleWhere((e) => e.mode == SuspectMode.patrol);
    expect(pat.x, inInclusiveRange(680, 1240));
    for (final s in sim.squad) {
      expect(s.distTo(sim.player), lessThan(140));
    }
  });

  test('the squad follows in a wedge, and holds where told', () {
    final sim = raid();
    // nobody in sight, or Bravo stops to engage
    sim.floor.people.singleWhere((e) => e.mode == SuspectMode.patrol).dead = true;
    final w = Walker(sim);
    runRaid(sim, 6, () => w.step(560, 450, 6));
    runRaid(sim, 2);
    for (final s in sim.squad) {
      expect(s.distTo(sim.player), lessThan(130), reason: s.name);
    }
    sim.orderHold();
    final spots = [for (final s in sim.squad) V2(s.x, s.y)];
    runRaid(sim, 4, () => w.step(260, 450, 6));
    for (var k = 0; k < 3; k++) {
      expect(sim.squad[k].distTo(spots[k]), lessThan(35));
    }
    sim.orderFollow();
    runRaid(sim, 4);
    for (final s in sim.squad) {
      expect(s.distTo(sim.player), lessThan(130));
    }
  });

  test('opening a door quietly lets people through it; kicking it stuns whoever is close', () {
    final sim = raid();
    final f = sim.floor, door = f.doors[0];
    place(sim, door.cx, sim.corTop + 30);
    expect(f.nav.lineClear(door.cx, 420, door.cx, 340), isFalse);
    sim.openQuiet();
    expect(door.open, isTrue);
    expect(f.nav.lineClear(door.cx, 420, door.cx, 340), isTrue);
    expect(f.people.where((e) => e.alert), isEmpty);

    final sim2 = raid();
    final d2 = sim2.floor.doors[0], guard = sim2.floor.people.firstWhere((e) => sim2.floor.roomAt(e.x, e.y) == d2.room);
    guard
      ..x = d2.cx
      ..y = d2.y - 60;
    place(sim2, d2.cx, sim2.corTop + 30);
    sim2.kickDoor();
    expect(d2.open, isTrue);
    expect(guard.alert, isTrue);
    expect(guard.stun, 1);
    expect(sim2.floors[1].alerted, isTrue);
  });

  test('breach: Bravo stacks on the door, flashes the room, goes in and cuffs who gives up', () {
    final sim = raid(d: Difficulty.easy, seed: 2);
    final f = sim.floor, door = f.doors[0];
    final inside = f.people.where((e) => f.roomAt(e.x, e.y) == door.room).toList();
    expect(inside, isNotEmpty);
    final w = Walker(sim);
    runRaid(sim, 8, () => w.step(door.cx + 20, sim.corTop + 30, 6));
    runRaid(sim, 1.5);
    sim.startBreach();
    expect(sim.breach, isNotNull);
    expect(sim.squad.every((s) => s.task?.kind == TaskKind.stack), isTrue);
    runRaid(sim, 6, () => door.open);
    expect(door.open, isTrue, reason: 'the breach goes within 5 s');
    expect(sim.flash, isNotEmpty);
    for (final e in inside) {
      expect(e.stun > 0 || !e.live, isTrue);
      expect(e.alert, isTrue);
    }
    expect(sim.squad.where((s) => s.task?.kind == TaskKind.entry).length, 3);
    runRaid(sim, 15, () => inside.every((e) => e.cuffed || e.dead));
    expect(inside.every((e) => e.cuffed || e.dead || e.surrendered), isTrue);
  });

  test('the stairs fade you up with the team; a gunshot below has the floor above waiting', () {
    final sim = raid();
    aimAt(sim, 70, 600);
    runRaid(sim, 0.1);
    standStill(sim);
    expect(sim.shots, greaterThan(0));
    expect(sim.floors[1].alerted, isTrue);
    final st = sim.stair!;
    place(sim, st.x + 80, st.y + 200);
    for (final s in sim.squad) {
      s
        ..x = st.x + 80
        ..y = st.y + 250;
    }
    expect(sim.inStairs(), isTrue);
    sim.changeFloor(1);
    runRaid(sim, 0.3);
    expect(sim.cur, 0);
    runRaid(sim, 0.1);
    expect(sim.cur, 1);
    expect((sim.player.x, sim.player.y), (sim.arrive!.x, sim.arrive!.y));
    expect(sim.squad.every((s) => s.floor == 1), isTrue);
    expect(sim.floors[1].visited, isTrue);
    expect(sim.floors[1].people.every((e) => e.alert), isTrue);
    runRaid(sim, 0.4);
    expect(sim.fadeTo, isNull);
    sim.changeFloor(-1);
    runRaid(sim, 0.8);
    expect(sim.cur, 0);
  });

  test('an officer who goes down bleeds out unless you get to them in time', () {
    final sim = raid(d: Difficulty.mid);
    place(sim, 300, 450);
    final kim = sim.squad[2];
    kim
      ..hp = 0
      ..downed = true
      ..bleed = sim.difficulty.bleedOut;
    runRaid(sim, sim.difficulty.bleedOut + 0.5);
    expect(kim.dead, isTrue);
    expect(sim.lost, 1);

    final sim2 = raid();
    final diaz = sim2.squad[1];
    diaz
      ..hp = 0
      ..downed = true
      ..bleed = 10;
    place(sim2, diaz.x + 20, diaz.y);
    runRaid(sim2, 1.8);
    expect(diaz.downed, isFalse);
    expect(diaz.hp, 50);
    expect(sim2.lost, 0);
  });

  test('a freed hostage walks to the stairwell and counts as rescued', () {
    final sim = raid();
    final f = sim.floor, civ = f.civs.single;
    for (final d in f.doors) {
      d.open = true;
    }
    f.refresh();
    for (final e in f.people) {
      e.dead = true;
    }
    place(sim, civ.x, civ.y - 22);
    runRaid(sim, 0.1);
    expect(civ.state, CivState.flee);
    runRaid(sim, 30, () => civ.state == CivState.safe);
    expect(civ.state, CivState.safe);
    expect(sim.rescued, 1);
  });

  test('shooting a hostage fails the mission; a taser hit is only a warning', () {
    final sim = raid();
    final civ = sim.floor.civs.single;
    place(sim, civ.x, civ.y - 80);
    for (final d in sim.floor.doors) {
      d.open = true;
    }
    sim.floor.refresh();
    sim.input.selectWeapon = Weapon.taser;
    runRaid(sim, 0.3);
    final before = sim.shots;
    aimAt(sim, civ.x, civ.y);
    runRaid(sim, 0.1);
    standStill(sim);
    runRaid(sim, 1);
    expect(sim.shots, greaterThan(before));
    expect(sim.over, isFalse);
    expect(civ.state, CivState.kneel);
    sim.input.selectWeapon = Weapon.gun;
    runRaid(sim, 0.3);
    aimAt(sim, civ.x, civ.y);
    runRaid(sim, 0.3, () => sim.over);
    standStill(sim);
    expect(sim.over, isTrue);
    expect(sim.endReason, 'civ');
    runRaid(sim, 2);
    expect(sim.result!.result, MissionResult.civilian);
    expect(sim.result!.eyebrow, 'MISSION FAILED');
  });

  test('tase a suspect, then cuff them by walking up', () {
    final sim = raid();
    final pat = sim.floor.people.singleWhere((e) => e.mode == SuspectMode.patrol);
    place(sim, pat.x - 100, pat.y);
    sim.input.selectWeapon = Weapon.taser;
    runRaid(sim, 0.02);
    aimAt(sim, pat.x, pat.y);
    runRaid(sim, 0.4, () => pat.stun > 0);
    expect(pat.stun, greaterThan(0));
    final w = Walker(sim);
    runRaid(sim, 2, () => pat.cuffed || w.step(pat.x, pat.y, 2));
    runRaid(sim, 0.1);
    expect(pat.cuffed, isTrue);
    expect(pat.dead, isFalse);
  });

  test('a suspect who sees you raises the alarm and shoots back', () {
    final sim = raid(d: Difficulty.hard);
    final pat = sim.floor.people.singleWhere((e) => e.mode == SuspectMode.patrol);
    place(sim, pat.x + 150, 450);
    pat.look = pat.ang = 1.5708;
    runRaid(sim, 3);
    expect(pat.alert, isTrue);
    expect(pat.mode, SuspectMode.combat);
    expect(sim.player.hp, lessThan(100));
  });

  test('swat bot: clears all three floors with Bravo, frees the hostages and wins', () {
    var wins = 0;
    final why = <String>[];
    for (var seed = 1; seed <= 10; seed++) {
      final sim = raid(d: Difficulty.easy, seed: seed);
      final bot = SwatBot(sim);
      runRaid(sim, 300, () {
        bot();
        return sim.result != null;
      });
      runRaid(sim, 2);
      final r = sim.result;
      if (r?.result == MissionResult.win) {
        wins++;
        expect(r!.eyebrow, 'BUILDING SECURE');
      } else {
        why.add('seed $seed: ${r?.result} floor ${sim.cur} left ${sim.leftInBuilding} hp ${sim.player.hp}');
      }
    }
    // ignore: avoid_print
    print('raid swat bot on easy: $wins/10 wins');
    expect(wins, greaterThanOrEqualTo(7), reason: why.join('\n'));
  });

  test('the end screen reports the clear', () {
    final sim = raid();
    final all = sim.allEnemies.toList();
    for (var k = 0; k < all.length; k++) {
      if (k.isEven) {
        all[k]
          ..surrendered = true
          ..cuffed = true;
      } else {
        all[k].dead = true;
      }
    }
    runRaid(sim, 2);
    final r = sim.result!;
    expect(r.result, MissionResult.win);
    expect(r.title, 'Building secure: 6 in cuffs, 6 dead');
    final rows = Map.fromEntries(r.rows.map((e) => MapEntry(e.$1, e.$2)));
    expect(rows['Taken alive'], '6 / 12');
    expect(rows['Civilians freed'], '0 / 4');
    expect(rows.containsKey('Kovač'), isFalse);
  });
}
