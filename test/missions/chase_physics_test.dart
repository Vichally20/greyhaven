import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:grayhaven/sim/missions/chase.dart';
import 'package:grayhaven/sim/vehicles/car.dart';
import 'package:grayhaven/sim/vehicles/city.dart';

/// The chase's city grid, lanes and car physics against results recorded from the web
/// game's own code (test/missions/chase_reference.json, written by
/// tools/export_maps/export_maps.js).
void main() {
  final ref = jsonDecode(File('test/missions/chase_reference.json').readAsStringSync()) as Map<String, dynamic>;
  final chaseJson = jsonDecode(File('assets/maps/chase.json').readAsStringSync()) as Map<String, dynamic>;
  final sim = ChaseSim.fromJson(chaseJson, seed: 1);
  final sizes = sim.carSizes;

  double n(Object? v) => (v as num).toDouble();
  Heading hd(Object? v) => Heading((v as List)[0] as int, v[1] as int);
  Axis ax(Object? v) => v == 'h' ? Axis.h : Axis.v;
  CarRole role(Object? v) => CarRole.values.byName(v as String);
  int col(String hex) => 0xFF000000 | int.parse(hex.substring(1), radix: 16);

  /// Close enough: physics runs through sin/cos/atan2, which may differ in the last bit.
  void near(double got, Object? want, String what) {
    final w = n(want);
    expect((got - w).abs() <= 1e-6 * math.max(1, w.abs()), isTrue, reason: '$what: got $got, want $w');
  }

  void sameCar(Car c, Map<String, dynamic> s, String what) {
    near(c.x, s['x'], '$what x');
    near(c.y, s['y'], '$what y');
    near(c.ang, s['ang'], '$what ang');
    near(c.vx, s['vx'], '$what vx');
    near(c.vy, s['vy'], '$what vy');
    near(c.av, s['av'], '$what av');
    near(c.gripT, s['gripT'], '$what gripT');
  }

  test('city blocks are generated exactly as in the web game', () {
    final city = CityGrid(sizes);
    var kinds = <BlockKind>{};
    for (final rb in (ref['blocks'] as List).cast<Map<String, dynamic>>()) {
      final b = city.block(rb['bi'] as int, rb['bj'] as int), at = '${rb['bi']},${rb['bj']}';
      kinds.add(b.kind);
      expect(b.kind.name, rb['kind'], reason: at);
      final solids = rb['solids'] as List;
      expect(b.solids.length, solids.length, reason: '$at solids');
      for (var i = 0; i < solids.length; i++) {
        final s = solids[i] as List, got = b.solids[i];
        expect([got.x, got.y, got.w, got.h, got.lamp], [n(s[0]), n(s[1]), n(s[2]), n(s[3]), s[4]], reason: '$at solid $i');
      }
      final blds = rb['blds'] as List;
      expect(b.blds.length, blds.length, reason: '$at buildings');
      for (var i = 0; i < blds.length; i++) {
        final d = blds[i] as Map<String, dynamic>, got = b.blds[i];
        expect([got.x, got.y, got.w, got.h, got.col], [n(d['x']), n(d['y']), n(d['w']), n(d['h']), col(d['col'] as String)]);
        expect([for (final a in got.ac) [a.x, a.y]], [for (final a in d['ac'] as List) [n(a[0]), n(a[1])]]);
        final sky = d['sky'] as List?;
        expect(got.sky == null ? null : [got.sky!.x, got.sky!.y, got.sky!.w], sky?.map(n).toList());
      }
      expect([for (final t in b.trees) [t.x, t.y, t.r]], [for (final t in rb['trees'] as List) [n(t[0]), n(t[1]), n(t[2])]]);
      expect([for (final p in b.parked) [p.key, p.x, p.y, p.ang]],
          [for (final p in rb['parked'] as List) [p[0], n(p[1]), n(p[2]), n(p[3])]]);
      expect([for (final l in b.lamps) [l.x, l.y]], [for (final l in rb['lamps'] as List) [n(l[0]), n(l[1])]]);
    }
    expect(kinds, BlockKind.values.toSet(), reason: 'the sample covers buildings, parks and car parks');
  });

  test('lane lines, crossings and turns match', () {
    for (final l in (ref['lanes'] as List).cast<Map<String, dynamic>>()) {
      final r = Route(ax(l['axis']), l['k'] as int, hd(l['h']), l['lane'] as int);
      expect(r.coord, n(l['coord']));
      expect(r.nextCross(n(l['x']), n(l['y'])), l['cross']);
      expect(turnHeading(r.h, Turn.l), hd(l['L']));
      expect(turnHeading(r.h, Turn.r), hd(l['R']));
      near(r.h.ang, l['ang'], 'heading angle');
    }
  });

  test('driving: throttle, steering, handbrake slides, brakes and reverse match step for step', () {
    const script = [
      (60, 1.0, 0.0, 0.0, false),
      (30, 1.0, 1.0, 0.0, false),
      (25, 0.6, -1.0, 0.0, true),
      (30, 0.0, 0.0, 1.0, false),
      (40, -1.0, 0.0, 0.0, false),
      (30, 1.0, -0.5, 0.0, false),
    ];
    for (final d in (ref['drives'] as List).cast<Map<String, dynamic>>()) {
      final r = role(d['role']);
      final c = Car(d['key'] as String, 260, 75, math.pi / 2, r, sizes, n(d['sp']))..gripT = n(d['grip']);
      expect([c.len, c.wid, c.mass], [n(d['L']), n(d['Wd']), n(d['mass'])]);
      final skids = <Skid>[];
      final trace = (d['trace'] as List).cast<Map<String, dynamic>>();
      var step = 0, ti = 0;
      for (final (steps, throttle, steer, brake, hand) in script) {
        for (var s = 0; s < steps; s++) {
          c
            ..throttle = throttle
            ..steer = steer
            ..brake = brake
            ..hand = hand;
          stepCar(c, 1 / 60, r == CarRole.player ? 37 * pxm : r == CarRole.getaway ? 29 * pxm : 16 * pxm,
              r == CarRole.player ? 14 * pxm : r == CarRole.getaway ? 10.5 * pxm : 6 * pxm, skids);
          if (++step % 5 == 0) sameCar(c, trace[ti++], '${d['key']} step $step');
        }
      }
      expect(skids.length, d['skids'], reason: '${d['key']} skid marks');
    }
  });

  test('cars hitting each other bounce, spin and lose grip like the web game', () {
    Car make(List a) => Car(a[0] as String, n(a[2]), n(a[3]), n(a[4]), role(a[1]), sizes, n(a[5]));
    for (final cr in (ref['crashes'] as List).cast<Map<String, dynamic>>()) {
      final a = make(cr['a'] as List), b = make(cr['b'] as List);
      final trace = cr['trace'] as List;
      for (var s = 0; s < trace.length; s++) {
        stepCar(a, 1 / 60, 37 * pxm, 14 * pxm, sim.skids);
        stepCar(b, 1 / 60, 37 * pxm, 14 * pxm, sim.skids);
        sim.collideCars(a, b);
        final t = trace[s] as List;
        sameCar(a, t[0] as Map<String, dynamic>, 'crash a step $s');
        sameCar(b, t[1] as Map<String, dynamic>, 'crash b step $s');
        near(a.bump, t[2], 'a bump');
        near(b.bump, t[3], 'b bump');
      }
    }
  });

  test('cars driven into buildings stop and bounce like the web game', () {
    for (final w in (ref['walls'] as List).cast<Map<String, dynamic>>()) {
      final st = w['start'] as List;
      final c = Car('car_police', n(st[0]), n(st[1]), n(st[2]), CarRole.player, sizes, n(st[3]));
      final trace = (w['trace'] as List).cast<Map<String, dynamic>>();
      for (var s = 0; s < trace.length; s++) {
        c.throttle = 1;
        stepCar(c, 1 / 60, 37 * pxm, 14 * pxm, sim.skids);
        sim.collideSolids(c);
        sameCar(c, trace[s], 'wall $st step $s');
      }
    }
  });

  test('cars follow their lane and turn at crossings like the web game', () {
    for (final rt in (ref['routes'] as List).cast<Map<String, dynamic>>()) {
      final turn = Turn.values.byName((rt['turn'] as String).toLowerCase());
      final c = Car('car_sedan_blue', 260, 25, math.pi / 2, CarRole.traffic, sizes, 220)..setRoute(Axis.h, 0, const Heading(1, 0), 0);
      final trace = (rt['trace'] as List).cast<Map<String, dynamic>>();
      var ti = 0;
      for (var s = 0; s < 240; s++) {
        final diff = followRoute(c, (_) => turn);
        c.throttle = c.speed < 220 ? 0.7 : 0;
        stepCar(c, 1 / 60, 16 * pxm, 6 * pxm, sim.skids);
        if (s % 4 == 0) {
          final t = trace[ti++];
          sameCar(c, t, '$turn step $s');
          near(c.steer, t['steer'], '$turn steer');
          near(diff, t['diff'], '$turn diff');
          final r = c.route!;
          expect([r.axis.name, r.k, r.h, r.lane, c.cross, c.turn?.name.toUpperCase()],
              [t['axis'], t['k'], hd(t['h']), t['lane'], t['cross'], t['turn']],
              reason: '$turn step $s');
        }
      }
    }
  });
}
