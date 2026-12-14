import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flame/components.dart';
import 'package:flutter/painting.dart';

import '../../sim/combat/weapons.dart';
import '../../sim/core/angles.dart';
import '../../sim/entities/character.dart';
import '../../sim/missions/subway.dart';
import '../grayhaven_game.dart';
import 'actors.dart';
import 'subway_art.dart';

/// Sprite frame for a commuter: hands up when stopped or stunned, a faster walk when
/// running. Port of `subFrame`.
String subwayFrame(Commuter p) {
  if (p.arrested) return '${p.type}/up';
  if (p.state == PersonState.hands || p.stun > 0) return '${p.type}/${(p.anim * 1.2).floor() % 2 == 1 ? 'up_2' : 'up'}';
  if (p.moving) return '${p.type}/walk_${1 + (p.anim * (p.state == PersonState.flee ? 18 : 12)).floor() % 8}';
  return '${p.type}/idle_${1 + (p.anim * 1.4).floor() % 2}';
}

/// Draws [SubwaySim] in world coordinates; the camera supplies the scroll.
/// Same layer order as the web game's `subwayRender`. Views only read the sim.
class SubwayView extends Component with HasGameReference<GrayhavenGame> {
  SubwayView(this.sim);

  final SubwaySim sim;
  final ActorPainter _a = ActorPainter();
  final TrainPainter _train = TrainPainter();
  late final ui.Image _bg;
  late final Rect _bgSrc, _bgDst;
  final List<Character> _sorted = [];
  final Paint _plain = Paint()..filterQuality = FilterQuality.medium;
  final Paint _fill = Paint();
  final Paint _stroke = Paint()..style = PaintingStyle.stroke;

  /// Laid-out speech bubbles and tags, by text.
  final Map<String, TextPainter> _text = {};

  late final Paint _vignette = Paint()
    ..shader = ui.Gradient.radial(
      const Offset(viewW / 2, viewH / 2),
      viewH * 0.95,
      const [Color(0x00000000), Color(0x00000000), Color(0x73000000)],
      const [0, 0.42 / 0.95, 1],
    );

  @override
  Future<void> onLoad() async {
    // bake at the screen's pixel density so the floor stays sharp (1.0 to 1.5x the world)
    final view = ui.PlatformDispatcher.instance.views.first;
    final px = view.physicalSize;
    final k = math.min(px.width / viewW, px.height / viewH).clamp(1.0, 1.5);
    _bg = bakeSubway(sim.layout, k);
    _bgSrc = Rect.fromLTWH(0, 0, _bg.width.toDouble(), _bg.height.toDouble());
    _bgDst = Rect.fromLTWH(0, 0, sim.layout.width, sim.layout.height);
  }

  @override
  void onRemove() {
    _bg.dispose();
    for (final t in _text.values) {
      t.dispose();
    }
    super.onRemove();
  }

  TextPainter _label(String s, Color c, double size, FontWeight w, {double? maxWidth, double? lineHeight}) {
    final key = '$s|${c.toARGB32()}|$size|$maxWidth';
    final hit = _text[key];
    if (hit != null) return hit;
    if (_text.length > 80) {
      for (final t in _text.values) {
        t.dispose();
      }
      _text.clear();
    }
    return _text[key] = TextPainter(
      text: TextSpan(
        text: s,
        style: TextStyle(color: c, fontSize: size, fontWeight: w, height: lineHeight),
      ),
      textDirection: TextDirection.ltr,
      textAlign: TextAlign.center,
    )..layout(maxWidth: maxWidth ?? double.infinity);
  }

  @override
  void render(Canvas canvas) {
    final p = sim.player, f = sim.firearm, atlas = game.characters;
    final camX = sim.cam.x.roundToDouble(), camY = sim.cam.y.roundToDouble();
    _fill.color = const Color(0xFF1A1C18);
    canvas.drawRect(Rect.fromLTWH(camX - 10, camY - 10, viewW + 20, viewH + 20), _fill);
    canvas.drawImageRect(_bg, _bgSrc, _bgDst, _plain);
    _train.paint(canvas, sim, camX, viewW);

    _sorted
      ..clear()
      ..addAll(sim.people.where((c) => !c.gone))
      ..add(p)
      ..sort((a, b) => a.y.compareTo(b.y));
    for (final c in _sorted) {
      _a.shadow(canvas, c);
      final key = c is Commuter ? subwayFrame(c) : playerFrame(c, f);
      atlas.draw(canvas, key, c.x, c.y, c.ang, charWidth);
    }

    for (final c in sim.people) {
      if (c.gone) continue;
      _a.stun(canvas, c, sim.time);
      if (c.arrested) {
        _fill.color = const Color(0xD90E100C);
        canvas.drawRect(Rect.fromLTWH(c.x - 40, c.y + 20, 80, 20), _fill);
        final tp = _label('ARRESTED', const Color(0xFF5FD39A), 13, FontWeight.w700);
        tp.paint(canvas, Offset(c.x - tp.width / 2, c.y + 30.5 - tp.height / 2));
      } else if (c.idChecked) {
        // a tick badge on people whose ID you have seen
        _fill.color = const Color(0xCC0E100C);
        canvas.drawCircle(Offset(c.x + 16, c.y - 18), 8, _fill);
        _stroke
          ..color = const Color(0xFF5FD39A)
          ..strokeWidth = 2;
        canvas.drawPath(
          Path()
            ..moveTo(c.x + 12, c.y - 18)
            ..lineTo(c.x + 15, c.y - 15)
            ..lineTo(c.x + 20, c.y - 21),
          _stroke,
        );
      }
    }

    // dashed ring on who you can talk to (green while talking)
    final near = sim.near ?? sim.talkTo;
    if (near != null && !near.gone) {
      _stroke
        ..color = sim.talkTo != null ? const Color(0xFF5FD39A) : const Color(0xCCF1EFE6)
        ..strokeWidth = 2;
      final rect = Rect.fromCircle(center: Offset(near.x, near.y), radius: 22);
      const on = 5 / 22, period = 9 / 22; // 5 px on, 4 px off
      for (var a = 0.0; a < 2 * math.pi; a += period) {
        canvas.drawArc(rect, a, math.min(on, 2 * math.pi - a), false, _stroke);
      }
    }

    _a.playerMarker(canvas, p);
    if (p.weapon != Weapon.gun) _a.aimLine(canvas, p, f);
    _a.shots(canvas, sim.bullets);
    _a.sparks(canvas, sim.fx);

    // speech bubbles over everyone talking
    for (final c in _sorted) {
      final line = c is Commuter ? c.line : (c.isPlayer ? sim.playerLine : null);
      if (line != null) _bubble(canvas, c.x, c.y, line.text, camX);
    }

    canvas.save();
    canvas.translate(camX, camY);
    canvas.drawRect(const Rect.fromLTWH(0, 0, viewW, viewH), _vignette);
    canvas.restore();
  }

  /// A rounded paper bubble with a tail, kept inside the view; long lines wrap at 300 px.
  /// Port of `drawBubble`.
  void _bubble(Canvas canvas, double x, double y, String text, double camX) {
    final tp = _label(text, const Color(0xFF14160F), 13, FontWeight.w600, maxWidth: 302, lineHeight: 17 / 13);
    final lines = tp.computeLineMetrics().length;
    final w = math.min(320.0, tp.width + 18), h = lines * 17.0 + 10;
    final bx = clampTo(x - w / 2, camX + 6, camX + viewW - w - 6), by = y - 44 - h;
    _fill.color = const Color(0xF2F1EFE6);
    canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(bx, by, w, h), const Radius.circular(8)), _fill);
    canvas.drawPath(
      Path()
        ..moveTo(x - 6, by + h)
        ..lineTo(x + 6, by + h)
        ..lineTo(x, by + h + 8)
        ..close(),
      _fill,
    );
    tp.paint(canvas, Offset(bx + w / 2 - tp.width / 2, by + 5));
  }
}
