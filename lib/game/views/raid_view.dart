import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flame/components.dart';
import 'package:flutter/painting.dart';

import '../../sim/ai/smarts.dart';
import '../../sim/combat/suppression.dart';
import '../../sim/combat/weapons.dart';
import '../../sim/core/angles.dart';
import '../../sim/entities/character.dart';
import '../../sim/missions/raid.dart';
import '../grayhaven_game.dart';
import 'actors.dart';
import 'raid_art.dart';

/// Sprite frame for the player and Bravo team. Port of `raidFrame`.
String raidFrame(Character c) {
  final step = 1 + (c.anim * 13).floor() % 8;
  if ((c is SquadMate && c.downed) || (c.isPlayer && c.out)) return 'swat/dead';
  if (c.fireT > 0) return 'swat/fire';
  if (c.aiming) return c.moving ? 'swat/aimwalk_$step' : 'swat/aim';
  if (c.moving) return 'swat/walk_$step';
  return 'swat/idle_${1 + (c.anim * 1.6).floor() % 2}';
}

/// Draws [RaidSim] (the raid or the docks) in world coordinates; the camera supplies the
/// scroll. Same layer order as the web game's `raidRender`. Views only read the sim.
class RaidView extends Component with HasGameReference<GrayhavenGame> {
  RaidView(this.sim);

  final RaidSim sim;
  final ActorPainter _a = ActorPainter();
  final List<ui.Image> _bgs = [];
  late final Rect _bgDst;
  final List<Character> _sorted = [];
  final Paint _plain = Paint()..filterQuality = FilterQuality.medium;
  final Paint _fill = Paint();
  final Paint _stroke = Paint()..style = PaintingStyle.stroke;
  final Map<String, TextPainter> _labels = {};

  late final Paint _vignette = Paint()
    ..shader = ui.Gradient.radial(
      const Offset(viewW / 2, viewH / 2),
      viewH * 0.95,
      const [Color(0x00000000), Color(0x00000000), Color(0x7A000000)],
      const [0, 0.42 / 0.95, 1],
    );

  final Paint _glow = Paint()..blendMode = BlendMode.plus;

  /// On the night docks, each gunshot briefly lights the ground around the gun (phase 1
  /// "Feedback"). [Character.fireT] is the muzzle-flash time every shooter already has.
  void _muzzleLight(Canvas canvas) {
    for (final c in _sorted) {
      if (c.fireT <= 0 || c.dead || (c.isPlayer && c.weapon == Weapon.taser)) continue;
      final k = math.min(1.0, c.fireT / 0.09);
      final x = c.x + dirX(c.ang) * 26, y = c.y + dirY(c.ang) * 26;
      _glow.shader = ui.Gradient.radial(
        Offset(x, y),
        150,
        [Color.fromRGBO(255, 190, 110, 0.32 * k), Color.fromRGBO(255, 150, 70, 0.12 * k), const Color(0x00000000)],
        const [0, 0.35, 1],
      );
      canvas.drawCircle(Offset(x, y), 150, _glow);
    }
  }

  @override
  Future<void> onLoad() async {
    _bgDst = Rect.fromLTWH(0, 0, sim.width, sim.height);
    if (sim.docks) {
      final sizes = <String, (double, double)>{
        for (final e in (game.docksMap['carSizes'] as Map<String, dynamic>).entries)
          e.key: ((e.value[0] as num).toDouble(), (e.value[1] as num).toDouble()),
      };
      _bgs.add(bakeDocks(sim.floors[0], sim.boat!, game.vehicles, sizes, 1));
    } else {
      final view = ui.PlatformDispatcher.instance.views.first;
      final px = view.physicalSize;
      final k = math.min(px.width / viewW, px.height / viewH).clamp(1.0, 1.25);
      for (final f in sim.floors) {
        _bgs.add(bakeRaidFloor(f, sim.stair!, k));
      }
    }
  }

  @override
  void onRemove() {
    for (final b in _bgs) {
      b.dispose();
    }
    _bgs.clear();
    super.onRemove();
  }

  TextPainter _label(String text, Color color, {double size = 11, FontWeight weight = FontWeight.w700}) {
    if (_labels.length > 80) _labels.clear(); // bleed-out countdowns change every second
    return _labels.putIfAbsent('$text|${color.toARGB32()}|$size', () {
      return TextPainter(
        text: TextSpan(
          text: text,
          style: TextStyle(color: color, fontSize: size, fontWeight: weight),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
    });
  }

  /// Text centred on x with its baseline at y, like canvas `fillText`.
  void _text(
    Canvas canvas,
    String s,
    double x,
    double y,
    Color c, {
    double size = 11,
    FontWeight weight = FontWeight.w700,
  }) {
    final tp = _label(s, c, size: size, weight: weight);
    tp.paint(canvas, Offset(x - tp.width / 2, y - tp.computeDistanceToActualBaseline(TextBaseline.alphabetic)));
  }

  void _dashedCircle(Canvas canvas, double x, double y, double r, double on, double off) {
    final rect = Rect.fromCircle(center: Offset(x, y), radius: r);
    final a1 = on / r, a2 = off / r;
    for (var a = 0.0; a < 2 * math.pi; a += a1 + a2) {
      canvas.drawArc(rect, a, math.min(a1, 2 * math.pi - a), false, _stroke);
    }
  }

  void _dashedRect(Canvas canvas, Rect r) {
    void seg(Offset a, Offset b) {
      final d = (b - a).distance, u = (b - a) / d;
      for (var t = 0.0; t < d; t += 9) {
        canvas.drawLine(a + u * t, a + u * math.min(d, t + 5), _stroke);
      }
    }

    seg(r.topLeft, r.topRight);
    seg(r.topRight, r.bottomRight);
    seg(r.bottomRight, r.bottomLeft);
    seg(r.bottomLeft, r.topLeft);
  }

  @override
  void render(Canvas canvas) {
    if (_bgs.isEmpty) return;
    final f = sim.floor, p = sim.player;
    final camX = sim.cam.x.roundToDouble(), camY = sim.cam.y.roundToDouble();
    _fill.color = const Color(0xFF1A1C18);
    canvas.drawRect(Rect.fromLTWH(camX - 10, camY - 10, sim.cam.w + 20, sim.cam.h + 20), _fill);
    final bg = _bgs[sim.docks ? 0 : sim.cur];
    canvas.drawImageRect(bg, Rect.fromLTWH(0, 0, bg.width.toDouble(), bg.height.toDouble()), _bgDst, _plain);

    // doors: open ones swung into the room, closed ones with a brass knob
    for (final d in f.doors) {
      if (d.open) {
        _fill.color = const Color(0xFF6B4E36);
        canvas.save();
        canvas.translate(d.x + 4, d.y + d.h / 2);
        canvas.rotate(d.side < 0 ? -1.2 : 1.2);
        canvas.drawRect(const Rect.fromLTWH(0, -3, 54, 6), _fill);
        canvas.restore();
      } else {
        _fill.color = const Color(0xFF8A6A4A);
        canvas.drawRect(Rect.fromLTWH(d.x, d.y + 3, d.w, d.h - 6), _fill);
        _fill.color = const Color(0xFFC9A227);
        canvas.drawCircle(Offset(d.x + d.w - 10, d.y + d.h / 2), 3, _fill);
        if (d.barred) {
          // furniture shoved against it from inside: dark planks across, one per kick left
          _stroke
            ..color = const Color(0xFF3B2A1C)
            ..strokeWidth = 4;
          for (var k = 0; k < d.bars; k++) {
            final x = d.x + 8 + k * (d.w - 16) / 2;
            canvas.drawLine(Offset(x - 6, d.y + 1), Offset(x + 6, d.y + d.h - 1), _stroke);
          }
        }
      }
    }

    // tripwires: a glint of wire between two pins, seen once you are close (or told)
    for (final w in f.wires) {
      if (w.tripped) continue;
      final near = segDist(p.x, p.y, w.a.x, w.a.y, w.b.x, w.b.y) < Smarts.wireSee;
      if (!w.seen && !near) continue;
      _stroke
        ..color = w.seen ? const Color(0xE6F0C060) : const Color(0x99D8D4C8)
        ..strokeWidth = 1.4;
      canvas.drawLine(Offset(w.a.x, w.a.y), Offset(w.b.x, w.b.y), _stroke);
      _fill.color = const Color(0xFF6E6A5E);
      canvas
        ..drawCircle(Offset(w.a.x, w.a.y), 2.5, _fill)
        ..drawCircle(Offset(w.b.x, w.b.y), 2.5, _fill);
    }

    // suspects' sight cones while unaware (220 px, 120 degrees)
    _fill.color = const Color(0x1AFFD678);
    for (final e in f.people) {
      if (!e.live || e.alert || e.stun > 0 || e.gone) continue;
      canvas.drawArc(
        Rect.fromCircle(center: Offset(e.x, e.y), radius: 220),
        e.look - math.pi / 2 - 1.05,
        2.1,
        true,
        _fill,
      );
    }

    // stack markers during a breach
    final b = sim.breach;
    if (b != null && b.phase == BreachPhase.stack) {
      _stroke
        ..color = const Color(0xCC5FD39A)
        ..strokeWidth = 2;
      for (final s in sim.activeSquad) {
        final at = s.task?.at;
        if (at != null) _dashedCircle(canvas, at.x, at.y, 16, 5, 4);
      }
    }

    _sorted
      ..clear()
      ..add(p);
    for (final s in sim.squad) {
      if (s.floor == sim.cur) _sorted.add(s);
    }
    for (final e in f.people) {
      if (!e.gone) _sorted.add(e);
    }
    for (final c in f.civs) {
      if (c.state != CivState.safe) _sorted.add(c);
    }
    _sorted.sort((a, b) => a.y.compareTo(b.y));
    for (final c in _sorted) {
      if (!c.dead) _a.shadow(canvas, c);
      final String key;
      if (c.team == Team.cop) {
        key = raidFrame(c);
      } else if (c.dead) {
        key = c.deadKey;
      } else if (c is RaidCiv) {
        key = c.state == CivState.kneel || c.state == CivState.frozen
            ? '${c.type}/${(c.anim * 1.2).floor() % 2 == 1 ? 'up_2' : 'up'}'
            : c.moving
            ? '${c.type}/walk_${1 + (c.anim * 14).floor() % 8}'
            : '${c.type}/idle_1';
      } else if (c is Suspect && c.disguised) {
        // an accomplice still dressed as a hostage
        key = c.surrendered || c.cuffed
            ? '${c.type}/up'
            : c.moving
            ? '${c.type}/walk_${1 + (c.anim * 14).floor() % 8}'
            : '${c.type}/idle_1';
      } else if (c.surrendered) {
        key = '${c.type}/surrender';
      } else {
        key = frameKey(c);
      }
      final downed = c is SquadMate && c.downed && !c.dead;
      game.atlasFor(c, sim.faction).draw(canvas, key, c.x, c.y, c.ang, charWidth, opacity: downed ? 0.85 : 1);
    }

    for (final c in _sorted) {
      _a.leaderCap(canvas, c);
      _a.bark(canvas, c);
      _a.hitRing(canvas, c);
      if (c is Suspect) {
        _a.stun(canvas, c, sim.time);
        if (c.dead) {
          _a.bodyTag(canvas, c, 'DEAD', const Color(0xFFC9C4B5));
        } else if (c.cuffed) {
          _a.bodyTag(canvas, c, 'CUFFED', const Color(0xFF5FD39A));
        } else if (c.surrendered) {
          _a.bodyTag(canvas, c, 'GAVE UP', const Color(0xFFF0A050));
        } else if (!sim.hidden(c)) {
          _a.intent(canvas, c);
        }
        if (c.live && c.disguised) _a.heldGun(canvas, c);
        if (c.live && !sim.hidden(c)) {
          if (c.alert && c.seeT > 0) _a.headMark(canvas, c, '!', const Color(0xFFFF7A6B));
          if (c.boss) {
            _text(
              canvas,
              c.dutch ? (c.fleeing ? 'KOVAČ, RUNNING!' : 'KOVAČ') : 'VALDEZ',
              c.x,
              c.y - 42,
              const Color(0xFFFF7A6B),
            );
          }
        }
      } else if (c is SquadMate) {
        final name = c.short;
        _text(
          canvas,
          c.dead
              ? '$name KIA'
              : c.downed
              ? '$name DOWN ${c.bleed.ceil()}s'
              : name,
          c.x,
          c.y - 30,
          c.downed ? const Color(0xFFFF7A6B) : const Color(0xFF8FD3FF),
        );
        if (c.downed && !c.dead && c.reviveT > 0) {
          _stroke
            ..color = const Color(0xFF5FD39A)
            ..strokeWidth = 3;
          canvas.drawArc(
            Rect.fromCircle(center: Offset(c.x, c.y), radius: 22),
            -math.pi / 2,
            math.pi * 2 * c.reviveT / 1.6,
            false,
            _stroke,
          );
        }
      } else if (c is RaidCiv && c.state == CivState.armed) {
        _a.heldGun(canvas, c);
      } else if (c is RaidCiv && c.state == CivState.kneel) {
        _stroke
          ..color = const Color(0xCC5FD39A)
          ..strokeWidth = 2;
        _dashedCircle(canvas, c.x, c.y, 22, 4, 4);
      }
    }

    if (!p.out) {
      _a.playerMarker(canvas, p);
      _a.aimLine(canvas, p, sim.firearm, spread: sim.gunSpread(p));
    }
    if (sim.panel == RaidPanel.door) {
      final nd = sim.nearDoor();
      if (nd != null) {
        _stroke
          ..color = const Color(0xFFF1EFE6)
          ..strokeWidth = 2;
        _dashedRect(canvas, Rect.fromLTWH(nd.x - 4, nd.y - 4, nd.w + 8, nd.h + 8));
      }
    }
    if (sim.docks) _muzzleLight(canvas);
    _a.shots(canvas, sim.bullets);
    _a.sparks(canvas, sim.fx);
    for (final fl in sim.flash) {
      _fill.color = Color.fromRGBO(255, 255, 240, math.min(0.85, fl.t * 1.6));
      canvas.drawRect(Rect.fromLTWH(fl.room.x, fl.room.y, fl.room.w, fl.room.h), _fill);
    }

    // over the whole view: the vignette, then the stairs fade
    canvas.save();
    canvas.translate(camX, camY);
    canvas.scale(sim.cam.zoom);
    canvas.drawRect(const Rect.fromLTWH(0, 0, viewW, viewH), _vignette);
    if (sim.fadeTo != null) {
      _fill.color = Color.fromRGBO(8, 9, 7, (1 - (sim.fade - 0.35).abs() / 0.35).clamp(0.0, 1.0));
      canvas.drawRect(const Rect.fromLTWH(0, 0, viewW, viewH), _fill);
    }
    canvas.restore();
  }
}
