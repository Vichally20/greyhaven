import 'dart:math' as math;

import 'package:flutter/painting.dart';

import '../../sim/ai/fireteam.dart';
import '../../sim/combat/suppression.dart';
import '../../sim/combat/weapons.dart';
import '../../sim/core/angles.dart';
import '../../sim/entities/character.dart';
import '../../sim/entities/shots.dart';

/// Character frame width in world units: 80 px frames at the web game's 1.1 scale.
const double charWidth = 80 * 1.1;

/// Sprite frame for a non-player character. Port of `frameKey`.
String frameKey(Character c) {
  final b = '${c.type}/';
  if (c.dead) return c.deadKey;
  if ((c.out || c.surrendered) && c.team == Team.robber) return '${b}surrender';
  if (c.out) return '${b}idle_1';
  if (c.fireT > 0) return '${b}fire';
  final step = 1 + (c.anim * 12).floor() % 8;
  if (c.aiming) return c.moving ? '${b}aimwalk_$step' : '${b}aim';
  if (c.moving) return '${b}walk_$step';
  return '${b}idle_${1 + (c.anim * 1.6).floor() % 2}';
}

/// Sprite frame for the player, by weapon in hand. Port of `playerFrame`.
String playerFrame(Character p, Firearm firearm) {
  final step = 1 + (p.anim * 13).floor() % 8;
  if (p.out) return 'police/idle_1';
  final idle2 = 1 + (p.anim * 1.6).floor() % 2;
  final m = firearm.sprite;
  if (p.weapon == Weapon.gun && m != null && p.type == 'police') {
    if (p.fireT > 0) return 'police/${m}_fire';
    if (p.aiming) return p.moving ? 'police/${m}_aimwalk_$step' : 'police/${m}_aim';
    return p.moving ? 'police/slung_walk_$step' : 'police/slung_idle_$idle2';
  }
  if (p.weapon == Weapon.baton) {
    if (p.swingT > 0) return p.swingT > 0.13 ? 'police/baton_windup' : 'police/baton_swing';
    return p.moving ? 'police/baton_walk_$step' : 'police/baton_idle_$idle2';
  }
  if (p.weapon == Weapon.taser) {
    if (p.fireT > 0) return 'police/taser_fire';
    if (p.aiming) return p.moving ? 'police/taser_aimwalk_$step' : 'police/taser_aim';
  }
  return frameKey(p);
}

/// Paints the small things drawn over and around characters. Holds its Paint objects and
/// laid-out labels so nothing is allocated per frame.
class ActorPainter {
  final Paint _stroke = Paint()..style = PaintingStyle.stroke;
  final Paint _fill = Paint();
  final Map<String, TextPainter> _labels = {};

  TextPainter _label(String text, Color color, double size, FontWeight weight) {
    return _labels.putIfAbsent('$text|${color.toARGB32()}|$size', () {
      return TextPainter(
        text: TextSpan(
          text: text,
          style: TextStyle(color: color, fontSize: size, fontWeight: weight, fontFamily: 'sans-serif'),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
    });
  }

  /// Soft shadow under a character, standing in for the web game's canvas shadow blur.
  void shadow(Canvas canvas, Character c) {
    _fill.color = const Color(0x40000000);
    canvas.drawOval(Rect.fromCenter(center: Offset(c.x + 2, c.y + 4), width: 30, height: 24), _fill);
  }

  /// White ring that grows out of a character for 0.18 s after a hit ([red] for the player).
  void hitRing(Canvas canvas, Character c, {bool red = false}) {
    if (c.hitT <= 0) return;
    final a = math.min(1.0, c.hitT * 4);
    _stroke
      ..color = (red ? const Color(0xFFFF7A6B) : const Color(0xFFFFFFFF)).withValues(alpha: a)
      ..strokeWidth = 2;
    canvas.drawCircle(Offset(c.x, c.y), 14 + (0.18 - c.hitT) * 60, _stroke);
  }

  /// Three blue dots circling a stunned head. Port of `drawStun`.
  void stun(Canvas canvas, Character c, double time) {
    if (!(c.stun > 0.4) || c.out) return;
    final t = time * 6;
    _fill.color = const Color(0xFF8FD3FF);
    for (var i = 0; i < 3; i++) {
      final a = t + i * 2.09;
      canvas.drawCircle(Offset(c.x + math.cos(a) * 15, c.y - 4 + math.sin(a) * 7), 2.6, _fill);
    }
  }

  /// A small tag under a body: DEAD, ARRESTED, GAVE UP. Port of `drawBodyTag`.
  void bodyTag(Canvas canvas, Character c, String text, Color color) {
    final tp = _label(text, color, 11, FontWeight.w700);
    final w = tp.width + 14;
    _fill.color = const Color(0xCC0E100C);
    canvas.drawRect(Rect.fromLTWH(c.x - w / 2, c.y + 22, w, 16), _fill);
    tp.paint(canvas, Offset(c.x - tp.width / 2, c.y + 30 - tp.height / 2));
  }

  final Path _pinned = Path();
  final Paint _chevron = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 3
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round
    ..color = const Color(0xFFB8C4CC);
  final Paint _chevronBack = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 5.5
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round
    ..color = const Color(0xCC1A1D20);

  /// Pinned down by near misses: a chevron pointing down over the head.
  void pinnedMark(Canvas canvas, Character c) {
    if (c.out || c.suppression < Suppress.pin) return;
    _pinned
      ..reset()
      ..moveTo(c.x - 7, c.y - 40)
      ..lineTo(c.x, c.y - 33)
      ..lineTo(c.x + 7, c.y - 40);
    canvas
      ..drawPath(_pinned, _chevronBack)
      ..drawPath(_pinned, _chevron);
  }

  final Paint _cap = Paint()..color = const Color(0xFFC8322A);
  final Paint _capEdge = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 1.5
    ..color = const Color(0xFF3A0C0A);

  /// A team leader's red cap: a crown over the head and a brim toward where they face.
  void leaderCap(Canvas canvas, Character c) {
    if (c is! TeamMember || !c.leads || c.dead || c.out || c.surrendered) return;
    final bx = c.x + dirX(c.ang) * 7, by = c.y + dirY(c.ang) * 7;
    canvas
      ..drawCircle(Offset(bx, by), 4.5, _cap)
      ..drawCircle(Offset(bx, by), 4.5, _capEdge)
      ..drawCircle(Offset(c.x, c.y), 7.5, _cap)
      ..drawCircle(Offset(c.x, c.y), 7.5, _capEdge);
  }

  /// The order a team member is shouting, in a small dark bubble over the head.
  void bark(Canvas canvas, Character c) {
    if (c is! TeamMember || c.barkT <= 0 || c.dead || c.out) return;
    final text = c.bark;
    if (text == null) return;
    final tp = _label(text, const Color(0xFFF1EFE6), 12, FontWeight.w800);
    final w = tp.width + 12, h = tp.height + 6, a = math.min(1.0, c.barkT / 0.3);
    final top = c.y - 50 - h;
    _fill.color = const Color(0xE60E100C).withValues(alpha: 0.9 * a);
    canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(c.x - w / 2, top, w, h), const Radius.circular(6)), _fill);
    canvas.drawPath(
      _barkTail
        ..reset()
        ..moveTo(c.x - 5, top + h)
        ..lineTo(c.x + 5, top + h)
        ..lineTo(c.x, top + h + 6)
        ..close(),
      _fill,
    );
    tp.paint(canvas, Offset(c.x - tp.width / 2, top + 3));
  }

  final Path _barkTail = Path();

  final Paint _gun = Paint()
    ..color = const Color(0xFF1C1D1F)
    ..strokeWidth = 4
    ..strokeCap = StrokeCap.round;

  /// A pistol held out in front by someone whose sprite has no gun (an armed civilian).
  void heldGun(Canvas canvas, Character c) {
    final a = c.ang,
        x0 = c.x + dirX(a) * 10 + dirX(a + math.pi / 2) * 5,
        y0 = c.y + dirY(a) * 10 + dirY(a + math.pi / 2) * 5;
    canvas.drawLine(Offset(x0, y0), Offset(x0 + dirX(a) * 13, y0 + dirY(a) * 13), _gun);
  }

  /// A mark over a head: "!" (spotted you) or "?" (wavering).
  void headMark(Canvas canvas, Character c, String text, Color color) {
    final tp = _label(text, color, text == '!' ? 20 : 16, FontWeight.w800);
    tp.paint(canvas, Offset(c.x - tp.width / 2, c.y - 30 - tp.height * 0.8));
  }

  /// A down chevron over someone pinned by near misses; red bar over a fighter who will
  /// not surrender, "?" over one who is wavering.
  /// Port of `drawIntent`.
  void intent(Canvas canvas, Character c) {
    if (c.dead || c.out || c.surrendered || c.cuffed) return;
    pinnedMark(canvas, c);
    if (c.bloodlust >= bloodlustFighter && c.alert) {
      _fill.color = const Color(0xFFFF5A4A);
      canvas.drawRect(Rect.fromLTWH(c.x - 7, c.y - 28, 14, 3), _fill);
    } else if (c.wavering > 0.25) {
      headMark(canvas, c, '?', const Color(0xFFF0C060));
    }
  }

  void healthBar(Canvas canvas, Character c, Color color) {
    _fill.color = const Color(0x8C000000);
    canvas.drawRect(Rect.fromLTWH(c.x - 18, c.y - 32, 36, 5), _fill);
    _fill.color = color;
    canvas.drawRect(Rect.fromLTWH(c.x - 18, c.y - 32, 36 * c.hp / c.maxhp, 5), _fill);
  }

  /// Green ring under the player.
  void playerMarker(Canvas canvas, Character p) {
    _stroke
      ..color = const Color(0xD95FD39A)
      ..strokeWidth = 2;
    canvas.drawOval(Rect.fromCenter(center: Offset(p.x + 2, p.y + 3), width: 34, height: 26), _stroke);
  }

  /// Dashed aim line (solid red for a scope, blue for the taser). Port of `drawAimLine`.
  /// For the gun it points where the recoil has pushed the aim, and two faint lines show
  /// the [spread] either side: wide on a snap shot, narrow once the aim is steady.
  void aimLine(Canvas canvas, Character p, Firearm firearm, {double spread = 0}) {
    if (!p.aiming || p.weapon == Weapon.baton) return;
    final gun = p.weapon == Weapon.gun;
    final scope = gun && firearm.scope;
    final len = gun ? firearm.aim : taserRange;
    final ang = gun ? p.ang + p.recoil + p.sway : p.ang;
    _stroke
      ..color = !gun
          ? const Color(0x738FD3FF)
          : scope
          ? const Color(0x8CFF4A3A)
          : const Color(0x40F1EFE6)
      ..strokeWidth = scope ? 1.4 : 2;
    final dx = dirX(ang), dy = dirY(ang);
    if (scope) {
      canvas.drawLine(Offset(p.x + dx * 24, p.y + dy * 24), Offset(p.x + dx * len, p.y + dy * len), _stroke);
    } else {
      // 6 on, 8 off
      for (var d = 24.0; d < len; d += 14) {
        final e = math.min(len, d + 6);
        canvas.drawLine(Offset(p.x + dx * d, p.y + dy * d), Offset(p.x + dx * e, p.y + dy * e), _stroke);
      }
    }
    if (!gun || spread <= 0.004) return;
    _stroke
      ..color = const Color(0x26F1EFE6)
      ..strokeWidth = 1.2;
    final reach = math.min(len, 420.0);
    for (final side in const [-1, 1]) {
      final a = ang + side * spread;
      canvas.drawLine(
        Offset(p.x + dirX(a) * 40, p.y + dirY(a) * 40),
        Offset(p.x + dirX(a) * reach, p.y + dirY(a) * reach),
        _stroke,
      );
    }
  }

  /// Tracers and taser wires. Port of `drawShots`.
  void shots(Canvas canvas, List<Bullet> bullets) {
    _stroke.strokeCap = StrokeCap.round;
    for (final b in bullets) {
      final sp = math.sqrt(b.vx * b.vx + b.vy * b.vy);
      if (sp == 0) continue;
      if (b.kind == ShotKind.taser) {
        final o = b.owner;
        final ox = o.x + dirX(o.ang) * 22, oy = o.y + dirY(o.ang) * 22;
        final nx = -b.vy / sp * 2.5, ny = b.vx / sp * 2.5;
        _stroke
          ..color = const Color(0x99D8E6FF)
          ..strokeWidth = 1;
        canvas.drawLine(Offset(ox + nx, oy + ny), Offset(b.x + nx, b.y + ny), _stroke);
        canvas.drawLine(Offset(ox - nx, oy - ny), Offset(b.x - nx, b.y - ny), _stroke);
        _fill.color = const Color(0xFF8FD3FF);
        canvas.drawCircle(Offset(b.x, b.y), 3, _fill);
      } else {
        final tl = b.gun == Firearm.sniper
            ? 60.0
            : b.gun == Firearm.battle
            ? 22.0
            : 16.0;
        _stroke
          ..color = b.team == Team.cop ? const Color(0xFFFFF2B0) : const Color(0xFFFFB27A)
          ..strokeWidth = b.gun == Firearm.sniper ? 3 : 2.2;
        canvas.drawLine(Offset(b.x, b.y), Offset(b.x - b.vx / sp * tl, b.y - b.vy / sp * tl), _stroke);
      }
    }
    _stroke.strokeCap = StrokeCap.butt;
  }

  void sparks(Canvas canvas, List<Spark> fx) {
    for (final f in fx) {
      _fill.color = Color(f.color).withValues(alpha: math.min(1.0, f.t * 4));
      canvas.drawRect(Rect.fromLTWH(f.x - 1.5, f.y - 1.5, 3, 3), _fill);
    }
  }

  /// The pale wedge a robber sees while they have not noticed you (230 px, 120 degrees).
  void sightCone(Canvas canvas, Character c, double look) {
    _fill.color = const Color(0x1AFFD678);
    final a0 = look - math.pi / 2 - 1.05;
    canvas.drawArc(Rect.fromCircle(center: Offset(c.x, c.y), radius: 230), a0, 2.1, true, _fill);
  }
}
