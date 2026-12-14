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
import '../sim/ai/fireteam.dart';
import '../sim/combat/faction.dart';
import '../sim/combat/radio.dart';
import '../sim/core/fixed_step.dart';
import '../sim/entities/character.dart';
import '../sim/core/follow_cam.dart';
import '../sim/combat/suppression.dart';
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
import 'input/control_layout.dart';
import 'input/controls.dart';
import 'sprites/attire.dart';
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

/// What the radio shows: open or closed, the last messages, whether any came in unseen,
/// and the one-off favours already used.
typedef RadioUi = ({bool open, List<RadioLine> lines, bool unread, Set<Phrase> spent, int seq});

/// Scale applied to character frames (80 px) and car frames, same as the web game.
const double charScale = 1.1, carScale = 0.9;

/// Runs the current mission: steps its simulation at a fixed 60 Hz, feeds it input,
/// plays the sounds it asks for, moves the camera, and draws it through a view component.
/// Menus and the HUD are Flutter widgets around it (see GrayhavenApp).
class GrayhavenGame extends FlameGame {
  GrayhavenGame({required this.session, required this.audio, required this.controls})
    : super(
        camera: CameraComponent.withFixedResolution(width: viewW, height: viewH),
      );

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

  /// The criminals' frames recoloured in each faction's clothes.
  Map<Faction, SpriteAtlas> crewAtlases = const {};

  /// The atlas to draw [c] from: criminals wear [faction]'s clothes.
  SpriteAtlas atlasFor(Character c, Faction faction) =>
      c.team == Team.robber && !c.type.startsWith('civ') ? crewAtlases[faction] ?? characters : characters;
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
    crewAtlases = await Attire.build(characters, images.fromCache('sprites/characters.png'));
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
        final c = ChaseSim.fromJson(chaseMap, difficulty: session.difficulty.value, firearm: session.firearm.value);
        s = c;
        view = ChaseView(c);
      case 'bank':
        final b = BankSim.fromJson(bankMap, difficulty: session.difficulty.value, firearm: session.firearm.value);
        s = b;
        view = BankView(b);
      case 'subway':
        final sw = SubwaySim.fromJson(subwayMap, difficulty: session.difficulty.value, firearm: session.firearm.value);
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
      s.wear(session.armour.value);
      s.rollFaction(); // who the criminals are this time, named in a message
      if (s is Fireteams) s.formTeams(); // they fight in teams under a leader
      // smarter criminals and unpredictable civilians (phase 3)
      s.enableSmarts();
      _lastPains = 0;
      _wasDown = false;
      session.ammo.value = (mag: s.ammo.mag, size: s.firearm.mag, spare: s.ammo.reserve, reloading: false);
    }
    _endDelay = -1;
    _syncCamera();
    controls
      ..reset()
      ..buttons = const []
      ..aimAllowed = true
      ..missionKey = _missionKeys(
        s is SubwaySim
            ? _subwayKey
            : s is RaidSim
            ? _raidKey
            : null,
      )
      ..enabled = true;
    _radioOpen = false;
    _radioSeen = 0;
    radioUi.value = null;
    refreshRadioUi();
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
    camera.viewfinder.zoom = 1;
  }

  final math.Random _shake = math.Random();

  void _syncCamera() {
    final s = sim;
    var zoom = 1.0;
    if (s is IndoorSim) {
      _camPos.setValues(s.cam.x.roundToDouble(), s.cam.y.roundToDouble());
      zoom = s.cam.zoom;
    } else if (s is RaidSim) {
      _camPos.setValues(s.cam.x.roundToDouble(), s.cam.y.roundToDouble());
      zoom = s.cam.zoom;
    } else if (s is ChaseSim) {
      // crashes shake the view by up to half the shake amount each way (unless turned off)
      final sh = session.shake.value ? s.shake : 0.0;
      _camPos.setValues(
        s.camX.roundToDouble() + (_shake.nextDouble() * 2 - 1) * sh * 0.5,
        s.camY.roundToDouble() + (_shake.nextDouble() * 2 - 1) * sh * 0.5,
      );
    } else if (s is StandoffSim) {
      // a fixed view; it only moves to shake
      _camPos.setValues(0, 0);
    } else {
      return;
    }
    // rounds cracking past the player shake the view (suppression)
    if (s is PlayerSim && session.shake.value) {
      final k = s.player.suppression * Suppress.shake;
      if (k > 0.2) {
        _camPos.setValues(_camPos.x + (_shake.nextDouble() * 2 - 1) * k, _camPos.y + (_shake.nextDouble() * 2 - 1) * k);
      }
    }
    // Viewfinder.position returns a copy, so it has to be assigned, not changed in place.
    camera.viewfinder.position = _camPos;
    // the scope pulls the camera out: the view shows `zoom` times as much of the world
    camera.viewfinder.zoom = 1 / zoom;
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

  // ------------------------------------------------------------------ radio

  /// The radio's state for the walkie button and panel (phase 2 "Radio panel").
  final ValueNotifier<RadioUi?> radioUi = ValueNotifier(null);
  bool _radioOpen = false;
  int _radioSeen = 0;

  /// Opens or closes the radio panel.
  void toggleRadio() {
    final s = sim;
    if (s is! PlayerSim || s.over) return;
    _radioOpen = !_radioOpen;
    refreshRadioUi();
  }

  /// The phrase the radio's dial is tuned to; it stays there between uses.
  int radioDial = 0;

  /// The dial clicked onto phrase [i]: a tick of static and a light buzz.
  void radioTune(int i) {
    radioDial = i;
    if (!session.muted.value) audio.play(Sfx.tune.name);
    HapticFeedback.selectionClick();
  }

  /// Sends [p] and closes the panel.
  void radioPick(Phrase p) {
    final s = sim;
    if (s is! PlayerSim || s.over) return;
    radioDial = p.index;
    s.radioSay(p);
    _radioOpen = false;
    refreshRadioUi();
    if (s is RaidSim) refreshRaidUi();
  }

  /// Publishes the radio's state, only when it changed.
  void refreshRadioUi() {
    final s = sim;
    // hidden in the menu demo and behind the subway's bulletin and the raid's panels
    final covered = (s is SubwaySim && s.modal) || (s is RaidSim && raidUi.value?.panel != null);
    if (s is! PlayerSim || s.over || (s is ChaseSim && s.demo) || covered) {
      _radioOpen = false;
      if (radioUi.value != null) radioUi.value = null;
      return;
    }
    if (_radioOpen) _radioSeen = s.radioSeq;
    final log = s.radioLog;
    final unread = s.radioSeq > _radioSeen && log.isNotEmpty && !log.last.mine;
    final now = radioUi.value;
    if (now != null && now.open == _radioOpen && now.seq == s.radioSeq && now.unread == unread) return;
    radioUi.value = (
      open: _radioOpen,
      lines: log.length > 4 ? log.sublist(log.length - 4) : List.of(log),
      unread: unread,
      spent: Set.of(s.radioSpent),
      seq: s.radioSeq,
    );
  }

  /// Radio keys first (C opens it; while open, 1-9, 0, - and = send a phrase), then the
  /// scene's own keys.
  bool Function(LogicalKeyboardKey) _missionKeys(bool Function(LogicalKeyboardKey)? scene) =>
      (k) => _radioKey(k) || (scene?.call(k) ?? false);

  static const _phraseKeys = [
    LogicalKeyboardKey.digit1,
    LogicalKeyboardKey.digit2,
    LogicalKeyboardKey.digit3,
    LogicalKeyboardKey.digit4,
    LogicalKeyboardKey.digit5,
    LogicalKeyboardKey.digit6,
    LogicalKeyboardKey.digit7,
    LogicalKeyboardKey.digit8,
    LogicalKeyboardKey.digit9,
    LogicalKeyboardKey.digit0,
    LogicalKeyboardKey.minus,
    LogicalKeyboardKey.equal,
  ];

  bool _radioKey(LogicalKeyboardKey k) {
    final s = sim;
    if (s is! PlayerSim || s.over) return false;
    if (k == LogicalKeyboardKey.keyC) {
      toggleRadio();
      return true;
    }
    if (!_radioOpen) return false;
    if (k == LogicalKeyboardKey.escape) {
      toggleRadio();
      return true;
    }
    final i = _phraseKeys.indexOf(k);
    if (i < 0) return false;
    radioPick(Phrase.values[i]);
    return true;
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
    final say = {
      LogicalKeyboardKey.digit1: 'freeze',
      LogicalKeyboardKey.digit2: 'id',
      LogicalKeyboardKey.digit3: 'hands',
    };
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
    c.buttons = [
      if (s.inCar) _button(ControlId.brake, 'BRAKE'),
      if (s.canExit) _button(ControlId.exit, 'GET OUT'),
      if (s.canEnter) _button(ControlId.enter, 'CAR'),
      if (!s.inCar) ..._footButtons(s),
    ];
  }

  /// The buttons on foot, above the move stick: SHOUT ("Police! Drop it!") in missions
  /// with armed criminals, and HOLD BREATH up and to its right while a scoped rifle is
  /// in hand (phase 1 "Shout button" and "Sniper zoom").
  List<TouchButton> _footButtons(PlayerSim s) {
    if (s.over || s.player.out) return const [];
    return [
      if (s.canShout) _button(ControlId.shout, 'SHOUT'),
      if (_scopeInHand(s)) _button(ControlId.breath, 'BREATH'),
      // in cover with the gun: fire over it without looking
      if (s.cover != null && s.player.weapon == Weapon.gun) _button(ControlId.blind, 'BLIND'),
      // hurt or wounded, with a bandage left: hold to put it on
      if (s.canBandage) _button(ControlId.bandage, 'BANDAGE'),
    ];
  }

  /// A round button where the player's control layout puts [id], at its size.
  TouchButton _button(ControlId id, String label) {
    final c = controls, p = c.layout.center(id, c.screen.width, c.screen.height);
    return TouchButton(id.name, p.x, p.y, c.layout.radius(id), label);
  }

  /// Sets [_footButtons] as the on-screen buttons, only when they change.
  void _setFootButtons(PlayerSim s) {
    final c = controls, want = _footButtons(s);
    final have = c.buttons;
    if (have.length == want.length &&
        [
          for (var i = 0; i < want.length; i++)
            have[i].id == want[i].id && have[i].x == want[i].x && have[i].y == want[i].y && have[i].r == want[i].r,
        ].every((x) => x)) {
      return;
    }
    c.buttons = want;
  }

  static bool _scopeInHand(PlayerSim s) => s.firearm.scope && s.player.weapon == Weapon.gun && !s.player.out && !s.over;

  @override
  void update(double dt) {
    if (PerfMeter.enabled) perf.frame(dt);
    final s = sim;
    if (s is ChaseSim && s.demo && (session.screen.value == Screen.menu || session.screen.value == Screen.controls)) {
      _advance(dt, s.step);
      if (s.demoDone) {
        _clearWorld();
        final next = ChaseSim.fromJson(chaseMap, demo: true);
        sim = next;
        world.add(ChaseView(next));
      }
      _syncCamera();
    } else if (s != null && session.screen.value == Screen.playing) {
      if (s is ChaseSim) {
        _chaseButtons(s);
      } else if (s is PlayerSim) {
        _setFootButtons(s);
      }
      if (s is PlayerSim) controls.fill(s.input);
      _advance(dt, s.step);
      if (s is CombatSim) {
        _playSounds(s);
        if (s is PlayerSim) {
          _buzz(s);
          final w = s.player.weapon;
          session.held.value = w;
          if (w != _lastHeld) session.weapon.value = w; // switching in a mission changes the start weapon
          _lastHeld = w;
          final a = s.ammo;
          // no ammo readout or Reload button while driving
          session.ammo.value = s is ChaseSim && s.inCar
              ? null
              : (mag: a.mag, size: a.gun.mag, spare: a.reserve, reloading: a.reloading);
        }
        _checkEnd(s, dt);
      }
      _syncCamera();
      if (s is SubwaySim) refreshSubwayUi();
      if (s is RaidSim) refreshRaidUi();
      refreshRadioUi();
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

  /// Hits taken and whether the player was down at the last frame, for the buzz.
  int _lastPains = 0;
  bool _wasDown = false;

  /// A light buzz for each hit the player takes and a heavy one when they go down
  /// (phase 1 "Feedback"). Android haptics need no permission.
  void _buzz(PlayerSim s) {
    final down = s.player.out;
    if (session.vibrate.value) {
      if (down && !_wasDown) {
        HapticFeedback.heavyImpact();
      } else if (s.pains > _lastPains && !down) {
        HapticFeedback.lightImpact();
      }
    }
    _lastPains = s.pains;
    _wasDown = down;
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
