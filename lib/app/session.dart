import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../game/input/control_layout.dart';
import '../services/save_service.dart';
import '../sim/combat/weapons.dart';
import '../sim/combat/wounds.dart';
import '../sim/config/difficulty.dart';
import '../sim/missions/crew_sim.dart';

/// Which screen is up around the game.
enum Screen { menu, playing, paused, ended, controls }

/// The main menu's right-hand panels. Story mode is not in version 1.
enum MenuPanel { scenes, loadout, howto, settings }

/// A mission's saved result: cleared, best time in seconds, hardest difficulty cleared.
typedef Clear = ({double best, Difficulty? diff});

/// App state outside the simulation, as ValueNotifiers (the plan's session controller).
/// Widgets listen to these; the game writes them.
/// What the HUD shows of the gun's rounds; see [Session.ammo].
typedef AmmoCount = ({int mag, int size, int spare, bool reloading});

class Session {
  Session(this.saves)
      : difficulty = ValueNotifier(Difficulty.fromSave(saves.readString(SaveService.difficultyKey))),
        firearm = ValueNotifier(Firearm.fromSave(saves.readString(SaveService.gunKey))),
        armour = ValueNotifier(Armour.fromSave(saves.readString(SaveService.armourKey))),
        muted = ValueNotifier(saves.readJson(SaveService.settingsKey)['muted'] == true),
        vibrate = ValueNotifier(saves.readJson(SaveService.settingsKey)['vibrate'] != false),
        shake = ValueNotifier(saves.readJson(SaveService.settingsKey)['shake'] != false),
        controls = ValueNotifier(ControlLayout.fromJson(saves.readJson(SaveService.controlsKey)));

  final SaveService saves;

  final ValueNotifier<Screen> screen = ValueNotifier(Screen.menu);
  final ValueNotifier<MenuPanel> menuPanel = ValueNotifier(MenuPanel.scenes);
  final ValueNotifier<Difficulty> difficulty;
  final ValueNotifier<Firearm> firearm;

  /// Armour worn into every scene (phase 2 "Wounds and armour").
  final ValueNotifier<Armour> armour;
  final ValueNotifier<bool> muted;

  /// Buzz the phone when the player is hit or goes down. On unless turned off.
  final ValueNotifier<bool> vibrate;

  /// Shake the view on crashes and when rounds crack past. On unless turned off.
  final ValueNotifier<bool> shake;

  /// Where the player has moved and sized the on-screen controls.
  final ValueNotifier<ControlLayout> controls;

  /// What each mission starts with in your hand (the loadout's "Start holding"); switching
  /// weapons in a mission changes it too, like the web game's `currentWeapon`.
  final ValueNotifier<Weapon> weapon = ValueNotifier(Weapon.gun);

  /// The weapon in the player's hand right now, for the HUD button.
  final ValueNotifier<Weapon> held = ValueNotifier(Weapon.gun);

  /// The gun's rounds right now, for the HUD: in the magazine, a full magazine, spare
  /// rounds, and whether a reload is under way. Null outside a mission.
  final ValueNotifier<AmmoCount?> ammo = ValueNotifier(null);

  /// Id of the mission being played ('standoff', 'bank'...).
  String? mission;

  /// Stats from the last mission that ended.
  MissionStats? lastStats;

  /// The web game's scene numbers, which key the saved progress.
  static const sceneNumbers = {'standoff': 1, 'chase': 2, 'bank': 3, 'subway': 4, 'raid': 5, 'docks': 6};

  /// Mission ids in scene order.
  static const missions = ['standoff', 'chase', 'bank', 'subway', 'raid', 'docks'];

  /// The campaign's next mission after [id]: standoff, chase, bank, subway, raid, then back
  /// to the standoff (the web game's `lastScene % 5 + 1`; the docks lead back there too).
  static String nextMission(String id) {
    final n = sceneNumbers[id] ?? 1;
    return missions[n >= 5 ? 0 : n];
  }

  /// The end screen's buttons, worded like the web game's `showEnd`.
  static String replayLabel(String id) => switch (id) {
        'chase' => 'Replay chase',
        'bank' => 'Replay bank heist',
        'subway' => 'Replay subway',
        'raid' => 'Replay raid',
        'docks' => 'Replay docks',
        _ => 'Play again',
      };
  static String nextLabel(String id) => switch (id) {
        'chase' => 'Next: Bank heist',
        'bank' => 'Next: Subway',
        'subway' => 'Next: The raid',
        'raid' || 'docks' => 'Back to the standoff',
        _ => 'Next: Car chase',
      };

  /// Saved results by mission id, for the scene cards.
  Map<String, Clear> clears() {
    final progress = saves.readJson(SaveService.progressKey);
    return {
      for (final id in missions)
        if (progress['${sceneNumbers[id]}'] case {'done': true} && final Map r)
          id: (
            best: r['best'] is num ? (r['best'] as num).toDouble() : 0,
            diff: Difficulty.values.asNameMap()[r['diff']],
          ),
    };
  }

  /// Records a won mission: best time and the hardest difficulty cleared. Port of `saveClear`.
  void saveClear(String id, double time) {
    final n = sceneNumbers[id];
    if (n == null) return;
    final progress = saves.readJson(SaveService.progressKey);
    final cur = progress['$n'];
    final prevDiff = cur is Map ? Difficulty.values.asNameMap()[cur['diff']] : null;
    final prevBest = cur is Map && cur['best'] is num ? (cur['best'] as num).toDouble() : null;
    final d = difficulty.value;
    progress['$n'] = {
      'done': true,
      'best': prevBest == null || prevBest <= 0 ? time : math.min(prevBest, time),
      'diff': (prevDiff != null && prevDiff.index > d.index ? prevDiff : d).name,
    };
    saves.writeJson(SaveService.progressKey, progress);
  }

  void setDifficulty(Difficulty d) {
    difficulty.value = d;
    saves.writeString(SaveService.difficultyKey, d.name);
  }

  void setFirearm(Firearm f) {
    firearm.value = f;
    saves.writeString(SaveService.gunKey, f.name);
  }

  void setArmour(Armour a) {
    armour.value = a;
    saves.writeString(SaveService.armourKey, a.name);
  }

  void toggleMute() {
    muted.value = !muted.value;
    final s = saves.readJson(SaveService.settingsKey)..['muted'] = muted.value;
    saves.writeJson(SaveService.settingsKey, s);
  }

  void toggleVibrate() {
    vibrate.value = !vibrate.value;
    final s = saves.readJson(SaveService.settingsKey)..['vibrate'] = vibrate.value;
    saves.writeJson(SaveService.settingsKey, s);
  }

  void toggleShake() {
    shake.value = !shake.value;
    final s = saves.readJson(SaveService.settingsKey)..['shake'] = shake.value;
    saves.writeJson(SaveService.settingsKey, s);
  }

  /// Keeps and saves a new control layout.
  void setControls(ControlLayout l) {
    controls.value = l;
    saves.writeJson(SaveService.controlsKey, l.toJson());
  }
}
