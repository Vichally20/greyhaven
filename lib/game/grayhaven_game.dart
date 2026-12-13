import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flame/components.dart';
import 'package:flame/game.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../app/session.dart';
import '../services/audio_service.dart';
import '../sim/combat/combat_sim.dart';
import '../sim/core/fixed_step.dart';
import '../sim/core/follow_cam.dart';
import '../sim/combat/weapons.dart';
import '../sim/events.dart';
import '../sim/missions/bank.dart';
import '../sim/missions/chase.dart';
import '../sim/missions/indoor_sim.dart';
import '../sim/missions/player_sim.dart';
import '../sim/missions/raid.dart';
import '../sim/missions/standoff.dart';
import '../sim/missions/subway.dart';
import '../sim/simulation.dart';
import 'input/controls.dart';
import 'sprites/sprite_atlas.dart';
import 'perf_meter.dart';
import 'views/chase_view.dart';
import 'views/standoff_view.dart';
import 'views/bank_view.dart';
import 'views/raid_view.dart';
import 'views/scene_thumbs.dart';
import 'views/subway_view.dart';

export '../sim/core/follow_cam.dart' show viewW, viewH;

/// What the subway's overlays show; the game publishes a new one only when it changes.
typedef SubwayUi = ({
  Commuter? near,
  Commuter? talkTo,
  Commuter? idFor,
  bool bulletin,
  bool bulletinStart,
  bool talkNamed,
  bool over,
});

/// What the raid's squad bar and door / stairs panel show; null outside the raid and docks.
typedef RaidUi = ({RaidPanel? panel, int cur, int floors, bool docks});

/// Scale applied to character frames (80 px) and car frames, same as the web game.
const double charScale = 1.1, carScale = 0.9;

/// Runs the current mission: steps its simulation at a fixed 60 Hz, feeds it input,
/// plays the sounds it asks for, moves the camera, and draws it through a view component.
/// Menus and the HUD are Flutter widgets around it (see GrayhavenApp).
class GrayhavenGame extends FlameGame {
  GrayhavenGame({required this.session, required this.audio, required this.controls})
      : super(camera: CameraComponent.withFixedResolution(width: viewW, height: viewH));

  final Session session;
  final AudioService audio;
  final Controls controls;

  final FixedStep clock = FixedStep();

  /// Frame and sim timing, shown only in builds with GH_PERF=true.
  final PerfMeter perf = PerfMeter();
  Simulation? sim;

  /// Ticks once per rendered frame; the HUD painter repaints on it.
  final ValueNotifier<int> frame = ValueNotifier(0);

  late final SpriteAtlas characters;
  late final SpriteAtlas vehicles;
  late final Map<String, dynamic> bankMap, standoffMap, chaseMap, subwayMap, raidMap, docksMap;

  /// The subway's talk / ID / bulletin state for its Flutter overlays; null in other missions.
  final ValueNotifier<SubwayUi?> subwayUi = ValueNotifier(null);

  /// The raid's squad orders and door / stairs actions; null in other missions.
  final ValueNotifier<RaidUi?> raidUi = ValueNotifier(null);

  /// The scene cards' pictures by mission id; filled in shortly after loading.
  final ValueNotifier<Map<String, ui.Image>> thumbs = ValueNotifier(const {});

  /// Assets and maps are loaded (true from the end of [onLoad]).
  bool _ready = false;

  /// The weapon in hand after the last step, to notice when the player switches.
  Weapon? _lastHeld;

  final Vector2 _camPos = Vector2.zero();

  /// Seconds left before the end screen, after a mission is won or lost.
  double _endDelay = -1;

  static final _sfxFiles = {for (final s in Sfx.values) s: 'assets/audio/sfx/${s.name}.ogg'};

  @override
  Future<void> onLoad() async {
    images.prefix = 'assets/';
    characters = await SpriteAtlas.load(this, 'sprites/characters.json');
    vehicles = await SpriteAtlas.load(this, 'sprites/vehicles.json');
    bankMap = await assets.readJson('maps/bank.json');
    standoffMap = await assets.readJson('maps/standoff.json');
    chaseMap = await assets.readJson('maps/chase.json');
    subwayMap = await assets.readJson('maps/subway.json');
    raidMap = await assets.readJson('maps/raid.json');
    docksMap = await assets.readJson('maps/docks.json');
    await audio.preload({for (final e in _sfxFiles.entries) e.key.name: e.value});
    // World coordinates match the web game: (0, 0) at the top-left of the map.
    camera.viewfinder.anchor = Anchor.topLeft;
    camera.viewfinder.position = Vector2.zero();
    _ready = true;
    showMenu();
    unawaited(buildSceneThumbs(this).then((t) => thumbs.value = t));
  }

  /// Opens the main menu over the self-driving chase, on [panel] if given. Port of the web
  /// game's `showMenu`.
  void showMenu([MenuPanel? panel]) {
    if (!_ready) return;
    _clearWorld();
    final demo = ChaseSim.fromJson(chaseMap, demo: true);
    sim = demo;
    world.add(ChaseView(demo));
    session
      ..mission = null
      ..lastStats = null;
    if (panel != null) session.menuPanel.value = panel;
    _endDelay = -1;
    controls
      ..reset()
      ..missionKey = null
      ..enabled = false;
    refreshSubwayUi();
    refreshRaidUi();
    _syncCamera();
    session.screen.value = Screen.menu;
  }

  /// The end screen's Next button: the campaign's next mission.
  void nextMission() {
    final id = session.mission;
    if (id != null) start(Session.nextMission(id));
  }

  /// Starts a mission by id ('standoff' ... 'docks'). Returns false before assets have loaded.
  bool start(String id) {
    if (!_ready) return false;
    final Simulation s;
    final Component view;
    switch (id) {
      case 'standoff':
        final st = StandoffSim.fromJson(
          standoffMap,
          difficulty: session.difficulty.value,
          firearm: session.firearm.value,
        );
        s = st;
        view = StandoffView(st);
      case 'chase':
        final c = ChaseSim.fromJson(
          chaseMap,
          difficulty: session.difficulty.value,
          firearm: session.firearm.value,
        );
        s = c;
        view = ChaseView(c);
      case 'bank':
        final b = BankSim.fromJson(
          bankMap,
          difficulty: session.difficulty.value,
          firearm: session.firearm.value,
        );
        s = b;
        view = BankView(b);
      case 'subway':
        final sw = SubwaySim.fromJson(
          subwayMap,
          difficulty: session.difficulty.value,
          firearm: session.firearm.value,
        );
        s = sw;
        view = SubwayView(sw);
      case 'raid' || 'docks':
        final r = id == 'raid'
            ? RaidSim.raid(raidMap, difficulty: session.difficulty.value, firearm: session.firearm.value)
            : RaidSim.docks(
                docksMap,
                squad: (raidMap['squad'] as List).cast<String>(),
                difficulty: session.difficulty.value,
                firearm: session.firearm.value,
              );
        s = r;
        view = RaidView(r);
      default:
        return false;
    }
    _clearWorld();
    sim = s;
    world.add(view);
    session
      ..mission = id
      ..lastStats = null;
    if (s is PlayerSim) {
      // start holding the loadout's weapon; the subway swaps the gun for the taser
      final w = session.weapon.value;
      s.player.weapon = s is SubwaySim && w == Weapon.gun ? Weapon.taser : w;
      session.held.value = _lastHeld = s.player.weapon;
    }
    _endDelay = -1;
    _syncCamera();
    controls
      ..reset()
      ..buttons = const []
      ..aimAllowed = true
      ..missionKey = s is SubwaySim
          ? _subwayKey
          : s is RaidSim
              ? _raidKey
              : null
      ..enabled = true;
    refreshSubwayUi();
    refreshRaidUi();
    session.screen.value = Screen.playing;
    return true;
  }

  void restart() {
    final id = session.mission;
    if (id != null) start(id);
  }

  void pause() {
    if (session.screen.value != Screen.playing) return;
    controls
      ..reset()
      ..enabled = false;
    session.screen.value = Screen.paused;
  }

  void resume() {
    if (session.screen.value != Screen.paused) return;
    clock.reset();
    controls.enabled = true;
    session.screen.value = Screen.playing;
  }


  void _clearWorld() {
    world.removeAll(world.children.toList());
    clock.reset();
    camera.viewfinder.position = Vector2.zero();
  }

  final math.Random _shake = math.Random();

  void _syncCamera() {
    final s = sim;
    if (s is IndoorSim) {
      _camPos.setValues(s.cam.x.roundToDouble(), s.cam.y.roundToDouble());
    } else if (s is RaidSim) {
      _camPos.setValues(s.cam.x.roundToDouble(), s.cam.y.roundToDouble());
    } else if (s is ChaseSim) {
      // crashes shake the view by up to half the shake amount each way
      final sh = s.shake;
      _camPos.setValues(
        s.camX.roundToDouble() + (_shake.nextDouble() * 2 - 1) * sh * 0.5,
        s.camY.roundToDouble() + (_shake.nextDouble() * 2 - 1) * sh * 0.5,
      );
    } else {
      return;
    }
    // Viewfinder.position returns a copy, so it has to be assigned, not changed in place.
    camera.viewfinder.position = _camPos;
  }

  /// Publishes what the subway's overlays should show (only changes notify).
  void refreshSubwayUi() {
    final s = sim;
    subwayUi.value = s is SubwaySim
        ? (
            near: s.near,
            talkTo: s.talkTo,
            idFor: s.idFor,
            bulletin: s.bulletin,
            bulletinStart: s.bulletinStart,
            talkNamed: s.talkTo?.idChecked ?? false,
            over: s.over,
          )
        : null;
  }

  /// Publishes what the raid's buttons should show (only changes notify).
  void refreshRaidUi() {
    final s = sim;
    raidUi.value = s is RaidSim && !s.over
        ? (panel: s.fadeTo != null ? null : s.panel, cur: s.cur, floors: s.floors.length, docks: s.docks)
        : null;
  }

  /// Runs a raid order or door / stairs action from a button or key. Port of the web game's
  /// `syncRaidUI` buttons.
  void raidAction(String what) {
    final s = sim;
    if (s is! RaidSim || s.over || s.fadeTo != null) return;
    switch (what) {
      case 'follow':
        s.orderFollow();
      case 'hold':
        s.orderHold();
      case 'breach':
        if (s.panel == RaidPanel.door) s.startBreach();
      case 'kick':
        if (s.panel == RaidPanel.door) s.kickDoor();
      case 'open':
        if (s.panel == RaidPanel.door) s.openQuiet();
      case 'up':
        if (s.panel == RaidPanel.stairs) s.changeFloor(1);
      case 'down':
        if (s.panel == RaidPanel.stairs) s.changeFloor(-1);
    }
    refreshRaidUi();
  }

  /// The raid's keys: F follow, H hold, B breach, K kick, E open the door or go up, Z down.
  bool _raidKey(LogicalKeyboardKey k) {
    final s = sim;
    if (s is! RaidSim || s.over) return false;
    final what = switch (k) {
      LogicalKeyboardKey.keyF => 'follow',
      LogicalKeyboardKey.keyH => 'hold',
      LogicalKeyboardKey.keyB => 'breach',
      LogicalKeyboardKey.keyK => 'kick',
      LogicalKeyboardKey.keyE => s.panel == RaidPanel.stairs ? 'up' : 'open',
      LogicalKeyboardKey.keyZ => 'down',
      _ => null,
    };
    if (what == null) return false;
    raidAction(what);
    return true;
  }

  /// Opens the wanted bulletin (the HUD's Bulletin button).
  void showBulletin() {
    final s = sim;
    if (s is SubwaySim) s.showBulletin();
    refreshSubwayUi();
  }

  /// The subway's keys: T talks, 1 to 3 pick what to say, B opens the bulletin, Escape
  /// closes the ID card, the bulletin or the talk. Port of the web game's scene-4 keys.
  bool _subwayKey(LogicalKeyboardKey k) {
    final s = sim;
    if (s is! SubwaySim || s.over) return false;
    var used = true;
    final say = {LogicalKeyboardKey.digit1: 'freeze', LogicalKeyboardKey.digit2: 'id', LogicalKeyboardKey.digit3: 'hands'};
    if (s.talkTo != null && s.idFor == null && say.containsKey(k)) {
      s.sayChoice(say[k]!);
    } else if (k == LogicalKeyboardKey.keyT && s.near != null && !s.modal) {
      s.openTalk(s.near);
    } else if (k == LogicalKeyboardKey.escape && s.idFor != null) {
      s.idDecision(false);
    } else if (k == LogicalKeyboardKey.escape && s.bulletin) {
      s.hideBulletin();
    } else if (k == LogicalKeyboardKey.escape && s.talkTo != null) {
      s.closeTalk();
    } else if (k == LogicalKeyboardKey.keyB && s.idFor == null) {
      s.showBulletin();
    } else {
      used = false;
    }
    if (used) refreshSubwayUi();
    return used;
  }

  /// The chase's on-screen buttons: BRAKE and GET OUT while driving, CAR on foot near
  /// the police car. Positions follow the web game's `chaseButtons`, in screen px.
  void _chaseButtons(ChaseSim s) {
    final c = controls;
    c.aimAllowed = !s.inCar;
    if (s.inCar) c.aim = null;
    if (s.over) {
      c.buttons = const [];
      return;
    }
    final bx = c.screen.width - 84, by = c.screen.height - 84;
    c.buttons = [
      if (s.inCar) TouchButton('brake', bx, by, 46, 'BRAKE'),
      if (s.canExit) TouchButton('exit', bx - 112, by + 6, 36, 'GET OUT'),
      if (s.canEnter) TouchButton('enter', bx + 10, by - 168, 34, 'CAR'),
    ];
  }

  @override
  void update(double dt) {
    if (PerfMeter.enabled) perf.frame(dt);
    final s = sim;
    if (s is ChaseSim && s.demo && session.screen.value == Screen.menu) {
      _advance(dt, s.step);
      if (s.demoDone) {
        _clearWorld();
        final next = ChaseSim.fromJson(chaseMap, demo: true);
        sim = next;
        world.add(ChaseView(next));
      }
      _syncCamera();
    } else if (s != null && session.screen.value == Screen.playing) {
      if (s is ChaseSim) _chaseButtons(s);
      if (s is PlayerSim) controls.fill(s.input);
      _advance(dt, s.step);
      if (s is CombatSim) {
        _playSounds(s);
        if (s is PlayerSim) {
          final w = s.player.weapon;
          session.held.value = w;
          if (w != _lastHeld) session.weapon.value = w; // switching in a mission changes the start weapon
          _lastHeld = w;
        }
        _checkEnd(s, dt);
      }
      _syncCamera();
      if (s is SubwaySim) refreshSubwayUi();
      if (s is RaidSim) refreshRaidUi();
    }
    super.update(dt);
    frame.value++;
  }

  void _advance(double dt, void Function(double) step) {
    if (PerfMeter.enabled) {
      perf.timeSim(() => clock.advance(dt, step));
    } else {
      clock.advance(dt, step);
    }
  }

  void _playSounds(CombatSim s) {
    if (s.sounds.isEmpty) return;
    if (!session.muted.value) {
      // the same sound many times in one frame plays once
      for (final name in s.sounds.toSet()) {
        audio.play(name.name);
      }
    }
    s.sounds.clear();
  }

  void _checkEnd(CombatSim s, double dt) {
    if (!s.over) return;
    if (_endDelay < 0) {
      _endDelay = s.endDelay; // let the last moment play out, like the web game
      return;
    }
    _endDelay -= dt;
    if (_endDelay > 0) return;
    final stats = s is PlayerSim ? s.result : null;
    session.lastStats = stats;
    final id = session.mission;
    if (stats != null && stats.win && id != null) session.saveClear(id, stats.time);
    controls
      ..reset()
      ..enabled = false;
    session.screen.value = Screen.ended;
    _endDelay = -1;
  }
}
