import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:grayhaven/sim/combat/weapons.dart';
import 'package:grayhaven/sim/core/angles.dart';
import 'package:grayhaven/sim/core/fixed_step.dart';
import 'package:grayhaven/sim/core/v2.dart';
import 'package:grayhaven/sim/events.dart';
import 'package:grayhaven/sim/missions/mission_stats.dart';
import 'package:grayhaven/sim/missions/subway.dart';

/// Bots for the subway, driving the sim directly with no screen.
void main() {
  final json = jsonDecode(File('assets/maps/subway.json').readAsStringSync()) as Map<String, dynamic>;

  SubwaySim subway({int seed = 1}) => SubwaySim.fromJson(json, seed: seed);

  /// Steps the sim for up to [seconds]; stops early once [each] returns true.
  void run(SubwaySim sim, double seconds, [bool Function()? each]) {
    final clock = FixedStep();
    for (var i = 0; i < (seconds * 60).round(); i++) {
      if (each != null && each()) return;
      clock.advance(1 / 60, sim.step);
    }
  }

  /// Opens a mission past the briefing.
  SubwaySim started({int seed = 1}) => subway(seed: seed)..hideBulletin();

  void stand(SubwaySim sim) => sim.input
    ..moveX = 0
    ..moveY = 0
    ..aimM = 0;

  /// Walks the player toward (tx, ty) through the turnstile gates, sidestepping when stuck.
  /// Returns a per-step function that writes the move input; true once within [reach].
  bool Function(double tx, double ty, double reach) walker(SubwaySim sim) {
    var stuck = 0.0, side = 0.0;
    double? lastX, lastY;
    var route = <V2>[];
    return (tx, ty, reach) {
      final p = sim.player;
      // plan through a gate once; plan again only when the target has moved off the end
      if (route.isEmpty || route.last.distTo(V2(tx, ty)) > 60) route = sim.subRoute(p.x, p.y, tx, ty);
      route.last = V2(tx, ty);
      while (route.length > 1 && route.first.distTo(p) < 14) {
        route.removeAt(0);
      }
      final w = route.first;
      final dx = w.x - p.x, dy = w.y - p.y, d = math.sqrt(dx * dx + dy * dy);
      final toT = math.sqrt((tx - p.x) * (tx - p.x) + (ty - p.y) * (ty - p.y));
      if (toT < reach) {
        stand(sim);
        return true;
      }
      var mx = dx / d, my = dy / d;
      if (lastX != null && math.sqrt((p.x - lastX!) * (p.x - lastX!) + (p.y - lastY!) * (p.y - lastY!)) < 0.8) {
        stuck += 1 / 60;
      } else {
        stuck = 0;
      }
      lastX = p.x;
      lastY = p.y;
      if (stuck > 0.4) {
        side = 0.5;
        stuck = 0;
      }
      if (side > 0) {
        side -= 1 / 60;
        final nx = -my, ny = mx;
        mx = nx * 0.9 + mx * 0.3;
        my = ny * 0.9 + my * 0.3;
      }
      sim.input
        ..moveX = mx
        ..moveY = my
        ..aimM = 0;
      return false;
    };
  }

  /// Points the aim stick at (x, y), pushed past the firing threshold when [fire].
  void aimAt(SubwaySim sim, double x, double y, {bool fire = true}) {
    final a = angTo(sim.player.x, sim.player.y, x, y);
    sim.input
      ..aimX = dirX(a)
      ..aimY = dirY(a)
      ..aimM = fire ? 0.6 : 0.3;
  }

  /// A careful officer: checks the IDs of people who look like the bulletin first,
  /// arrests only when the date of birth and an alias both match, and runs down Kane
  /// if he bolts. Returns true once the mission is over.
  bool Function() detective(SubwaySim sim, {bool lookalikesFirst = true}) {
    final walk = walker(sim);
    final subj = sim.subject;
    Commuter? target;
    var wait = 0.0;
    return () {
      if (sim.over) return true;
      if (sim.idFor != null) {
        final p = sim.idFor!;
        sim.idDecision(p.ident.dob == subj.dob && subj.aka.contains(p.ident.name));
        return false;
      }
      final k = sim.kane;
      if (k.state == PersonState.flee) {
        walk(k.x, k.y, 0);
        return false;
      }
      if (sim.talkTo != null) {
        stand(sim);
        wait -= 1 / 60;
        if (wait <= 0 && !sim.talkTo!.idChecked) {
          sim.sayChoice('id');
          wait = 1;
        } else if (wait <= 0) {
          sim.closeTalk(); // the card never came up: he walked off
        }
        return false;
      }
      final t = target;
      if (t == null || t.gone || t.idChecked || t.arrested) {
        final left = sim.people.where((p) => !p.gone && !p.idChecked && !p.arrested).toList();
        if (left.isEmpty) return false;
        double score(Commuter p) =>
            p.distTo(sim.player) + (lookalikesFirst && p.type != subj.look ? 3000 : 0);
        left.sort((a, b) => score(a).compareTo(score(b)));
        target = left.first;
        return false;
      }
      if (walk(t.x, t.y, 40) && sim.near == t) {
        sim.openTalk(t);
        wait = 0.1;
      }
      return false;
    };
  }

  test('the mission opens on the wanted bulletin, with the station frozen behind it', () {
    final sim = subway();
    expect(sim.bulletin, isTrue);
    expect(sim.bulletinStart, isTrue);
    expect(sim.modal, isTrue);
    run(sim, 2);
    expect(sim.time, 0);
    sim.hideBulletin();
    run(sim, 1);
    expect(sim.time, closeTo(1, 1e-9));
    expect(sim.player.weapon, Weapon.taser, reason: 'the gun slot starts as the taser underground');
  });

  test('the crowd: 18 commuters, look-alike decoys, a shared birthday and Kane himself', () {
    final sim = subway(seed: 4);
    final s = sim.subject;
    expect(s.name, 'Victor Kane');
    expect(sim.people, hasLength(19));
    expect(sim.people.where((p) => p.criminal), [sim.kane]);
    final k = sim.kane;
    expect(k.type, 'civ4');
    expect(s.aka, contains(k.ident.name));
    expect(k.ident.dob, '14 Mar 1988');
    expect(k.face.beard && k.face.scar && !k.face.glasses, isTrue);
    expect(k.items, ['thick envelope of cash', 'burner phone']);
    expect(k.x, inInclusiveRange(700, 1500));
    expect(k.y, inInclusiveRange(320, 420));
    final decoys = sim.people.where((p) => p.type == 'civ4' && !p.criminal).toList();
    expect(decoys, hasLength(3));
    expect([for (final d in decoys) (d.face.beard, d.face.scar, d.face.glasses)],
        [(true, false, false), (true, false, true), (false, true, false)]);
    expect(decoys[2].ident.name, 'Victor Kahnemann');
    expect(sim.people.where((p) => !p.criminal && p.ident.dob == s.dob), hasLength(1));
    expect(sim.people.firstWhere((p) => p.type == 'civ2').items, ['envelope of rent money', 'phone']);
  });

  test('trains: arrive after 12 s, open their doors, let people off, leave, come back in 20 s', () {
    final sim = started();
    run(sim, 11.9);
    expect(sim.train.state, TrainState.away);
    expect(sim.timeToTrain, greaterThan(0));
    run(sim, 0.2);
    expect(sim.train.state, TrainState.arriving);
    expect(sim.sounds, contains(Sfx.ping));
    run(sim, 6);
    expect(sim.train.state, TrainState.stopped);
    expect(sim.train.x, 150);
    run(sim, 1.2);
    expect(sim.train.doors, isTrue);
    expect(sim.doorXs(), hasLength(12));
    run(sim, 12);
    expect(sim.train.state, TrainState.departing);
    expect(sim.train.n, 1);
    run(sim, 6);
    expect(sim.train.state, TrainState.away);
    expect(sim.train.t, closeTo(20 - 0.3, 0.05), reason: 'away since 37 s');
  });

  test('commuters come and go: the crowd keeps moving and refills from the stairs', () {
    final sim = started(seed: 2);
    final first = {...sim.people};
    run(sim, 90);
    expect(sim.over, isFalse);
    expect(sim.people.where((p) => !first.contains(p)), isNotEmpty, reason: 'new arrivals');
    expect(first.where((p) => !sim.people.contains(p)), isNotEmpty, reason: 'some left on a train or the stairs');
    for (final p in sim.people) {
      expect(p.y, lessThanOrEqualTo(sim.platEdge), reason: 'nobody walks onto the track');
    }
  });

  test('talking: Talk opens on the nearest person, ID shows after half a second and freezes the station', () {
    final sim = started();
    final p = sim.people.firstWhere((c) => !c.criminal);
    p.plan = [PlanStep.wait(60)];
    sim.player
      ..x = p.x - 36
      ..y = p.y;
    run(sim, 1 / 60);
    expect(sim.near, p);
    sim.openTalk(sim.near);
    expect(sim.talkTo, p);
    expect(sim.questioned, 1);
    expect(p.state, PersonState.held);
    sim.sayChoice('id');
    expect(sim.idsChecked, 1);
    expect(sim.playerLine?.text, "Let's see some ID.");
    run(sim, 0.4);
    expect(sim.idFor, isNull);
    run(sim, 0.2);
    expect(sim.idFor, p);
    expect(sim.modal, isTrue);
    final t = sim.time;
    run(sim, 1);
    expect(sim.time, t, reason: 'the ID card stops the clock');
    sim.idDecision(false);
    expect(p.line?.text, 'Thanks, officer.');
    expect(sim.talkTo, isNull);
    expect(sim.wrong, 0);
  });

  test('show your hands lists what they carry; walking away ends the talk', () {
    final sim = started();
    final p = sim.people.firstWhere((c) => !c.criminal);
    p.plan = [PlanStep.wait(60)];
    sim.player
      ..x = p.x - 36
      ..y = p.y;
    sim.openTalk(p);
    sim.sayChoice('hands');
    expect(p.state, PersonState.hands);
    expect(p.handsChecked, isTrue);
    expect(p.line!.text, endsWith('(${p.items.join(', ')})'));
    sim.player.x = p.x - 200;
    run(sim, 1 / 60);
    expect(sim.talkTo, isNull, reason: 'more than 110 px away');
  });

  test('arresting the wrong person counts against you and lets them go', () {
    final sim = started();
    final p = sim.people.firstWhere((c) => !c.criminal);
    p.plan = [PlanStep.wait(60)];
    sim.player
      ..x = p.x - 36
      ..y = p.y;
    sim.openTalk(p);
    sim.sayChoice('id');
    run(sim, 0.6);
    sim.idDecision(true);
    expect(sim.wrong, 1);
    expect(sim.over, isFalse);
    expect(sim.msg!.text, 'Wrong person: ${p.ident.name} is not Kane. You let them go with an apology');
    expect(p.line!.text, 'This is a mistake!');
  });

  test('detective bot: check the look-alikes, spot the fake ID, arrest Kane', () {
    for (final seed in [1, 2, 3, 5, 8]) {
      final sim = started(seed: seed);
      run(sim, 240, detective(sim));
      expect(sim.over, isTrue, reason: 'seed $seed');
      final r = sim.result!;
      expect(r.result, MissionResult.win,
          reason: 'seed $seed: ${sim.escaped} at ${sim.time.toStringAsFixed(1)} s, ${sim.idsChecked} IDs, '
              'kane ${sim.kane.idChecked} at ${sim.kane.x.round()},${sim.kane.y.round()}, '
              'player ${sim.player.x.round()},${sim.player.y.round()}');
      expect(r.eyebrow, 'SUSPECT IN CUSTODY');
      expect(sim.kane.arrested, isTrue);
      expect(sim.wrong, 0, reason: 'seed $seed');
      expect(r.rows.map((e) => e.$1), ['Time', 'People questioned', 'IDs checked', 'Wrong arrests', 'Force on innocents']);
    }
  });

  test('ignore him and Kane gets away: on a train or up the stairs', () {
    for (final seed in [1, 2, 3]) {
      final sim = started(seed: seed);
      run(sim, 260, () => sim.over);
      expect(sim.over, isTrue, reason: 'seed $seed');
      expect(sim.result!.result, MissionResult.escaped);
      expect(sim.result!.eyebrow, 'HE GOT AWAY');
      expect(sim.escaped, anyOf('He boarded the train and slipped away', 'He walked out through the station exit'));
      expect(sim.time, greaterThan(90), reason: 'he waits for a train after 90 s');
    }
  });

  /// Talks to Kane and says Freeze until he bolts (45% each time). Returns the seed's sim.
  SubwaySim boltedKane() {
    for (var seed = 1; seed < 40; seed++) {
      final sim = started(seed: seed);
      final k = sim.kane..plan = [PlanStep.wait(60)];
      sim.player
        ..x = k.x - 40
        ..y = k.y;
      sim.openTalk(k);
      sim.sayChoice('freeze');
      if (k.state == PersonState.flee) return sim;
    }
    fail('Kane never bolted');
  }

  test('Freeze! can make Kane bolt; leave him and he escapes', () {
    final sim = boltedKane();
    expect(sim.talkTo, isNull);
    expect(sim.msg!.text, 'He is running! Stop him!');
    expect(sim.sounds, contains(Sfx.alarm));
    expect(sim.kane.line!.text, '!');
    sim.player
      ..x = 1100
      ..y = 800; // out of his way, on the platform
    run(sim, 40, () => sim.over);
    expect(sim.result!.result, MissionResult.escaped);
    expect(sim.escaped, anyOf('He ran up the stairs and out of the station', 'He dived onto the train as the doors closed'));
  });

  test('run him down: reaching a fleeing Kane tackles him', () {
    final sim = boltedKane();
    final walk = walker(sim);
    run(sim, 30, () {
      walk(sim.kane.x, sim.kane.y, 0);
      return sim.over;
    });
    expect(sim.result!.result, MissionResult.win);
    expect(sim.caught, 'You tackled Victor Kane before he could get away');
  });

  test('tase Kane, then cuff him while he is down', () {
    final sim = started();
    final k = sim.kane
      ..x = 1000
      ..y = 400
      ..plan = [PlanStep.wait(60)]
      ..nervousT = 99;
    sim.player
      ..x = 840
      ..y = 400;
    run(sim, 1.5, () {
      aimAt(sim, k.x, k.y);
      return k.stun > 0;
    });
    expect(k.stun, greaterThan(2));
    expect(sim.msg!.text, 'Tased! Cuff him before he gets up');
    expect(sim.hits, 1);
    final walk = walker(sim);
    run(sim, 3, () {
      walk(k.x, k.y, 0);
      return sim.over;
    });
    expect(sim.caught, 'You cuffed Victor Kane while he was stunned');
    expect(sim.wrongForce, 0);
  });

  test('two baton hits subdue Kane', () {
    final sim = started();
    final k = sim.kane
      ..x = 1000
      ..y = 400
      ..plan = [PlanStep.wait(60)]
      ..nervousT = 99;
    sim.player
      ..x = 955
      ..y = 400;
    sim.input.selectWeapon = Weapon.baton;
    run(sim, 3, () {
      sim.player
        ..x = k.x - 45
        ..y = k.y;
      aimAt(sim, k.x, k.y);
      return sim.over;
    });
    expect(sim.caught, 'You subdued Victor Kane with the baton');
  });

  test('force on an innocent commuter is counted; the gun will not fire in a crowd', () {
    final sim = started();
    final p = sim.people.firstWhere((c) => !c.criminal);
    p
      ..x = 1000
      ..y = 400
      ..plan = [PlanStep.wait(60)];
    sim.kane
      ..x = 1800
      ..y = 380;
    sim.player
      ..x = 860
      ..y = 400;
    run(sim, 1.5, () {
      aimAt(sim, p.x, p.y);
      return p.stun > 0;
    });
    expect(sim.wrongForce, 1);
    expect(sim.msg!.text, 'You tased an innocent commuter');
    expect(p.line!.text, 'Ow! What was that for?!');
    stand(sim);
    sim.input.selectWeapon = Weapon.gun;
    run(sim, 0.5);
    final shots = sim.shots;
    run(sim, 0.5, () {
      aimAt(sim, p.x, p.y);
      return false;
    });
    expect(sim.shots, shots);
    expect(sim.bullets, isEmpty);
    expect(sim.msg!.text, 'Too many people to fire a gun. Use the taser or baton');
  });
}
