import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:grayhaven/sim/ai/crew_robber.dart';
import 'package:grayhaven/sim/combat/radio.dart';
import 'package:grayhaven/sim/core/angles.dart';
import 'package:grayhaven/sim/core/fixed_step.dart';
import 'package:grayhaven/sim/entities/character.dart';
import 'package:grayhaven/sim/entities/shots.dart';
import 'package:grayhaven/sim/events.dart';
import 'package:grayhaven/sim/missions/bank.dart';
import 'package:grayhaven/sim/missions/chase.dart';
import 'package:grayhaven/sim/missions/player_sim.dart';
import 'package:grayhaven/sim/missions/raid.dart';
import 'package:grayhaven/sim/missions/standoff.dart';
import 'package:grayhaven/sim/missions/subway.dart';

import 'raid_bot.dart';

/// The radio (phase 2 "Radio panel"): twelve generic phrases in every scene; the squad,
/// the officers or dispatch answer with the same phrases and act on what they can.
void main() {
  Map<String, dynamic> map(String name) =>
      jsonDecode(File('assets/maps/$name.json').readAsStringSync()) as Map<String, dynamic>;
  final bankJson = map('bank'), chaseJson = map('chase'), raidJson = map('raid'), standoffJson = map('standoff');
  final subwayJson = map('subway');

  void run(PlayerSim sim, double seconds, [void Function()? each]) {
    final clock = FixedStep();
    for (var i = 0; i < (seconds * 60).round(); i++) {
      each?.call();
      clock.advance(1 / 60, sim.step);
    }
  }

  test('twelve phrases; what you say goes on the log, and the answer repeats the phrase', () {
    expect(Phrase.values.length, 12);
    final sim = BankSim.fromJson(bankJson, seed: 3);
    sim.radioSay(Phrase.status);
    expect(sim.radioLog.map((l) => l.who), ['You', 'Dispatch']);
    expect(sim.radioLog.last.phrase, Phrase.status);
    expect(sim.radioLog.last.detail, '6 robbers free, 0 of 6 hostages out, 180 s on the vault.');
    expect(sim.msg!.text, 'Dispatch: Status. 6 robbers free, 0 of 6 hostages out, 180 s on the vault.');
    sim.radioSay(Phrase.breach);
    expect(sim.radioLog.last.text, 'Dispatch: Breach. No units in position for that.');
    expect(sim.radioSeq, 4);
    expect(sim.sounds.where((s) => s == Sfx.radio).length, 2, reason: 'radio static once a send');
  });

  test('Officer down: a medic brings one extra bandage, once a scene, in every scene', () {
    for (final sim in <PlayerSim>[
      BankSim.fromJson(bankJson, seed: 3),
      StandoffSim.fromJson(standoffJson, seed: 2),
      ChaseSim.fromJson(chaseJson, seed: 1),
      SubwaySim.fromJson(subwayJson, seed: 2),
      RaidSim.raid(raidJson, seed: 3),
    ]) {
      final n = sim.bandages;
      sim.radioSay(Phrase.officerDown);
      sim.radioSay(Phrase.officerDown);
      expect(sim.bandages, n + 1, reason: sim.runtimeType.toString());
      expect(sim.radioLog.last.detail, contains('been and gone'));
    }
  });

  test('bank: backup puts 30 s on the vault, once; lock it down slows the alarm by 3 s', () {
    final sim = BankSim.fromJson(bankJson, seed: 3);
    sim.radioSay(Phrase.backup);
    expect(sim.vaultT, 210);
    sim.radioSay(Phrase.backup);
    expect(sim.vaultT, 210);
    sim.radioSay(Phrase.lockdown);
    final CrewRobber r = sim.robbers.first;
    sim.onSpotted(r);
    expect(sim.alarm, isFalse);
    run(sim, 2.9);
    expect(sim.alarm, isFalse);
    run(sim, 0.2);
    expect(sim.alarm, isTrue);
    expect(sim.radioLog.any((l) => l.detail == "The alarm's ringing inside."), isTrue);
    final plain = BankSim.fromJson(bankJson, seed: 3);
    plain.onSpotted(plain.robbers.first);
    expect(plain.alarm, isTrue, reason: 'without it the alarm goes at once');
  });

  test('bank: dispatch calls the vault at 60 and 30 seconds left', () {
    final sim = BankSim.fromJson(bankJson, seed: 3)..vaultT = 61;
    run(sim, 1.2);
    expect(sim.radioLog.last.text, 'Dispatch: Status. 60 s left on the vault.');
    sim.vaultT = 30.5;
    run(sim, 0.6);
    expect(sim.radioLog.last.text, 'Dispatch: Status. 30 s left on the vault.');
  });

  test('chase: backup boxes the truck in, the spike strip takes a tyre, dispatch calls turns', () {
    double ran(bool boxed) {
      final sim = ChaseSim.fromJson(chaseJson, seed: 5);
      run(sim, 3);
      if (boxed) sim.radioSay(Phrase.backup);
      final x0 = sim.gcar.x, y0 = sim.gcar.y;
      run(sim, 6);
      return (sim.gcar.x - x0).abs() + (sim.gcar.y - y0).abs();
    }

    expect(ran(true), lessThan(ran(false) * 0.95));
    final sim = ChaseSim.fromJson(chaseJson, seed: 5);
    sim.radioSay(Phrase.lockdown);
    run(sim, Radio.spikeTime - 0.2);
    expect(sim.gcar.hull.flats, 0);
    run(sim, 0.4);
    expect(sim.gcar.hull.flats, 1);
    expect(sim.radioLog.last.text, 'Dispatch: Lock it down. Spikes got them: a tyre is gone.');
    // the police car parked across its road ahead: the driver turns off, and dispatch says so
    final turned = ChaseSim.fromJson(chaseJson, seed: 5);
    run(turned, 12, () {
      final g = turned.gcar;
      turned.pcar
        ..x = g.x + g.fx * 420
        ..y = g.y + g.fy * 420
        ..vx = 0
        ..vy = 0;
    });
    expect(turned.radioLog.any((l) => l.detail.startsWith('Suspect turning')), isTrue);
    final demo = ChaseSim.fromJson(chaseJson, seed: 5, demo: true);
    run(demo, 20);
    expect(demo.radioLog, isEmpty, reason: 'the menu demo stays off the air');
  });

  test('subway: backup holds the next train 20 s; lock it down shuts the exits for 20 s', () {
    final sim = SubwaySim.fromJson(subwayJson, seed: 2)..hideBulletin();
    final before = sim.timeToTrain;
    sim.radioSay(Phrase.backup);
    expect(sim.timeToTrain, before + 20);
    sim.radioSay(Phrase.lockdown);
    expect(sim.exitsLocked, isTrue);
    run(sim, 15);
    final left = sim.people.where((p) => p.gone).length;
    expect(left, 0, reason: 'nobody walks out while the exits are shut');
    expect(sim.escaped, isNull);
    run(sim, 6);
    expect(sim.exitsLocked, isFalse);
    sim.train.t = 4.5;
    run(sim, 1);
    expect(sim.radioLog.last.text, 'Dispatch: Status. Train in 10 s.');
  });

  test('standoff: hold fire stops the officers shooting; backup, cover and hold set their orders', () {
    int copShots(bool quiet) {
      final sim = StandoffSim.fromJson(standoffJson, seed: 2);
      if (quiet) sim.radioSay(Phrase.holdFire);
      var n = 0;
      run(sim, 10, () => n += sim.bullets.where((b) => b.team == Team.cop && !b.owner.isPlayer && b.life > 0.98).length);
      return n;
    }

    expect(copShots(false), greaterThan(0));
    expect(copShots(true), 0);
    final sim = StandoffSim.fromJson(standoffJson, seed: 2);
    sim.radioSay(Phrase.backup);
    expect(sim.fastT, Radio.standoffOrder);
    final target = sim.robbers[1];
    sim.player.ang = angTo(sim.player.x, sim.player.y, target.x, target.y);
    sim.radioSay(Phrase.cover);
    expect(sim.focus, same(target));
    expect(sim.radioLog.last.text, 'Officer: Cover me. On your target.');
    sim.radioSay(Phrase.hold);
    run(sim, 5);
    expect(sim.cops.every((c) => c.state == CoverState.hide), isTrue);
    sim.radioSay(Phrase.weaponsFree);
    expect(sim.holdFire, isFalse);
  });

  test('standoff: a downed officer is called in', () {
    final sim = StandoffSim.fromJson(standoffJson, seed: 2);
    sim.damage(sim.cops[0], 999, sim.robbers[0]);
    expect(sim.radioLog.last.text, 'Officer: Officer down. Hold the line.');
    sim.damage(sim.cops[1], 999, sim.robbers[0]);
    expect(sim.radioLog.last.phrase, Phrase.backup);
    expect(sim.msg!.text, 'Officer: Need backup. Two of us are down.');
  });

  test('raid: cover, hold, move up and fall back move Bravo; breach needs a door', () {
    final sim = RaidSim.raid(raidJson, seed: 3);
    run(sim, 0.5);
    final p = sim.player..ang = 0;
    sim.radioSay(Phrase.cover);
    expect(sim.squad.every((m) => m.order == SquadOrder.cover && m.watchAng == 0), isTrue);
    expect(sim.radioLog.last.who, 'Hale');
    sim.radioSay(Phrase.moveUp);
    expect(sim.squad.every((m) => m.order == SquadOrder.hold), isTrue);
    final ahead = sim.squad[1].holdAt!;
    expect(ahead.y, lessThan(p.y - 20), reason: 'up the screen, where you face');
    expect(ahead.distTo(p), lessThanOrEqualTo(Radio.moveUp + 1));
    sim.radioSay(Phrase.fallBack);
    expect(sim.squad[1].holdAt!.distTo(sim.entryPoint), lessThan(40));
    sim.radioSay(Phrase.breach);
    expect(sim.radioLog.last.detail, 'No door by you.');
    sim.radioSay(Phrase.backup);
    expect(sim.squad.every((m) => m.order == SquadOrder.follow), isTrue);
    sim.radioSay(Phrase.holdFire);
    expect(sim.holdFire, isTrue);
    sim.radioSay(Phrase.lockdown);
    expect(sim.radioLog.last.detail, 'No units in position for that.');
  });

  test('raid: hold fire keeps Bravo from opening up on a suspect who is not aiming', () {
    int squadShots(bool quiet) {
      final sim = RaidSim.raid(raidJson, seed: 3);
      if (quiet) sim.radioSay(Phrase.holdFire);
      final e = sim.floor.people.first;
      var n = 0;
      runRaid(sim, 3, () {
        e
          ..x = sim.squad[0].x + 120
          ..y = sim.squad[0].y
          ..alert = false
          ..aiming = false;
        n += sim.bullets.where((b) => b.owner is SquadMate && b.life > 0.98).length;
        return false;
      });
      return n;
    }

    expect(squadShots(false), greaterThan(0));
    expect(squadShots(true), 0);
  });

  test('raid: cuff them sends the nearest mate; officer down sends one to revive', () {
    final sim = RaidSim.raid(raidJson, seed: 3);
    final p = sim.player;
    final e = sim.floor.people.first
      ..x = p.x + 80
      ..y = p.y
      ..surrendered = true;
    sim.radioSay(Phrase.cuff);
    expect(sim.squad.any((m) => m.task?.who == e), isTrue);
    expect(sim.radioLog.last.detail, 'On it.');
    runRaid(sim, 4);
    expect(e.cuffed, isTrue);
    // a teammate goes down: called in, and a mate goes to pick them up
    final down = sim.squad[2];
    sim.bullets.add(Bullet(x: down.x, y: down.y, vx: 0, vy: 0, team: Team.robber, dmg: 999, life: 1, owner: e, kind: ShotKind.bullet));
    runRaid(sim, 1 / 60);
    expect(down.downed, isTrue);
    expect(sim.radioLog.any((l) => l.who == down.short && l.phrase == Phrase.officerDown), isTrue);
    p
      ..x = down.x + 200
      ..y = down.y;
    sim.radioSay(Phrase.officerDown);
    expect(sim.squad.any((m) => m.medicFor == down), isTrue);
    runRaid(sim, 6);
    expect(down.downed, isFalse);
  });
}
