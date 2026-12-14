import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flame/components.dart';
import 'package:flutter/painting.dart';

import '../../sim/entities/character.dart';
import '../../sim/missions/bank.dart';
import '../grayhaven_game.dart';
import 'actors.dart';
import 'bank_art.dart';

/// Draws [BankSim] in world coordinates; the camera supplies the scroll.
/// Same layer order as the web game's `bankRender`. Views only read the sim.
class BankView extends Component with HasGameReference<GrayhavenGame> {
  BankView(this.sim);

  final BankSim sim;
  final ActorPainter _a = ActorPainter();
  late final ui.Image _bg;
  late final Rect _bgSrc, _bgDst;
  final List<Character> _sorted = [];
  final Paint _plain = Paint()..filterQuality = FilterQuality.medium;
  final Paint _fill = Paint();
  final Paint _ring = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 2
    ..color = const Color(0xCC5FD39A);

  /// Siren glows: [car][light][on], built once. Drawn with additive blending.
  late final List<List<List<Paint>>> _sirens;
  static const _carLights = [(820.0, 50.0), (1190.0, 52.0)];

  late final Paint _vignette = Paint()
    ..shader = ui.Gradient.radial(
      const Offset(viewW / 2, viewH / 2),
      viewH * 0.95,
      const [Color(0x00000000), Color(0x00000000), Color(0x80000000)],
      const [0, 0.4 / 0.95, 1],
    );

  @override
  Future<void> onLoad() async {
    // bake at the screen's pixel density so the floor stays sharp (1.0 to 1.5x the world)
    final view = ui.PlatformDispatcher.instance.views.first;
    final px = view.physicalSize;
    final k = math.min(px.width / viewW, px.height / viewH).clamp(1.0, 1.5);
    _bg = bakeBank(sim.map, game.vehicles, k);
    _bgSrc = Rect.fromLTWH(0, 0, _bg.width.toDouble(), _bg.height.toDouble());
    _bgDst = Rect.fromLTWH(0, 0, sim.map.width, sim.map.worldHeight);

    final bh = sim.map.height;
    _sirens = [
      for (final (x, dy) in _carLights)
        [
          for (var i = 0; i < 2; i++)
            [
              for (final on in const [false, true])
                Paint()
                  ..blendMode = BlendMode.plus
                  ..shader = ui.Gradient.radial(
                    Offset(x, bh + dy),
                    on ? 60 : 20,
                    [
                      (i == 1 ? const Color(0xFF2E6BD2) : const Color(0xFFD23A2E)).withValues(alpha: on ? 0.6 : 0.25),
                      (i == 1 ? const Color(0xFF2E6BD2) : const Color(0xFFD23A2E)).withValues(alpha: 0),
                    ],
                    null,
                    TileMode.clamp,
                    null,
                    Offset(x + (i == 1 ? 6 : -6), bh + dy),
                    1,
                  ),
            ],
        ],
    ];
  }

  @override
  void onRemove() {
    _bg.dispose();
    super.onRemove();
  }

  @override
  void render(Canvas canvas) {
    final p = sim.player, f = sim.firearm;
    final camX = sim.cam.x.roundToDouble(), camY = sim.cam.y.roundToDouble();
    _fill.color = const Color(0xFF1A1C18);
    canvas.drawRect(Rect.fromLTWH(camX - 10, camY - 10, sim.cam.w + 20, sim.cam.h + 20), _fill);
    canvas.drawImageRect(_bg, _bgSrc, _bgDst, _plain);

    // sirens on the cars outside, flashing red and blue
    final ph = (sim.time * 4).floor() % 2;
    final bh = sim.map.height;
    for (var c = 0; c < _carLights.length; c++) {
      final (x, dy) = _carLights[c];
      for (var i = 0; i < 2; i++) {
        final on = i == ph;
        canvas.drawCircle(Offset(x, bh + dy), on ? 60 : 20, _sirens[c][i][on ? 1 : 0]);
      }
    }

    // robbers' sight cones while they have not noticed you
    for (final r in sim.robbers) {
      if (!r.out && !r.surrendered && !r.alert && r.stun <= 0) _a.sightCone(canvas, r, r.look);
    }

    _sorted
      ..clear()
      ..add(p)
      ..addAll(sim.robbers);
    for (final h in sim.hostages) {
      if (h.state != HostageState.safe) _sorted.add(h);
    }
    _sorted.sort((a, b) => a.y.compareTo(b.y));
    for (final c in _sorted) {
      if (!c.dead) _a.shadow(canvas, c);
      final String key;
      if (c.isPlayer) {
        key = playerFrame(c, f);
      } else if (c is Hostage) {
        key = _hostageFrame(c);
      } else {
        key = frameKey(c);
      }
      game
          .atlasFor(c, sim.faction)
          .draw(canvas, key, c.x, c.y, c.ang, charWidth, opacity: c.isPlayer && c.out ? 0.45 : 1);
    }

    for (final r in sim.robbers) {
      _a.leaderCap(canvas, r);
      _a.bark(canvas, r);
      if (r.calling && !r.out) _a.bodyTag(canvas, r, 'ON THE PHONE', const Color(0xFFF0C060));
      _a.hitRing(canvas, r);
      _a.stun(canvas, r, sim.time);
      _a.pinnedMark(canvas, r);
      if (r.dead) {
        _a.bodyTag(canvas, r, 'DEAD', const Color(0xFFC9C4B5));
      } else if (r.out) {
        _a.bodyTag(canvas, r, 'ARRESTED', const Color(0xFF5FD39A));
      } else if (r.surrendered) {
        _a.bodyTag(canvas, r, 'GAVE UP', const Color(0xFFF0A050));
      } else if (r.alert && r.seeT > 0) {
        _a.headMark(canvas, r, '!', const Color(0xFFFF7A6B));
      } else if (r.hp < r.maxhp) {
        _a.healthBar(canvas, r, const Color(0xFFFF7A6B));
      }
    }

    // dashed green rings on the hostages still waiting to be freed
    for (final h in sim.hostages) {
      if (h.state != HostageState.kneel) continue;
      final rect = Rect.fromCircle(center: Offset(h.x, h.y), radius: 22);
      const dash = 4 / 22; // 4 px on, 4 px off
      for (var a = 0.0; a < 2 * math.pi; a += 2 * dash) {
        canvas.drawArc(rect, a, math.min(dash, 2 * math.pi - a), false, _ring);
      }
    }

    if (!p.out) {
      _a.playerMarker(canvas, p);
      _a.aimLine(canvas, p, f, spread: sim.gunSpread(p));
      _a.hitRing(canvas, p, red: true);
    }
    _a.shots(canvas, sim.bullets);
    _a.sparks(canvas, sim.fx);

    // over the whole view: the alarm's red pulse, then the vignette
    canvas.save();
    canvas.translate(camX, camY);
    canvas.scale(sim.cam.zoom);
    if (sim.alarm) {
      _fill.color = Color.fromRGBO(200, 30, 30, 0.06 + 0.06 * math.sin(sim.time * 6));
      canvas.drawRect(const Rect.fromLTWH(0, 0, viewW, viewH), _fill);
    }
    canvas.drawRect(const Rect.fromLTWH(0, 0, viewW, viewH), _vignette);
    canvas.restore();
  }

  /// Kneeling hostages raise their hands in turn; freed ones walk.
  static String _hostageFrame(Hostage h) {
    if (h.dead) return h.deadKey;
    if (h.state == HostageState.kneel) return '${h.type}/${(h.anim * 1.2).floor() % 2 == 1 ? 'up_2' : 'up'}';
    if (h.state == HostageState.held) {
      return h.moving ? '${h.type}/walk_${1 + (h.anim * 9).floor() % 8}' : '${h.type}/idle_1';
    }
    if (h.moving) return '${h.type}/walk_${1 + (h.anim * 14).floor() % 8}';
    return '${h.type}/idle_1';
  }
}
