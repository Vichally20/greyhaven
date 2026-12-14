import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flame/components.dart';
import 'package:flutter/painting.dart';

import '../../sim/entities/character.dart';
import '../../sim/missions/standoff.dart';
import '../grayhaven_game.dart';
import 'actors.dart';
import 'car_damage_art.dart';
import 'scenery.dart';
import 'standoff_art.dart';

/// Draws [StandoffSim]. The street fits the 1280x720 view, so the camera stays put.
/// Same layer order as the web game's `render`. Views only read the sim.
class StandoffView extends Component with HasGameReference<GrayhavenGame> {
  StandoffView(this.sim);

  final StandoffSim sim;
  final ActorPainter _a = ActorPainter();
  final CarDamageArt _damage = CarDamageArt();
  late final ui.Image _bg;
  late final Rect _bgSrc;
  final List<Character> _sorted = [];
  final Paint _plain = Paint()..filterQuality = FilterQuality.medium;

  /// Siren glows on the two parked police cars, red then blue on each: where the light
  /// sits, and its paint when off and when on.
  late final List<List<({Offset at, List<Paint> paints})>> _sirens;

  late final Paint _vignette = Paint()
    ..shader = ui.Gradient.radial(
      const Offset(viewW / 2, viewH / 2),
      viewH * 0.95,
      const [Color(0x00000000), Color(0x00000000), Color(0x73000000)],
      const [0, 0.45 / 0.95, 1],
    );

  @override
  Future<void> onLoad() async {
    final px = ui.PlatformDispatcher.instance.views.first.physicalSize;
    final k = math.min(px.width / viewW, px.height / viewH).clamp(1.0, 2.0);
    _bg = bakeStandoff(sim.layout, game.vehicles, k);
    _bgSrc = Rect.fromLTWH(0, 0, _bg.width.toDouble(), _bg.height.toDouble());
    _sirens = [
      for (final p in sim.layout.parked)
        if (p.key == 'car_police')
          [
            for (var i = 0; i < 2; i++)
              _light(Offset(p.x + (i == 1 ? 6 : -6) * (p.ang > 0 ? -1 : 1), p.y + (i == 1 ? -6 : 6) * 0.2), i),
          ],
    ];
  }

  static ({Offset at, List<Paint> paints}) _light(Offset at, int i) {
    final col = i == 1 ? const Color(0xFF2E6BD2) : const Color(0xFFD23A2E);
    return (
      at: at,
      paints: [
        for (final on in const [false, true])
          Paint()
            ..blendMode = BlendMode.plus
            ..shader = ui.Gradient.radial(at, on ? 46 : 18, [
              col.withValues(alpha: on ? 0.75 : 0.35),
              col.withValues(alpha: 0),
            ]),
      ],
    );
  }

  @override
  void onRemove() {
    _bg.dispose();
    super.onRemove();
  }

  @override
  void render(Canvas canvas) {
    final p = sim.player, f = sim.firearm;
    canvas.drawImageRect(_bg, _bgSrc, const Rect.fromLTWH(0, 0, viewW, viewH), _plain);

    // siren lights
    final ph = (sim.time * 4).floor() % 2;
    for (final car in _sirens) {
      for (var i = 0; i < 2; i++) {
        final on = i == ph;
        canvas.drawCircle(car[i].at, on ? 46 : 18, car[i].paints[on ? 1 : 0]);
      }
    }

    // the parked cars' damage (their art is in the background)
    for (final e in sim.parkedHulls.entries) {
      final b = e.key, across = b.w > b.h;
      _damage.draw(
        canvas,
        e.value,
        b.x + b.w / 2,
        b.y + b.h / 2,
        across ? math.pi / 2 : 0,
        across ? b.w : b.h,
        across ? b.h : b.w,
        sim.time,
      );
    }

    // traffic
    for (final car in sim.cars) {
      final size = sim.layout.carSizes[car.key]!, ang = car.dir > 0 ? math.pi / 2 : -math.pi / 2;
      drawShadowedSprite(
        canvas,
        game.vehicles,
        car.key,
        car.x,
        car.y,
        ang,
        size.w * StandoffSim.carScale,
        dx: 4.2,
        dy: 5.6,
        blur: 2.5,
      );
      _damage.draw(canvas, car.hull, car.x, car.y, ang, car.len, car.wid, sim.time);
    }

    // characters, sorted by y
    _sorted
      ..clear()
      ..addAll(sim.people)
      ..sort((a, b) => a.y.compareTo(b.y));
    for (final c in _sorted) {
      if (!c.dead) _a.shadow(canvas, c);
      final key = c.isPlayer ? playerFrame(c, f) : frameKey(c);
      game
          .atlasFor(c, sim.faction)
          .draw(canvas, key, c.x, c.y, c.ang, charWidth, opacity: c.out && c.team == Team.cop ? 0.45 : 1);
    }
    for (final c in _sorted) {
      _a.leaderCap(canvas, c);
      _a.bark(canvas, c);
      _a.hitRing(canvas, c);
      _a.stun(canvas, c, sim.time);
      if (c.dead) {
        _a.bodyTag(canvas, c, 'DEAD', const Color(0xFFC9C4B5));
      } else if (c.out && c.team == Team.robber) {
        _a.bodyTag(canvas, c, 'ARRESTED', const Color(0xFF5FD39A));
      } else if (c.team == Team.robber) {
        _a.intent(canvas, c);
      }
      if (!c.out && !c.isPlayer && c.hp < c.maxhp) {
        _a.healthBar(canvas, c, c.team == Team.robber ? const Color(0xFFFF7A6B) : const Color(0xFF5FD39A));
      }
    }

    if (!p.out) {
      _a.playerMarker(canvas, p);
      _a.aimLine(canvas, p, f, spread: sim.gunSpread(p));
    }
    _a.shots(canvas, sim.bullets);
    _damage.smoke(canvas, sim.smoke);
    _a.sparks(canvas, sim.fx);
    canvas.drawRect(const Rect.fromLTWH(0, 0, viewW, viewH), _vignette);
  }
}
