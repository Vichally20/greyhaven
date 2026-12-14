import 'dart:math' as math;

import '../ai/smarts.dart';
import '../combat/radio.dart';
import '../combat/weapons.dart';
import '../config/difficulty.dart';
import '../core/angles.dart';
import '../core/follow_cam.dart';
import '../core/geometry.dart';
import '../core/v2.dart';
import '../entities/character.dart';
import '../entities/shots.dart';
import '../events.dart';
import '../input.dart';
import '../world/map_data.dart';
import 'indoor_sim.dart';
import 'mission_stats.dart';

/// What an ID photo shows. Colours are web hex strings ('#c68a5e').
class Face {
  Face({
    required this.skin,
    required this.hair,
    required this.shirt,
    this.style = 'short',
    this.beard = false,
    this.glasses = false,
    this.scar = false,
  });

  String skin, hair, shirt;

  /// short, long, bald, curly or bun.
  String style;
  bool beard, glasses, scar;

  /// Copies the fields present in [m], like `Object.assign(face, m)`.
  void assign(Map<String, dynamic> m) {
    if (m['skin'] != null) skin = m['skin'] as String;
    if (m['hair'] != null) hair = m['hair'] as String;
    if (m['shirt'] != null) shirt = m['shirt'] as String;
    if (m['style'] != null) style = m['style'] as String;
    if (m['beard'] != null) beard = m['beard'] as bool;
    if (m['glasses'] != null) glasses = m['glasses'] as bool;
    if (m['scar'] != null) scar = m['scar'] as bool;
  }
}

/// The lines of an identity card.
class Ident {
  Ident(this.name, this.dob, this.no, this.addr, this.exp);

  String name, dob;
  final String no, addr, exp;
}

/// The wanted person and the bulletin about them (the web game's `SUBJECTS.kane`).
class Subject {
  Subject.fromJson(Map<String, dynamic> j)
    : name = j['name'] as String,
      short = j['short'] as String,
      title = j['title'] as String,
      aka = (j['aka'] as List).cast<String>(),
      dob = j['dob'] as String,
      no = j['no'] as String,
      addr = j['addr'] as String,
      exp = j['exp'] as String,
      look = j['look'] as String,
      face = (j['face'] as Map).cast<String, dynamic>(),
      items = (j['items'] as List).cast<String>(),
      record = j['record'] as String,
      decoys = [for (final d in j['decoys'] as List) (d as Map).cast<String, dynamic>()],
      lastSeen = j['lastSeen'] as String,
      notes = j['notes'] as String,
      brief = j['brief'] as String,
      hud = j['hud'] as String;

  final String name, short, title, dob, no, addr, exp, look, record, lastSeen, notes, brief, hud;
  final List<String> aka, items;
  final Map<String, dynamic> face;

  /// Commuters dressed like him: each sets face fields and maybe a name.
  final List<Map<String, dynamic>> decoys;
}

/// The station from assets/maps/subway.json: solids in build order, gates, exits,
/// seats, ticket machines, the kiosk, the train's measurements and the word lists.
class SubwayLayout {
  SubwayLayout.fromJson(Map<String, dynamic> j)
    : width = _n(j['width']),
      height = _n(j['height']),
      solids = [
        for (final s in j['solids'] as List) Furniture(_n(s[0]), _n(s[1]), _n(s[2]), _n(s[3]), s[4] as String, false),
      ],
      turnY = _n(j['turnY']),
      platEdge = _n(j['platEdge']),
      gates = [for (final g in j['gates'] as List) _n(g)],
      exits = [for (final e in j['exits'] as List) V2(_n(e[0]), _n(e[1]))],
      carLen = _n(j['train']['carLen']),
      carGap = _n(j['train']['carGap']),
      trainStopX = _n(j['train']['stopX']),
      doorOffs = [for (final d in j['train']['doors'] as List) _n(d)],
      seats = [for (final s in j['seats'] as List) V2(_n(s[0]), _n(s[1]))],
      machines = [for (final s in j['machines'] as List) V2(_n(s[0]), _n(s[1]))],
      kiosk = V2(_n(j['kiosk'][0]), _n(j['kiosk'][1])),
      first = (j['first'] as List).cast<String>(),
      last = (j['last'] as List).cast<String>(),
      streets = (j['streets'] as List).cast<String>(),
      months = (j['months'] as List).cast<String>(),
      items = (j['items'] as List).cast<String>(),
      looks = {
        for (final e in (j['looks'] as Map<String, dynamic>).entries) e.key: (e.value as Map).cast<String, dynamic>(),
      },
      subject = Subject.fromJson(j['subject'] as Map<String, dynamic>);

  final double width, height, turnY, platEdge, carLen, carGap, trainStopX;
  final List<Furniture> solids;
  final List<double> gates, doorOffs;
  final List<V2> exits, seats, machines;
  final V2 kiosk;
  final List<String> first, last, streets, months, items;
  final Map<String, Map<String, dynamic>> looks;
  final Subject subject;

  /// Four cars and three gaps.
  double get trainLen => 4 * carLen + 3 * carGap;

  /// The station as an indoor map: the walls, and everything else as furniture.
  MapData toMap() => MapData(
    name: 'subway',
    width: width,
    height: height,
    worldHeight: height,
    walls: [
      for (final s in solids)
        if (s.type == 'wall') s,
    ],
    furniture: [
      for (final s in solids)
        if (s.type != 'wall') s,
    ],
    exit: null,
  );

  static double _n(Object? v) => (v as num).toDouble();
}

enum PlanKind { go, wait, board, exit }

/// One step of a commuter's plan: walk to (x, y), wait [t] seconds, board a train or leave.
class PlanStep {
  PlanStep.go(this.x, this.y) : kind = PlanKind.go, t = 0;
  PlanStep.wait(this.t) : kind = PlanKind.wait, x = 0, y = 0;
  PlanStep.board() : kind = PlanKind.board, x = 0, y = 0, t = 0;
  PlanStep.exit() : kind = PlanKind.exit, x = 0, y = 0, t = 0;

  final PlanKind kind;
  final double x, y;
  double t;
}

/// walk: following the plan. held: stopped by you, facing you. hands: showing their hands.
/// flee: Kane running for it. arrested: Kane in cuffs. panic: a commuter running for the
/// nearest exit after Kane bolts (phase 3 "Unpredictable civilians").
enum PersonState { walk, held, hands, flee, panic, arrested }

/// A speech bubble.
class Speech {
  Speech(this.text, this.t);

  final String text;
  double t;
}

/// Where a fleeing Kane is headed: a train door or a station exit.
class FleeTarget {
  const FleeTarget(this.x, this.y, this.train);

  final double x, y;
  final bool train;
}

/// A commuter, or Kane himself ([criminal]).
class Commuter extends Character {
  Commuter(
    String type,
    double x,
    double y, {
    required this.ident,
    required this.face,
    required this.items,
    required this.speed,
    super.anim,
  }) : super(type, Team.civ, x, y, 2);

  bool criminal = false;
  PersonState state = PersonState.walk;
  List<V2>? route;
  List<PlanStep> plan = [];
  double speed;

  /// Seconds left held or showing hands.
  double holdT = 0;

  /// Seconds pushing against something; past 0.5 a sidestep is tried.
  double blockT = 0;

  /// Asked to talk, ID checked, hands checked.
  bool talked = false, idChecked = false, handsChecked = false;

  /// Walked on once when told to freeze; seconds left running in a panic.
  bool ignored = false;
  double panicT = 0;

  Ident ident;
  final Face face;
  List<String> items;
  Speech? line;

  /// Left the station (train or exit), or in cuffs.
  bool gone = false, arrested = false;

  // ---- Kane
  double nervousT = 0;
  bool fled = false, boarding = false, leaving = false;
  FleeTarget? fleeTo;
  double fleeDelay = 0;
}

enum TrainState { away, arriving, stopped, departing }

/// The train on the far track: arrives, opens its doors, leaves, and comes back.
class Train {
  Train(this.x);

  double x;
  TrainState state = TrainState.away;

  /// Countdown for the current state.
  double t = 12;
  bool doors = false;

  /// Trains that have left so far.
  int n = 0;
}

/// Scene 4, the subway: find Victor Kane among the commuters by checking IDs before he
/// boards a train or walks out. Port of the web game's `subwayNew`, `subwayUpdate`,
/// `trainUpdate`, `personStep`, `kaneFlee`, the talk and ID functions and `subwayEnd`.
///
/// The talk dialog, ID card and bulletin are Flutter overlays; they call [openTalk],
/// [sayChoice], [closeTalk], [idDecision], [showBulletin] and [hideBulletin]. While the
/// ID card or the bulletin is up ([modal]) the station stands still.
class SubwaySim extends IndoorSim {
  /// The subway's suspect is no crew.
  @override
  bool get hasCrew => false;

  // ------------------------------------------------------------------ radio

  /// Seconds the exits stay shut ("Lock it down"), and whether the next train is held.
  double exitLockT = 0;
  bool _holdNext = false;

  bool get exitsLocked => exitLockT > 0;

  @override
  String statusReport() {
    final next = timeToTrain;
    final train = next < 0
        ? 'a train is in'
        : next == 0
        ? 'a train is pulling in'
        : 'next train in ${(next + 6).ceil()} s';
    return '$idsChecked IDs checked, ${time.floor()} s in, $train.';
  }

  @override
  (String, String) hearRadio(Phrase p) {
    switch (p) {
      case Phrase.backup:
        if (!spend(p)) return ('Dispatch', 'The trains are already held once.');
        if (train.state == TrainState.away) {
          train.t += Radio.trainHold;
        } else {
          _holdNext = true;
        }
        return ('Dispatch', 'Holding the next train ${Radio.trainHold.round()} s.');
      case Phrase.lockdown:
        if (!spend(p)) return ('Dispatch', 'The exits were already shut once.');
        exitLockT = Radio.exitLock;
        return ('Dispatch', 'Station staff shutting the exits for ${Radio.exitLock.round()} s.');
      default:
        return super.hearRadio(p);
    }
  }

  SubwaySim(this.layout, {super.difficulty, super.firearm, super.seed}) : super(layout.toMap()) {
    player = Character('police', Team.cop, 200, 300, 100, anim: rng.next() * 3)
      ..isPlayer = true
      ..ang = math.pi
      ..weapon = Weapon.taser;
    final subj = layout.subject;
    const looks = ['civ1', 'civ2', 'civ3', 'civ5', 'civ6', 'civ4'];
    for (var i = 0; i < 18; i++) {
      final conc = i < 9;
      people.add(
        _commuter(
          conc ? rand(300, 1950) : rand(250, 1950),
          conc ? rand(110, 430) : rand(560, 850),
          looks[i % looks.length],
        ),
      );
    }
    // decoys who could pass for Kane at a glance
    final d = people.where((p) => p.type == subj.look).toList();
    for (var i = 0; i < subj.decoys.length && i < d.length; i++) {
      final spec = subj.decoys[i];
      d[i].face
        ..assign(subj.face)
        ..assign(spec);
      if (spec['name'] != null) d[i].ident.name = spec['name'] as String;
    }
    for (final p in people) {
      if (p.type != subj.look) {
        p.ident.dob = subj.dob;
        break;
      }
    }
    for (final p in people) {
      if (p.type == 'civ2') {
        p.items = ['envelope of rent money', 'phone'];
        break;
      }
    }
    kane = _kane(rand(700, 1500), rand(320, 420));
    people.add(kane);
    train = Train(-layout.trainLen - 400);
    cam.x = 0;
    cam.y = 0;
    showBulletin(start: true);
  }

  /// Loads the station from its decoded JSON (assets/maps/subway.json).
  factory SubwaySim.fromJson(
    Map<String, dynamic> json, {
    Difficulty difficulty = Difficulty.mid,
    Firearm firearm = Firearm.pistol,
    int? seed,
  }) => SubwaySim(SubwayLayout.fromJson(json), difficulty: difficulty, firearm: firearm, seed: seed);

  final SubwayLayout layout;
  Subject get subject => layout.subject;

  /// Everyone in the station, Kane included; people who left are dropped, except Kane.
  final List<Commuter> people = [];
  late final Commuter kane;
  late final Train train;

  /// Who you are talking to, and the nearest person you could talk to.
  Commuter? talkTo, near;

  /// The person whose ID card is up.
  Commuter? idFor;

  /// The wanted bulletin is up; [bulletinStart] while it is the opening briefing.
  bool bulletin = false, bulletinStart = false;

  /// The ID card or the bulletin is up: the station stands still.
  bool get modal => bulletin || idFor != null;

  /// What the player just said.
  Speech? playerLine;

  int idsChecked = 0, questioned = 0, wrong = 0, wrongForce = 0;

  /// Why the mission ended: how Kane was caught, or how he got away.
  String? caught, escaped;

  bool _kaneAsked = false;
  double _spawnT = 0;
  double _gunWarned = -99;

  /// The ID card shows half a second after he hands it over.
  Commuter? _idPending;
  double _idDelay = 0;

  @override
  double get endDelay => 1.1;

  double get turnY => layout.turnY;
  double get platEdge => layout.platEdge;

  /// Seconds until the next train pulls in: 0 while one is arriving, -1 while one is in.
  double get timeToTrain => switch (train.state) {
    TrainState.away => train.t,
    TrainState.arriving => 0,
    _ => -1,
  };

  // ------------------------------------------------------------------ layout

  bool _concourse(double y) => y < turnY + 10;

  /// Waypoints to (tx, ty): straight there on the same level, else through the gate
  /// nearest the middle of the trip. Port of `subRoute`.
  List<V2> subRoute(double x, double y, double tx, double ty) {
    if (_concourse(y) == _concourse(ty)) return [V2(tx, ty)];
    final mid = (x + tx) / 2;
    var g = layout.gates.first;
    for (final b in layout.gates.skip(1)) {
      if ((b - mid).abs() < (g - mid).abs()) g = b;
    }
    final above = V2(g, turnY - 30), below = V2(g, turnY + 50);
    return _concourse(y) ? [above, below, V2(tx, ty)] : [below, above, V2(tx, ty)];
  }

  /// Pushes [ch] out of every solid and keeps them off the track. Port of `subCollide`.
  @override
  void collide(Character ch) {
    for (final s in layout.solids) {
      circleRectPush(ch, ch.r, s);
    }
    ch.x = clampTo(ch.x, 24, layout.width - 24);
    ch.y = clampTo(ch.y, 24, platEdge);
  }

  /// The x of every train door.
  List<double> doorXs() => [
    for (var c = 0; c < 4; c++)
      for (final o in layout.doorOffs) train.x + c * (layout.carLen + layout.carGap) + o,
  ];

  double _nearestDoor(double x) {
    final ds = doorXs();
    var best = ds.first;
    for (final d in ds.skip(1)) {
      if ((d - x).abs() < (best - x).abs()) best = d;
    }
    return best;
  }

  // ------------------------------------------------------------------ people

  String _dob() {
    final y = 1958 + (rng.next() * 46).floor();
    return '${1 + (rng.next() * 28).floor()} ${rng.pick(layout.months)} $y';
  }

  Face _randomFace(String look) {
    final l = layout.looks[look]!;
    return Face(
      skin: l['skin'] as String,
      hair: l['hair'] as String,
      shirt: l['shirt'] as String,
      style: rng.pick(const ['short', 'short', 'long', 'bald', 'curly', 'bun']),
      beard: rng.next() < 0.25,
      glasses: rng.next() < 0.25,
    );
  }

  Commuter _commuter(double x, double y, [String? look]) {
    final lk = look ?? rng.pick<String>(layout.looks.keys.toList());
    final ident = Ident(
      '${rng.pick(layout.first)} ${rng.pick(layout.last)}',
      _dob(),
      'GH ${1000 + (rng.next() * 9000).floor()} ${100 + (rng.next() * 900).floor()}',
      '${1 + (rng.next() * 240).floor()} ${rng.pick(layout.streets)}',
      '${1 + (rng.next() * 28).floor()} ${rng.pick(layout.months)} ${2027 + (rng.next() * 5).floor()}',
    );
    final a = rng.pick(layout.items), b = rng.pick(layout.items);
    final p = Commuter(
      lk,
      x,
      y,
      ident: ident,
      face: _randomFace(lk),
      items: a == b ? [a] : [a, b],
      speed: rand(70, 95),
      anim: rng.next() * 3,
    );
    newPlan(p);
    return p;
  }

  Commuter _kane(double x, double y) {
    final s = subject;
    final k = _commuter(x, y, s.look)
      ..criminal = true
      ..speed = 82
      ..ident = Ident(rng.pick(s.aka), s.dob, s.no, s.addr, s.exp)
      ..items = [...s.items];
    k.face
      ..beard = false
      ..glasses = false
      ..scar = false
      ..assign(s.face);
    newPlan(k);
    return k;
  }

  V2 _machineSpot(double jitter) {
    final m = rng.pick(layout.machines);
    return V2(m.x + (jitter > 0 ? rand(-jitter, jitter) : 0), m.y + 26);
  }

  /// Picks what a commuter does next; Kane wanders between machines, the kiosk and both
  /// levels. Port of `newPlan`.
  void newPlan(Commuter p) {
    PlanStep plat() => PlanStep.go(rand(200, 2000), rand(790, 860));
    if (p.criminal) {
      final m = _machineSpot(10);
      p.plan = [
        PlanStep.go(m.x, m.y),
        PlanStep.wait(rand(3, 6)),
        PlanStep.go(layout.kiosk.x + rand(-40, 40), layout.kiosk.y + 10),
        PlanStep.wait(rand(3, 5)),
        PlanStep.go(rand(300, 1900), rand(560, 620)),
        PlanStep.wait(rand(4, 8)),
        PlanStep.go(rand(300, 1900), rand(330, 420)),
        PlanStep.wait(rand(3, 6)),
      ];
      return;
    }
    final r = rng.next();
    if (r < 0.35) {
      p.plan = [plat(), PlanStep.board()];
    } else if (r < 0.55) {
      final m = _machineSpot(0);
      p.plan = [PlanStep.go(m.x, m.y), PlanStep.wait(rand(2, 5)), plat(), PlanStep.board()];
    } else if (r < 0.7) {
      final s = rng.pick(layout.seats);
      p.plan = [
        PlanStep.go(s.x + rand(-30, 30), s.y),
        PlanStep.wait(rand(8, 18)),
        rng.next() < 0.5 ? PlanStep.exit() : plat(),
        PlanStep.board(),
      ];
    } else if (r < 0.82) {
      p.plan = [
        PlanStep.go(layout.kiosk.x + rand(-50, 50), layout.kiosk.y + 12),
        PlanStep.wait(rand(3, 6)),
        PlanStep.exit(),
      ];
    } else {
      p.plan = [PlanStep.exit()];
    }
  }

  void say(Commuter p, String text, [double t = 2.6]) => p.line = Speech(text, t);

  void _playerSay(String text) => playerLine = Speech(text, 1.2);

  // ------------------------------------------------------------------ trains

  void _trainUpdate(double dt) {
    final t = train, len = layout.trainLen;
    t.t -= dt;
    switch (t.state) {
      case TrainState.away:
        // 10 s before it is in, as the HUD counts (6 s of that is pulling in)
        if (t.t <= 4 && t.t + dt > 4) radioIn('Dispatch', Phrase.status, 'Train in 10 s.');
        if (t.t <= 0) {
          t
            ..state = TrainState.arriving
            ..t = 6
            ..x = -len - 200;
          sfx(Sfx.ping);
        }
      case TrainState.arriving:
        final k = 1 - math.max(0, t.t) / 6;
        t.x = -len - 200 + (layout.trainStopX + len + 200) * (1 - math.pow(1 - k, 2.4));
        if (t.t <= 0) {
          t
            ..state = TrainState.stopped
            ..t = 13
            ..x = layout.trainStopX;
        }
      case TrainState.stopped:
        final was = t.doors;
        t.doors = t.t > 1.5 && t.t < 12;
        if (t.doors && !was) _alightPeople();
        if (t.t <= 0) {
          t
            ..state = TrainState.departing
            ..t = 6
            ..doors = false
            ..n += 1;
        }
      case TrainState.departing:
        final k = 1 - math.max(0, t.t) / 6;
        t.x = layout.trainStopX + (layout.width + 300) * math.pow(k, 2.2);
        if (t.t <= 0) {
          t
            ..state = TrainState.away
            ..t = 20 + (_holdNext ? Radio.trainHold : 0)
            ..x = -len - 400;
          _holdNext = false;
        }
    }
  }

  void _alightPeople() {
    final doors = doorXs(), live = people.where((p) => !p.gone).length;
    final n = clampTo(22 - live + rand(0, 3).floorToDouble(), 0, 6).toInt();
    for (var i = 0; i < n; i++) {
      final dx = rng.pick(doors);
      final p = _commuter(dx + rand(-10, 10), platEdge - 6);
      if (rng.next() < 0.7) {
        p.plan = [PlanStep.exit()];
      } else {
        final m = _machineSpot(0);
        p.plan = [PlanStep.go(m.x, m.y), PlanStep.wait(2), PlanStep.exit()];
      }
      p.ang = 0;
      people.add(p);
    }
  }

  // ------------------------------------------------------------------ AI

  void _personStep(Commuter p, double dt) {
    if (p.gone || p.arrested) return;
    p.anim += dt;
    final l = p.line;
    if (l != null) {
      l.t -= dt;
      if (l.t <= 0) p.line = null;
    }
    if (p.stun > 0) {
      p
        ..stun -= dt
        ..moving = false;
      return;
    }
    if (p.state == PersonState.held) {
      p
        ..moving = false
        ..ang = angTo(p.x, p.y, player.x, player.y)
        ..holdT -= dt;
      if (p.holdT <= 0 && talkTo != p) p.state = PersonState.walk;
      return;
    }
    if (p.state == PersonState.hands) {
      p
        ..moving = false
        ..holdT -= dt;
      if (p.holdT <= 0) {
        p
          ..state = PersonState.held
          ..holdT = 1.5;
      }
      return;
    }
    if (p.state == PersonState.panic) {
      // running for the nearest exit; out of the station if it is open
      final e = layout.exits.reduce((a, b) => p.distTo(a) <= p.distTo(b) ? a : b);
      if (walkTo(p, e.x, e.y, p.speed * 1.9, dt) && !exitsLocked) {
        p.gone = true;
        return;
      }
      p.panicT -= dt;
      if (p.panicT <= 0) {
        p
          ..state = PersonState.walk
          ..route = null;
        newPlan(p);
      }
      return;
    }
    final dP = p.distTo(player);
    if (p.criminal) {
      if (p.state == PersonState.flee) return _kaneFlee(p, dt);
      // when a train is coming and you are not close, he heads down to board it
      if ((train.state == TrainState.arriving || train.doors) && time > 90 && dP > 230 && !p.boarding && !p.leaving) {
        p
          ..boarding = true
          ..plan = [PlanStep.go(clampTo(p.x + rand(-120, 120), 260, 1940), platEdge - 30), PlanStep.board()]
          ..route = null;
      }
      if (p.boarding && train.state == TrainState.away) {
        p.boarding = false;
        newPlan(p);
      }
      if (time > 200 && !p.leaving && !p.boarding) {
        p
          ..leaving = true
          ..plan = [PlanStep.exit()]
          ..route = null;
      }
      // gets nervous and drifts away when you come close without talking
      p.nervousT -= dt;
      if (dP < 150 && p.nervousT <= 0 && !p.boarding) {
        p.nervousT = 4;
        p.plan.insert(
          0,
          PlanStep.go(clampTo(p.x + (p.x - player.x) * 2.2, 260, 1940), p.y < turnY ? rand(120, 420) : rand(560, 850)),
        );
        p.route = null;
      }
    }
    if (p.plan.isEmpty) newPlan(p);
    final step = p.plan.first;
    switch (step.kind) {
      case PlanKind.wait:
        p.moving = false;
        step.t -= dt;
        if (step.t <= 0) p.plan.removeAt(0);
        return;
      case PlanKind.board:
        if (!train.doors) {
          p.moving = false;
          if (train.state == TrainState.away && train.t > 15 && rng.next() < 0.002) newPlan(p);
          return;
        }
        final dx = _nearestDoor(p.x);
        if (walkTo(p, dx, platEdge - 2, p.speed * 1.3, dt) || ((p.x - dx).abs() < 16 && p.y > platEdge - 14)) {
          p.gone = true;
          if (p.criminal) _kaneEscaped('He boarded the train and slipped away');
        }
        return;
      case PlanKind.go:
      case PlanKind.exit:
        final exit = step.kind == PlanKind.exit;
        final e = p.x < layout.width / 2 ? layout.exits[0] : layout.exits[1];
        final tx = exit ? e.x : step.x, ty = exit ? e.y : step.y;
        if (walkTo(p, tx, ty, p.speed, dt)) {
          if (exit && exitsLocked) {
            p.moving = false; // the gates are shut: wait at them
            return;
          }
          p.plan.removeAt(0);
          p.route = null;
          if (exit) {
            p.gone = true;
            if (p.criminal) _kaneEscaped('He walked out through the station exit');
          }
        }
    }
  }

  /// Walks [p] along its route to (tx, ty), sidestepping when stuck on something.
  /// Returns true on arrival. Port of `walkTo`.
  bool walkTo(Commuter p, double tx, double ty, double speed, double dt) {
    final route = p.route ??= subRoute(p.x, p.y, tx, ty);
    final w = route.first, dx = w.x - p.x, dy = w.y - p.y, d = math.sqrt(dx * dx + dy * dy);
    if (d < 10) {
      route.removeAt(0);
      if (route.isEmpty) {
        p
          ..route = null
          ..moving = false;
        return true;
      }
      return false;
    }
    final s = math.min(d, speed * dt);
    p
      ..x += dx / d * s
      ..y += dy / d * s
      ..moving = true
      ..ang = angTo(0, 0, dx, dy);
    final ox = p.x, oy = p.y;
    collide(p);
    // stuck against something: add a sidestep around it
    final px = p.x - ox, py = p.y - oy;
    if (math.sqrt(px * px + py * py) > s * 0.6) {
      p.blockT += dt;
      if (p.blockT > 0.5) {
        p.blockT = 0;
        final nx = -dy / d, ny = dx / d;
        for (final side in const [1, -1, 2, -2]) {
          final sx = p.x + nx * 60 * side + dx / d * 30, sy = p.y + ny * 60 * side + dy / d * 30;
          final blocked = layout.solids.any(
            (r) => sx > r.x - 16 && sx < r.right + 16 && sy > r.y - 16 && sy < r.bottom + 16,
          );
          if (!blocked) {
            route.insert(0, V2(sx, sy));
            break;
          }
        }
      }
    } else {
      p.blockT = 0;
    }
    return false;
  }

  void _kaneFlee(Commuter k, double dt) {
    if (k.fleeTo == null) {
      if (train.doors && k.y > turnY) {
        k.fleeTo = FleeTarget(_nearestDoor(k.x), platEdge - 2, true);
      } else {
        // the exit where he leads you by the most
        double lead(V2 e) => e.distTo(player) - e.distTo(k);
        var e = layout.exits.first;
        for (final b in layout.exits.skip(1)) {
          if (lead(b) > lead(e)) e = b;
        }
        k.fleeTo = FleeTarget(e.x, e.y, false);
      }
      k.route = null;
    }
    final to = k.fleeTo!;
    if (to.train && !train.doors) {
      k.fleeTo = null;
      return;
    }
    if (k.fleeDelay > 0) {
      k
        ..fleeDelay -= dt
        ..moving = false;
      return;
    }
    if (walkTo(k, to.x, to.y, 138, dt)) {
      if (!to.train && exitsLocked) {
        k.moving = false; // trapped at the shut gates
        return;
      }
      k.gone = true;
      _kaneEscaped(
        to.train ? 'He dived onto the train as the doors closed' : 'He ran up the stairs and out of the station',
      );
    }
  }

  void _kaneEscaped(String why) {
    if (escaped != null || caught != null) return;
    escaped = why;
  }

  // ------------------------------------------------------------------ talking

  /// The closest person within 64 px who can be talked to.
  Commuter? nearestPerson() {
    Commuter? best;
    var bd = 64.0;
    for (final p in people) {
      if (p.gone || p.arrested) continue;
      final d = p.distTo(player);
      if (d < bd) {
        bd = d;
        best = p;
      }
    }
    return best;
  }

  /// Stops [p] to talk (the Talk button or T).
  void openTalk(Commuter? p) {
    if (p == null || modal || over) return;
    talkTo = p;
    p
      ..state = PersonState.held
      ..holdT = 6
      ..route = null;
    if (!p.talked) {
      p.talked = true;
      questioned++;
    }
  }

  void closeTalk() {
    final p = talkTo;
    if (p == null) return;
    if (p.state == PersonState.held) p.holdT = 0.6;
    talkTo = null;
  }

  /// The three things you can say: 'freeze', 'id' or 'hands'.
  void sayChoice(String kind) {
    final p = talkTo;
    if (p == null || p.gone || p.arrested) return closeTalk();
    final crim = p.criminal;
    switch (kind) {
      case 'freeze':
        _playerSay('Freeze!');
        if (crim && !p.fled && rng.next() < 0.45) return _kaneBolts(p);
        if (smart && !crim && !p.ignored && rng.next() < Smarts.ignoreChance) {
          // some just keep walking; asked again, they stop
          p.ignored = true;
          closeTalk();
          p
            ..state = PersonState.walk
            ..holdT = 0;
          say(p, rng.pick(const ["I'm late!", 'Not now, officer.', 'I have a train to catch!']));
          return;
        }
        p
          ..state = PersonState.hands
          ..holdT = 2.6;
        say(
          p,
          crim
              ? 'Easy, officer. What is this about?'
              : rng.pick(const [
                  'Whoa! Okay, okay.',
                  'I did not do anything!',
                  'Is something wrong, officer?',
                  'I am just going to work!',
                ]),
        );
      case 'id':
        _playerSay("Let's see some ID.");
        if (crim && !p.fled && _kaneAsked && rng.next() < 0.35) return _kaneBolts(p);
        if (crim) _kaneAsked = true;
        say(
          p,
          crim
              ? 'Yeah... here.'
              : rng.pick(const ['Here you go.', 'Sure, one second.', 'Is this about my fare?', 'Of course.']),
        );
        p
          ..state = PersonState.held
          ..holdT = 99;
        if (!p.idChecked) {
          p.idChecked = true;
          idsChecked++;
        }
        _idPending = p;
        _idDelay = 0.5;
      case 'hands':
        _playerSay('Show your hands.');
        p
          ..state = PersonState.hands
          ..holdT = 3
          ..handsChecked = true;
        final what = crim ? 'Just... my stuff.' : rng.pick(const ['See? Nothing.', 'Just my stuff.', 'Okay, here.']);
        say(p, '$what (${p.items.join(', ')})', 3.6);
    }
  }

  void _kaneBolts(Commuter k) {
    closeTalk();
    k
      ..state = PersonState.flee
      ..fled = true
      ..fleeTo = null
      ..route = null
      ..fleeDelay = 0.45;
    say(k, '!', 1.5);
    toast('He is running! Stop him!', 2.2);
    if (smart) {
      // the crowd around him scatters for the exits
      for (final p in people) {
        if (p == k || p.gone || p.arrested || p == talkTo || p.distTo(k) > Smarts.crowdPanicRange) continue;
        p
          ..state = PersonState.panic
          ..panicT = Smarts.panicTime
          ..route = null;
        say(p, rng.pick(const ['Aaah!', 'Watch out!', 'Move!']), 1.4);
      }
    }
    sfx(Sfx.alarm);
  }

  void _showIdCard(Commuter p) {
    idFor = p;
  }

  /// Arrest (true) or let go (false) the person whose ID card is up.
  void idDecision(bool arrest) {
    final p = idFor;
    idFor = null;
    if (p == null) return;
    if (arrest) {
      if (p.criminal) return _catchKane(p, '${subject.name} is in custody. The fake ID gave him away');
      wrong++;
      say(p, 'This is a mistake!', 2.4);
      toast('Wrong person: ${p.ident.name} is not ${subject.short}. You let them go with an apology', 2.6);
      sfx(Sfx.hit);
    } else {
      say(p, 'Thanks, officer.', 1.6);
    }
    p
      ..state = PersonState.held
      ..holdT = 0.8;
    closeTalk();
  }

  void _catchKane(Commuter k, String why) {
    if (caught != null || escaped != null) return;
    caught = why;
    k
      ..arrested = true
      ..state = PersonState.arrested
      ..moving = false;
    closeTalk();
    sfx(Sfx.arrest);
    toast('Got him!', 2);
  }

  /// Opens the wanted bulletin (B or the Bulletin button); not over an ID card.
  void showBulletin({bool start = false}) {
    if (idFor != null || over) return;
    bulletin = true;
    bulletinStart = start;
  }

  void hideBulletin() => bulletin = false;

  // ------------------------------------------------------------------ update

  /// Everyone still in the station.
  Iterable<Commuter> get live => people.where((p) => !p.gone);

  @override
  void step(double dt) {
    if (modal) {
      input.clearOneShots();
      return;
    }
    time += dt;
    exitLockT = math.max(0, exitLockT - dt);
    final p = player;
    p.tickTimers(dt);
    handleWeaponInput(dt);
    final firing = steerPlayer(p, input, 165, dt, collide, camX: cam.x, camY: cam.y, canMove: !bandaging) && !bandaging;
    final t = talkTo;
    if (t != null && !p.moving && !p.aiming) p.ang = angTo(p.x, p.y, t.x, t.y);
    if (firing && p.cool <= 0) {
      if (p.weapon == Weapon.gun) {
        if (time - _gunWarned > 3) {
          _gunWarned = time;
          toast('Too many people to fire a gun. Use the taser or baton', 2.4);
        }
        p.cool = 0.5;
      } else {
        useWeapon(p);
      }
    }
    batonTick(p, live, (c) {
      final h = c as Commuter;
      h.stun = math.max(h.stun, 1.3);
      if (h.criminal) {
        h.hp -= 1;
        if (h.hp <= 0) _catchKane(h, 'You subdued ${subject.name} with the baton');
      } else {
        wrongForce++;
        toast('That was an innocent commuter!', 1.8);
      }
    }, dt);
    // tackle a fleeing or stunned Kane
    final k = kane;
    if (!k.gone && !k.arrested && (k.state == PersonState.flee || k.stun > 0) && k.distTo(p) < p.r + k.r + 6) {
      _catchKane(
        k,
        k.stun > 0
            ? 'You cuffed ${subject.name} while he was stunned'
            : 'You tackled ${subject.name} before he could get away',
      );
    }
    _trainUpdate(dt);
    for (final c in [...people]) {
      _personStep(c, dt);
    }
    _separate();
    final liveCount = live.length;
    people.removeWhere((c) => c.gone && c != kane);
    // new arrivals down the stairs
    _spawnT -= dt;
    if (_spawnT <= 0 && liveCount < 20) {
      _spawnT = rand(2.5, 5);
      final e = rng.pick(layout.exits);
      people.add(_commuter(e.x + rand(-20, 20), e.y + 30));
    }
    stepBullets(dt, _dart);
    stepEffects(dt);
    final pl = playerLine;
    if (pl != null) {
      pl.t -= dt;
      if (pl.t <= 0) playerLine = null;
    }
    // the ID card comes up half a second after asking
    final idp = _idPending;
    if (idp != null) {
      _idDelay -= dt;
      if (_idDelay <= 0) {
        _idPending = null;
        if (talkTo == idp && !over) _showIdCard(idp);
      }
    }
    // the person you are talking to walks off, runs or is taken away
    final tt = talkTo;
    if (tt != null && (tt.gone || tt.arrested || tt.state == PersonState.flee || tt.distTo(p) > 110)) closeTalk();
    near = talkTo == null && !over ? nearestPerson() : null;
    cam.follow(
      p.x,
      p.y,
      p.ang,
      aimLead(110),
      dt,
      minX: -40,
      maxX: layout.width + 40 - viewW,
      minY: -40,
      maxY: layout.height + 40 - viewH,
    );
    if (!over && (caught != null || escaped != null)) _end();
    input.clearOneShots();
  }

  /// People keep 26 px apart, and 28 px from you.
  void _separate() {
    final l = live.toList();
    for (var i = 0; i < l.length; i++) {
      for (var j = i + 1; j < l.length; j++) {
        final a = l[i], b = l[j], dx = b.x - a.x, dy = b.y - a.y, d = math.sqrt(dx * dx + dy * dy);
        if (d > 0.01 && d < 26) {
          final push = (26 - d) / 2;
          a
            ..x -= dx / d * push
            ..y -= dy / d * push;
          b
            ..x += dx / d * push
            ..y += dy / d * push;
        }
      }
    }
    final pl = player;
    for (final c in l) {
      final dx = c.x - pl.x, dy = c.y - pl.y, d = math.sqrt(dx * dx + dy * dy);
      if (d > 0.01 && d < 28) {
        c
          ..x += dx / d * (28 - d)
          ..y += dy / d * (28 - d);
        collide(c);
      }
    }
  }

  /// A taser dart: stopped by fixtures (not the track bed), stuns whoever it reaches.
  bool _dart(Bullet b) {
    for (final s in layout.solids) {
      if (s.type != 'track' && pointInRect(b.x, b.y, s)) {
        spark(b.x, b.y);
        return true;
      }
    }
    for (final h in people) {
      if (h.gone || h.arrested) continue;
      final dx = h.x - b.x, dy = h.y - b.y;
      if (math.sqrt(dx * dx + dy * dy) < h.r + 1) {
        h.stun = 3;
        spark(b.x, b.y, color: SparkColors.taser, n: 8);
        sfx(Sfx.zap);
        hits++;
        markHit(h, stun: true);
        if (h.criminal) {
          toast('Tased! Cuff him before he gets up', 1.6);
        } else {
          wrongForce++;
          say(h, 'Ow! What was that for?!', 2);
          toast('You tased an innocent commuter', 1.8);
        }
        return true;
      }
    }
    return false;
  }

  void _end() {
    over = true;
    closeTalk();
    near = null;
    final win = caught != null;
    result = MissionStats(
      result: win ? MissionResult.win : MissionResult.escaped,
      time: time,
      takenAlive: win ? 1 : 0,
      shots: shots,
      hits: hits,
      eyebrow: win ? 'SUSPECT IN CUSTODY' : 'HE GOT AWAY',
      title: win ? caught! : escaped!,
      rows: [
        ('Time', '${time.floor()}s'),
        ('People questioned', '$questioned'),
        ('IDs checked', '$idsChecked'),
        ('Wrong arrests', '$wrong'),
        ('Force on innocents', '$wrongForce'),
      ],
    );
  }
}
