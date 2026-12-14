import 'dart:math' as math;

import '../ai/fireteam.dart';
import '../ai/smarts.dart';
import '../combat/faction.dart';
import '../combat/radio.dart';
import '../combat/combat_sim.dart';
import '../combat/shout.dart';
import '../combat/suppression.dart';
import '../combat/weapons.dart';
import '../config/difficulty.dart';
import '../core/angles.dart';
import '../core/follow_cam.dart';
import '../core/geometry.dart';
import '../core/v2.dart';
import '../entities/character.dart';
import '../entities/shots.dart';
import '../events.dart';
import '../world/map_data.dart';
import '../world/movement.dart';
import '../world/nav_grid.dart';
import 'mission_stats.dart';
import 'player_sim.dart';

double _n(Object? v) => (v as num).toDouble();
Box _box(List b) => Box(_n(b[0]), _n(b[1]), _n(b[2]), _n(b[3]));

/// A room on a raid floor; its floor material sets how it is drawn.
class RaidRoom extends Box {
  const RaidRoom(super.x, super.y, super.w, super.h, this.kind);

  /// tile, concrete, carpet, wood or stairs.
  final String kind;
}

/// A door in a corridor wall. Closed, it blocks movement, shots and sight.
class RaidDoor extends Box {
  RaidDoor(super.x, super.y, super.w, super.h, this.cx, this.side, this.room);

  /// Centre x, and which side of the corridor its room is on (-1 above, 1 below).
  final double cx;
  final int side;
  final RaidRoom? room;
  bool open = false;

  /// Furniture pushed against it from inside: kicks it still takes alone (a breach
  /// with the team clears it at once).
  int bars = 0;
  bool get barred => bars > 0 && !open;
}

/// A wall; on the docks most walls are shipping containers with a [color] ('#c47a2a').
class RaidWall extends Box {
  const RaidWall(super.x, super.y, super.w, super.h, [this.color]);

  final String? color;
}

/// Furniture, plus the sprite [key] of a parked truck on the docks.
class RaidProp extends Furniture {
  const RaidProp(super.x, super.y, super.w, super.h, super.type, super.tall, [this.key]);

  final String? key;
}

enum SuspectMode { guard, patrol, combat }

/// Where a Hard-mode suspect waits with gun up, covering their room's door.
class HoldSpot {
  const HoldSpot(this.x, this.y, this.door);

  final double x, y;
  final RaidDoor door;
}

/// An armed suspect: guards a spot or patrols until they see the team, then fights.
/// The boss is Rico Valdez in the raid and Dutch Kovač on the docks.
class Suspect extends Character with TeamMember {
  Suspect(
    double x,
    double y,
    double hp, {
    required this.idx,
    required this.mode,
    required this.look,
    required this.seed,
    this.wps,
    this.boss = false,
    this.name,
    this.dutch = false,
    super.anim,
  }) : home = V2(x, y),
       baseLook = look,
       super('robber', Team.robber, x, y, hp) {
    ang = look;
  }

  final int idx;
  SuspectMode mode;
  final bool boss, dutch;
  final String? name;
  final V2 home;
  final double baseLook, seed;
  double look;

  /// Patrol waypoints and the one being walked to.
  final List<V2>? wps;
  int wp = 0;

  int shots = 3;
  double shotT = 0, aimT = 0.6, strafeT = 0, strafeA = 0, repathT = 0, seeT = 0;
  double intelT = -99;

  /// Stunned by a flashbang or taser: may give up when it wears off.
  bool flashed = false, tased = false;

  /// Hard mode: the door-covering spot, worked out once.
  bool holdChecked = false;
  HoldSpot? holdSpot;

  /// An accomplice dressed as a hostage: holds their gun on you for [holdT] s before firing.
  bool disguised = false;
  double holdT = 0;

  /// Running for the stairs to join the floor above; pushing furniture against [barring].
  bool upstairs = false;
  RaidDoor? barring;
  double barT = 0;

  // ---- Dutch Kovač
  bool fleeing = false, gone = false;
  double alertT = 0;

  /// Neither surrendered nor dead.
  bool get live => !surrendered && !dead;

  /// First name, for the radio.
  String get first => name?.split(' ').first ?? '';
}

enum SquadOrder {
  follow,
  hold,

  /// Hold where they stand and watch [SquadMate.watchAng] ("Cover me").
  cover,
}

enum TaskKind { stack, entry, cuff }

/// What a squad mate is busy with: a breach position, entering a room, or cuffing someone.
class SquadTask {
  SquadTask.stack(this.at) : kind = TaskKind.stack, who = null;
  SquadTask.entry(this.at, this.hold, this.delay) : kind = TaskKind.entry, who = null;
  SquadTask.cuff(this.who) : kind = TaskKind.cuff, at = null;

  final TaskKind kind;
  final V2? at;
  final Suspect? who;
  double hold = 0, delay = 0;
}

/// One of the three officers of Bravo team.
class SquadMate extends Character {
  SquadMate(this.name, this.slot, double x, double y, {super.anim}) : super('swat', Team.cop, x, y, 100) {
    ang = math.pi / 2;
  }

  final String name;
  final int slot;
  SquadOrder order = SquadOrder.follow;
  SquadTask? task;
  V2? holdAt;

  /// The sector they watch under "Cover me".
  double watchAng = 0;

  /// The downed teammate they are going to revive ("Officer down").
  SquadMate? medicFor;
  double repathT = 0, shotT = 0, aimT = 0.35, reviveT = 0, cuffT = 0;
  int shots = 3;

  /// Which floor they are on.
  int floor = 0;

  /// Shot down: seconds left before they bleed out, unless you stand by them.
  bool downed = false;
  double bleed = 0;

  /// Surname, for the radio and the HUD.
  String get short => name.split(' ')[1];
}

/// [held]: grabbed by a suspect as a shield (phase 3 "Smarter criminals"). [panic]:
/// running blind for a few seconds; [frozen]: freed but too scared to move until you
/// shout; [armed]: standing with a gun out, scared (phase 3 "Unpredictable civilians").
enum CivState { kneel, held, panic, frozen, armed, flee, safe, dead }

/// A hostage with a gun: [scared] (points it at the suspects, never fires) or an
/// [accomplice] (turns it on you).
enum CivArm { none, scared, accomplice }

/// A hostage kneeling where the suspects left them; free them by walking up.
class RaidCiv extends Character with TeamMember {
  RaidCiv(String type, double x, double y, {super.anim}) : super(type, Team.civ, x, y, 1) {
    ang = math.pi;
  }

  CivState state = CivState.kneel;
  CivArm arm = CivArm.none;

  /// Seconds left running in a panic, the way they run, and before they can panic again.
  double panicT = 0, panicA = 0, calmT = 0;
}

/// One floor (or the docks yard): walls, doors, rooms, furniture, its people and its nav grid.
class RaidFloor {
  RaidFloor.fromJson(Map<String, dynamic> j, this.i, this.width, this.height)
    : name = j['name'] as String,
      walls = [
        for (final w in j['walls'] as List)
          RaidWall(_n(w[0]), _n(w[1]), _n(w[2]), _n(w[3]), w.length > 4 ? w[4] as String : null),
      ],
      rooms = [for (final r in j['rooms'] as List) RaidRoom(_n(r[0]), _n(r[1]), _n(r[2]), _n(r[3]), r[4] as String)],
      furn = [
        for (final f in j['furniture'] as List)
          RaidProp(
            _n(f[0]),
            _n(f[1]),
            _n(f[2]),
            _n(f[3]),
            f[4] as String,
            f[5] as bool,
            f.length > 6 ? f[6] as String : null,
          ),
      ],
      enemies = j['enemies'] as List,
      civSpots = [for (final c in j['civs'] as List) V2(_n(c[0]), _n(c[1]))] {
    doors.addAll([
      for (final d in j['doors'] as List)
        RaidDoor(
          _n(d[0]),
          _n(d[1]),
          _n(d[2]),
          _n(d[3]),
          _n(d[4]),
          (d[5] as num).toInt(),
          (d[6] as num) < 0 ? null : rooms[(d[6] as num).toInt()],
        ),
    ]);
    refresh();
  }

  final int i;
  final String name;
  final double width, height;
  final List<RaidWall> walls;
  final List<RaidDoor> doors = [];
  final List<RaidRoom> rooms;
  final List<RaidProp> furn;

  /// The exported spawn specs: enemies [x, y, mode, look or waypoints], hostage spots.
  final List enemies;
  final List<V2> civSpots;

  final List<Suspect> people = [];
  final List<RaidCiv> civs = [];

  /// A gunshot below alerts this floor; it goes to combat when you arrive.
  bool alerted = false, visited = false;

  /// Someone here has tried barricading a door; the tripwires laid here.
  bool barDone = false;
  final List<Tripwire> wires = [];

  late List<Box> solids, vision;
  late NavGrid nav;

  /// Rebuilds the solids, sight blockers and nav grid after a door opens. Port of `refreshFloor`.
  void refresh() {
    final closed = doors.where((d) => !d.open);
    solids = [...walls, ...furn, ...closed];
    vision = [...walls, ...furn.where((f) => f.tall), ...closed];
    nav = NavGrid.build(width, height, solids);
  }

  /// The room containing (x, y), or null in the corridor.
  RaidRoom? roomAt(double x, double y) {
    for (final r in rooms) {
      if (x > r.x && x < r.right && y > r.y && y < r.bottom) return r;
    }
    return null;
  }

  /// A walkable spot at least 30 px from the edges. Port of `rFreeXY`.
  bool freeXY(double x, double y) => x > 30 && y > 30 && x < width - 30 && y < height - 30 && nav.freeAt(x, y);
}

enum BreachPhase { stack, go }

/// A breach in progress: the team stacks on the door, then flashes the room and goes in.
class Breach {
  Breach(this.door);

  final RaidDoor door;
  double t = 0;
  BreachPhase phase = BreachPhase.stack;
}

/// The white-out over a flashed room.
class RoomFlash {
  RoomFlash(this.room, this.t);

  final Box room;
  double t;
}

enum RaidKind { raid, docks }

/// What the door / stairs panel offers.
enum RaidPanel { door, stairs }

/// Scene 5, the raid: SWAT clears a three-storey building with Bravo team (Hale, Diaz,
/// Kim): stack on a door and breach with a flashbang, kick it, or open it quietly; take the
/// stairs between floors; free hostages; revive downed teammates. Scene 6, Ash Bay docks,
/// runs on the same engine: one yard of containers, and Dutch Kovač runs for the launch
/// once things go wrong. Port of the web game's `raidNew`, `squadStep`, `enemyStep`,
/// `dutchStep`, `raidUpdate` and `raidEnd`.
class RaidSim extends PlayerSim with Fireteams {
  RaidSim._(
    this.kind,
    this.floors,
    this.width,
    this.height, {
    required this.exit,
    this.stair,
    this.arrive,
    this.boat,
    this.squadNames = const [],
    this.corTop = 400,
    this.corBot = 500,
    super.difficulty,
    super.firearm,
    super.seed,
  }) : cam = FollowCam(0, 0) {
    final docks = kind == RaidKind.docks;
    for (final f in floors) {
      for (var k = 0; k < f.enemies.length; k++) {
        final s = f.enemies[k] as List;
        final mode = s[2] as String, boss = mode == 'boss', patrol = mode == 'patrol';
        final e = Suspect(
          _n(s[0]),
          _n(s[1]),
          boss ? 8 : 4,
          idx: k,
          mode: patrol ? SuspectMode.patrol : SuspectMode.guard,
          look: patrol ? math.pi / 2 : _n(s[3]),
          seed: k * 1.7 + f.i,
          wps: patrol ? [for (final w in s[3] as List) V2(_n(w[0]), _n(w[1]))] : null,
          boss: boss,
          name: boss ? (docks ? 'Dutch Kovač' : 'Rico Valdez') : null,
          dutch: docks && boss,
          anim: rng.next() * 3,
        );
        armCriminal(e, boss ? CrimGun.rifle : null);
        f.people.add(e);
      }
      const types = ['civ1', 'civ2', 'civ3', 'civ5'];
      for (var k = 0; k < f.civSpots.length; k++) {
        f.civs.add(RaidCiv(types[(f.i + k) % 4], f.civSpots[k].x, f.civSpots[k].y, anim: rng.next() * 3));
      }
    }
    if (docks) {
      final d = floors[0].people.firstWhere((e) => e.dutch);
      d
        ..hp = 6
        ..maxhp = 6
        ..bloodlust = math.min(d.bloodlust, 0.45);
    }
    player = Character('swat', Team.cop, docks ? 190 : 70, docks ? 1320 : 450, 100, anim: rng.next() * 3)
      ..isPlayer = true
      ..ang = docks ? 0 : math.pi / 2;
    for (var k = 0; k < squadNames.length; k++) {
      squad.add(
        SquadMate(squadNames[k], k, docks ? 150 + k * 30.0 : 40, docks ? 1360 : 420 + k * 22.0, anim: rng.next() * 3),
      );
    }
    floors[0].visited = true;
    toast(
      docks
          ? "Hale: Bravo on you. Kovač is at the trucks on the north quay. Don't let him reach the launch"
          : 'Hale: Bravo on you. Stack on any door and call the breach',
      3.2,
    );
  }

  /// The raid building from assets/maps/raid.json.
  factory RaidSim.raid(
    Map<String, dynamic> j, {
    Difficulty difficulty = Difficulty.mid,
    Firearm firearm = Firearm.pistol,
    int? seed,
  }) {
    final w = _n(j['width']), h = _n(j['height']);
    final st = j['stair'] as List;
    final stair = _box(st);
    return RaidSim._(
      RaidKind.raid,
      [
        for (var i = 0; i < (j['floors'] as List).length; i++)
          RaidFloor.fromJson(j['floors'][i] as Map<String, dynamic>, i, w, h),
      ],
      w,
      h,
      exit: V2(stair.x + 80, stair.y + 150),
      stair: stair,
      arrive: V2(_n(st[4]), _n(st[5])),
      squadNames: (j['squad'] as List).cast<String>(),
      corTop: _n(j['corTop']),
      corBot: _n(j['corBot']),
      difficulty: difficulty,
      firearm: firearm,
      seed: seed,
    );
  }

  /// Ash Bay docks from assets/maps/docks.json. The squad names come from the raid.
  factory RaidSim.docks(
    Map<String, dynamic> j, {
    List<String> squad = const ['Lt. Hale', 'Ofc. Diaz', 'Ofc. Kim'],
    Difficulty difficulty = Difficulty.mid,
    Firearm firearm = Firearm.pistol,
    int? seed,
  }) {
    final w = _n(j['width']), h = _n(j['height']);
    return RaidSim._(
      RaidKind.docks,
      [RaidFloor.fromJson(j['floor'] as Map<String, dynamic>, 0, w, h)],
      w,
      h,
      exit: V2(_n(j['exit'][0]), _n(j['exit'][1])),
      boat: V2(_n(j['boat'][0]), _n(j['boat'][1])),
      squadNames: squad,
      difficulty: difficulty,
      firearm: firearm,
      seed: seed,
    );
  }

  final RaidKind kind;
  bool get docks => kind == RaidKind.docks;
  final List<RaidFloor> floors;
  final double width, height, corTop, corBot;

  /// Where freed hostages walk to (the stairwell, or Gate 3).
  final V2 exit;

  /// The raid's stairwell and where you arrive on a new floor.
  final Box? stair;
  final V2? arrive;

  /// The docks' launch gangway: Kovač escapes if he reaches it.
  final V2? boat;

  final List<String> squadNames;
  final List<SquadMate> squad = [];
  final FollowCam cam;

  /// The floor you are on.
  int cur = 0;

  /// Stairs fade: seconds in, and the floor being moved to.
  double fade = 0;
  int? fadeTo;

  Breach? breach;
  final List<RoomFlash> flash = [];

  int rescued = 0, downs = 0, lost = 0;
  bool dutchGone = false;
  final Set<String> _roomClearSaid = {};

  /// The door / stairs panel to show, if any.
  RaidPanel? panel;

  /// Why the mission was lost: 'civ', 'dutch' or empty.
  String endReason = '';

  @override
  double get endDelay => 1.1;

  RaidFloor get floor => floors[cur];
  Iterable<Suspect> get allEnemies => floors.expand((f) => f.people);
  Iterable<RaidCiv> get allCivs => floors.expand((f) => f.civs);
  List<SquadMate> get activeSquad => [
    for (final s in squad)
      if (!s.downed && s.floor == cur) s,
  ];
  int get leftInBuilding => allEnemies.where((e) => !e.cuffed && !e.dead).length;

  /// An accomplice still holding fire looks like a civilian: the HUD counts them as one.
  bool hidden(Suspect e) => e.disguised && e.holdT > 0 && e.live;
  int get civTotal => allCivs.length + allEnemies.where(hidden).length;

  // ------------------------------------------------------------------ radio

  /// "Hold fire": the squad shoots only at a suspect who is aiming.
  bool holdFire = false;

  /// Floors where the squad already called for backup.
  final Set<int> _backupCalled = {};

  /// Where you came onto this floor: the squad falls back there.
  V2 get entryPoint => docks
      ? V2(190, 1320)
      : cur == 0
      ? V2(70, 450)
      : arrive!;

  @override
  String get radioPartner {
    final a = activeSquad;
    return a.isEmpty ? 'Dispatch' : a.first.short;
  }

  @override
  String statusReport() {
    final civs = allCivs.toList(),
        freed = civs.where((c) => c.state == CivState.flee || c.state == CivState.safe).length;
    final up = squad.where((m) => !m.downed && !m.dead).length;
    return '$leftInBuilding left $_place, $freed of ${civs.length} ${docks ? 'workers' : 'civilians'} out, $up of ${squad.length} of Bravo up.';
  }

  @override
  (String, String) hearRadio(Phrase p) {
    final team = activeSquad, who = radioPartner;
    if (team.isEmpty && p != Phrase.status && p != Phrase.officerDown) return (who, 'Nobody from Bravo on this floor.');
    switch (p) {
      case Phrase.backup:
        orderFollow();
        return (who, 'Coming to you.');
      case Phrase.cover:
        for (final m in team) {
          m
            ..order = SquadOrder.cover
            ..task = null
            ..holdAt = V2(m.x, m.y)
            ..watchAng = player.ang
            ..path = null;
        }
        return (who, 'Covering your sector.');
      case Phrase.hold:
        orderHold();
        return (who, 'Holding.');
      case Phrase.holdFire:
        holdFire = true;
        return (who, 'Holding fire unless they aim at us.');
      case Phrase.weaponsFree:
        holdFire = false;
        return (who, 'Weapons free.');
      case Phrase.moveUp:
        _holdTeamAt(_reach(player.x, player.y, player.ang, Radio.moveUp), player.ang);
        return (who, 'Moving up.');
      case Phrase.fallBack:
        final e = entryPoint;
        _holdTeamAt(e, angTo(player.x, player.y, e.x, e.y));
        return (who, 'Falling back.');
      case Phrase.breach:
        if (breach != null) return (who, 'Already breaching.');
        if (nearDoor() == null) return (who, 'No door by you.');
        startBreach();
        return (who, 'Breaching.');
      case Phrase.cuff:
        Suspect? best;
        var bd = Radio.cuffRange;
        for (final e in floor.people) {
          if (!e.surrendered || e.cuffed || e.dead) continue;
          final d = e.distTo(player);
          if (d < bd && !squad.any((m) => m.task?.who == e)) {
            bd = d;
            best = e;
          }
        }
        if (best == null) return (who, 'Nobody to cuff.');
        final e = best;
        team.sort((a, b) => a.distTo(e).compareTo(b.distTo(e)));
        final m = team.first
          ..task = SquadTask.cuff(e)
          ..path = path(team.first.x, team.first.y, e.x, e.y);
        return (m.short, 'On it.');
      case Phrase.officerDown:
        final down = [
          for (final m in squad)
            if (m.downed && !m.dead && m.floor == cur) m,
        ];
        final bandage = medic();
        if (down.isEmpty || team.isEmpty) return (who, bandage);
        final d = down.first;
        team.sort((a, b) => a.distTo(d).compareTo(b.distTo(d)));
        final m = team.first
          ..medicFor = d
          ..task = null
          ..path = null;
        return (m.short, 'Going to ${d.short}. $bandage');
      case Phrase.status:
      case Phrase.lockdown:
        return super.hearRadio(p);
    }
  }

  /// The furthest clear point up to [dist] from (x, y) along [ang] on this floor.
  V2 _reach(double x, double y, double ang, double dist) {
    final nav = floor.nav;
    for (var d = dist; d > 20; d -= 20) {
      final tx = x + dirX(ang) * d, ty = y + dirY(ang) * d;
      if (nav.lineClear(x, y, tx, ty)) return V2(tx, ty);
    }
    return V2(x, y);
  }

  /// The squad on this floor holds in a line across [ang] at [at].
  void _holdTeamAt(V2 at, double ang) {
    final rx = -dirY(ang), ry = dirX(ang);
    for (final m in activeSquad) {
      final k = m.slot - 1.0;
      final spot = V2(at.x + rx * k * 34, at.y + ry * k * 34);
      m
        ..order = SquadOrder.hold
        ..task = null
        ..medicFor = null
        ..holdAt = floor.nav.lineClear(at.x, at.y, spot.x, spot.y) ? spot : at
        ..path = null;
    }
  }

  Suspect? get dutch {
    for (final e in allEnemies) {
      if (e.dutch) return e;
    }
    return null;
  }

  // ------------------------------------------------------------------ world helpers

  void collide(Character ch) => collideBoxes(ch, floor.solids, 24, 24, width - 24, height - 24);
  bool sees(V2 a, V2 b) => coverClear(a, b, floor.vision);

  // ------------------------------------------------------------------ fireteams

  @override
  Iterable<(int, List<TeamMember>)> teamPools() => [
    for (var i = 0; i < floors.length; i++)
      (
        i,
        [
          for (final e in floors[i].people)
            if (!e.dutch) e,
        ],
      ),
  ];

  @override
  Iterable<Fireteam> get activeTeams => teams.where((t) => t.area == cur);

  /// The team fights you, or the nearest of Bravo once you are down.
  @override
  Character? teamFoe(Fireteam t) {
    if (!player.out) return player;
    final a = activeSquad.where((m) => !m.downed);
    return a.isEmpty ? null : a.first;
  }

  @override
  bool teamFighting(TeamMember e) {
    final s = e as Suspect;
    return s.live && s.alert && s.mode == SuspectMode.combat && s.stun <= 0 && !s.fleeing;
  }

  @override
  bool teamGone(TeamMember e) => e.out || e.dead || e.surrendered || (e as Suspect).cuffed;

  @override
  bool teamSees(TeamMember e, Character foe) => sees(e, foe);

  @override
  bool teamOpenLine(V2 e, V2 at) => !floor.vision.any((q) => segRect(e.x, e.y, at.x, at.y, q));

  @override
  bool teamFree(double x, double y) => floor.freeXY(x, y);

  @override
  List<V2> teamRoute(TeamMember e, V2 to) => path(e.x, e.y, to.x, to.y);

  /// The boss always leads their team.
  @override
  double teamRank(TeamMember e) => super.teamRank(e) + ((e as Suspect).boss ? 1000 : 0);

  // ------------------------------------------------------------------ smarter criminals

  /// Lays the tripwires: one or two doorways with someone behind them on each floor of the
  /// raid, and two narrow gaps between containers on the way to Kovač at the docks.
  @override
  void enableSmarts() {
    super.enableSmarts();
    // Mid and Hard: one hostage has a gun, scared or an accomplice
    final civs = allCivs.toList();
    if (difficulty != Difficulty.easy && civs.isNotEmpty) {
      rng.pick(civs).arm = rng.next() < 0.5 ? CivArm.scared : CivArm.accomplice;
    }
    for (final f in floors) {
      f.wires.clear();
      if (docks) {
        f.wires.addAll(_gapWires(f));
        continue;
      }
      final doors = [
        for (final d in f.doors)
          if (d.room != null && f.people.any((e) => !e.boss && f.roomAt(e.x, e.y) == d.room)) d,
      ];
      for (var i = doors.length - 1; i > 0; i--) {
        final j = (rng.next() * (i + 1)).floor(), t = doors[i];
        doors[i] = doors[j];
        doors[j] = t;
      }
      for (final d in doors.take(math.min(doors.length, rng.next() < 0.5 ? 1 : 2))) {
        final y = d.side < 0 ? d.y - 8 : d.y + d.h + 8;
        f.wires.add(Tripwire(V2(d.x + 2, y), V2(d.x + d.w - 2, y)));
      }
    }
  }

  /// Narrow gaps (under 170 px across) on the way from Gate 3 to Kovač: up to two, 450 px
  /// or more apart and clear of where you start.
  List<Tripwire> _gapWires(RaidFloor f) {
    final boss = f.people.where((e) => e.boss).firstOrNull;
    if (boss == null) return const [];
    final route = path(player.x, player.y, boss.x, boss.y);
    bool solid(double x, double y) =>
        x < 0 || y < 0 || x > width || y > height || f.solids.any((s) => pointInRect(x, y, s));
    double reach(double x, double y, double a) {
      for (var k = 0.0; k <= 110; k += 5) {
        if (solid(x + dirX(a) * k, y + dirY(a) * k)) return k;
      }
      return -1;
    }

    final found = <(V2, Tripwire)>[];
    var from = V2(player.x, player.y);
    for (final to in route) {
      final a = angTo(from.x, from.y, to.x, to.y), len = from.distTo(to);
      for (var s = 0.0; s < len; s += 30) {
        final x = from.x + dirX(a) * s, y = from.y + dirY(a) * s, at = V2(x, y);
        if (at.distTo(player) < 350 || at.distTo(boss) < 250 || found.any((g) => g.$1.distTo(at) < 450)) continue;
        final l1 = reach(x, y, a + math.pi / 2), l2 = reach(x, y, a - math.pi / 2);
        if (l1 < 0 || l2 < 0 || l1 + l2 > 170) continue;
        final p1 = V2(x + dirX(a + math.pi / 2) * (l1 - 2), y + dirY(a + math.pi / 2) * (l1 - 2));
        final p2 = V2(x + dirX(a - math.pi / 2) * (l2 - 2), y + dirY(a - math.pi / 2) * (l2 - 2));
        found.add((at, Tripwire(p1, p2)));
      }
      from = to;
    }
    found.shuffle(math.Random((rng.next() * 1e6).floor()));
    return [for (final g in found.take(2)) g.$2];
  }

  /// You (facing it, close) or Bravo (close, any way) spot a wire; crossing one unseen, or
  /// sprinting over a seen one, rattles the cans and the whole floor comes.
  void _stepWires(RaidFloor f) {
    final p = player;
    for (final w in f.wires) {
      if (w.tripped) continue;
      if (!w.seen && !p.out) {
        final c = segClosest(p.x, p.y, w.a.x, w.a.y, w.b.x, w.b.y);
        final n = V2(w.a.x + (w.b.x - w.a.x) * c.t, w.a.y + (w.b.y - w.a.y) * c.t);
        if (c.d < Smarts.wireSee &&
            wrapAng(angTo(p.x, p.y, n.x, n.y) - p.ang).abs() < Smarts.wireFace &&
            teamOpenLine(p, n)) {
          w.seen = true;
        }
      }
      for (final m in activeSquad) {
        if (w.called) break;
        final c = segClosest(m.x, m.y, w.a.x, w.a.y, w.b.x, w.b.y);
        final n = V2(w.a.x + (w.b.x - w.a.x) * c.t, w.a.y + (w.b.y - w.a.y) * c.t);
        if (c.d < Smarts.wireSquad && teamOpenLine(m, n)) {
          w
            ..seen = true
            ..called = true;
          radio('${m.short}: Tripwire ${docks ? 'across the gap' : 'in the doorway'}! Step over it, slow', 1.8);
        }
      }
      for (final c in [p, ...activeSquad]) {
        if (c.out || segDist(c.x, c.y, w.a.x, w.a.y, w.b.x, w.b.y) >= Smarts.wireCross) continue;
        if (!w.seen || (c.isPlayer && c.sprinting)) {
          _trip(f, w);
          break;
        }
      }
    }
  }

  void _trip(RaidFloor f, Tripwire w) {
    w.tripped = true;
    final m = w.mid;
    sfx(Sfx.alarm);
    spark(m.x, m.y, color: 0xFFC9C4B5, n: 6);
    radio('Cans rattling: a tripwire! The whole ${docks ? 'yard' : 'floor'} heard that', 2);
    for (final e in f.people) {
      if (!e.live) continue;
      e
        ..alert = true
        ..mode = SuspectMode.combat
        ..lastKnown = m
        ..intelT = time
        ..path = null;
    }
  }

  /// Where a suspect stands to push furniture against [d]: just inside the room.
  V2 _barSpot(RaidDoor d) => V2(d.cx, d.side < 0 ? d.y - Smarts.barInside : d.y + d.h + Smarts.barInside);

  /// Once a floor is alerted, one suspect behind a closed door barricades it.
  void _planBarricade(RaidFloor f) {
    if (f.barDone || docks || !f.people.any((e) => e.live && e.alert)) return;
    Suspect? who;
    RaidDoor? door;
    var bd = 1e9;
    for (final d in f.doors) {
      if (d.open || d.room == null) continue;
      for (final e in f.people) {
        if (!e.live || e.boss || e.stun > 0 || e.upstairs || e.hostage != null || f.roomAt(e.x, e.y) != d.room) {
          continue;
        }
        final dist = e.distTo(_barSpot(d));
        if (dist < bd) {
          bd = dist;
          who = e;
          door = d;
        }
      }
    }
    if (who == null) return;
    f.barDone = true;
    who
      ..barring = door
      ..barT = 0
      ..tactic = null
      ..path = null;
  }

  /// A suspect pushing furniture against their door. Stops if they see one of you first or
  /// the door opens.
  bool _barricade(Suspect e, Character? tgt, double dt) {
    final d = e.barring;
    if (d == null) return false;
    if (tgt != null || d.open) {
      e
        ..barring = null
        ..barT = 0
        ..path = null;
      return false;
    }
    final at = _barSpot(d);
    if (e.distTo(at) > 12) {
      e.path ??= path(e.x, e.y, at.x, at.y);
      if (!walk(e, 110, dt)) {
        e
          ..aiming = false
          ..look = e.ang;
        return true;
      }
    }
    e
      ..moving = false
      ..aiming = false
      ..ang = angTo(e.x, e.y, d.cx, d.y + d.h / 2)
      ..look = e.ang
      ..barT += dt;
    if (e.barT >= Smarts.barTime) {
      d.bars = Smarts.bars;
      e
        ..barring = null
        ..barT = 0
        ..path = null
        ..say('Door is blocked!');
    }
    return true;
  }

  /// Suspects who reached the stairs this step.
  final List<Suspect> _climbers = [];

  /// A team breaking or down to half on a lower floor runs for the stairs (not the boss).
  @override
  bool teamRunsOff(Fireteam t) {
    if (!smart || docks || t.area + 1 >= floors.length) return false;
    final f = floors[t.area];
    Suspect? first;
    for (final m in t.members) {
      final s = m as Suspect;
      if (!s.live || s.cuffed || s.boss || s.hostage != null || !f.people.contains(s)) continue;
      if (path(s.x, s.y, exit.x, exit.y).isEmpty) continue; // shut in behind a closed door
      s
        ..upstairs = true
        ..tactic = null
        ..barring = null
        ..path = null;
      first ??= s;
    }
    first?.say(rng.pick(const ['Upstairs, go!', 'Get to the stairs!']));
    return first != null;
  }

  bool _runUpstairs(Suspect e, double dt) {
    if (!e.upstairs) return false;
    if (e.distTo(exit) < 40) {
      if (!_climbers.contains(e)) _climbers.add(e);
      return true;
    }
    if (e.path == null || e.path!.isEmpty) {
      e.path = path(e.x, e.y, exit.x, exit.y);
      if (e.path!.isEmpty) {
        // no way out (a closed door): stay and fight here
        e.upstairs = false;
        return false;
      }
    }
    e.aiming = false;
    walk(e, 150, dt);
    e.look = e.ang;
    return true;
  }

  /// Moves this step's climbers to the floor above: they wait in the corridor near the
  /// stairs, watching where you will come up.
  void _climb(RaidFloor f) {
    if (_climbers.isEmpty) return;
    final up = floors[f.i + 1], a = arrive!;
    for (final c in _climbers) {
      f.people.remove(c);
      c.crew?.members.remove(c);
      c.crew = null;
      var x = a.x, y = a.y;
      for (var k = 0; k < 10; k++) {
        final tx = a.x - rand(90, 260), ty = rand(corTop + 20, corBot - 20);
        if (up.freeXY(tx, ty)) {
          x = tx;
          y = ty;
          break;
        }
      }
      c
        ..x = x
        ..y = y
        ..upstairs = false
        ..path = null
        ..tactic = null
        ..alert = true
        ..mode = SuspectMode.combat
        ..lastKnown = V2(a.x, a.y)
        ..intelT = time;
      up
        ..people.add(c)
        ..alerted = true;
    }
    radio('Hale: ${_climbers.length == 1 ? 'One of them' : '${_climbers.length} of them'} ran upstairs.', 1.6);
    _climbers.clear();
  }

  // ------------------------------------------------------------------ unpredictable civilians

  /// Freeing a hostage: an armed one draws, some bolt, some freeze, the rest walk out.
  void _freeCiv(RaidCiv c) {
    if (smart && c.arm != CivArm.none) {
      _draw(c);
      return;
    }
    if (smart && rng.next() < Smarts.panicChance[difficulty.index]) {
      _panic(c, player);
      radio(docks ? 'The worker panicked and ran!' : 'The civilian panicked and ran!', 1.6);
      return;
    }
    if (smart && rng.next() < Smarts.freezeChance) {
      c
        ..state = CivState.frozen
        ..say(rng.pick(const ["I can't move!", "I can't... I can't!", 'Please, no...']));
      radio("Hale: They're frozen. Shout at them to get them moving", 1.8);
      return;
    }
    _sendOut(c);
    radio(
      docks ? 'Worker freed. Head for Gate 3, you are safe!' : 'Civilian freed. Head down the stairs, you are safe!',
      1.8,
    );
    sfx(Sfx.ping);
  }

  void _sendOut(RaidCiv c) => c
    ..state = CivState.flee
    ..moving = false
    ..path = path(c.x, c.y, exit.x, exit.y);

  void _panic(RaidCiv c, V2 from) {
    c
      ..state = CivState.panic
      ..panicT = Smarts.panicTime
      ..calmT = Smarts.calmTime
      ..panicA = angTo(from.x, from.y, c.x, c.y) + rand(-0.6, 0.6)
      ..path = _panicRoute(c)
      ..say(rng.pick(const ['Aaah!', 'No no no!', 'Help!']));
  }

  /// Where a panicking hostage runs: away from the noise, as far as 3 s takes them, to
  /// open floor (so you can always reach them again). Turns aside if that way is blocked.
  List<V2> _panicRoute(RaidCiv c) {
    final f = floor, reach = Smarts.panicSpeed * Smarts.panicTime;
    for (final turn in const [0.0, 0.7, -0.7, 1.4, -1.4, 2.2, -2.2]) {
      final a = c.panicA + turn;
      for (final k in const [1.0, 0.7, 0.45, 0.25]) {
        final tx = c.x + dirX(a) * reach * k, ty = c.y + dirY(a) * reach * k;
        if (!f.freeXY(tx, ty)) continue;
        final route = path(c.x, c.y, tx, ty);
        if (route.isNotEmpty) return route;
      }
    }
    return const [];
  }

  /// Running blind away from the noise; they get down again where they stop.
  void _panicStep(RaidCiv c, double dt) {
    c.anim += dt;
    final route = c.path;
    if (route != null && route.isNotEmpty) {
      final w = route.first;
      c.ang = angTo(c.x, c.y, w.x, w.y);
      walk(c, Smarts.panicSpeed, dt);
      c.moving = true;
    } else {
      c.moving = false;
    }
    c.panicT -= dt;
    if (c.panicT <= 0) {
      c
        ..state = CivState.kneel
        ..moving = false
        ..calmT = Smarts.calmTime;
    }
  }

  /// A gun going off near kneeling hostages may send one running.
  @override
  void onGunshot(Character ch) {
    if (!smart) return;
    for (final c in floor.civs) {
      if (c.state != CivState.kneel || c.calmT > 0 || c.distTo(ch) > Smarts.panicRange) continue;
      c.calmT = Smarts.calmTime;
      if (rng.next() < Smarts.panicChance[difficulty.index]) _panic(c, ch);
    }
  }

  /// A shout: panicking civilians get down, frozen ones get moving, a scared one with a
  /// gun drops it and goes.
  @override
  void shoutCivilians() {
    if (!smart) return;
    final p = player;
    for (final c in floor.civs) {
      if (c.distTo(p) > Shout.range || !sees(p, c)) continue;
      switch (c.state) {
        case CivState.panic:
          c
            ..state = CivState.kneel
            ..moving = false
            ..say('Okay! Okay!');
        case CivState.frozen:
          _sendOut(c);
          c.say('Going! Going!');
        case CivState.armed:
          _disarm(c);
        default:
          break;
      }
    }
  }

  /// A scared civilian lets the gun fall and heads out.
  void _disarm(RaidCiv c) {
    c
      ..arm = CivArm.none
      ..say("Okay! I'm putting it down!");
    _sendOut(c);
    radio('Hale: They dropped it. Civilian heading out', 1.6);
  }

  /// Hostages who drew a gun this step as accomplices: they become suspects after the loop.
  final List<RaidCiv> _drawn = [];

  /// A hostage with a gun draws it. Scared or accomplice, they say the same thing.
  void _draw(RaidCiv c) {
    final line = rng.pick(const ['Stay back!', "Don't come near me!", 'Stay away!']);
    radio(docks ? 'Hale: That worker has a gun! Careful.' : 'Hale: Civilian with a gun! Careful.', 2);
    c.say(line);
    if (c.arm == CivArm.scared) {
      c.state = CivState.armed;
      return;
    }
    _drawn.add(c);
  }

  /// Turns this step's accomplices into suspects who keep the hostage's look.
  void _unmaskNow(RaidFloor f) {
    for (final c in _drawn) {
      final e =
          Suspect(
              c.x,
              c.y,
              4,
              idx: f.people.length,
              mode: SuspectMode.combat,
              look: angTo(c.x, c.y, player.x, player.y),
              seed: rng.next() * 3,
              anim: c.anim,
            )
            ..disguised = true
            ..holdT = Smarts.unmaskTime
            ..alert = true
            ..lastKnown = V2(player.x, player.y)
            ..intelT = time
            ..bark = c.bark
            ..barkT = c.barkT;
      armCriminal(e, CrimGun.pistol);
      e.type = c.type; // still dressed as the hostage
      // hostage spots can sit against a wall or container: step clear of it to fight
      for (var i = 0; i < 4; i++) {
        collide(e);
      }
      f.civs.remove(c);
      f.people.add(e);
    }
    _drawn.clear();
  }

  /// An accomplice with their gun on you, not firing yet. False once they start.
  bool _holdOnYou(Suspect e, double dt) {
    final p = player;
    final d = e.distTo(p);
    // charging them once they have backed off makes them fire
    final charged = d < Smarts.unmaskNear && e.holdT < Smarts.unmaskTime - Smarts.unmaskGrace;
    if (!e.live || e.stun > 0 || p.out || charged) {
      e.holdT = 0;
      return false;
    }
    final a = angTo(e.x, e.y, p.x, p.y);
    e
      ..holdT -= dt
      ..moving = d < Smarts.backOff
      ..aiming = true
      ..ang = a
      ..look = a
      ..aimT = 0.2;
    if (e.moving) {
      // "Stay back!": backs away with the gun on you
      e
        ..x -= dirX(a) * Smarts.backPace * dt
        ..y -= dirY(a) * Smarts.backPace * dt;
      collide(e);
    }
    return e.holdT > 0;
  }

  /// A shout at an accomplice holding fire: they open up at once. True if they were one.
  bool _unmask(Suspect e) {
    if (!hidden(e)) return false;
    e
      ..holdT = 0
      ..aimT = 0.15
      ..say('Too late, cop!');
    return true;
  }

  /// A scared civilian with a gun: pointing it, shaking, at the nearest suspect.
  void _scaredStep(RaidCiv c, double dt) {
    Suspect? near;
    var nd = 1e9;
    for (final e in floor.people) {
      if (!e.live || e.cuffed) continue;
      final d = e.distTo(c);
      if (d < nd) {
        nd = d;
        near = e;
      }
    }
    final at = near ?? player;
    c
      ..moving = false
      ..anim = c.anim + dt
      ..ang = angTo(c.x, c.y, at.x, at.y) + math.sin(time * 23 + c.x) * 0.12;
  }

  @override
  Character? hostageNear(TeamMember e) {
    RaidCiv? best;
    var bd = Smarts.grabReach;
    for (final c in floor.civs) {
      if (c.state != CivState.kneel) continue;
      final d = c.distTo(e);
      if (d < bd && !floor.people.any((o) => o.hostage == c)) {
        bd = d;
        best = c;
      }
    }
    return best;
  }

  @override
  void onGrab(TeamMember e, Character h) {
    (h as RaidCiv)
      ..state = CivState.held
      ..path = null;
    radio('Hale: He has a hostage! Shout at him, or wait for a clean shot', 2);
  }

  @override
  void onLetGo(TeamMember e, Character h) {
    final c = h as RaidCiv;
    if (c.dead) return;
    c
      ..state = CivState.flee
      ..moving = false
      ..path = path(c.x, c.y, exit.x, exit.y);
    radio('The hostage broke free!', 1.4);
  }

  @override
  void teamCollide(Character c) => collide(c);

  @override
  void shieldFire(TeamMember e, double a, double dt) {
    final s = e as Suspect;
    s
      ..aimT -= dt
      ..shotT -= dt;
    if (s.aimT <= 0 && s.shots > 0 && s.shotT <= 0) {
      crimFire(s, a);
      s
        ..shots -= 1
        ..shotT = s.gun!.cycle;
    }
    if (s.shots <= 0 && s.shotT <= 0) {
      s
        ..shots = crimBurst(s)
        ..aimT = crimPause(s);
    }
  }

  @override
  Iterable<Character> get suppressible => [player, ...activeSquad, ...floor.people];

  @override
  Iterable<Character> get criminals => [for (final f in floors) ...f.people];

  @override
  String crewLine(Faction f) => f.holds(docks ? 'the docks' : 'the building');
  bool shotClear(V2 a, V2 b) => coverClear(a, b, floor.solids);

  /// Furniture, and the docks' shipping containers.
  @override
  Iterable<Box> get coverBoxes => [...floor.furn.where((f) => f.cover), ...floor.walls.where((w) => w.color != null)];
  List<V2> path(double sx, double sy, double tx, double ty) =>
      floor.nav.findPath(sx, sy, tx, ty, reach: 6, maxIter: 6000);
  bool walk(Character ch, double speed, double dt) => followPath(ch, speed, dt, collide);
  void radio(String text, [double t = 1.8]) => toast(text, t);

  double aimLead(double base) {
    final p = player;
    if (p.aiming && p.weapon == Weapon.gun && firearm.scope) return 330;
    return p.aiming ? base : 40;
  }

  String get _place => docks ? 'on the docks' : 'in the building';
  String get _secure => docks ? 'Docks secure!' : 'Building secure!';

  // ------------------------------------------------------------------ orders

  /// Everyone up follows you (F).
  void orderFollow() {
    for (final s in squad) {
      if (s.downed) continue;
      s
        ..order = SquadOrder.follow
        ..task = null
        ..path = null;
    }
    radio('Hale: On you.');
    sfx(Sfx.ping);
  }

  /// Everyone on this floor holds where they stand (H).
  void orderHold() {
    for (final s in squad) {
      if (s.downed || s.floor != cur) continue;
      s
        ..order = SquadOrder.hold
        ..task = null
        ..holdAt = V2(s.x, s.y)
        ..path = null;
    }
    radio('Hale: Holding here.');
    sfx(Sfx.ping);
  }

  /// The closed door within 70 px of you.
  RaidDoor? nearDoor() {
    final p = player;
    RaidDoor? best;
    var bd = 70.0;
    for (final d in floor.doors) {
      if (d.open) continue;
      final dx = p.x - d.cx, dy = p.y - (d.y + d.h / 2), dd = math.sqrt(dx * dx + dy * dy);
      if (dd < bd) {
        bd = dd;
        best = d;
      }
    }
    return best;
  }

  bool inStairs() {
    final s = stair, p = player;
    return s != null && p.x > s.x && p.x < s.right && p.y > s.y && p.y < s.bottom;
  }

  void openDoor(RaidDoor d, {bool kick = false}) {
    final f = floor;
    d
      ..open = true
      ..bars = 0;
    f.refresh();
    for (final e in f.people) {
      e.path = null;
    }
    for (final s in squad) {
      s.path = null;
    }
    if (kick) {
      sfx(Sfx.crash);
      spark(d.cx, d.y + 10, color: 0xFFC9A26A, n: 10);
      for (final e in f.people) {
        if (e.live && d.room != null && f.roomAt(e.x, e.y) == d.room) {
          e
            ..alert = true
            ..mode = SuspectMode.combat
            ..lastKnown = V2(d.cx, d.y + d.h / 2);
          final dx = e.x - d.cx, dy = e.y - d.y;
          if (math.sqrt(dx * dx + dy * dy) < 110) e.stun = 1;
        }
      }
    } else {
      sfx(Sfx.ping);
    }
  }

  /// Kick the nearest door in (K): loud, startles the room.
  void kickDoor() {
    final d = nearDoor();
    if (d == null) return;
    if (d.barred) {
      _kickBars(d);
      return;
    }
    openDoor(d, kick: true);
    loudNoise();
  }

  /// Open the nearest door quietly (E).
  void openQuiet() {
    final d = nearDoor();
    if (d == null) return;
    if (d.barred) {
      radio("Hale: It's barricaded. Breach it with us, or kick it in", 1.8);
      sfx(Sfx.ping);
      return;
    }
    openDoor(d);
  }

  /// A kick at a barricaded door: loud, and it gives a little each time.
  void _kickBars(RaidDoor d) {
    d.bars--;
    sfx(Sfx.crash);
    spark(d.cx, d.y + d.h / 2, color: 0xFFC9A26A, n: 8);
    loudNoise();
    if (d.bars > 0) {
      radio('Barricaded. It is giving (${d.bars} more)', 1.2);
    } else {
      openDoor(d, kick: true);
    }
  }

  bool _coordReady(Suspect e) {
    final h = e.holdSpot;
    if (!coord || h == null) return false;
    final dx = e.x - h.x, dy = e.y - h.y;
    return math.sqrt(dx * dx + dy * dy) < 14;
  }

  void _flashRoom(RaidDoor d) {
    final f = floor, r = d.room;
    if (r == null) return;
    flash.add(RoomFlash(r, 0.6));
    sfx(Sfx.crash);
    sfx(Sfx.zap);
    for (final e in f.people) {
      if (!e.live || f.roomAt(e.x, e.y) != r) continue;
      e
        ..tactic = null
        ..alert = true
        ..mode = SuspectMode.combat
        ..lastKnown = V2(d.cx, d.y);
      // Hard: someone already covering the door may have looked away from the bang
      if (_coordReady(e) && rng.next() < 0.45) {
        e
          ..stun = 0.6
          ..flashed = false
          ..aimT = 0.3;
      } else {
        e
          ..stun = difficulty.flash
          ..flashed = true;
      }
    }
  }

  /// Breach the nearest door (B): the team stacks up, then flashbangs the room and goes in.
  void startBreach() {
    final d = nearDoor();
    if (d == null) return;
    final team = activeSquad;
    if (team.isEmpty && d.barred) {
      _kickBars(d);
      return;
    }
    if (team.isEmpty) {
      openDoor(d, kick: true);
      _flashRoom(d);
      radio('No team with you, so you flashed it yourself');
      return;
    }
    final cy = d.side < 0 ? corTop + 26 : corBot - 26;
    final spots = [V2(d.cx - 56, cy), V2(d.cx + 56, cy), V2(d.cx - 96, cy)];
    breach = Breach(d);
    for (var k = 0; k < team.length; k++) {
      final s = team[k];
      s
        ..task = SquadTask.stack(spots[k])
        ..path = path(s.x, s.y, spots[k].x, spots[k].y);
    }
    radio('Hale: Stacking up. Flashbang ready', 2);
  }

  void _breachUpdate(double dt) {
    final b = breach;
    if (b == null) return;
    b.t += dt;
    final team = [
      for (final s in activeSquad)
        if (s.task != null && (s.task!.kind == TaskKind.stack || s.task!.kind == TaskKind.entry)) s,
    ];
    if (b.phase == BreachPhase.stack) {
      final ready = team.every((s) => s.distTo(s.task!.at!) < 20);
      if (ready || b.t > 5) {
        b.phase = BreachPhase.go;
        openDoor(b.door);
        _flashRoom(b.door);
        radio('Hale: Flashbang out! Go, go!', 1.6);
        final r = b.door.room;
        final pts = r == null
            ? <V2>[]
            : [
                V2(r.x + r.w * 0.25, r.y + r.h * 0.5),
                V2(r.x + r.w * 0.75, r.y + r.h * 0.5),
                V2(r.x + r.w * 0.5, r.y + r.h * (b.door.side < 0 ? 0.3 : 0.7)),
              ];
        final door = V2(b.door.cx, b.door.y);
        team.sort((a, c) => a.distTo(door).compareTo(c.distTo(door)));
        for (var k = 0; k < team.length; k++) {
          final s = team[k];
          if (pts.isEmpty) {
            s.task = null;
            continue;
          }
          final at = pts[k % pts.length];
          s
            ..task = SquadTask.entry(at, 1.8, k * 0.45)
            ..path = path(s.x, s.y, at.x, at.y);
        }
      }
    } else if (team.isEmpty || b.t > 12) {
      breach = null;
    }
  }

  /// Takes the stairs ([dir] +1 up, -1 down) with a short fade.
  void changeFloor(int dir) {
    final to = cur + dir;
    if (to < 0 || to >= floors.length || fadeTo != null) return;
    fadeTo = to;
    fade = 0;
    sfx(Sfx.swish);
  }

  void _arriveFloor(int to) {
    final from = cur;
    cur = to;
    final f = floor, p = player, a = arrive!;
    p
      ..x = a.x
      ..y = a.y
      ..ang = math.pi;
    bullets.clear();
    breach = null;
    var k = 0;
    for (final s in squad) {
      if (s.floor != from || s.order != SquadOrder.follow || s.downed) continue;
      s
        ..floor = to
        ..x = a.x + const [-30.0, 30.0, 0.0][k % 3]
        ..y = a.y - 40 - (k > 1 ? 40 : 0)
        ..path = null
        ..task = null;
      k++;
    }
    if (f.alerted && !f.visited) {
      for (final e in f.people) {
        if (e.live) {
          e
            ..alert = true
            ..mode = SuspectMode.combat;
        }
      }
    }
    f.visited = true;
    radio('${f.name}${k > 0 ? '. Bravo with you' : '. You are alone up here'}', 1.8);
  }

  /// Squad mates who already handed you a magazine, by name and floor.
  final Set<String> _magsGiven = {};

  /// Stand by a squad mate for a second and they hand you a magazine, once each per floor.
  void _squadResupply(double dt) {
    final p = player;
    SquadMate? giver;
    if (ammo.reserve < ammo.maxReserve) {
      for (final m in squad) {
        if (!m.out && !m.downed && m.distTo(p) < 56 && !_magsGiven.contains('${m.name}@$cur')) {
          giver = m;
          break;
        }
      }
    }
    if (!standToResupply(giver != null, dt)) return;
    _magsGiven.add('${giver!.name}@$cur');
    ammo.addMag();
    radio('${giver.name}: Here, take a mag', 1.6);
    sfx(Sfx.ping);
  }

  /// A gunshot: wakes the floor above and everyone within earshot.
  void loudNoise() {
    if (cur + 1 < floors.length) floors[cur + 1].alerted = true;
    _alertFloor(player.x, player.y, math.max(640, difficulty.hear));
  }

  void _alertFloor(double x, double y, double r) {
    for (final e in floor.people) {
      if (!e.live) continue;
      final dx = e.x - x, dy = e.y - y;
      if (math.sqrt(dx * dx + dy * dy) < r) {
        e
          ..alert = true
          ..mode = SuspectMode.combat;
        e.lastKnown ??= V2(x, y);
      }
    }
  }

  // ------------------------------------------------------------------ squad AI

  void _squadStep(SquadMate s, double dt) {
    final f = floor, p = player;
    s.tickTimers(dt);
    if (s.floor != cur) return;
    if (s.downed) {
      s
        ..moving = false
        ..aiming = false;
      if (s.dead) return;
      s.bleed -= dt;
      if (s.bleed <= 0) {
        s.dead = true;
        lost++;
        radio('Hale: We lost ${s.short}.', 2.4);
        return;
      }
      if (p.distTo(s) < 40 && !p.out) {
        s.reviveT += dt;
        if (s.reviveT > 1.6) {
          s
            ..downed = false
            ..hp = 50
            ..reviveT = 0;
          radio("${s.name}: I'm up. Thanks.");
          sfx(Sfx.arrest);
        }
      } else if (!squad.any((m) => m.medicFor == s)) {
        s.reviveT = math.max(0, s.reviveT - dt);
      }
      return;
    }
    // "Officer down": go and pick up a downed teammate
    final hurt = s.medicFor;
    if (hurt != null) {
      if (!hurt.downed || hurt.dead || hurt.floor != cur) {
        s.medicFor = null;
      } else if (s.distTo(hurt) > 36) {
        s.repathT -= dt;
        if (s.path == null || s.path!.isEmpty || s.repathT <= 0) {
          s
            ..path = path(s.x, s.y, hurt.x, hurt.y)
            ..repathT = 0.5;
        }
        walk(s, 170, dt);
        s.aiming = false;
        return;
      } else {
        s
          ..moving = false
          ..aiming = false;
        if (hurt.reviveT == 0) radioIn(s.short, Phrase.cover, 'Reviving ${hurt.short}.');
        hurt.reviveT += dt;
        if (hurt.reviveT > 1.6) {
          hurt
            ..downed = false
            ..hp = 50
            ..reviveT = 0;
          s.medicFor = null;
          radio("${hurt.name}: I'm up. Thanks, ${s.short}.");
          sfx(Sfx.arrest);
        }
        return;
      }
    }
    // two or more of them hurt: they call for backup, once a floor
    if (!_backupCalled.contains(cur) &&
        activeSquad.length + squad.where((m) => m.downed && m.floor == cur).length > 1) {
      final hit = squad.where((m) => m.floor == cur && !m.dead && (m.downed || m.hp < 50)).length;
      if (hit >= 2) {
        _backupCalled.add(cur);
        radioIn(s.short, Phrase.backup, "We're taking hits.", true);
      }
    }
    // engage the nearest armed suspect in sight
    Suspect? tgt;
    final covering = s.order == SquadOrder.cover;
    var td = covering ? 700.0 : 560.0;
    for (final e in f.people) {
      // no shots at anyone holding a hostage in front of them
      if (!e.live || e.stun > 0 || e.hostage != null || hidden(e)) continue;
      if (covering && wrapAng(angTo(s.x, s.y, e.x, e.y) - s.watchAng).abs() > 0.8) continue;
      final d = e.distTo(s);
      if (d < td && sees(s, e)) {
        td = d;
        tgt = e;
      }
    }
    if (tgt != null) {
      s
        ..aiming = true
        ..ang = angTo(s.x, s.y, tgt.x, tgt.y);
      // "Hold fire": only at a suspect who is aiming
      if (shotClear(s, tgt) && (!holdFire || tgt.aiming)) {
        s
          ..aimT -= dt
          ..shotT -= dt;
        if (s.aimT <= 0 && s.shots > 0 && s.shotT <= 0) {
          fire(s, s.ang, 0.07, 1);
          s
            ..shots -= 1
            ..shotT = 0.16;
        }
        if (s.shots <= 0 && s.shotT <= 0) {
          s
            ..shots = 3
            ..aimT = rand(0.5, 0.9);
        }
        if (s.task?.kind != TaskKind.entry) {
          // the suspect has their head down: close in while the others keep them there
          if (pinned(tgt) && s.distTo(tgt) > Suppress.moveUpTo) {
            moveToward(s, tgt.x, tgt.y, 110, dt, collide);
          } else {
            s.moving = false;
          }
          return;
        }
      }
    } else {
      s
        ..aiming = false
        ..aimT = math.max(s.aimT, 0.35);
    }
    // cuff suspects who have given up nearby, or the one you sent them to ("Cuff them")
    final sent = s.task?.kind == TaskKind.cuff ? s.task!.who : null;
    Suspect? sur = sent != null && sent.surrendered && !sent.cuffed && !sent.dead ? sent : null;
    for (final e in sur == null ? f.people : const <Suspect>[]) {
      if (!e.surrendered || e.cuffed || e.dead || e.distTo(s) >= 520) continue;
      if (!(sees(s, e) || f.roomAt(e.x, e.y) == f.roomAt(s.x, s.y))) continue;
      if (squad.any((o) => o != s && o.task?.who == e)) continue;
      if (f.people.any((o) => o != e && o.live && o.alert && sees(o, s))) continue;
      sur = e;
      break;
    }
    final task = s.task;
    if (sur != null && tgt == null && (task == null || task.kind == TaskKind.cuff) && breach == null) {
      if (task == null || task.kind != TaskKind.cuff || task.who != sur) {
        s
          ..task = SquadTask.cuff(sur)
          ..path = path(s.x, s.y, sur.x, sur.y);
      }
      if (sur.distTo(s) < 34) {
        s
          ..moving = false
          ..cuffT += dt;
        if (s.cuffT > 0.8) {
          cuffSuspect(sur, s.name);
          s
            ..task = null
            ..cuffT = 0;
        }
        return;
      }
      walk(s, 150, dt);
      return;
    }
    if (s.task?.kind == TaskKind.cuff) s.task = null;
    // breach tasks
    final t = s.task;
    if (t != null && (t.kind == TaskKind.stack || t.kind == TaskKind.entry)) {
      if (t.delay > 0) {
        t.delay -= dt;
        s.moving = false;
        return;
      }
      if (walk(s, t.kind == TaskKind.entry ? 170 : 150, dt)) {
        s.moving = false;
        if (t.kind == TaskKind.stack) {
          final b = breach;
          s.ang = angTo(s.x, s.y, b != null ? b.door.cx : s.x, b != null ? b.door.y : s.y);
        } else {
          t.hold -= dt;
          s.ang += 1.6 * dt;
          if (t.hold <= 0) s.task = null;
        }
      }
      return;
    }
    // follow in a loose wedge behind you, or hold position
    double tx, ty;
    final hold = s.holdAt;
    if ((s.order == SquadOrder.hold || s.order == SquadOrder.cover) && hold != null) {
      tx = hold.x;
      ty = hold.y;
    } else {
      const backs = [(-34.0, 58.0), (34.0, 58.0), (0.0, 100.0)];
      final (bx, by) = backs[s.slot];
      final fx = dirX(p.ang), fy = dirY(p.ang), rx = -fy, ry = fx;
      tx = p.x - fx * by + rx * bx;
      ty = p.y - fy * by + ry * bx;
      if (!f.nav.lineClear(p.x, p.y, tx, ty)) {
        final back2 = 44 + 40.0 * s.slot;
        tx = p.x - fx * back2;
        ty = p.y - fy * back2;
        if (!f.nav.lineClear(p.x, p.y, tx, ty)) {
          tx = p.x;
          ty = p.y;
        }
      }
    }
    final dx = tx - s.x, dy = ty - s.y, d = math.sqrt(dx * dx + dy * dy);
    if (d > 30) {
      s.repathT -= dt;
      if (s.path == null || s.path!.isEmpty || s.repathT <= 0) {
        s
          ..path = path(s.x, s.y, tx, ty)
          ..repathT = 0.45;
      }
      walk(s, d > 70 ? 190 : 150, dt);
    } else {
      s.moving = false;
      final face = s.order == SquadOrder.cover ? s.watchAng : p.ang;
      if (tgt == null) s.ang += clampTo(wrapAng(face - s.ang), -3 * dt, 3 * dt);
    }
  }

  /// [by] cuffs [e] and radios how many are left.
  void cuffSuspect(Suspect e, String by) {
    if (e.cuffed) return;
    e
      ..cuffed = true
      ..surrendered = true
      ..aiming = false;
    sfx(Sfx.arrest);
    final left = leftInBuilding;
    radio(
      '$by: ${e.boss ? '${e.first} is in cuffs!' : 'Suspect cuffed.'} ${left > 0 ? '$left left $_place' : _secure}',
      2,
    );
  }

  // ------------------------------------------------------------------ suspects

  /// Hard: whoever sees you tells everyone in earshot.
  void _shareIntel(Suspect e, Character tgt) {
    for (final o in floor.people) {
      if (o == e || !o.live || o.distTo(e) >= difficulty.hear) continue;
      o
        ..alert = true
        ..lastKnown = V2(tgt.x, tgt.y)
        ..intelT = time;
      if (o.mode != SuspectMode.combat) o.mode = SuspectMode.combat;
    }
  }

  /// Hard: a spot inside their room covering its door, so a breach walks into raised guns.
  HoldSpot? _doorHoldSpot(Suspect e, RaidFloor f) {
    if (e.holdChecked) return e.holdSpot;
    e.holdChecked = true;
    final room = f.roomAt(e.home.x, e.home.y);
    RaidDoor? door;
    if (room != null) {
      for (final d in f.doors) {
        if (d.room == room) {
          door = d;
          break;
        }
      }
    }
    if (room == null || door == null) return null;
    final inward = -door.side;
    for (var k = 0; k < 10 && e.holdSpot == null; k++) {
      final x = clampTo(door.cx + (e.idx % 2 == 1 ? 1 : -1) * rand(40, 120), room.x + 34, room.right - 34);
      final y = clampTo(door.y + door.h / 2 + inward * rand(130, 200), room.y + 34, room.bottom - 34);
      if (f.freeXY(x, y) && !f.vision.any((q) => q != door && segRect(x, y, door!.cx, door.y + door.h / 2, q))) {
        e.holdSpot = HoldSpot(x, y, door);
      }
    }
    return e.holdSpot;
  }

  void _enemyStep(Suspect e, double dt) {
    final f = floor, coord = this.coord;
    e
      ..anim += dt
      ..fireT = math.max(0, e.fireT - dt)
      ..hitT = math.max(0, e.hitT - dt);
    if (shieldStep(e, dt)) return;
    if (e.holdT > 0 && _holdOnYou(e, dt)) return;
    if (!e.live) {
      e
        ..moving = false
        ..aiming = false;
      return;
    }
    if (e.stun > 0) {
      e
        ..stun -= dt
        ..moving = false
        ..aiming = false
        ..tactic = null;
      if (e.stun <= 0 && (e.flashed || e.tased)) {
        final k = e.tased ? 0.8 : 1.0;
        e
          ..flashed = false
          ..tased = false;
        if (rng.next() < stunGiveUpChance(e) * k) giveUp(e);
      }
      return;
    }
    final cops = <Character>[
      for (final c in [player, ...activeSquad])
        if (!c.out && !(c is SquadMate && c.downed)) c,
    ];
    final range = e.gun!.range;
    Character? tgt;
    var td = 1e9;
    final seers = <Character>[];
    for (final c in cops) {
      final d = c.distTo(e), off = wrapAng(angTo(e.x, e.y, c.x, c.y) - e.look).abs();
      if (d < range && (e.alert || off < 1.05 || d < 80) && sees(e, c)) {
        seers.add(c);
        if (d < td) {
          td = d;
          tgt = c;
        }
      }
    }
    if (tgt != null) {
      e.seeT += dt;
      if (!e.alert && e.seeT > (td < 200 ? 0.2 : 0.5) * crimReact) {
        e
          ..alert = true
          ..mode = SuspectMode.combat
          ..aimT = 0.6 * crimReact;
        _alertFloor(e.x, e.y, difficulty.hear);
      }
      if (e.alert) {
        e
          ..lastKnown = V2(tgt.x, tgt.y)
          ..intelT = time;
        if (coord) _shareIntel(e, tgt);
      }
      final allies = f.people.where((o) => o != e && o.alert && o.live && !(o.stun > 0) && o.distTo(e) < 420).length;
      if (e.alert && pressureTick(e, dt, seers, allies)) {
        giveUp(e);
        return;
      }
    } else {
      e.seeT = math.max(0, e.seeT - dt);
    }
    if (e.dutch && _dutchStep(e, dt)) return;
    if (pinned(e)) {
      // rounds cracking past: head down, hold still, hold fire
      e
        ..moving = false
        ..aiming = false;
      return;
    }
    if (smart) {
      tryGrab(e, dt);
      if (e.hostage != null) return;
      if (_runUpstairs(e, dt) || _barricade(e, tgt, dt)) return;
    }
    if (e.mode == SuspectMode.guard) {
      e
        ..moving = false
        ..look = e.baseLook + math.sin(time * 0.5 + e.seed) * 0.8
        ..ang = e.look;
      return;
    }
    if (e.mode == SuspectMode.patrol) {
      final wps = e.wps!;
      if (e.path == null || e.path!.isEmpty) {
        final w = wps[e.wp];
        e.path = path(e.x, e.y, w.x, w.y);
      }
      if (walk(e, 70, dt)) {
        e
          ..wp = (e.wp + 1) % wps.length
          ..path = null;
      }
      e.look = e.ang;
      return;
    }
    // a planned move (Hard, or a team's order): flank, fall back, bound up or retreat,
    // shooting on the move when there is a clear line; or fire at your cover
    final tac = e.tactic;
    if (tac != null && tac.kind == TacticMode.suppress) {
      if (tgt != null) {
        e.tactic = null; // there you are: back to aimed fire
      } else {
        tac.t -= dt;
        final at = tac.at!;
        e
          ..moving = false
          ..aiming = true
          ..ang = angTo(e.x, e.y, at.x, at.y)
          ..look = e.ang
          ..shotT -= dt;
        if (e.shotT <= 0 && e.shots > 0) {
          crimFire(e, e.ang, 0.08);
          e
            ..shots -= 1
            ..shotT = e.gun!.cycle * 1.2;
        }
        if (e.shots <= 0) {
          e
            ..shots = crimBurst(e)
            ..shotT = 0.5;
        }
        if (tac.t <= 0) e.tactic = null;
        return;
      }
    } else if (tac != null) {
      tac.t -= dt;
      if (tgt != null && shotClear(e, tgt)) {
        e
          ..aiming = true
          ..ang = angTo(e.x, e.y, tgt.x, tgt.y)
          ..look = e.ang
          ..shotT -= dt;
        if (e.shotT <= 0 && e.shots > 0) {
          crimFire(e, e.ang, 0.05);
          e
            ..shots -= 1
            ..shotT = e.gun!.cycle * 1.4;
        }
        if (e.shots <= 0) {
          e
            ..shots = crimBurst(e)
            ..shotT = 0.6;
        }
      } else {
        e.aiming = false;
      }
      final fast = tac.kind == TacticMode.fallback || tac.kind == TacticMode.retreat;
      if (walk(e, fast ? 130 : 125, dt) || tac.t <= 0) {
        e
          ..tactic = null
          ..aimT = 0.25;
      }
      if (!e.aiming) e.look = e.ang;
      return;
    }
    // combat
    if (tgt != null) {
      e
        ..ang = angTo(e.x, e.y, tgt.x, tgt.y)
        ..look = e.ang
        ..aiming = true
        ..path = null;
      if (!shotClear(e, tgt)) {
        e
          ..aiming = false
          ..repathT -= dt;
        if (e.repathT <= 0) {
          e
            ..path = path(e.x, e.y, tgt.x, tgt.y)
            ..repathT = 0.7;
        }
        walk(e, 100, dt);
        return;
      }
      if (charging(e) && e.distTo(tgt) > 70) {
        // wounded and fanatical: straight at them, firing as they come
        e
          ..moving = true
          ..x += dirX(e.ang) * 115 * e.pace * dt
          ..y += dirY(e.ang) * 115 * e.pace * dt
          ..shotT -= dt;
        collide(e);
        if (e.shotT <= 0) {
          crimFire(e, e.ang, 0.04);
          e.shotT = e.gun!.cycle * 1.5;
        }
        return;
      }
      if (e.strafeT > 0) {
        e
          ..strafeT -= dt
          ..moving = true
          ..x += dirX(e.strafeA) * 90 * e.pace * dt
          ..y += dirY(e.strafeA) * 90 * e.pace * dt;
        collide(e);
        return;
      }
      e
        ..moving = false
        ..aimT -= dt
        ..shotT -= dt;
      if (e.aimT <= 0 && e.shots > 0 && e.shotT <= 0) {
        crimFire(e, e.ang);
        e
          ..shots -= 1
          ..shotT = e.gun!.cycle;
      }
      if (e.shots <= 0 && e.shotT <= 0) {
        e
          ..shots = crimBurst(e)
          ..aimT = crimPause(e)
          ..strafeT = 0.4
          ..strafeA = e.ang + (rng.next() < 0.5 ? 1.57 : -1.57);
        if (coord && !teamsOn) {
          final t = tgt;
          final mates = [
            for (final o in f.people)
              if (o != e && o.alert && o.live && !(o.stun > 0)) o,
          ];
          bool seesFrom(double x, double y, Character c) => !f.vision.any((q) => segRect(x, y, c.x, c.y, q));
          V2? spot;
          TacticMode? kind;
          if (e.hp <= e.maxhp * 0.5 && mates.isNotEmpty) {
            spot = tacticalSpot(e, t, mates, f.freeXY, seesFrom, TacticMode.fallback);
            kind = TacticMode.fallback;
          } else if (mates.any((o) => o.tactic == null && sees(o, t)) &&
              !mates.any((o) => o.tactic?.kind == TacticMode.flank) &&
              rng.next() < 0.55) {
            spot = tacticalSpot(e, t, mates, f.freeXY, seesFrom, TacticMode.flank);
            kind = TacticMode.flank;
          }
          if (spot != null && kind != null) {
            e
              ..tactic = Tactic(kind, 5)
              ..path = path(e.x, e.y, spot.x, spot.y)
              ..strafeT = 0;
            if (kind == TacticMode.flank && rng.next() < 0.6) {
              radio(
                rng.pick(const [
                  'Suspect: Go around, go around!',
                  'Suspect: Flank them!',
                  'Suspect: Hit them from the side!',
                ]),
                1.3,
              );
            }
          }
        }
      }
      return;
    }
    e.aiming = false;
    if (coord) {
      // Hard: pushers chase fresh sightings, the rest hold their doorway with guns up
      final lk = e.lastKnown;
      if (e.idx % 3 == 1 && lk != null && time - e.intelT < 6) {
        e.repathT -= dt;
        if (e.path == null || e.repathT <= 0) {
          e
            ..path = path(e.x, e.y, lk.x, lk.y)
            ..repathT = 0.8;
        }
        if (walk(e, 110, dt)) e.intelT = -99;
        e.look = e.ang;
        return;
      }
      final h = _doorHoldSpot(e, f);
      if (h != null) {
        final dx = e.x - h.x, dy = e.y - h.y;
        if (math.sqrt(dx * dx + dy * dy) > 10) {
          e.repathT -= dt;
          if (e.path == null || e.repathT <= 0) {
            e
              ..path = path(e.x, e.y, h.x, h.y)
              ..repathT = 1;
          }
          walk(e, 110, dt);
          e.look = e.ang;
        } else {
          e
            ..moving = false
            ..aiming = true
            ..ang = angTo(e.x, e.y, h.door.cx, h.door.y + h.door.h / 2) + math.sin(time * 0.7 + e.seed) * 0.12
            ..look = e.ang
            ..aimT = math.min(e.aimT, 0.15);
        }
        return;
      }
    }
    // hold a defensive spot inside their own room instead of wandering the corridor
    final home = e.home;
    if (e.distTo(home) > 12) {
      e.repathT -= dt;
      if (e.path == null || e.repathT <= 0) {
        e
          ..path = path(e.x, e.y, home.x, home.y)
          ..repathT = 1;
      }
      walk(e, 90, dt);
    } else {
      e
        ..moving = false
        ..look += 1.4 * dt
        ..ang = e.look;
    }
  }

  /// Dutch Kovač: once things go wrong he runs for the launch. Returns true while running.
  bool _dutchStep(Suspect e, double dt) {
    final b = boat!;
    if (!e.fleeing) {
      if (!e.alert) return false;
      e.alertT += dt;
      final down = allEnemies.where((x) => x != e && (!x.live || x.stun > 0)).length;
      if (e.alertT > 9 || down >= 3 || e.hp < e.maxhp) {
        e
          ..fleeing = true
          ..tactic = null
          ..path = path(e.x, e.y, b.x, b.y)
          ..repathT = 1.5;
        radio('Overwatch: Kovač is running for the launch on the west quay! Cut him off!', 2.6);
      }
      return false;
    }
    e
      ..aiming = false
      ..repathT -= dt;
    if (e.path == null || e.path!.isEmpty || e.repathT <= 0) {
      e
        ..path = path(e.x, e.y, b.x, b.y)
        ..repathT = 1.5;
    }
    walk(e, 122, dt);
    e.look = e.ang;
    if (e.distTo(b) < 34) {
      dutchGone = true;
      e
        ..gone = true
        ..x = b.x
        ..y = 100;
    }
    return true;
  }

  // ------------------------------------------------------------------ shout

  @override
  bool get canShout => true;

  @override
  List<(Character, bool)> hearShout() => [
    for (final e in floor.people)
      if (e.live && e.stun <= 0 && e.distTo(player) < Shout.range && sees(player, e)) (e, e.alert),
  ];

  @override
  void complied(Character e) {
    if (_unmask(e as Suspect)) return; // an accomplice answers a shout with fire
    letGo(e);
    giveUp(e);
  }

  /// A suspect who refuses has seen you now: they fight, and the floor hears it.
  @override
  void defied(Character e) {
    final s = e as Suspect;
    if (_unmask(s)) return;
    letGo(s); // shouted at with a hostage: they let go and fight
    if (s.alert) return;
    s
      ..alert = true
      ..mode = SuspectMode.combat
      ..aimT = 0.6 * crimReact
      ..lastKnown = V2(player.x, player.y)
      ..intelT = time;
    _alertFloor(s.x, s.y, difficulty.hear);
  }

  void giveUp(Suspect e) {
    e
      ..surrendered = true
      ..aiming = false
      ..moving = false
      ..path = null;
    final m = msg;
    if (m == null || m.t < 0.5) {
      radio(e.boss ? '${e.first}: Okay! Okay, I give up!' : "Suspect: Don't shoot! I give up!", 1.6);
    }
  }

  void hurtEnemy(Suspect e, double dmg, {bool lethal = true}) {
    if (!e.live) return;
    letGo(e);
    e
      ..hp -= dmg
      ..hitT = 0.18;
    if (e.hp <= 0 && lethal) {
      killPerson(e);
      e.tactic = null;
      final left = leftInBuilding;
      radio(
        '${e.boss ? "Hale: ${e.first} is down. He won't get up." : 'Suspect down.'} ${left > 0 ? '$left left $_place' : _secure}',
        1.8,
      );
    } else if (e.hp <= 0) {
      e.hp = 0.5;
      giveUp(e);
    } else if (rng.next() < 0.5) {
      e
        ..strafeT = 0.45
        ..strafeA = e.ang + (rng.next() < 0.5 ? 1.57 : -1.57);
    }
  }

  // ------------------------------------------------------------------ update

  @override
  void step(double dt) {
    time += dt;
    final ft = fadeTo;
    if (ft != null) {
      fade += dt;
      if (fade >= 0.35 && cur != ft) _arriveFloor(ft);
      if (fade >= 0.7) {
        fadeTo = null;
        fade = 0;
      }
      input.clearOneShots();
      return;
    }
    final p = player, f = floor;
    p.tickTimers(dt);
    if (!p.out) {
      handleWeaponInput(dt);
      final firing = steer(160, dt, collide, camX: cam.x, camY: cam.y, zoom: cam.zoom);
      if (firing && p.cool <= 0 && useWeapon(p) && p.weapon == Weapon.gun) loudNoise();
      _squadResupply(dt);
      batonTick(p, f.people.where((e) => e.live), (c) {
        final e = c as Suspect;
        e.stun = math.max(e.stun, 1.3);
        hurtEnemy(e, 1.5, lethal: false);
      }, dt);
      heal(p, dt, k: 0.85);
      for (final e in f.people) {
        if (!e.cuffed && !e.dead && (e.surrendered || e.stun > 0) && e.distTo(p) < p.r + e.r + 6) {
          e.surrendered = true;
          cuffSuspect(e, 'You');
        }
      }
      for (final c in f.civs) {
        if (c.state == CivState.kneel && c.distTo(p) < p.r + c.r + 10) _freeCiv(c);
      }
      _unmaskNow(f);
    }
    _breachUpdate(dt);
    for (final s in squad) {
      _squadStep(s, dt);
    }
    stepTeams(dt);
    if (smart) {
      _planBarricade(f);
      _stepWires(f);
    }
    for (final e in f.people) {
      _enemyStep(e, dt);
    }
    _climb(f);
    for (final c in f.civs) {
      c
        ..calmT = math.max(0, c.calmT - dt)
        ..barkT = math.max(0, c.barkT - dt);
      if (c.state == CivState.panic) _panicStep(c, dt);
      if (c.state == CivState.armed) _scaredStep(c, dt);
      if (c.state != CivState.flee) continue;
      c.anim += dt;
      if (walk(c, 140, dt)) {
        c.state = CivState.safe;
        rescued++;
      }
    }
    _separate();
    stepBullets(dt, _bullet);
    stepEffects(dt);
    for (final fl in flash) {
      fl.t -= dt;
    }
    flash.removeWhere((fl) => fl.t <= 0);
    _roomCallouts();
    panel = p.out
        ? null
        : inStairs()
        ? RaidPanel.stairs
        : nearDoor() != null
        ? RaidPanel.door
        : null;
    cam.follow(
      p.x,
      p.y,
      p.ang,
      aimLead(100),
      dt,
      minX: -40,
      maxX: width + 40 - viewW,
      minY: -40,
      maxY: height + 40 - viewH,
      zoomTo: scopeZoom,
    );
    if (!over) {
      if (p.out) {
        _end(false);
      } else if (dutchGone) {
        _end(false, 'dutch');
      } else if (allEnemies.every((e) => e.cuffed || e.dead)) {
        _end(true);
      }
    }
    input.clearOneShots();
  }

  /// Bodies keep 30 px apart; you are never pushed, and nobody pushes a teammate who is
  /// mid-entry.
  void _separate() {
    final bodies = <Character>[player, ...activeSquad, ...floor.people];
    bool entering(Character c) => c is SquadMate && c.task?.kind == TaskKind.entry && !(c.task!.delay > 0);
    for (var i = 0; i < bodies.length; i++) {
      for (var j = i + 1; j < bodies.length; j++) {
        final a = bodies[i], b = bodies[j];
        if (entering(a) || entering(b)) continue;
        final dx = b.x - a.x, dy = b.y - a.y, d = math.sqrt(dx * dx + dy * dy);
        if (d > 0.01 && d < 30) {
          final push = (30 - d) / 2;
          if (!a.isPlayer) {
            a
              ..x -= dx / d * push
              ..y -= dy / d * push;
          }
          if (!b.isPlayer) {
            b
              ..x += dx / d * push
              ..y += dy / d * push;
          }
        }
      }
    }
  }

  bool _bullet(Bullet b) {
    final f = floor, p = player;
    for (final s in f.solids) {
      if (pointInRect(b.x, b.y, s) && stopsBullet(b, s)) {
        spark(b.x, b.y);
        return true;
      }
    }
    if (b.team == Team.robber) {
      for (final c in [p, ...activeSquad]) {
        if (c.out) continue;
        final dx = c.x - b.x, dy = c.y - b.y;
        if (math.sqrt(dx * dx + dy * dy) >= c.r + 1) continue;
        c
          ..hp -= gunHit(c, b.dmg)
          ..hitT = 0.18;
        spark(b.x, b.y, color: SparkColors.hit, n: 5);
        sfx(Sfx.hit);
        if (c.isPlayer) {
          c.lastHit = time;
          notePain(b.owner);
          if (c.hp <= 0) {
            c
              ..hp = 0
              ..out = true;
          }
        } else if (c is SquadMate && c.hp <= 0) {
          c
            ..hp = 0
            ..downed = true
            ..task = null
            ..bleed = difficulty.bleedOut;
          downs++;
          radio('Officer down! ${c.name} is hit. Get to them within ${c.bleed.round()}s!', 2.4);
          radioIn(c.short, Phrase.officerDown, 'Get to me within ${c.bleed.round()}s!');
        }
        return true;
      }
      return false;
    }
    if (b.owner.isPlayer) {
      for (final c in f.civs) {
        if (c.state == CivState.safe || c.dead) continue;
        final dx = c.x - b.x, dy = c.y - b.y;
        if (math.sqrt(dx * dx + dy * dy) >= c.r) continue;
        spark(b.x, b.y, color: SparkColors.hit, n: 4);
        if (b.kind == ShotKind.taser) {
          if (c.state == CivState.armed) {
            _disarm(c);
          } else {
            radio('Hale: You tased a civilian! Check your fire!', 1.6);
          }
          return true;
        }
        killPerson(c);
        c.state = CivState.dead;
        radio('Hale: Cease fire! You hit a civilian!', 2.2);
        if (!over) _end(false, 'civ');
        return true;
      }
    }
    for (final e in f.people) {
      if (e.dead || e.cuffed) continue;
      final dx = e.x - b.x, dy = e.y - b.y;
      if (math.sqrt(dx * dx + dy * dy) >= e.r + 1) continue;
      if (e.surrendered) {
        // hands up and not yet cuffed: only the player's gun rounds stop here, and that
        // is unauthorized force
        if (!b.owner.isPlayer || b.kind == ShotKind.taser) continue;
        _shootSurrendered(e, b);
        return true;
      }
      if (b.owner.isPlayer) {
        hits++;
        markHit(e, stun: b.kind == ShotKind.taser);
      }
      if (!e.alert) {
        e
          ..alert = true
          ..mode = SuspectMode.combat;
      }
      if (b.kind == ShotKind.taser) {
        e
          ..stun = 3
          ..tased = true
          ..tactic = null;
        spark(b.x, b.y, color: SparkColors.taser, n: 8);
        sfx(Sfx.zap);
      } else {
        spark(b.x, b.y, color: SparkColors.hit, n: 5);
        hurtEnemy(e, gunHit(e, b.dmg));
      }
      return true;
    }
    return false;
  }

  /// The player's round hit [e], who had given up: logged as unauthorized force. It hurts
  /// like any hit, and kills at 0 health.
  void _shootSurrendered(Suspect e, Bullet b) {
    hits++;
    markHit(e, stun: false);
    spark(b.x, b.y, color: SparkColors.hit, n: 5);
    noteUnauthorized(e);
    e
      ..hp -= b.dmg
      ..hitT = 0.18;
    if (e.hp <= 0) {
      killPerson(e);
      e
        ..surrendered = false
        ..tactic = null;
    } else {
      sfx(Sfx.hit);
    }
  }

  /// "Room clear!" the first time the team is in a room where everyone is cuffed or dead.
  void _roomCallouts() {
    final f = floor;
    for (var k = 0; k < f.rooms.length; k++) {
      final r = f.rooms[k], key = '${f.i}:$k';
      if (r.kind == 'stairs' || _roomClearSaid.contains(key)) continue;
      final inside = [
        for (final e in f.people)
          if (f.roomAt(e.x, e.y) == r) e,
      ];
      final entered = [player, ...activeSquad].any((c) => f.roomAt(c.x, c.y) == r);
      if (entered && inside.every((e) => e.cuffed || e.dead)) {
        _roomClearSaid.add(key);
        if (inside.isNotEmpty) radio(rng.pick(const ['Kim: Room clear!', 'Diaz: Clear!', 'Hale: Room secure.']), 1.4);
      }
    }
  }

  void _end(bool win, [String reason = '']) {
    over = true;
    endReason = reason;
    breach = null;
    final all = allEnemies.toList(),
        cuffed = all.where((e) => e.cuffed).length,
        killed = all.where((e) => e.dead).length;
    final civs = allCivs.toList(),
        freed = civs.where((c) => c.state == CivState.flee || c.state == CivState.safe).length;
    final what = docks ? 'Docks' : 'Building';
    final String title;
    if (reason == 'dutch') {
      title = 'Dutch Kovač reached the launch and slipped away';
    } else if (reason == 'civ') {
      title = 'A civilian was killed by police fire';
    } else if (!win) {
      title = docks ? 'You were taken down on the docks' : 'You were taken down inside the building';
    } else if (killed == 0 && lost == 0) {
      title = 'Every suspect taken alive, the whole team walks out';
    } else {
      title =
          '$what secure: $cuffed in cuffs, $killed dead${lost > 0 ? ', $lost officer${lost > 1 ? 's' : ''} lost' : ''}';
    }
    final d = dutch;
    result = MissionStats(
      result: win
          ? MissionResult.win
          : reason == 'civ'
          ? MissionResult.civilian
          : reason == 'dutch'
          ? MissionResult.escaped
          : MissionResult.down,
      time: time,
      takenAlive: cuffed,
      killed: killed,
      shots: shots,
      hits: hits,
      eyebrow: win ? (docks ? 'DOCKS SECURE' : 'BUILDING SECURE') : 'MISSION FAILED',
      title: title,
      rows: [
        ('Difficulty', difficulty.label),
        ('Time', '${time.floor()}s'),
        ('Taken alive', '$cuffed / ${all.length}'),
        ('Killed', '$killed'),
        ('Civilians freed', '$freed / ${civs.length}'),
        if (unauthorized > 0) ('Unauthorized force', '$unauthorized'),
        if (d != null)
          (
            'Kovač',
            d.dead
                ? 'Dead'
                : d.cuffed
                ? 'Arrested'
                : 'Escaped',
          ),
        ('Officers lost', '$lost'),
        ('Accuracy', '${MissionStats.accuracyOf(shots, hits)}%'),
        if (faction != Faction.none) ('Crew', faction.label),
      ],
    );
  }
}
