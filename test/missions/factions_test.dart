import 'dart:convert';
import 'dart:math' as math;
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:grayhaven/sim/ai/crew_robber.dart';
import 'package:grayhaven/sim/combat/faction.dart';
import 'package:grayhaven/sim/combat/suppression.dart';
import 'package:grayhaven/sim/combat/weapons.dart';
import 'package:grayhaven/sim/config/difficulty.dart';
import 'package:grayhaven/sim/core/angles.dart';
import 'package:grayhaven/sim/core/fixed_step.dart';
import 'package:grayhaven/sim/core/v2.dart';
import 'package:grayhaven/sim/missions/bank.dart';
import 'package:grayhaven/sim/missions/chase.dart';
import 'package:grayhaven/sim/missions/mission_stats.dart';
import 'package:grayhaven/sim/missions/player_sim.dart';
import 'package:grayhaven/sim/missions/raid.dart';
import 'package:grayhaven/sim/missions/standoff.dart';
import 'package:grayhaven/sim/missions/subway.dart';

import 'raid_bot.dart';

/// Criminal factions (phase 2 "Criminal skill tiers", built as factions at the user's
/// request): one faction per scene, rolled from the difficulty's mix, scaling each
/// criminal and changing how they fight.
void main() {
  Map<String, dynamic> map(String name) =>
      jsonDecode(File('assets/maps/$name.json').readAsStringSync()) as Map<String, dynamic>;
  final bankJson = map('bank'), standoffJson = map('standoff'), chaseJson = map('chase'), raidJson = map('raid');

  StandoffSim standoff({Difficulty d = Difficulty.mid, int seed = 2}) =>
      StandoffSim.fromJson(standoffJson, difficulty: d, seed: seed);

  void run(PlayerSim sim, double seconds) {
    final clock = FixedStep();
    for (var i = 0; i < (seconds * 60).round(); i++) {
      clock.advance(1 / 60, sim.step);
    }
  }

  test('the mix: each difficulty adds up to 100; Easy has no mercs or terrorists, Hard no street crews', () {
    for (final m in Faction.mix.values) {
      expect(m.reduce((a, b) => a + b), 100);
    }
    Set<Faction> seen(Difficulty d) => {for (var i = 0; i < 1000; i++) Faction.roll(d, i / 1000)};
    expect(seen(Difficulty.easy), {Faction.street, Faction.veteran, Faction.cartel, Faction.cult});
    expect(seen(Difficulty.mid), Faction.rollable.toSet());
    expect(seen(Difficulty.hard), {Faction.veteran, Faction.cartel, Faction.cult, Faction.mercs, Faction.terror});
    expect(Faction.roll(Difficulty.easy, 0.49), Faction.street);
    expect(Faction.roll(Difficulty.easy, 0.5), Faction.veteran);
    expect(Faction.roll(Difficulty.hard, 0.999), Faction.terror);
  });

  test('refitting the crew: health, guns, plates and will to fight by faction', () {
    final plain = standoff(),
        mercs = standoff()..useFaction(Faction.mercs),
        street = standoff()..useFaction(Faction.street);
    for (var i = 0; i < plain.robbers.length; i++) {
      final a = plain.robbers[i], m = mercs.robbers[i], s = street.robbers[i];
      expect(m.maxhp, closeTo(a.maxhp * 1.25, 1e-9));
      expect(m.gun, CrimGun.rifle);
      expect(m.type, 'gunman');
      expect(m.plates, 1);
      expect(m.bloodlust, closeTo((a.bloodlust + 0.1).clamp(0, 1), 1e-9));
      expect(s.maxhp, closeTo(a.maxhp * 0.8, 1e-9));
      expect(s.gun, CrimGun.pistol);
      expect(s.type, 'robber');
      expect(s.plates, 0);
      expect(s.bloodlust, closeTo((a.bloodlust - 0.2).clamp(0, 1), 1e-9));
    }
    final terror = standoff()..useFaction(Faction.terror);
    expect(terror.robbers.every((r) => r.bloodlust == 1), isTrue, reason: 'a terrorist cell never surrenders');
  });

  test('aim, spread, reaction, bursts and pauses scale by faction; police are not touched', () {
    // the same gun, the same roll: veterans aim 10% quicker
    final a = standoff(), m = standoff()..useFaction(Faction.mercs), v0 = standoff()..useFaction(Faction.veteran);
    expect(v0.crimAim(v0.robbers[0]), closeTo(a.crimAim(a.robbers[0]) * 0.9, 1e-9));
    final v = standoff()..useFaction(Faction.veteran), a2 = standoff();
    expect(v.crimPause(v.robbers[0]), closeTo(a2.crimPause(a2.robbers[0]) * 0.9 * 0.75, 1e-9));
    final c = standoff()..useFaction(Faction.cartel);
    final r = c.robbers[0];
    expect(c.crimBurst(r), r.gun!.burst + 2);
    // spread: the same round, fired the same way, strays further from a street crew
    final s1 = standoff()..useFaction(Faction.cult), s2 = standoff();
    final b1 = s1.crimFire(s1.robbers[0], 0)!, b2 = s2.crimFire(s2.robbers[0], 0)!;
    expect(math.atan2(b1.vx, -b1.vy), closeTo(math.atan2(b2.vx, -b2.vy) * 1.15, 1e-9));
    expect(m.coord, isTrue, reason: 'mercenaries work as a team on Mid');
    expect(a.coord, isFalse);
    expect(m.crimReact, closeTo(0.75, 1e-9));
    expect(m.cops.every((cop) => cop.plates == 0 && cop.maxhp == 10), isTrue);
  });

  test('pinned: a street crew ducks sooner, mercenaries hardly at all; officers as before', () {
    final s = standoff()..useFaction(Faction.street), m = standoff()..useFaction(Faction.mercs);
    final rs = s.robbers[0], rm = m.robbers[0];
    rs.suppression = rm.suppression = 0.45;
    expect(s.pinned(rs), isTrue);
    expect(m.pinned(rm), isFalse);
    rm.suppression = 0.9;
    expect(m.pinned(rm), isFalse);
    rm.suppression = 1;
    expect(m.pinned(rm), isTrue);
    final cop = s.cops[0]..suppression = Suppress.pin;
    expect(s.pinned(cop), isTrue);
    cop.suppression = 0.45;
    expect(s.pinned(cop), isFalse);
  });

  test('veteran robbers give up far sooner once half the crew is down', () {
    double pressure(Faction f, {required bool halfDown}) {
      final sim = standoff()..useFaction(f);
      final e = sim.robbers[0]
        ..bloodlust = 0.2
        ..pressT = 0;
      if (halfDown) {
        for (final r in sim.robbers.skip(sim.robbers.length ~/ 2)) {
          r.out = true;
        }
      }
      sim.pressureTick(e, 0, [V2(e.x + 200, e.y)], 1);
      return e.wavering;
    }

    expect(pressure(Faction.veteran, halfDown: false), pressure(Faction.cartel, halfDown: false));
    expect(
      pressure(Faction.veteran, halfDown: true),
      closeTo(pressure(Faction.cartel, halfDown: true) + 0.35 * 0.8, 1e-9),
    );
  });

  test('a wounded cult member stops fighting from where they stand and charges you', () {
    BankSim bank(Faction f) => BankSim.fromJson(bankJson, seed: 4)..useFaction(f);
    double closed(Faction f) {
      final sim = bank(f);
      final p = sim.player;
      final CrewRobber r = sim.robbers.first;
      p
        ..x = r.x
        ..y = r.y + 260;
      r
        ..alert = true
        ..mode = RobberMode.combat
        ..look = angTo(r.x, r.y, p.x, p.y)
        ..hp = r.maxhp * 0.4;
      for (final o in sim.robbers.skip(1)) {
        o.out = true;
      }
      final d0 = r.distTo(p);
      run(sim, 0.6);
      return d0 - r.distTo(p);
    }

    expect(bank(Faction.cult).charging(bank(Faction.cult).robbers.first..hp = 1), isTrue);
    expect(bank(Faction.cartel).charging(bank(Faction.cartel).robbers.first..hp = 1), isFalse);
    expect(closed(Faction.cult), greaterThan(40));
    expect(closed(Faction.cartel), lessThan(40));
  });

  test('the game rolls the crew and names it; the subway and the menu demo have none', () {
    final b = BankSim.fromJson(bankJson, difficulty: Difficulty.hard, seed: 9)..rollFaction();
    expect(b.faction, isNot(Faction.none));
    expect(b.faction, isNot(Faction.street));
    expect(b.msg!.text, '${b.faction.holds('the bank')}. Free the hostages and stop the vault crew. Tasers and batons are silent');
    final s = standoff()..useFaction(Faction.terror);
    expect(s.crewLine(s.faction), 'A terrorist cell is dug in behind their truck');
    final r = RaidSim.raid(raidJson, seed: 3)..useFaction(Faction.mercs);
    expect(r.crewLine(r.faction), 'Mercenaries hold the building');
    expect(r.allEnemies.every((e) => e.gun == CrimGun.rifle && e.plates == 1), isTrue);
    final sub = SubwaySim.fromJson(map('subway'), seed: 2)..rollFaction();
    expect(sub.faction, Faction.none);
    final demo = ChaseSim.fromJson(chaseJson, demo: true, seed: 1)..rollFaction();
    expect(demo.faction, Faction.none);
  });

  test('chase: runners who bail later are fitted out too; the end screen names the crew', () {
    final sim = ChaseSim.fromJson(chaseJson, seed: 1)..useFaction(Faction.street);
    sim.gcar.hull.hp = 10;
    run(sim, 6);
    expect(sim.runners.length, 3);
    expect(sim.runners.every((r) => r.gun == CrimGun.pistol && r.maxhp < 3), isTrue);
    sim.over = true;
    final s = standoff()..useFaction(Faction.cult);
    for (final r in s.robbers) {
      s.damage(r, r.hp, null, lethal: false);
    }
    run(s, 0.05);
    expect(s.result?.rows.last, ('Crew', 'Supremacist cult'));
    final plain = standoff();
    for (final r in plain.robbers) {
      plain.damage(r, r.hp, null, lethal: false);
    }
    run(plain, 0.05);
    expect(plain.result?.rows.any((row) => row.$1 == 'Crew'), isFalse);
  });

  test('swat bot still wins the raid on Easy with rolled crews', () {
    var wins = 0;
    final seen = <Faction>{};
    for (var seed = 1; seed <= 10; seed++) {
      final sim = RaidSim.raid(raidJson, difficulty: Difficulty.easy, seed: seed)..rollFaction();
      seen.add(sim.faction);
      final bot = SwatBot(sim);
      runRaid(sim, 300, () {
        bot();
        return sim.result != null;
      });
      runRaid(sim, 2);
      if (sim.result?.result == MissionResult.win) wins++;
    }
    // ignore: avoid_print
    print('raid swat bot on easy with factions ${seen.map((f) => f.name)}: $wins/10 wins');
    expect(wins, greaterThanOrEqualTo(6));
  });
}
