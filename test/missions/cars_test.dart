import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:grayhaven/sim/combat/weapons.dart';
import 'package:grayhaven/sim/core/fixed_step.dart';
import 'package:grayhaven/sim/core/v2.dart';
import 'package:grayhaven/sim/entities/character.dart';
import 'package:grayhaven/sim/entities/shots.dart';
import 'package:grayhaven/sim/missions/chase.dart';
import 'package:grayhaven/sim/missions/player_sim.dart';
import 'package:grayhaven/sim/missions/standoff.dart';
import 'package:grayhaven/sim/vehicles/car.dart';
import 'package:grayhaven/sim/vehicles/city.dart';
import 'package:grayhaven/sim/vehicles/damage.dart';

/// Destructible cars (phase 2 of the Future features plan): health by weight, crash and
/// gunfire damage, smoke, fire and wrecks, tyres, wrecks as cover, bystander damage.
void main() {
  Map<String, dynamic> map(String name) =>
      jsonDecode(File('assets/maps/$name.json').readAsStringSync()) as Map<String, dynamic>;
  final chaseJson = map('chase'), standoffJson = map('standoff');

  void run(PlayerSim sim, double seconds, [void Function()? each]) {
    final clock = FixedStep();
    for (var i = 0; i < (seconds * 60).round(); i++) {
      each?.call();
      clock.advance(1 / 60, sim.step);
    }
  }

  Bullet round(Character owner, double x, double y, {Firearm? gun, ShotKind kind = ShotKind.bullet, double dmg = 1}) =>
      Bullet(x: x, y: y, vx: 0, vy: 0, team: owner.team, dmg: dmg, life: 1, owner: owner, kind: kind)..gun = gun;

  test('health by weight; dents, smoke, fire, then a wreck; fire burns it out', () {
    final h = Hull(1.2);
    expect(h.max, 120);
    expect(h.stage, CarStage.fine);
    h.hit(40);
    expect(h.stage, CarStage.dented);
    h.hit(40);
    expect(h.stage, CarStage.smoking);
    h.hit(25);
    expect(h.stage, CarStage.burning);
    var t = 0.0;
    while (!h.tick(1 / 60) && t < 60) {
      t += 1 / 60;
    }
    expect(h.wrecked, isTrue);
    expect(t, closeTo(15 / CarDamage.burn, 0.05), reason: '15 health at 2 a second');
    expect(h.hit(10), isFalse, reason: 'a wreck takes no more');
    expect(Hull(1).max, 100);
    expect(Hull(1.5).max, 150);
  });

  test('tyres: up to four flats, each slows the car and pulls it to the side hit', () {
    final h = Hull(1);
    expect(h.blowTyre(-3), isTrue);
    expect(h.pace, closeTo(0.8, 1e-9));
    expect(h.pull, closeTo(-CarDamage.flatPull, 1e-9));
    for (var i = 0; i < 5; i++) {
      h.blowTyre(1);
    }
    expect(h.flats, 4);
    expect(h.pace, closeTo(math.pow(0.8, 4), 1e-9));
    expect(h.pull, closeTo(4 * CarDamage.flatPull, 1e-9));
  });

  test('what a round does to a car: 3, the battle rifle 6, the sniper 12, a dart nothing', () {
    final you = Character('police', Team.cop, 0, 0, 100)..isPlayer = true;
    final crook = Character('robber', Team.robber, 0, 0, 3);
    expect(CarDamage.ofRound(round(you, 0, 0, gun: Firearm.pistol)), 3);
    expect(CarDamage.ofRound(round(you, 0, 0, gun: Firearm.battle)), 6);
    expect(CarDamage.ofRound(round(you, 0, 0, gun: Firearm.sniper)), 12);
    expect(CarDamage.ofRound(round(crook, 0, 0, dmg: 8)), 3);
    expect(CarDamage.ofRound(round(you, 0, 0, kind: ShotKind.taser)), 0);
  });

  test('chase: a crash dents both cars by the impact; rammed traffic counts against you', () {
    final sim = ChaseSim.fromJson(chaseJson, seed: 1);
    final pc = sim.pcar;
    final t = Car('car_sedan_red', pc.x + pc.len - 6, pc.y, pc.ang, CarRole.traffic, sim.carSizes);
    sim.traffic.add(t);
    pc
      ..vx = 15 * pxm
      ..vy = 0;
    sim.collideCars(pc, t);
    final lostCar = pc.hull.max - pc.hull.hp, lostT = t.hull.max - t.hull.hp;
    expect(lostCar, greaterThan(5));
    expect(lostT, closeTo(lostCar, 1e-9), reason: 'both sides take the same');
    expect(sim.bystanders, contains(t));
    expect(sim.msg?.text, 'Civilian car hit: careful');
    // a gentle nudge does nothing
    final soft = ChaseSim.fromJson(chaseJson, seed: 1);
    final t2 = Car(
      'car_taxi',
      soft.pcar.x + soft.pcar.len - 6,
      soft.pcar.y,
      soft.pcar.ang,
      CarRole.traffic,
      soft.carSizes,
    );
    soft.pcar
      ..vx = 2 * pxm
      ..vy = 0;
    soft.collideCars(soft.pcar, t2);
    expect(t2.hull.hp, t2.hull.max);
  });

  test('chase: your wrecked car puts you on foot for good', () {
    final sim = ChaseSim.fromJson(chaseJson, seed: 1);
    sim.pcar.hull.hp = 1;
    sim.pcar.hull.hit(1, player: false);
    run(sim, 1 / 60);
    expect(sim.inCar, isFalse);
    expect(sim.msg?.text, 'Your car is wrecked. Go after them on foot');
    sim.player
      ..x = sim.pcar.x
      ..y = sim.pcar.y + 40;
    expect(sim.canEnter, isFalse);
    final x0 = sim.pcar.x;
    run(sim, 1);
    expect(sim.pcar.x, x0, reason: 'a wreck stays put');
    expect(sim.pcar.coverBox, isNotNull);
  });

  test('chase: a wrecked getaway truck crashes and the crew bails', () {
    final sim = ChaseSim.fromJson(chaseJson, seed: 1);
    final g = sim.gcar;
    g.hull.hp = 10;
    // burning: it burns out by itself
    run(sim, 6);
    expect(g.hull.wrecked, isTrue);
    expect(g.crashed, isTrue);
    expect(sim.runners.length, 3);
  });

  test('chase on foot: your round dents a car and can blow a tyre; parked cars and wrecks are cover', () {
    final sim = ChaseSim.fromJson(chaseJson, seed: 3);
    sim.pcar
      ..vx = 0
      ..vy = 0;
    sim.toggleCar();
    expect(sim.inCar, isFalse);
    final p = sim.player;
    final t = Car('car_sedan_blue', p.x + 300, p.y, math.pi / 2, CarRole.traffic, sim.carSizes);
    sim.traffic.add(t);
    // rounds into the front end of the car, until a tyre goes
    var shots = 0;
    while (t.hull.flats == 0 && shots < 60) {
      sim.bullets.add(round(p, t.x + t.len * 0.4, t.y + 5, gun: Firearm.pistol)..vx = 0);
      run(sim, 1 / 60);
      shots++;
    }
    expect(t.hull.flats, 1);
    expect(t.hull.max - t.hull.hp, closeTo(3.0 * shots, 1e-6));
    expect(sim.bystanders, contains(t));
    expect(t.hull.pullSide, 1, reason: 'hit on its right side');
    // cover: the parked cars near you, and the wreck
    t.hull.hit(999);
    run(sim, 1 / 60);
    expect(sim.coverBoxes, contains(t.coverBox));
  });

  test('chase on foot: runners do not shoot you crouched behind a car', () {
    final sim = ChaseSim.fromJson(chaseJson, seed: 3);
    sim.pcar
      ..vx = 0
      ..vy = 0;
    sim.toggleCar();
    final p = sim.player;
    final t = Car('car_suv_grey', p.x, p.y - 60, math.pi / 2, CarRole.traffic, sim.carSizes)..hull.hit(999);
    sim.traffic.add(t);
    run(sim, 1 / 60);
    final box = t.coverBox!;
    p
      ..x = box.x + box.w / 2
      ..y = box.y + box.h + p.r;
    sim.input.moveY = -1;
    run(sim, 0.3);
    sim.input.moveY = 0;
    run(sim, 1 / 60);
    expect(sim.ducked, isTrue);
    final r = Character('robber', Team.robber, p.x, box.y - 120, 3);
    expect(sim.coverClear(r, p, const []), isFalse);
    expect(sim.coverClear(V2(p.x, p.y + 150), p, const []), isTrue, reason: 'from your side you are open');
  });

  test('standoff: shot traffic stops for good as cover; parked cars wear down too', () {
    final sim = StandoffSim.fromJson(standoffJson, seed: 2);
    final car = sim.cars.first;
    run(sim, 1 / 60);
    final p = sim.player;
    for (var i = 0; i < 40 && !car.hull.wrecked; i++) {
      sim.bullets.add(round(p, car.x, car.y, gun: Firearm.sniper, dmg: 8));
      run(sim, 1 / 60);
    }
    expect(car.hull.wrecked, isTrue);
    expect(sim.bystanders, contains(car));
    expect(sim.result, isNull);
    final box = car.rect, x0 = car.x;
    run(sim, 2);
    expect(car.x, x0);
    expect(identical(car.rect, box), isTrue, reason: 'the same box, so cover holds');
    expect(sim.coverBoxes, contains(box));
    expect(sim.clearShot(V2(box.x + box.w / 2, box.y - 40), V2(box.x + box.w / 2, box.bottom + 40)), isFalse);
    // a robber's round into a parked police car dents it, without counting against you
    final police = sim.parkedHulls.entries.firstWhere((e) => e.value.max == 120);
    final crook = sim.robbers.first;
    sim.bullets.add(round(crook, police.key.x + police.key.w / 2, police.key.y + police.key.h / 2, dmg: 8));
    run(sim, 1 / 60);
    expect(police.value.hp, 117);
    expect(sim.bystanders.length, 1);
    expect(sim.parkedHulls.length, 3);
  });

  test('standoff: flat tyres slow a passing car', () {
    final sim = StandoffSim.fromJson(standoffJson, seed: 2);
    final car = sim.cars.first;
    car.hull
      ..blowTyre(1)
      ..blowTyre(1);
    sim.player
      ..x = 640
      ..y = 900;
    run(sim, 3);
    expect(car.speed, closeTo(car.base * 0.64, 1));
  });
}
