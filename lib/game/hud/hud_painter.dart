import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../app/theme.dart';
import '../../sim/combat/cover.dart';
import '../../sim/combat/shout.dart';
import '../../sim/combat/wounds.dart';
import '../../sim/events.dart';
import '../../sim/missions/bank.dart';
import '../../sim/missions/chase.dart';
import '../../sim/missions/player_sim.dart';
import '../../sim/missions/raid.dart';
import '../../sim/missions/standoff.dart';
import '../../sim/missions/subway.dart';
import '../../sim/vehicles/city.dart';
import '../grayhaven_game.dart';
import '../input/control_layout.dart';
import '../input/controls.dart';

/// The in-mission HUD, drawn in screen space so it stays readable on small phones:
/// health, the mission's objectives, the message line and the touch sticks. Repaints every frame
/// without rebuilding any widget. Port of the web game's `bankHUD` and the HUD part of `render`.
class HudPainter extends CustomPainter {
  HudPainter(this.game) : super(repaint: game.frame);

  final GrayhavenGame game;

  final Paint _p = Paint();
  final Paint _stroke = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 2;
  final Map<String, TextPainter> _text = {};

  TextPainter _t(String s, Color c, double size, FontWeight w) {
    final key = '$s|${c.toARGB32()}|$size|${w.value}';
    final cached = _text[key];
    if (cached != null) return cached;
    if (_text.length > 64) _text.clear(); // the timer label changes every second
    return _text[key] = TextPainter(
      text: TextSpan(
        text: s,
        style: TextStyle(color: c, fontSize: size, fontWeight: w, letterSpacing: 0.3),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
  }

  void _box(Canvas canvas, double x, double y, double w, double h) {
    _p.color = const Color(0xD10E100C);
    canvas.drawRect(Rect.fromLTWH(x, y, w, h), _p);
  }

  /// Draws [tp] with its left edge at x, vertically centred on y.
  void _left(Canvas canvas, TextPainter tp, double x, double y) => tp.paint(canvas, Offset(x, y - tp.height / 2));

  @override
  void paint(Canvas canvas, Size size) {
    final s = game.sim;
    if (s is! PlayerSim) return;
    final view = game.controls.view;
    final hx = view.ox + 12, hy = view.oy + 10;
    if (s is BankSim) {
      // the bank's health bar is a little shorter, to fit its second row
      final hpw = math.max(90.0, math.min(150.0, size.width * 0.12));
      _health(canvas, s, hx, hy, hpw);
      _bank(canvas, s, view, hx, hy, hpw);
      _message(canvas, s, view, view.oy + view.rect.height * 0.64);
    } else if (s is StandoffSim) {
      final hpw = math.max(90.0, math.min(180.0, size.width * 0.14));
      _health(canvas, s, hx, hy, hpw);
      final left = s.robbers.where((r) => !r.out).length;
      final line = _t(
        'ROBBERS LEFT $left/${s.robbers.length}  ·  ${s.time.floor()}s',
        GhColors.paper,
        15,
        FontWeight.w800,
      );
      final lx = hx + _healthW + 8;
      _box(canvas, lx, hy, line.width + 28, 32);
      _left(canvas, line, lx + 14, hy + 16.5);
      _message(canvas, s, view, hy + 40);
    } else if (s is ChaseSim) {
      _chase(canvas, s, view, size, hx, hy);
      if (!s.inCar) _reloadRing(canvas, s, view);
      _shoutBubble(canvas, s, view);
      _feedback(canvas, s, view);
      return;
    } else if (s is SubwaySim) {
      _subway(canvas, s, hx, hy);
      _message(canvas, s, view, view.oy + view.rect.height * 0.64);
    } else if (s is RaidSim) {
      final hpw = math.max(80.0, math.min(130.0, size.width * 0.1));
      _health(canvas, s, hx, hy, hpw);
      _raid(canvas, s, view, size, hx, hy, hpw);
      _message(canvas, s, view, view.oy + view.rect.height * 0.6, color: GhColors.blue);
    }
    _coverEdge(canvas, s, view);
    _reloadRing(canvas, s, view);
    _shoutBubble(canvas, s, view);
    _feedback(canvas, s, view);
    // touch sticks
    final c = game.controls;
    if (_touch && !s.over && !(s is SubwaySim && s.modal)) {
      _stick(canvas, c.move, ControlId.move, 'MOVE');
      _stick(canvas, c.aim, ControlId.aim, 'AIM + FIRE');
      _buttons(canvas, s, view);
    }
  }

  /// World px to screen px, through the game camera.
  Offset _screen(ViewRect view, double x, double y) {
    final cam = game.camera.viewfinder.position, z = game.camera.viewfinder.zoom;
    return Offset(view.ox + (x - cam.x) * view.s * z, view.oy + (y - cam.y) * view.s * z);
  }

  /// Hit markers where the player's hits land, and red arcs around the player pointing
  /// at whoever hit them (a red edge when nothing did, such as a car).
  void _feedback(Canvas canvas, PlayerSim s, ViewRect view) {
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = math.max(2.5, 3.5 * view.s);
    for (final m in s.marks) {
      final c = _screen(view, m.x, m.y);
      final k = m.t / HitMark.life, d = (7 + 5 * (1 - k)) * view.s;
      final color = m.stun
          ? const Color(0xFF8FD3FF)
          : m.kill
          ? GhColors.red
          : GhColors.paper;
      line.color = color.withValues(alpha: 0.35 + 0.65 * k);
      canvas.drawLine(c + Offset(-d, -d), c + Offset(-d * 0.35, -d * 0.35), line);
      canvas.drawLine(c + Offset(d, -d), c + Offset(d * 0.35, -d * 0.35), line);
      canvas.drawLine(c + Offset(-d, d), c + Offset(-d * 0.35, d * 0.35), line);
      canvas.drawLine(c + Offset(d, d), c + Offset(d * 0.35, d * 0.35), line);
    }
    if (s.pain.isEmpty) return;
    final p = s.player, c = _screen(view, p.x, p.y);
    final rect = view.rect;
    final r = math.min(rect.width, rect.height) * 0.36;
    final arc = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 9 * view.s;
    var edge = 0.0;
    for (final h in s.pain) {
      final k = h.t / Pain.life;
      final fx = h.fromX, fy = h.fromY;
      if (fx == null || fy == null) {
        edge = math.max(edge, k);
        continue;
      }
      final a = math.atan2(fy - p.y, fx - p.x);
      arc.color = GhColors.red.withValues(alpha: 0.85 * k);
      canvas.drawArc(Rect.fromCircle(center: c, radius: r), a - 0.32, 0.64, false, arc);
    }
    if (edge > 0) {
      final frame = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 14 * view.s
        ..color = GhColors.red.withValues(alpha: 0.45 * edge);
      canvas.drawRect(rect.deflate(7 * view.s), frame);
    }
  }

  /// A ring around the officer that fills as a reload runs.
  void _reloadRing(Canvas canvas, PlayerSim s, ViewRect view) {
    final a = s.ammo, p = s.player;
    if (!a.reloading || p.out) return;
    final c = _screen(view, p.x, p.y);
    final r = 26 * view.s;
    final ring = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(2.5, 4 * view.s)
      ..strokeCap = StrokeCap.round
      ..color = const Color(0x660E100C);
    canvas.drawCircle(c, r, ring);
    ring.color = GhColors.amber;
    canvas.drawArc(Rect.fromCircle(center: c, radius: r), -math.pi / 2, math.pi * 2 * a.progress, false, ring);
  }

  /// "POLICE! DROP IT!" over the player for a moment after a shout.
  /// In cover: a bar along the face the player is against, green while crouched and
  /// hidden, amber while leaning out (or firing blind).
  void _coverEdge(Canvas canvas, PlayerSim s, ViewRect view) {
    final c = s.cover;
    if (c == null || s.player.out) return;
    final (x1, y1, x2, y2) = coverEdge(c, s.player.x, s.player.y, 46);
    // just outside the face, on the player's side
    final a = _screen(view, x1 + c.nx * 3, y1 + c.ny * 3), b = _screen(view, x2 + c.nx * 3, y2 + c.ny * 3);
    final hidden = s.ducked && !s.blindFiring;
    final bar = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = math.max(3, 5 * view.s)
      ..color = (hidden ? GhColors.green : GhColors.amber).withValues(alpha: 0.85);
    canvas.drawLine(a, b, bar);
  }

  void _shoutBubble(Canvas canvas, PlayerSim s, ViewRect view) {
    if (s.shoutT <= 0 || s.player.out) return;
    final c = _screen(view, s.player.x, s.player.y);
    // fades out over the last 0.3 s, in tenths so the cached label is reused
    final a = (math.min(1.0, s.shoutT / 0.3) * 10).round() / 10;
    final tp = _t('POLICE! DROP IT!', GhColors.ink.withValues(alpha: a), 12, FontWeight.w900);
    final w = tp.width + 14, h = tp.height + 6;
    final top = c.dy - 34 * view.s - h - 4;
    final box = RRect.fromRectAndRadius(Rect.fromLTWH(c.dx - w / 2, top, w, h), const Radius.circular(5));
    _p.color = GhColors.amber.withValues(alpha: a);
    canvas.drawRRect(box, _p);
    final tail = Path()
      ..moveTo(c.dx - 5, top + h)
      ..lineTo(c.dx + 5, top + h)
      ..lineTo(c.dx, top + h + 6)
      ..close();
    canvas.drawPath(tail, _p);
    tp.paint(canvas, Offset(c.dx - tp.width / 2, top + 3));
  }

  /// Touch controls show once the screen is touched, and from the start on a phone
  /// (the web game's `pointer: coarse` check).
  bool get _touch =>
      game.controls.touchUsed ||
      defaultTargetPlatform == TargetPlatform.android ||
      defaultTargetPlatform == TargetPlatform.iOS;

  Color _hpColor(double hp) => hp > 0.5
      ? GhColors.green
      : hp > 0.25
      ? GhColors.amber
      : GhColors.red;

  /// Speed or ON FOOT, health, the escape meter and targets, the minimap, arrows to
  /// targets off screen, the message line, and the sticks and buttons. Port of `chaseHUD`.
  void _chase(Canvas canvas, ChaseSim s, ViewRect view, Size size, double hx, double hy) {
    final p = s.player, vx0 = view.ox, vy0 = view.oy, vw = view.rect.width, vh = view.rect.height;
    _box(canvas, hx, hy, 118, 32);
    _left(
      canvas,
      _t(s.inCar ? '${(s.pcar.speed / pxm * 3.6).round()} km/h' : 'ON FOOT', GhColors.paper, 15, FontWeight.w800),
      hx + 12,
      hy + 16.5,
    );
    var by = hy + 38;
    // your car's health, once it has taken damage (phase 2 "Destructible cars")
    final car = s.pcar.hull;
    if (s.inCar && car.hp < car.max) {
      _box(canvas, hx, by, 118, 18);
      _left(canvas, _t('CAR', GhColors.muted, 9, FontWeight.w800), hx + 7, by + 9);
      final hp = car.share;
      _p.color = const Color(0xFF2C3027);
      canvas.drawRect(Rect.fromLTWH(hx + 32, by + 6, 78, 6), _p);
      _p.color = _hpColor(hp);
      canvas.drawRect(Rect.fromLTWH(hx + 32, by + 6, 78 * hp, 6), _p);
      by += 22;
    }
    if (!s.inCar || p.hp < p.maxhp) {
      _box(canvas, hx, by, 118, 18);
      final hp = (p.hp / p.maxhp).clamp(0.0, 1.0);
      _p.color = const Color(0xFF2C3027);
      canvas.drawRect(Rect.fromLTWH(hx + 8, by + 6, 102, 6), _p);
      _p.color = _hpColor(hp);
      canvas.drawRect(Rect.fromLTWH(hx + 8, by + 6, 102 * hp, 6), _p);
    }

    // escape meter: how far the furthest target is, out of 700 m
    final targets = s.targets,
        live = [
          for (final t in targets)
            if (t.d != null) t,
        ];
    final far = live.isEmpty ? 0.0 : live.map((t) => t.d!).reduce(math.max);
    final tx = hx + 126, tw = math.min(330.0, size.width * 0.36);
    _box(canvas, tx, hy, tw, 32);
    _left(canvas, _t('ESCAPE', GhColors.muted, 11, FontWeight.w700), tx + 10, hy + 16.5);
    final mx = tx + 64, mw = tw - 120, frac = (far / escapeM).clamp(0.0, 1.0);
    _p.color = const Color(0xFF2C3027);
    canvas.drawRect(Rect.fromLTWH(mx, hy + 11, mw, 10), _p);
    _p.color = frac < 0.5
        ? GhColors.green
        : frac < 0.8
        ? GhColors.amber
        : GhColors.red;
    canvas.drawRect(Rect.fromLTWH(mx, hy + 11, mw * frac, 10), _p);
    final dist = _t('${far.round()}/${escapeM.round()} m', GhColors.paper, 14, FontWeight.w800);
    _left(canvas, dist, tx + tw - 8 - dist.width, hy + 16.5);
    for (var i = 0; i < targets.length; i++) {
      final t = targets[i], y = hy + 40 + i * 24;
      _box(canvas, tx, y, tw * 0.75, 21);
      _p.color = t.status == 'arrested'
          ? GhColors.green
          : t.status == 'got away'
          ? GhColors.muted
          : GhColors.red;
      canvas.drawCircle(Offset(tx + 10, y + 10.5), 4, _p);
      final d = t.d;
      final text =
          '${t.label}: ${d != null ? '${d.round()} m' : ''}${t.status.isNotEmpty ? '${d != null ? ' · ' : ''}${t.status}' : ''}';
      _left(canvas, _t(text, GhColors.paper, 12, FontWeight.w600), tx + 20, y + 11);
    }

    // minimap: roads around you, targets as red dots (pinned to the edge when far)
    final ms = math.min(118.0, size.height * 0.28), mmx = vx0 + vw - ms - 12, mmy = vy0 + 62;
    const k = 1 / 55;
    final ccx = s.px, ccy = s.py;
    canvas.save();
    canvas.clipRect(Rect.fromLTWH(mmx, mmy, ms, ms));
    _p.color = const Color(0xD90E100C);
    canvas.drawRect(Rect.fromLTWH(mmx, mmy, ms, ms), _p);
    _stroke
      ..color = const Color(0x8CA9A59A)
      ..strokeWidth = math.max(2, 2 * roadHalf * k);
    final half = ms / 2 / k;
    for (var i = ((ccx - half) / cell).ceil(); i <= ((ccx + half) / cell).floor(); i++) {
      final x = mmx + ms / 2 + (i * cell - ccx) * k;
      canvas.drawLine(Offset(x, mmy), Offset(x, mmy + ms), _stroke);
    }
    for (var j = ((ccy - half) / cell).ceil(); j <= ((ccy + half) / cell).floor(); j++) {
      final y = mmy + ms / 2 + (j * cell - ccy) * k;
      canvas.drawLine(Offset(mmx, y), Offset(mmx + ms, y), _stroke);
    }
    canvas.restore();
    _p.color = GhColors.red;
    for (final t in live) {
      final dx = (t.x - ccx) * k, dy = (t.y - ccy) * k, lim = ms / 2 - 5, m = math.max(dx.abs(), dy.abs());
      final sc = m > lim ? lim / m : 1.0;
      canvas.drawCircle(Offset(mmx + ms / 2 + dx * sc, mmy + ms / 2 + dy * sc), 4, _p);
    }
    _p.color = GhColors.green;
    canvas.drawCircle(Offset(mmx + ms / 2, mmy + ms / 2), 4, _p);
    _stroke
      ..color = const Color(0x4DF1EFE6)
      ..strokeWidth = 1;
    canvas.drawRect(Rect.fromLTWH(mmx + 0.5, mmy + 0.5, ms - 1, ms - 1), _stroke);
    _stroke.strokeWidth = 2;

    // arrows at the screen edge toward anyone off screen, with their distance
    final scx = vx0 + vw / 2, scy = vy0 + vh / 2;
    for (final t in live) {
      final sx = vx0 + (t.x - s.camX) * view.s, sy = vy0 + (t.y - s.camY) * view.s;
      if (sx > vx0 + 20 && sx < vx0 + vw - 20 && sy > vy0 + 20 && sy < vy0 + vh - 20) continue;
      final dx = sx - scx, dy = sy - scy;
      const m = 34.0;
      final f = math.min((vw / 2 - m) / math.max(dx.abs(), 1e-6), (vh / 2 - m) / math.max(dy.abs(), 1e-6));
      final ax = scx + dx * f, ay = scy + dy * f, a = math.atan2(dy, dx);
      canvas.save();
      canvas.translate(ax, ay);
      canvas.rotate(a);
      _p.color = GhColors.red;
      canvas.drawPath(_bigArrow, _p);
      canvas.restore();
      final lab = _t('${t.d!.round()} m', GhColors.paper, 12, FontWeight.w700), lw = lab.width + 12;
      final lx = (ax - lw / 2 - math.cos(a) * 26).clamp(vx0 + 4, vx0 + vw - lw - 4);
      final ly = (ay - 9 - math.sin(a) * 24).clamp(vy0 + 4, vy0 + vh - 22);
      _box(canvas, lx, ly, lw, 18);
      _left(canvas, lab, lx + 6, ly + 9.5);
    }

    _message(canvas, s, view, vy0 + vh * 0.64);

    // touch controls: the move stick drives or runs, the aim stick only on foot
    final c = game.controls;
    if (!_touch || s.over) return;
    _stick(canvas, c.move, ControlId.move, s.inCar ? 'DRIVE' : 'RUN');
    if (!s.inCar) _stick(canvas, c.aim, ControlId.aim, 'AIM + FIRE');
    _buttons(canvas, s, view);
  }

  /// The round touch buttons the game has put on screen: the chase's BRAKE, GET OUT and
  /// CAR, SHOUT (dim, its rim refilling, while it cools down) and HOLD BREATH with a
  /// scoped rifle, whose rim shows the breath left. A button
  /// the player is at or near fades, so it never hides them or their squad (the raid
  /// starts at the left edge, right under BREATH).
  void _buttons(Canvas canvas, PlayerSim s, ViewRect view) {
    final c = game.controls;
    final me = _screen(view, s.player.x, s.player.y);
    for (final b in c.buttons) {
      final on = c.pressed.containsKey(b.id);
      final breath = b.id == 'breath';
      final under = (me - Offset(b.x, b.y)).distance < b.r * 2; // the squad stacks round the player
      final fade = under && !on ? 0.3 : 1.0;
      final shout = b.id == 'shout', ready = s.shoutCool <= 0;
      final fill = b.id == 'brake'
          ? (on ? const Color(0x8CFF7A6B) : const Color(0x40FF7A6B))
          : b.id == 'blind'
          ? (on ? const Color(0x99D8D4C4) : const Color(0x40D8D4C4))
          : b.id == 'bandage'
          ? (on ? const Color(0x99F4F1E8) : const Color(0x4DF4F1E8))
          : breath
          ? (s.holdingBreath ? const Color(0x998FD3FF) : const Color(0x4D8FD3FF))
          : shout
          ? (!ready
                ? const Color(0x26F0A050)
                : on
                ? const Color(0x99F0A050)
                : const Color(0x4DF0A050))
          : (on ? const Color(0x995FD39A) : const Color(0x4D5FD39A));
      _p.color = fill.withValues(alpha: fill.a * fade);
      canvas.drawCircle(Offset(b.x, b.y), b.r, _p);
      _stroke.color = Color.fromRGBO(0xF1, 0xEF, 0xE6, 0.5 * fade);
      canvas.drawCircle(Offset(b.x, b.y), b.r, _stroke);
      if (breath) {
        // the rim empties as the breath runs out; red while winded
        final rim = Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 4
          ..strokeCap = StrokeCap.round
          ..color = (s.windedT > 0 ? GhColors.red : const Color(0xFF8FD3FF)).withValues(alpha: fade);
        canvas.drawArc(
          Rect.fromCircle(center: Offset(b.x, b.y), radius: b.r + 5),
          -math.pi / 2,
          math.pi * 2 * s.breath,
          false,
          rim,
        );
      }
      if (shout && !ready) {
        // the rim fills back up as the shout cools down
        final rim = Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 4
          ..strokeCap = StrokeCap.round
          ..color = GhColors.amber.withValues(alpha: fade);
        canvas.drawArc(
          Rect.fromCircle(center: Offset(b.x, b.y), radius: b.r + 5),
          -math.pi / 2,
          math.pi * 2 * (1 - s.shoutCool / Shout.cooldown),
          false,
          rim,
        );
      }
      if (b.id == 'bandage') {
        // the rim fills while the bandage goes on; the count left below the label
        if (s.bandaging) {
          final rim = Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 4
            ..strokeCap = StrokeCap.round
            ..color = GhColors.green.withValues(alpha: fade);
          canvas.drawArc(
            Rect.fromCircle(center: Offset(b.x, b.y), radius: b.r + 5),
            -math.pi / 2,
            math.pi * 2 * (s.bandageT / Wounds.bandageTime).clamp(0.0, 1.0),
            false,
            rim,
          );
        }
        final n = _t('${s.bandages} LEFT', GhColors.paper.withValues(alpha: 0.75 * fade), 9, FontWeight.w700);
        n.paint(canvas, Offset(b.x - n.width / 2, b.y + 9));
      }
      final dim = shout && !ready ? 0.5 : 1.0;
      final tp = _t(
        b.label,
        GhColors.paper.withValues(alpha: fade * dim),
        breath || shout || b.id == 'blind' || b.id == 'bandage' ? 11 : 12,
        FontWeight.w800,
      );
      tp.paint(canvas, Offset(b.x - tp.width / 2, b.y + (b.id == 'bandage' ? -4 : 1) - tp.height / 2));
    }
  }

  static final Path _bigArrow = Path()
    ..moveTo(14, 0)
    ..lineTo(-6, -11)
    ..lineTo(-6, 11)
    ..close();

  /// Width of the health box as last drawn (it grows with plates and wounds), so the
  /// boxes to its right sit after it.
  double _healthW = 0;

  /// HEALTH and its bar, then a pip per armour plate (the outer one empties as it soaks
  /// damage) and a red LEG / ARM tag per wound.
  void _health(Canvas canvas, PlayerSim s, double hx, double hy, double hpw) {
    final p = s.player;
    final tags = [if (p.legHit) 'LEG', if (p.armHit) 'ARM'];
    var extra = 0.0;
    if (p.plates > 0) extra += 6 + p.plates * 13;
    for (final t in tags) {
      extra += 8 + _t(t, GhColors.red, 11, FontWeight.w800).width;
    }
    _healthW = hpw + 74 + extra;
    _box(canvas, hx, hy, _healthW, 32);
    var x = hx + 64 + hpw + 10;
    for (var i = 0; i < p.plates; i++) {
      final r = Rect.fromLTWH(x, hy + 9, 9, 14);
      // the outer (last) plate shows what it has left
      final left = i == p.plates - 1 ? 1 - p.plateWear / Wounds.plateHold : 1.0;
      _p.color = const Color(0xFF2C3027);
      canvas.drawRect(r, _p);
      _p.color = const Color(0xFF9FB6CC);
      canvas.drawRect(Rect.fromLTRB(r.left, r.bottom - r.height * left, r.right, r.bottom), _p);
      x += 13;
    }
    if (p.plates > 0) x += 4;
    for (final t in tags) {
      final tp = _t(t, GhColors.red, 11, FontWeight.w800);
      _left(canvas, tp, x, hy + 16.5);
      x += tp.width + 8;
    }
    _left(canvas, _t('HEALTH', GhColors.muted, 12, FontWeight.w700), hx + 10, hy + 16.5);
    _p.color = const Color(0xFF2C3027);
    canvas.drawRect(Rect.fromLTWH(hx + 64, hy + 10, hpw, 12), _p);
    final hp = (s.player.hp / s.player.maxhp).clamp(0.0, 1.0);
    _p.color = hp > 0.5
        ? GhColors.green
        : hp > 0.25
        ? GhColors.amber
        : GhColors.red;
    canvas.drawRect(Rect.fromLTWH(hx + 64, hy + 10, hpw * hp, 12), _p);
  }

  /// The message line, centred, with its top at [y]; fades out over its last half second.
  void _message(Canvas canvas, PlayerSim s, ViewRect view, double y, {Color color = GhColors.green}) {
    final msg = s.msg;
    if (msg == null) return;
    final a = math.min(1.0, msg.t * 2);
    final tp = _t(msg.text, color, 14, FontWeight.w700);
    final mw = tp.width + 32, cx = view.ox + view.rect.width / 2;
    canvas.saveLayer(null, Paint()..color = Color.fromRGBO(0, 0, 0, a));
    _box(canvas, cx - mw / 2, y, mw, 30);
    tp.paint(canvas, Offset(cx - tp.width / 2, y + 15.5 - tp.height / 2));
    canvas.restore();
  }

  /// The floor or yard, suspects left and hostages freed; squad pills; the minimap with
  /// floor tabs (raid) or Kovač's status (docks). Port of `raidHUD`.
  void _raid(Canvas canvas, RaidSim s, ViewRect view, Size size, double hx, double hy, double hpw) {
    final all = s.allEnemies.where((e) => !s.hidden(e)).toList(), done = all.where((e) => e.cuffed || e.dead).length;
    final civs = s.allCivs.toList(),
        freed = civs.where((c) => c.state == CivState.flee || c.state == CivState.safe).length;
    final ox = hx + _healthW + 8;
    final lab = _t(
      '${s.docks ? 'ASH BAY' : '${s.cur + 1}F'}  ·  SUSPECTS ${all.length - done}  ·  ${s.docks ? 'WORKERS' : 'CIVILIANS'} $freed/${s.civTotal}',
      GhColors.paper,
      15,
      FontWeight.w800,
    );
    _box(canvas, ox, hy, lab.width + 24, 32);
    _left(canvas, lab, ox + 12, hy + 16.5);

    // squad pills
    var sx = hx;
    for (final m in s.squad) {
      final t = m.task;
      final st = m.dead
          ? 'KIA'
          : m.downed
          ? 'DOWN ${m.bleed.ceil()}s'
          : m.floor != s.cur
          ? '${m.floor + 1}F'
          : t != null
          ? switch (t.kind) {
              TaskKind.cuff => 'CUFFING',
              TaskKind.stack => 'STACKED',
              TaskKind.entry => 'ENTRY',
            }
          : m.order == SquadOrder.hold
          ? 'HOLD'
          : 'FOLLOW';
      final tp = _t('${m.short}: $st', GhColors.paper, 12, FontWeight.w700), w = tp.width + 26;
      _box(canvas, sx, hy + 40, w, 24);
      _p.color = m.downed ? GhColors.red : GhColors.blue;
      canvas.drawCircle(Offset(sx + 10, hy + 52), 4, _p);
      _left(canvas, tp, sx + 18, hy + 52.5);
      sx += w + 6;
    }

    // minimap of this floor
    final f = s.floor;
    final ms = math.min(150.0, size.width * 0.17), mh = ms * s.height / s.width;
    final mx0 = view.ox + view.rect.width - ms - 12, my0 = view.oy + 62, k = ms / s.width;
    _box(canvas, mx0 - 4, my0 - 4, ms + 8, mh + 8);
    _p.color = const Color(0xBFA9A59A);
    for (final w in f.walls) {
      canvas.drawRect(Rect.fromLTWH(mx0 + w.x * k, my0 + w.y * k, math.max(1, w.w * k), math.max(1, w.h * k)), _p);
    }
    for (final d in f.doors) {
      _p.color = d.open ? const Color(0x995FD39A) : const Color(0xFFC9A26A);
      canvas.drawRect(Rect.fromLTWH(mx0 + d.x * k, my0 + d.y * k, d.w * k, math.max(2, d.h * k)), _p);
    }
    final dutch = s.dutch;
    if (s.docks) {
      _p.color = const Color(0xFFF0C060);
      canvas.drawRect(Rect.fromLTWH(mx0 + s.boat!.x * k - 4, my0 + 1, 8, 5), _p);
      if (dutch != null && dutch.live && !dutch.gone) {
        canvas.drawCircle(Offset(mx0 + dutch.x * k, my0 + dutch.y * k), 3.5, _p);
      }
    } else {
      final st = s.stair!;
      _p.color = const Color(0xFFC9A227);
      canvas.drawRect(Rect.fromLTWH(mx0 + st.x * k, my0 + st.y * k, st.w * k, st.h * k * 0.15), _p);
    }
    for (final e in f.people) {
      if (!e.alert && e.live) continue;
      _p.color = e.dead
          ? const Color(0xFF77736A)
          : e.cuffed
          ? GhColors.green
          : e.surrendered
          ? GhColors.amber
          : GhColors.red;
      canvas.drawCircle(Offset(mx0 + e.x * k, my0 + e.y * k), 2.5, _p);
    }
    for (final m in s.squad) {
      if (m.floor != s.cur) continue;
      _p.color = m.downed ? GhColors.red : GhColors.blue;
      canvas.drawCircle(Offset(mx0 + m.x * k, my0 + m.y * k), 2.5, _p);
    }
    _p.color = GhColors.green;
    canvas.drawCircle(Offset(mx0 + s.player.x * k, my0 + s.player.y * k), 3.5, _p);

    if (s.docks) {
      final d = dutch;
      final st = d == null
          ? ''
          : d.gone
          ? 'GONE'
          : d.dead
          ? 'DEAD'
          : d.cuffed
          ? 'IN CUFFS'
          : d.surrendered
          ? 'GAVE UP'
          : d.fleeing
          ? 'RUNNING FOR THE LAUNCH!'
          : 'AT THE TRUCKS';
      final tp = _t(
        'KOVAČ: $st',
        d != null && d.fleeing && d.live ? GhColors.red : const Color(0xFFF0C060),
        12,
        FontWeight.w700,
      );
      final tw = tp.width + 20;
      _box(canvas, mx0 + ms - tw + 4, my0 + mh + 8, tw, 22);
      _left(canvas, tp, mx0 + ms - tw + 14, my0 + mh + 19.5);
    } else {
      final tabW = ms / s.floors.length;
      for (var i = 0; i < s.floors.length; i++) {
        final fx = mx0 + i * tabW, clear = s.floors[i].people.every((e) => e.cuffed || e.dead);
        _box(canvas, fx, my0 + mh + 8, tabW - 4, 20);
        final tp = _t(
          '${i + 1}F${clear ? ' ✓' : ''}',
          i == s.cur
              ? GhColors.paper
              : clear
              ? GhColors.green
              : GhColors.muted,
          12,
          FontWeight.w700,
        );
        _left(canvas, tp, fx + (tabW - 4 - tp.width) / 2, my0 + mh + 18.5);
      }
    }
  }

  /// Who to find, the next train, and IDs checked. Port of `subwayHUD`.
  void _subway(Canvas canvas, SubwaySim s, double hx, double hy) {
    const soft = Color(0xFFC4C6B9);
    final t1 = _t(s.subject.hud, GhColors.paper, 15, FontWeight.w800);
    final w1 = t1.width + 24;
    _box(canvas, hx, hy, w1, 32);
    _left(canvas, t1, hx + 12, hy + 16.5);
    final tr = s.train, tt = s.timeToTrain;
    final status = switch (tr.state) {
      TrainState.stopped => tr.doors ? 'DOORS OPEN ${(tr.t - 1.5).ceil()}s' : 'TRAIN IN STATION',
      TrainState.departing => 'TRAIN LEAVING',
      _ => tt == 0 ? 'TRAIN ARRIVING' : 'NEXT TRAIN ${(tt + 6).ceil()}s',
    };
    final t2 = _t(status, tr.doors ? GhColors.amber : soft, 13, FontWeight.w700);
    _box(canvas, hx + w1 + 8, hy, t2.width + 24, 32);
    _left(canvas, t2, hx + w1 + 20, hy + 16.5);
    final t3 = _t(
      'IDs CHECKED ${s.idsChecked}${s.wrong > 0 ? ' · WRONG ARRESTS ${s.wrong}' : ''}',
      soft,
      13,
      FontWeight.w700,
    );
    _box(canvas, hx, hy + 40, t3.width + 24, 28);
    _left(canvas, t3, hx + 12, hy + 54.5);
  }

  /// Objectives, the vault timer, the alarm light and arrows to waiting hostages.
  void _bank(Canvas canvas, BankSim s, ViewRect view, double hx, double hy, double hpw) {
    final vw = view.rect.width, vh = view.rect.height;
    // objectives
    final ox = hx + _healthW + 8;
    final freed = s.freed;
    final caught = s.robbers.where((r) => r.out).length;
    final goals = _t(
      'HOSTAGES $freed/${s.hostages.length}  ·  ROBBERS $caught/${s.robbers.length}',
      GhColors.paper,
      15,
      FontWeight.w800,
    );
    _box(canvas, ox, hy, goals.width + 24, 32);
    _left(canvas, goals, ox + 12, hy + 16.5);

    // vault timer and alarm state
    final secured = s.vaultSecured;
    final t = s.vaultT.ceil();
    _box(canvas, hx, hy + 40, hpw + 74, 32);
    _left(canvas, _t('VAULT', GhColors.muted, 12, FontWeight.w700), hx + 10, hy + 56.5);
    _left(
      canvas,
      _t(
        secured ? 'SECURED' : '${t ~/ 60}:${(t % 60).toString().padLeft(2, '0')}',
        secured
            ? GhColors.green
            : s.vaultT < 30
            ? GhColors.red
            : GhColors.paper,
        15,
        FontWeight.w800,
      ),
      hx + 64,
      hy + 56.5,
    );
    _box(canvas, ox, hy + 40, 112, 32);
    _p.color = s.alarm ? ((s.time * 3).floor() % 2 == 1 ? GhColors.red : const Color(0xFFC0392B)) : GhColors.green;
    canvas.drawCircle(Offset(ox + 16, hy + 56), 5, _p);
    final call = s.caller != null ? 'CALL ${s.callT.ceil()}s' : null;
    _left(
      canvas,
      _t(call ?? (s.alarm ? 'ALARM' : 'UNSEEN'), call != null ? GhColors.red : GhColors.paper, 13, FontWeight.w700),
      ox + 28,
      hy + 56.5,
    );

    // arrows at the screen edge toward hostages you have not freed yet
    final scx = view.ox + vw / 2;
    for (final h in s.hostages) {
      if (h.state != HostageState.kneel) continue;
      final o = _screen(view, h.x, h.y), sx = o.dx, sy = o.dy;
      if (sx > view.ox + 20 && sx < view.ox + vw - 20 && sy > view.oy + 20 && sy < view.oy + vh - 20) continue;
      // keep arrows inside the play area below the HUD rows
      final top = view.oy + 92, bot = view.oy + vh - 24, cy = (top + bot) / 2;
      final dx = sx - scx, dy = sy - cy;
      const m = 26.0;
      final f = math.min((vw / 2 - m) / math.max(dx.abs(), 1e-6), ((bot - top) / 2) / math.max(dy.abs(), 1e-6));
      canvas.save();
      canvas.translate(scx + dx * f, cy + dy * f);
      canvas.rotate(math.atan2(dy, dx));
      _p.color = GhColors.green;
      canvas.drawPath(_arrow, _p);
      canvas.restore();
    }
  }

  static final Path _arrow = Path()
    ..moveTo(12, 0)
    ..lineTo(-5, -9)
    ..lineTo(-5, 9)
    ..close();

  /// A touch stick: where it rests (the Controls screen sets that and its size) until a
  /// thumb lands on its half of the screen, then under the thumb.
  void _stick(Canvas canvas, Stick? s, ControlId id, String label) {
    final c = game.controls, rest = c.rest(id), r = c.layout.radius(id);
    final ox = s?.ox ?? rest.x, oy = s?.oy ?? rest.y;
    _p.color = const Color(0x1AF1EFE6);
    canvas.drawCircle(Offset(ox, oy), r, _p);
    _stroke.color = const Color(0x59F1EFE6);
    canvas.drawCircle(Offset(ox, oy), r, _stroke);
    _p.color = const Color(0x73F1EFE6);
    canvas.drawCircle(Offset(s?.x ?? ox, s?.y ?? oy), 24 * r / Controls.stickR, _p);
    if (s == null) {
      final tp = _t(label, const Color(0xB3F1EFE6), 11, FontWeight.w700);
      // under the stick, or above it when it was moved to the bottom edge
      final below = oy + r + 10;
      tp.paint(
        canvas,
        Offset(ox - tp.width / 2, below + tp.height <= c.screen.height ? below : oy - r - 10 - tp.height),
      );
    }
  }

  @override
  bool shouldRepaint(HudPainter oldDelegate) => oldDelegate.game != game;
}
