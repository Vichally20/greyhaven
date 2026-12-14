import 'dart:math' as math;

import '../combat/cover.dart';
import '../combat/radio.dart';
import '../combat/weapons.dart';
import '../combat/combat_sim.dart';
import '../combat/shout.dart';
import '../combat/suppression.dart';
import '../combat/wounds.dart';
import '../core/angles.dart';
import '../core/geometry.dart';
import '../core/v2.dart';
import '../events.dart';
import '../entities/character.dart';
import '../entities/shots.dart';
import '../input.dart';
import '../world/map_data.dart';
import 'mission_stats.dart';

/// A combat mission with a player on foot: every mission except the setup check.
/// Holds the player, the input the game layer fills in before each step, and the
/// end-screen result.
abstract class PlayerSim extends CombatSim {
  PlayerSim({super.difficulty, super.firearm, super.seed});

  late final Character player;

  /// Filled by the game layer before each step.
  final PlayerInput input = PlayerInput();

  /// Set when the mission ends, for the end screen.
  MissionStats? result;

  /// Reads the one-shot weapon and reload requests from [input] and advances a reload.
  void handleWeaponInput(double dt) {
    final sel = input.selectWeapon;
    if (sel != null) {
      setWeapon(player, sel);
    } else if (input.cycleWeapon) {
      setWeapon(player, player.weapon.next);
    }
    if (input.reload) reload(player);
    tickAmmo(dt, slow: player.armHit);
    tickBandage(dt);
    // recoil eases back once the burst is over
    final p = player;
    if (p.recoil != 0 && time - (p.lastShotT ?? -9) > firearm.burstGap) {
      p.recoil *= math.exp(-dt / Handling.settle);
      if (p.recoil.abs() < 1e-4) p.recoil = 0;
    }
    tickScope(dt);
    shoutCool = math.max(0, shoutCool - dt);
    shoutT = math.max(0, shoutT - dt);
    if (input.shout && canShout && !p.out && shoutCool <= 0) shout();
  }

  // ------------------------------------------------------------------ wounds and armour

  /// Bandages left this scene.
  int bandages = Wounds.bandages;

  /// Seconds the bandage button has been held (0 = not bandaging).
  double bandageT = 0;
  bool _bandageDone = false;

  /// Putting on a bandage: the player stands still and holds fire.
  bool get bandaging => bandageT > 0;

  /// Hurt or wounded, so a bandage would help.
  bool get playerHurt => player.legHit || player.armHit || player.hp < player.maxhp;

  /// The mission lets the player bandage now (not from a car).
  bool get bandageHere => true;

  /// The BANDAGE button shows.
  bool get canBandage => bandageHere && bandages > 0 && playerHurt && !player.out && !over;

  /// Puts on [a] for this scene: its plates, and the speed it leaves.
  void wear(Armour a) {
    player
      ..plates = a.plates
      ..plateWear = 0
      ..armourPace = a.pace;
  }

  /// Holding the bandage button ([PlayerInput.bandage]) for [Wounds.bandageTime] seconds
  /// clears the player's wounds and gives back [Wounds.bandageHeal] health. Let go and it
  /// starts again; keep holding after one and nothing more happens until it is let go.
  void tickBandage(double dt) {
    if (!input.bandage) _bandageDone = false;
    if (!input.bandage || _bandageDone || !canBandage) {
      bandageT = 0;
      return;
    }
    bandageT += dt;
    if (bandageT < Wounds.bandageTime) return;
    final p = player;
    bandages--;
    bandageT = 0;
    _bandageDone = true;
    p
      ..legHit = false
      ..armHit = false
      ..hp = math.min(p.maxhp, p.hp + Wounds.bandageHeal);
    sfx(Sfx.ping);
    toast(bandages == 0 ? 'Bandaged. That was the last one' : 'Bandaged. $bandages left', 1.6);
  }

  // ------------------------------------------------------------------ phase 3

  /// Smarter criminals and unpredictable civilians: shields, barricades, tripwires, running
  /// upstairs, the backup call, panicking, freezing and armed civilians. Off unless the
  /// game turns it on (tests and the menu demo leave it off).
  bool smart = false;

  /// Turns them on; the raid also lays its tripwires and arms a civilian here.
  void enableSmarts() => smart = true;

  // ------------------------------------------------------------------ shout

  /// Seconds before the next shout, and left of the "POLICE! DROP IT!" bubble.
  double shoutCool = 0, shoutT = 0;

  /// Times the player has shouted.
  int shouts = 0;

  /// Criminals the player hit with a gun after they had given up (each counted once):
  /// unauthorized force.
  final Set<Character> abused = {};
  int get unauthorized => abused.length;

  /// Missions with armed criminals to shout at say true (not the subway).
  bool get canShout => false;

  /// The armed, free criminals who hear a shout now (within [Shout.range], with a clear
  /// line to the player), each with whether they already knew the player was there.
  List<(Character, bool aware)> hearShout() => const [];

  /// Civilians who hear a shout (missions with unpredictable civilians): they get down,
  /// get moving, or drop a gun.
  void shoutCivilians() {}

  /// [e] heard the shout and gave up.
  void complied(Character e) {}

  /// [e] heard the shout and refused; they turn to fight.
  void defied(Character e) {}

  /// "Police! Drop it!": every criminal who hears gets one chance to give up
  /// ([shoutChance]); the rest turn to fight. Then [Shout.cooldown] s before the next.
  void shout() {
    shoutCool = Shout.cooldown;
    shoutT = Shout.showTime;
    shouts++;
    shoutCivilians();
    final heard = hearShout();
    var gave = 0;
    for (final (e, aware) in heard) {
      if (rng.next() < shoutChance(e, aware: aware)) {
        complied(e);
        gave++;
      } else {
        defied(e);
      }
    }
    if (heard.isNotEmpty && gave == 0) {
      toast(heard.length == 1 ? 'They did not drop the gun' : 'Nobody dropped their gun', 1.4);
    }
  }

  /// A gun round from the player hit [e], who had already given up: unauthorized force.
  /// Counted once per person, with a warning. The mission still applies the damage.
  void noteUnauthorized(Character e) {
    if (abused.add(e)) toast('Unauthorized force: they had surrendered', 2.2);
  }

  /// True while the player aims a scoped rifle: the camera pulls out and the sight sways.
  bool get scoped {
    final p = player;
    return firearm.scope && p.weapon == Weapon.gun && p.aiming && !p.out;
  }

  /// How far the camera should pull out now: [Scope.zoom] while [scoped], else 1.
  double get scopeZoom => scoped ? Scope.zoom : 1;

  /// Breath left for steadying the scope, 1 = full.
  double breath = 1;

  /// Seconds left winded after running out of breath: the sway is worse and the breath
  /// cannot be held again until it is over.
  double windedT = 0;

  /// True while the player is holding their breath this step.
  bool holdingBreath = false;

  /// Clock for the sway's slow figure-of-eight.
  double _swayT = 0;

  /// Moves the scope's sway and the breath. Holding breath (the button or Shift) while
  /// scoped calms the sway to [Scope.held] for up to [Scope.breathTime] s; running out
  /// leaves you winded for [Scope.windedTime] s with the sway at [Scope.windedShare].
  void tickScope(double dt) {
    final p = player;
    windedT = math.max(0, windedT - dt);
    holdingBreath = scoped && input.holdBreath && breath > 0 && windedT <= 0;
    if (holdingBreath) {
      breath = math.max(0, breath - dt / Scope.breathTime);
      if (breath <= 0) windedT = Scope.windedTime;
    } else if (windedT <= 0) {
      breath = math.min(1, breath + dt / Scope.refillTime);
    }
    var target = 0.0;
    if (scoped) {
      _swayT += dt;
      final share = holdingBreath
          ? Scope.held
          : windedT > 0
          ? Scope.windedShare
          : 1.0;
      // two slow waves that never quite repeat
      final wave = 0.65 * math.sin(_swayT * 1.7) + 0.35 * math.sin(_swayT * 2.9 + 1.3);
      target = Scope.sway * share * wave;
    }
    // ease toward the target, so holding or letting go of breath does not snap the sight
    p.sway += (target - p.sway) * math.min(1.0, 8 * dt);
    if (p.sway.abs() < 1e-5 && target == 0) p.sway = 0;
  }

  /// Seconds the player has stood at a resupply point (a car boot, a squad mate).
  double resupplyT = 0;

  /// Counts time standing at a resupply point while [near]; true once 1 s has passed,
  /// then starts counting again. Leaving resets it.
  bool standToResupply(bool near, double dt) {
    if (!near) {
      resupplyT = 0;
      return false;
    }
    resupplyT += dt;
    if (resupplyT < 1) return false;
    resupplyT = 0;
    return true;
  }

  // ------------------------------------------------------------------ cover

  /// What the player is in cover behind, or null.
  CoverHold? cover;

  /// Seconds the player has walked into an obstacle, toward snapping against it.
  double _pushT = 0;

  /// Whether the "in cover" tip has shown this mission.
  bool _coverTipped = false;

  /// Obstacles the player can take cover behind. Missions without any say none.
  Iterable<Box> get coverBoxes => const [];

  /// In cover and aiming: leaning out over it.
  bool get leaning => cover != null && player.aiming;

  /// In cover and not aiming: crouched, hidden from anyone on its far side.
  bool get ducked => cover != null && !player.aiming;

  /// Holding BLIND (or F) in cover with the gun: firing over it without looking.
  bool get blindFiring => ducked && input.blind && player.weapon == Weapon.gun && !player.out;

  @override
  double extraSpread(Character p) => p.isPlayer && blindFiring ? Cover.blindSpread : 0;

  /// Crouched in cover, near misses rattle you less.
  @override
  double suppressGain(Character c) => identical(c, player) && ducked ? Suppress.coverShare : 1;

  /// [steerPlayer] with cover: slower and no sprint while crouched behind something, then
  /// snaps into or out of cover. Returns true when the player fires this step, including
  /// firing blind.
  bool steer(
    double speed,
    double dt,
    void Function(Character) collide, {
    double camX = 0,
    double camY = 0,
    double zoom = 1,
    bool canMove = true,
  }) {
    final p = player, inCover = cover != null, sprint = input.sprint;
    if (inCover) input.sprint = false;
    final firing = steerPlayer(
      p,
      input,
      inCover ? speed * Cover.crawl : speed,
      dt,
      collide,
      camX: camX,
      camY: camY,
      zoom: zoom,
      canMove: canMove && !bandaging,
    );
    input.sprint = sprint;
    tickCover(dt);
    return !bandaging && (firing || blindFiring);
  }

  /// Snaps the player against an obstacle they keep walking into, and out again when they
  /// push away from it or slide off its end. Crouched, they face it.
  void tickCover(double dt) {
    final p = player;
    if (p.out) {
      cover = null;
      _pushT = 0;
      return;
    }
    var mx = input.moveX, my = input.moveY;
    final ml = math.sqrt(mx * mx + my * my);
    final pushing = p.moving && ml > 0.3;
    if (pushing) {
      mx /= ml;
      my /= ml;
    }
    final c = cover;
    if (c == null) {
      if (!pushing || p.aiming) {
        _pushT = 0;
        return;
      }
      for (final b in coverBoxes) {
        final f = faceOf(b, p.x, p.y);
        if (f == null || f.d > p.r + 2 || -(mx * f.nx + my * f.ny) < Cover.snapPush) continue;
        _pushT += dt;
        if (_pushT >= Cover.snapTime) {
          cover = CoverHold(b, f.nx, f.ny);
          _pushT = 0;
          if (!_coverTipped) {
            _coverTipped = true;
            toast('In cover. Aim to lean out; hold BLIND to fire over it', 2.4);
          }
        }
        return;
      }
      _pushT = 0;
      return;
    }
    final f = faceOf(c.box, p.x, p.y);
    if (f == null || f.d > p.r + 4 || (pushing && mx * f.nx + my * f.ny > Cover.leavePush)) {
      cover = null;
      return;
    }
    c
      ..nx = f.nx
      ..ny = f.ny;
    if (!p.aiming) p.ang = angTo(0, 0, -f.nx, -f.ny);
  }

  /// [clearLine] for sight or a shot between [a] and [b], with the player's cover: while
  /// crouched it blocks lines to the player across it, low or not; while leaning out it
  /// no longer does.
  bool coverClear(V2 a, V2 b, List<Box> boxes) {
    final c = cover;
    final mine = c != null && (identical(a, player) || identical(b, player));
    for (final s in boxes) {
      if (mine && identical(s, c.box)) continue;
      if (segRect(a.x, a.y, b.x, b.y, s)) return false;
    }
    if (mine && !leaning) return !segRect(a.x, a.y, b.x, b.y, c.box);
    return true;
  }

  /// Whether [b], now inside the obstacle [s], stops there. The player's own rounds pass
  /// over their cover, and so do others' near them while they lean out; battle-rifle and
  /// sniper rounds go through wood, losing some damage.
  bool stopsBullet(Bullet b, Box s) {
    final c = cover;
    if (c != null && identical(s, c.box)) {
      if (identical(b.owner, player)) return false;
      if (leaning && math.sqrt(math.pow(player.x - b.x, 2) + math.pow(player.y - b.y, 2)) < Cover.openReach) {
        return false;
      }
    }
    if ((b.gun?.pierce ?? false) && matterOf(s) == Matter.wood) {
      if (!b.pierced.contains(s)) {
        b.pierced.add(s);
        b.dmg *= Cover.woodKeep;
        spark(b.x, b.y, color: SparkColors.wood, n: 4);
      }
      return false;
    }
    return true;
  }

  // ------------------------------------------------------------------ radio

  /// Everything said on the radio, oldest first (phase 2 "Radio panel").
  final List<RadioLine> radioLog = [];

  /// Counts every message, so the game layer can tell when the log changed.
  int radioSeq = 0;

  /// One-off favours already asked for in this scene.
  final Set<Phrase> radioSpent = {};

  /// Who answers you: a squad mate, 'Officer' or 'Dispatch'.
  String get radioPartner => 'Dispatch';

  /// Puts a message on the radio; [urgent] ones also show on screen.
  void radioIn(String who, Phrase phrase, [String detail = '', bool urgent = false]) {
    if (over) return;
    final line = RadioLine(who, phrase, time, detail);
    radioLog.add(line);
    if (radioLog.length > Radio.keep) radioLog.removeAt(0);
    radioSeq++;
    if (who != 'You') sfx(Sfx.radio); // static as it comes in (your own send plays it once)
    if (urgent) toast(line.text, 2.2);
  }

  /// You send [p]; the scene acts on it and your partner answers.
  void radioSay(Phrase p) {
    if (over || player.out) return;
    radioIn('You', p);
    final (who, detail) = hearRadio(p);
    radioIn(who, p, detail, true); // its static covers your send and the answer
  }

  /// Whether [p] was a one-off favour already used here.
  bool spent(Phrase p) => radioSpent.contains(p);

  /// Acts on [p] and returns who answers and what they add. The base answers Status with
  /// [statusReport], sends a medic with a bandage once for Officer down, and otherwise
  /// says there is nobody to do it. Scenes override for their partners.
  (String, String) hearRadio(Phrase p) {
    switch (p) {
      case Phrase.status:
        return (radioPartner, statusReport());
      case Phrase.officerDown:
        return (radioPartner, medic());
      default:
        return (radioPartner, 'No units in position for that.');
    }
  }

  /// "Officer down": a medic drops one extra bandage, once a scene.
  String medic() {
    if (!radioSpent.add(Phrase.officerDown)) return 'The medic has been and gone.';
    bandages += Radio.medicBandages;
    return 'Medic on the way. An extra bandage for you.';
  }

  /// Uses the one-off favour [p], or returns false when it is already spent.
  bool spend(Phrase p) => radioSpent.add(p);

  /// What's left, for "Status".
  String statusReport() => 'All quiet.';
}
