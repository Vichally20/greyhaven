import 'dart:math' as math;

import '../ai/crew_robber.dart';
import '../ai/fireteam.dart';
import '../ai/smarts.dart';
import '../combat/faction.dart';
import '../combat/radio.dart';
import '../combat/weapons.dart';
import '../config/difficulty.dart';
import '../core/follow_cam.dart';
import '../core/v2.dart';
import '../entities/character.dart';
import '../entities/shots.dart';
import '../events.dart';
import '../world/map_data.dart';
import '../world/movement.dart';
import 'crew_sim.dart';

/// Seconds the vault crew needs to crack the vault.
const double vaultTime = 180;

/// [held]: grabbed by a robber as a shield (phase 3 "Smarter criminals").
enum HostageState { kneel, held, flee, safe, dead }

/// A bank customer held on the floor. Kneels until the player reaches them, then walks
/// out of the front door. Port of the web game's hostage objects and `hostageAI`.
class Hostage extends Character {
  Hostage(String type, double x, double y, {required double ang, required super.anim})
    : super(type, Team.hostage, x, y, 1) {
    this.ang = ang;
  }

  HostageState state = HostageState.kneel;

  void think(BankSim w, double dt) {
    if (dead) return;
    anim += dt;
    switch (state) {
      case HostageState.kneel:
        moving = false;
      case HostageState.held:
        break; // their captor moves them
      case HostageState.flee:
        final exit = w.exit;
        path ??= [...w.findPath(x, y, exit.x, w.map.height - 40), V2(exit.x, w.map.height + 50)];
        followPath(this, 150, dt, w.collide);
        if (y > w.map.height + 10) {
          state = HostageState.safe;
          w.rescued++;
          w.toast('Hostage safe outside (${w.rescued}/${w.hostages.length})', 1.4);
          w.sfx(Sfx.arrest);
        }
      case HostageState.safe:
      case HostageState.dead:
        break;
    }
  }
}

/// Scene 3, the bank heist inside Grayhaven Savings: free six hostages and stop a crew of
/// six before the two at the vault crack it. Sight cones and silent takedowns until someone
/// spots you or you fire a gun; then the alarm goes off and the floor crew hunts you.
/// Port of the web game's `bankNew`, `bankUpdate`, `raiseAlarm`, `checkVault` and `bankEnd`.
class BankSim extends CrewSim {
  BankSim(super.map, {super.difficulty, super.firearm, super.seed}) {
    // keep the front door walkable so hostages can leave (web game `buildNav`)
    nav.clear(47, 52, nav.gh - 3, nav.gh - 1);
    player = Character('police', Team.cop, 1000, 1190, 100)..isPlayer = true;
    double seed() => rng.next() * 6;
    addRobbers([
      CrewRobber(760, 880, RobberMode.guard, math.pi * 0.3, seed: seed()),
      CrewRobber(860, 560, RobberMode.guard, math.pi, seed: seed()),
      CrewRobber(300, 1100, RobberMode.guard, math.pi * 0.5, seed: seed()),
      CrewRobber(160, 310, RobberMode.patrol, math.pi / 2, seed: seed(), waypoints: [V2(160, 310), V2(1840, 310)])
        ..wp = 1,
      CrewRobber(900, 150, RobberMode.drill, 0, seed: seed())..vault = true,
      CrewRobber(1100, 150, RobberMode.drill, 0, seed: seed())..vault = true,
    ]);
    const spots = [(900.0, 880.0), (1000.0, 930.0), (1100.0, 880.0), (240.0, 640.0), (1760.0, 640.0), (1000.0, 560.0)];
    for (var i = 0; i < spots.length; i++) {
      final (x, y) = spots[i];
      hostages.add(Hostage('civ${i % 3 + 1}', x, y, ang: rand(-0.6, 0.6) + math.pi, anim: rng.next() * 3));
    }
    cam
      ..x = 1000 - viewW / 2
      ..y = map.worldHeight - viewH;
    toast('Free the hostages and stop the vault crew. Tasers and batons are silent', 3.5);
  }

  /// Loads the bank floor plan from its decoded JSON (assets/maps/bank.json).
  factory BankSim.fromJson(
    Map<String, dynamic> bankJson, {
    Difficulty difficulty = Difficulty.mid,
    Firearm firearm = Firearm.pistol,
    int? seed,
  }) => BankSim(MapData.fromJson(bankJson), difficulty: difficulty, firearm: firearm, seed: seed);

  final List<Hostage> hostages = [];

  /// Hostages who made it out of the front door.
  int rescued = 0;

  /// Seconds until the vault is cracked; runs while any of the vault crew is free.
  double vaultT = vaultTime;

  bool alarm = false;

  /// Seconds until the alarm bell rings again.
  double alarmT = 0;

  /// Your bullets and taser darts that hit a hostage.
  int hostageHits = 0;

  /// Countdown to the "Vault secured" message (the web game waits 1.5 s), or -1.
  double _vaultMsgT = -1;

  V2 get exit => map.exit ?? V2(1000, 1206);

  int get freed => hostages.where((h) => h.state == HostageState.flee || h.state == HostageState.safe).length;
  bool get vaultSecured => robbers.where((r) => r.vault).every((r) => r.out);

  @override
  double get endDelay => 1.0;

  /// The alarm goes off once: every free robber except the vault crew comes looking,
  /// heading for roughly where you are.
  void raiseAlarm(String text) {
    if (alarm) return;
    alarm = true;
    _alarmPending = -1;
    toast(text, 2.2);
    radioIn('Dispatch', Phrase.status, "The alarm's ringing inside.");
    if (smart) _startCall();
    for (final r in robbers) {
      if (!r.out && !r.surrendered && !r.vault && !r.alert) {
        r
          ..alert = true
          ..mode = RobberMode.combat
          ..lastKnown = V2(player.x + rand(-80, 80), player.y + rand(-80, 80));
      }
    }
  }

  @override
  void onSpotted(CrewRobber r) {
    super.onSpotted(r);
    if (spent(Phrase.lockdown) && !alarm) {
      // "Lock it down": the cameras are cut, so the alarm is slow to go off
      if (_alarmPending < 0) _alarmPending = Radio.alarmDelay;
      return;
    }
    raiseAlarm('You were spotted! The alarm is going off');
  }

  /// Seconds until a slowed alarm goes off, or -1.
  double _alarmPending = -1;

  // ------------------------------------------------------------------ smarter criminals

  @override
  Character? hostageNear(TeamMember e) {
    Hostage? best;
    var bd = Smarts.grabReach;
    for (final h in hostages) {
      if (h.state != HostageState.kneel || h.dead) continue;
      final d = h.distTo(e);
      if (d < bd && !robbers.any((r) => r.hostage == h)) {
        bd = d;
        best = h;
      }
    }
    return best;
  }

  @override
  void onGrab(TeamMember e, Character h) {
    (h as Hostage)
      ..state = HostageState.held
      ..path = null;
    toast('A robber grabbed a hostage! Shout, or hit them clear of the hostage', 2.2);
    sfx(Sfx.ping);
  }

  @override
  void onLetGo(TeamMember e, Character h) {
    final g = h as Hostage;
    if (g.dead) return;
    g
      ..state = HostageState.flee
      ..moving = false
      ..path = null;
    toast('The hostage broke free and is running for the door', 1.6);
  }

  /// The robber on the phone calling for backup, and seconds left on the call.
  CrewRobber? caller;
  double callT = 0;

  /// Robbers who came in answer to the call.
  int backupIn = 0;

  /// Once the alarm rings, a robber away from you gets on the phone; unless you down or
  /// cuff them within [Smarts.callTime], two more come in through the front door.
  void _startCall() {
    CrewRobber? who;
    var far = -1.0;
    for (final r in robbers) {
      if (r.out || r.surrendered || r.vault) continue;
      final d = r.distTo(player);
      if (d > far) {
        far = d;
        who = r;
      }
    }
    if (who == null) return;
    caller = who
      ..calling = true
      ..say('Get over here, now!');
    callT = Smarts.callTime;
    radioIn(
      'Dispatch',
      Phrase.status,
      'One of them is on the phone for backup. Stop them within ${Smarts.callTime.round()} s.',
    );
  }

  void _stepCall(double dt) {
    final c = caller;
    if (c == null) return;
    if (c.out || c.surrendered || c.dead) {
      c.calling = false;
      caller = null;
      radioIn('Dispatch', Phrase.status, 'Their call was cut off. No backup coming.');
      return;
    }
    callT -= dt;
    if (callT > 0) return;
    c.calling = false;
    caller = null;
    final door = exit, fresh = <CrewRobber>[];
    for (var k = 0; k < Smarts.backupCount; k++) {
      fresh.add(
        CrewRobber(door.x - 30 + k * 60.0, door.y - 40, RobberMode.combat, -math.pi / 2, seed: rng.next() * 6)
          ..alert = true
          ..lastKnown = V2(player.x, player.y),
      );
    }
    addRobbers(fresh);
    backupIn += fresh.length;
    if (teamsOn) {
      var lead = fresh.first;
      for (final r in fresh) {
        if (teamRank(r) > teamRank(lead)) lead = r;
      }
      teams.add(Fireteam([...fresh], lead, 0));
    }
    toast('Their backup is here: ${fresh.length} more came in the front door!', 2.2);
    radioIn('Dispatch', Phrase.status, '${fresh.length} more armed suspects went in the front door.');
    sfx(Sfx.alarm);
  }

  // ------------------------------------------------------------------ radio

  @override
  String statusReport() {
    final free = robbers.where((r) => !r.out && !r.surrendered).length;
    final vault = vaultSecured ? 'vault secured' : '${vaultT.ceil()} s on the vault';
    return '$free robbers free, $rescued of ${hostages.length} hostages out, $vault.';
  }

  @override
  (String, String) hearRadio(Phrase p) {
    switch (p) {
      case Phrase.backup:
        if (vaultSecured) return ('Dispatch', 'The vault is safe. Units holding outside.');
        if (!spend(p)) return ('Dispatch', 'Units are already blocking their van.');
        vaultT += Radio.vaultDelay;
        return ('Dispatch', 'Units are blocking their van: ${Radio.vaultDelay.round()} more seconds on the vault.');
      case Phrase.lockdown:
        if (alarm) return ('Dispatch', 'Too late, the alarm is already ringing.');
        if (!spend(p)) return ('Dispatch', 'The cameras are already cut.');
        return ('Dispatch', 'Cameras cut. The alarm will be slow to go off.');
      default:
        return super.hearRadio(p);
    }
  }

  @override
  void onShotsFired() {
    super.onShotsFired();
    raiseAlarm('Shots fired! The robbers know you are here');
  }

  @override
  void onRobberOut(CrewRobber r) {
    if (r.vault && vaultSecured) _vaultMsgT = 1.5;
  }

  @override
  void step(double dt) {
    time += dt;
    stepPlayer(dt);
    if (!player.out) _freeHostages();
    stepTeams(dt);
    for (final r in [...robbers]) {
      tryGrab(r, dt);
      if (shieldStep(r, dt)) continue;
      r.think(this, dt);
    }
    _stepCall(dt);
    for (final h in hostages) {
      h.think(this, dt);
    }
    stepCrewBullets(dt, hitOthers: _hitHostage);
    stepEffects(dt);
    if (_vaultMsgT >= 0) {
      _vaultMsgT -= dt;
      if (_vaultMsgT < 0 && !over) toast('Vault secured! The timer has stopped', 2);
    }
    if (robbers.any((r) => r.vault && !r.out)) {
      final was = vaultT;
      vaultT = math.max(0, vaultT - dt);
      for (final left in const [60.0, 30.0]) {
        if (was > left && vaultT <= left) radioIn('Dispatch', Phrase.status, '${left.round()} s left on the vault.');
      }
    }
    if (_alarmPending >= 0 && !alarm) {
      _alarmPending -= dt;
      if (_alarmPending < 0) raiseAlarm('You were spotted! The alarm is going off');
    }
    if (alarm) {
      alarmT -= dt;
      if (alarmT <= 0) {
        alarmT = 1.2;
        sfx(Sfx.alarm);
      }
    }
    followCamera(dt);
    if (!over) {
      if (player.out) {
        _end(MissionResult.down);
      } else if (hostages.any((h) => h.dead)) {
        _end(MissionResult.civilian);
      } else if (robbers.every((r) => r.out)) {
        _end(MissionResult.win);
      } else if (vaultT <= 0) {
        _end(MissionResult.timeout);
      }
    }
    endStep();
  }

  /// Reaching a kneeling hostage frees them.
  void _freeHostages() {
    final p = player;
    for (final h in hostages) {
      if (h.state == HostageState.kneel && h.distTo(p) < p.r + h.r + 10) {
        h
          ..state = HostageState.flee
          ..path = null;
        toast('Hostage freed. They are heading for the door', 1.5);
        sfx(Sfx.ping);
      }
    }
  }

  /// Your shots hit hostages before robbers. A taser dart only scares them; a bullet kills.
  bool _hitHostage(Bullet b) {
    for (final h in hostages) {
      if (h.state == HostageState.safe || h.dead) continue;
      final dx = h.x - b.x, dy = h.y - b.y;
      if (math.sqrt(dx * dx + dy * dy) >= h.r) continue;
      hostageHits++;
      spark(b.x, b.y, color: SparkColors.hit, n: 4);
      if (b.kind == ShotKind.taser) {
        toast('You tased a hostage! Watch your aim', 1.4);
      } else {
        killPerson(h);
        h.state = HostageState.dead;
        toast('A hostage was killed by your fire', 2);
      }
      return true;
    }
    return false;
  }

  void _end(MissionResult reason) {
    over = true;
    final caught = takenAlive, dead = killed, n = hostages.length;
    result = MissionStats(
      result: reason,
      time: time,
      takenAlive: caught,
      killed: dead,
      shots: shots,
      hits: hits,
      eyebrow: switch (reason) {
        MissionResult.win => 'BANK SECURED',
        MissionResult.down => 'OFFICER DOWN',
        MissionResult.civilian => 'MISSION FAILED',
        _ => 'VAULT CRACKED',
      },
      title: switch (reason) {
        MissionResult.civilian => 'A hostage was killed by police fire',
        MissionResult.win when dead > 0 => 'Bank secured: $caught arrested, $dead dead',
        MissionResult.win when freed == n => 'Every robber arrested, every hostage safe',
        MissionResult.win => 'Every robber arrested',
        MissionResult.down => 'You were taken down inside the bank',
        _ => 'The crew cracked the vault and slipped out the back',
      },
      rows: [
        ('Time', '${time.floor()}s'),
        ('Taken alive', '$caught / ${robbers.length}'),
        ('Killed', '$dead'),
        ('Hostages freed', '$freed / $n'),
        ('Silent arrests', '$silent'),
        ('Accuracy', '${MissionStats.accuracyOf(shots, hits)}%'),
        ('Hostages in your line of fire', '$hostageHits'),
        if (unauthorized > 0) ('Unauthorized force', '$unauthorized'),
        if (faction != Faction.none) ('Crew', faction.label),
      ],
    );
  }
}
