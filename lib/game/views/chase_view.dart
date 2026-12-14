import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flame/components.dart';
import 'package:flutter/painting.dart';

import '../../sim/entities/character.dart';
import '../../sim/missions/chase.dart';
import '../../sim/vehicles/car.dart';
import '../../sim/vehicles/city.dart';
import '../grayhaven_game.dart' hide carScale;
import 'actors.dart';
import 'car_damage_art.dart';
import 'chase_art.dart';
import 'scenery.dart';

/// Sprite frame for a runner. Port of `chaseFrameKey`.
String chaseFrameKey(Character c) {
  final b = '${c.type}/';
  if (c.dead) return c.deadKey;
  if (c.out) return '${b}surrender';
  if (c.fireT > 0) return '${b}fire';
  if (c.aiming) return '${b}aim';
  if (c.moving) return '${b}walk_${1 + (c.anim * 13).floor() % 8}';
  return '${b}idle_${1 + (c.anim * 1.6).floor() % 2}';
}

/// Draws [ChaseSim]: the city around the camera, skid marks, cars, the people on foot,
/// the police car's lights, smoke and sparks. Same layer order as the web game's
/// `chaseRender`. The camera follows the sim's camX / camY (see GrayhavenGame).
class ChaseView extends Component with HasGameReference<GrayhavenGame> {
  ChaseView(this.sim) : _city = CityArt(sim.city);

  final ChaseSim sim;
  final CityArt _city;
  final ActorPainter _a = ActorPainter();
  final List<Character> _people = [];
  final Path _skids = Path();

  final Paint _skid = Paint()
    ..color = const Color(0x660F0F0F)
    ..strokeWidth = 4
    ..strokeCap = StrokeCap.round
    ..style = PaintingStyle.stroke;
  final Paint _stroke = Paint()..style = PaintingStyle.stroke;

  /// The police car's light bar, red then blue, each off and on, centred on the origin.
  static final List<List<Paint>> _sirens = [
    for (final col in const [Color(0xFFD23A2E), Color(0xFF2E6BD2)])
      [
        for (final on in const [false, true])
          Paint()
            ..blendMode = BlendMode.plus
            ..shader = ui.Gradient.radial(Offset.zero, on ? 44 : 16, [
              col.withValues(alpha: on ? 0.7 : 0.3),
              col.withValues(alpha: 0),
            ]),
      ],
  ];

  late final Paint _vignette = Paint()
    ..shader = ui.Gradient.radial(
      const Offset(viewW / 2, viewH / 2),
      viewH * 0.95,
      const [Color(0x00000000), Color(0x00000000), Color(0x6B000000)],
      const [0, 0.45 / 0.95, 1],
    );

  @override
  void onRemove() {
    _city.dispose();
    super.onRemove();
  }

  final CarDamageArt _damage = CarDamageArt();

  void _car(Canvas canvas, Car c, double k) {
    drawShadowedSprite(
      canvas,
      game.vehicles,
      c.key,
      c.x,
      c.y,
      c.ang,
      carSizeW(c.key) * carScale,
      dx: 3 * k,
      dy: 4 * k,
      blur: 2.5,
    );
    _damage.draw(canvas, c.hull, c.x, c.y, c.ang, c.len + 4, c.wid + 4, sim.time);
  }

  double carSizeW(String key) => sim.carSizes[key]!.w;

  @override
  void render(Canvas canvas) {
    final camX = sim.camX.roundToDouble(), camY = sim.camY.roundToDouble();
    final x0 = camX - 80, y0 = camY - 80, x1 = camX + viewW + 80, y1 = camY + viewH + 80;
    final p = sim.player, pc = sim.pcar, g = sim.gcar;

    // the city, skid marks, parked cars
    _city.draw(canvas, x0, y0, x1, y1);
    _skids.reset();
    for (final s in sim.skids) {
      if (s.$1 > x0 && s.$1 < x1 && s.$2 > y0 && s.$2 < y1) {
        _skids
          ..moveTo(s.$1, s.$2)
          ..lineTo(s.$3, s.$4);
      }
    }
    canvas.drawPath(_skids, _skid);
    final bi0 = (x0 / cell).floor(), bi1 = (x1 / cell).floor(), bj0 = (y0 / cell).floor(), bj1 = (y1 / cell).floor();
    for (var i = bi0; i <= bi1; i++) {
      for (var j = bj0; j <= bj1; j++) {
        for (final pk in sim.city.block(i, j).parked) {
          drawShadowedSprite(
            canvas,
            game.vehicles,
            pk.key,
            pk.x,
            pk.y,
            pk.ang,
            carSizeW(pk.key) * carScale,
            dx: 3.6,
            dy: 4.8,
            blur: 2.5,
          );
        }
      }
    }

    // cars
    for (final t in sim.traffic) {
      if (sim.inView(t.x, t.y)) _car(canvas, t, 1.4);
    }
    if (sim.inView(g.x, g.y)) _car(canvas, g, 1.4);
    _car(canvas, pc, 1.4);

    // people on foot, sorted by y
    _people
      ..clear()
      ..addAll(sim.runners.where((r) => !r.escaped && sim.inView(r.x, r.y)));
    if (!sim.inCar) _people.add(p);
    _people.sort((a, b) => a.y.compareTo(b.y));
    for (final c in _people) {
      if (!c.dead) _a.shadow(canvas, c);
      final key = c.isPlayer ? playerFrame(c, sim.firearm) : chaseFrameKey(c);
      final opacity = c.isPlayer
          ? (c.out ? 0.45 : 1.0)
          : c.stun > 0
          ? 0.8
          : 1.0;
      game.atlasFor(c, sim.faction).draw(canvas, key, c.x, c.y, c.ang, charWidth, opacity: opacity);
    }
    for (final r in sim.runners) {
      if (r.out && sim.inView(r.x, r.y)) {
        if (r.dead) {
          _a.bodyTag(canvas, r, 'DEAD', const Color(0xFFC9C4B5));
        } else {
          _a.bodyTag(canvas, r, 'ARRESTED', const Color(0xFF5FD39A));
        }
      } else if (!r.escaped && !r.out) {
        _a.intent(canvas, r);
        _ring(canvas, r, const Color(0xE6FF7A6B));
      }
    }
    if (!sim.inCar) {
      _ring(canvas, p, const Color(0xD95FD39A));
      _a.aimLine(canvas, p, sim.firearm, spread: sim.gunSpread(p));
      _a.hitRing(canvas, p, red: true);
    }
    for (final r in sim.runners) {
      if (!r.escaped) _a.stun(canvas, r, sim.time);
      _a.hitRing(canvas, r);
    }
    _a.shots(canvas, sim.bullets);

    // the getaway car's dashed target ring
    if (!g.crashed && !g.escaped) {
      _stroke
        ..color = const Color(0xD9FF7A6B)
        ..strokeWidth = 2.5;
      final rad = g.len * 0.7, circ = 2 * math.pi * rad;
      for (var s = 0.0; s < circ; s += 14) {
        canvas.drawArc(
          Rect.fromCircle(center: Offset(g.x, g.y), radius: rad),
          s / rad,
          math.min(8, circ - s) / rad,
          false,
          _stroke,
        );
      }
    }

    // the police car's lights
    final ph = (sim.time * 5).floor() % 2, rx = math.cos(pc.ang), ry = math.sin(pc.ang);
    for (var i = 0; i < 2; i++) {
      final on = i == ph, s = i == 1 ? 1 : -1;
      canvas.save();
      canvas.translate(pc.x + rx * 6 * s, pc.y + ry * 6 * s);
      canvas.drawCircle(Offset.zero, on ? 44 : 16, _sirens[i][on ? 1 : 0]);
      canvas.restore();
    }

    _damage.smoke(canvas, sim.smoke);
    _a.sparks(canvas, sim.fx);

    // vignette over the view
    final cam = game.camera.viewfinder.position;
    canvas.save();
    canvas.translate(cam.x, cam.y);
    canvas.drawRect(const Rect.fromLTWH(0, 0, viewW, viewH), _vignette);
    canvas.restore();
  }

  /// The ellipse under someone on foot: green for you, red for a runner.
  void _ring(Canvas canvas, Character c, Color color) {
    _stroke
      ..color = color
      ..strokeWidth = 2;
    canvas.drawOval(Rect.fromCenter(center: Offset(c.x + 2, c.y + 3), width: 36, height: 28), _stroke);
  }
}
