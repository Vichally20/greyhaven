import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:grayhaven/sim/combat/cover.dart';
import 'package:grayhaven/sim/combat/weapons.dart';
import 'package:grayhaven/sim/core/fixed_step.dart';
import 'package:grayhaven/sim/core/v2.dart';
import 'package:grayhaven/sim/entities/character.dart';
import 'package:grayhaven/sim/entities/shots.dart';
import 'package:grayhaven/sim/missions/bank.dart';
import 'package:grayhaven/sim/missions/player_sim.dart';
import 'package:grayhaven/sim/missions/raid.dart';
import 'package:grayhaven/sim/missions/standoff.dart';
import 'package:grayhaven/sim/world/map_data.dart';

/// Cover (phase 2 of the Future features plan): walk into an obstacle to snap into cover;
/// crouched you are hidden behind it, aiming leans out, BLIND fires over it; battle-rifle
/// and sniper rounds go through wood.
void main() {
  Map<String, dynamic> map(String name) =>
      jsonDecode(File('assets/maps/$name.json').readAsStringSync()) as Map<String, dynamic>;
  final bankJson = map('bank'), standoffJson = map('standoff'), docksJson = map('docks');

  void run(PlayerSim sim, double seconds, [void Function()? each]) {
    final clock = FixedStep();
    for (var i = 0; i < (seconds * 60).round(); i++) {
      each?.call();
      clock.advance(1 / 60, sim.step);
    }
  }

  void move(PlayerSim sim, double x, double y) => sim.input
    ..moveX = x
    ..moveY = y;

  void aim(PlayerSim sim, double x, double y) => sim.input
    ..aimX = x
    ..aimY = y
    ..aimM = 0.35; // aiming, not firing

  Bullet round(PlayerSim sim, Character owner, double x, double y, {Firearm? gun}) => Bullet(
        x: x, y: y, vx: 0, vy: 0, team: owner.team, dmg: gun?.dmg ?? 1, life: 1, owner: owner, kind: ShotKind.bullet)
    ..gun = gun;

  // The bank's long wooden counter (low) and a stone pillar (tall).
  BankSim bank({Firearm firearm = Firearm.pistol}) => BankSim.fromJson(bankJson, firearm: firearm, seed: 1);
  Furniture counter(BankSim s) => s.map.furniture.firstWhere((f) => f.type == 'counter');
  Furniture pillar(BankSim s) => s.map.furniture.firstWhere((f) => f.type == 'pillar');

  /// Puts the player just south of the counter and walks them into it.
  BankSim behindCounter({Firearm firearm = Firearm.pistol}) {
    final sim = bank(firearm: firearm);
    final c = counter(sim);
    sim.player
      ..x = 900
      ..y = c.bottom + 16;
    move(sim, 0, -1);
    run(sim, 0.3);
    move(sim, 0, 0);
    run(sim, 1 / 60);
    return sim;
  }

  test('materials: wood furniture, stone and steel everything else', () {
    final sim = bank();
    expect(counter(sim).matter, Matter.wood);
    expect(pillar(sim).matter, Matter.concrete);
    expect(matterOf(sim.map.walls.first), Matter.concrete);
    expect(Firearm.battle.pierce && Firearm.sniper.pierce, isTrue);
    expect(Firearm.values.where((f) => f.pierce), [Firearm.battle, Firearm.sniper]);
  });

  test('walking into the counter snaps you into cover; a brush past does not', () {
    final sim = bank(), c = counter(sim);
    sim.player
      ..x = 900
      ..y = c.bottom + 16;
    move(sim, 0, -1);
    run(sim, 0.1);
    expect(sim.cover, isNull, reason: 'not yet');
    run(sim, 0.2);
    final spot = sim.cover!;
    expect(identical(spot.box, c), isTrue);
    expect((spot.nx, spot.ny), (0.0, 1.0), reason: 'against its south face');
    // walking at it from the side at a slant does not count
    final side = bank();
    side.player
      ..x = 900
      ..y = c.bottom + 16;
    move(side, 0.9, -0.3);
    run(side, 0.5);
    expect(side.cover, isNull);
  });

  test('in cover you crouch-walk along it, and leave by stepping back or off its end', () {
    final sim = behindCounter(), c = counter(sim);
    final x0 = sim.player.x;
    move(sim, 1, 0);
    run(sim, 0.5);
    expect(sim.cover, isNotNull);
    final crawled = sim.player.x - x0;
    expect(crawled, closeTo(150 * Cover.crawl * 0.5, 6), reason: 'bank walk speed 150 x crawl');
    expect(sim.player.y, closeTo(c.bottom + sim.player.r, 1.5), reason: 'stays flush');
    move(sim, 0, 1);
    run(sim, 0.1);
    expect(sim.cover, isNull, reason: 'stepped back');
    // off the end
    final end = behindCounter();
    end.player.x = c.right - 20;
    move(end, 1, 0);
    run(end, 1);
    expect(end.cover, isNull, reason: 'slid past the end');
  });

  test('crouched you are hidden from the far side; leaning out you are not', () {
    final sim = behindCounter(), c = counter(sim), p = sim.player;
    final north = V2(p.x + 40, c.y - 200), south = V2(p.x + 200, p.y + 60);
    expect(sim.ducked, isTrue);
    expect(sim.sees(north, p), isFalse);
    expect(sim.sees(p, north), isFalse);
    expect(sim.sees(south, p), isTrue, reason: 'same side');
    expect(sim.shotClear(north, p), isFalse);
    aim(sim, 0, -1);
    run(sim, 1 / 60);
    expect(sim.leaning, isTrue);
    expect(sim.sees(north, p), isTrue);
    expect(sim.shotClear(north, p), isTrue);
    // out of cover the low counter does not hide you, but it does stop a shot
    final open = bank();
    open.player
      ..x = 900
      ..y = c.bottom + 30;
    expect(open.sees(north, open.player), isTrue);
    expect(open.shotClear(north, open.player), isFalse);
  });

  test('rounds: your own go over your cover; theirs stop on it unless you lean out', () {
    final sim = behindCounter(), c = counter(sim), p = sim.player;
    final crook = Character('robber', Team.robber, p.x, c.y - 100, 3);
    expect(sim.stopsBullet(round(sim, p, p.x, c.y + 10), c), isFalse);
    expect(sim.stopsBullet(round(sim, crook, p.x, c.y + 10), c), isTrue);
    aim(sim, 0, -1);
    run(sim, 1 / 60);
    expect(sim.stopsBullet(round(sim, crook, p.x, c.y + 10), c), isFalse, reason: 'leaning: near you it is open');
    expect(sim.stopsBullet(round(sim, crook, p.x + 400, c.y + 10), c), isTrue, reason: 'far along the counter');
    // another obstacle is not your cover
    expect(sim.stopsBullet(round(sim, p, 700, 760), pillar(sim)), isTrue);
  });

  test('firing blind: shoots over the cover with a wild spread and stays crouched', () {
    final sim = behindCounter(), c = counter(sim);
    sim.input.blind = true;
    expect(sim.blindFiring, isTrue);
    expect(sim.extraSpread(sim.player), Cover.blindSpread);
    final before = sim.shots;
    var over = 0;
    run(sim, 1, () {
      for (final b in sim.bullets) {
        if (b.owner.isPlayer && b.y < c.y) over++;
      }
    });
    expect(sim.shots, greaterThan(before));
    expect(over, greaterThan(0), reason: 'rounds cleared the counter');
    expect(sim.ducked, isTrue);
    expect(sim.player.ang, closeTo(0, 1e-9), reason: 'facing the counter (north)');
    // the taser and baton cannot fire blind
    sim.input.selectWeapon = Weapon.taser;
    run(sim, 0.1);
    expect(sim.blindFiring, isFalse);
  });

  test('battle-rifle and sniper rounds go through wood once each, losing damage; not stone', () {
    final sim = bank(firearm: Firearm.battle), p = sim.player, c = counter(sim);
    final b = round(sim, p, c.x + 10, c.y + 10, gun: Firearm.battle);
    expect(sim.stopsBullet(b, c), isFalse);
    expect(b.dmg, closeTo(Firearm.battle.dmg * Cover.woodKeep, 1e-9));
    expect(sim.stopsBullet(b, c), isFalse);
    expect(b.dmg, closeTo(Firearm.battle.dmg * Cover.woodKeep, 1e-9), reason: 'charged once per piece');
    expect(sim.stopsBullet(round(sim, p, 0, 0, gun: Firearm.sniper), c), isFalse);
    expect(sim.stopsBullet(round(sim, p, 0, 0, gun: Firearm.battle), pillar(sim)), isTrue);
    expect(sim.stopsBullet(round(sim, p, 0, 0, gun: Firearm.pistol), c), isTrue);
    expect(sim.stopsBullet(round(sim, p, 0, 0, gun: Firearm.battle), sim.map.walls.first), isTrue);
  });

  test('standoff: crouched behind a planter you are not exposed; leaning out you are', () {
    final sim = StandoffSim.fromJson(standoffJson, seed: 2);
    final planter = sim.map.furniture.firstWhere((f) => f.type == 'planter');
    expect(sim.coverBoxes.any((b) => (b as Furniture).type == 'building'), isFalse);
    sim.player
      ..x = planter.x + planter.w / 2
      ..y = planter.bottom + 16;
    move(sim, 0, -1);
    run(sim, 0.3);
    move(sim, 0, 0);
    run(sim, 1 / 60);
    expect(identical(sim.cover?.box, planter), isTrue);
    expect(sim.exposed(sim.player), isFalse);
    aim(sim, 0, -1);
    run(sim, 1 / 60);
    expect(sim.exposed(sim.player), isTrue);
  });

  test('docks: the shipping containers are cover; the water is not', () {
    final sim = RaidSim.docks(docksJson, seed: 3);
    final boxes = sim.coverBoxes.toList();
    expect(boxes.whereType<RaidWall>().length, greaterThan(20));
    expect(boxes.whereType<Furniture>().any((f) => f.type == 'water'), isFalse);
  });
}
