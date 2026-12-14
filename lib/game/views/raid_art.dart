import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';

import '../../sim/core/geometry.dart';
import '../../sim/core/v2.dart';
import '../../sim/missions/raid.dart';
import '../sprites/sprite_atlas.dart';
import 'bank_art.dart' show drawFurniture;
import 'scenery.dart';

Color _hex(String s) => Color(0xFF000000 | int.parse(s.substring(1), radix: 16));

void _crate(Canvas g, Box f, Paint p, Paint line, {int shadow = 0x4D000000, double sx = 4, double sy = 6}) {
  p.color = Color(shadow);
  g.drawRect(Rect.fromLTWH(f.x + sx, f.y + sy, f.w, f.h), p);
  p.color = const Color(0xFF8A6A42);
  g.drawRect(Rect.fromLTWH(f.x, f.y, f.w, f.h), p);
  line
    ..color = const Color(0xFF5A4428)
    ..strokeWidth = 3;
  g.drawRect(Rect.fromLTWH(f.x + 3, f.y + 3, f.w - 6, f.h - 6), line);
  g.drawLine(Offset(f.x + 3, f.y + 3), Offset(f.x + f.w - 3, f.y + f.h - 3), line);
}

/// One floor of the raid building baked into an image [k] times the world size: room floors
/// by material, the corridor runner, the stairwell with its UP / DOWN signs, furniture, walls
/// and windows. Port of the web game's `drawFloorBG` (baked at k = 1.25).
ui.Image bakeRaidFloor(RaidFloor f, Box stair, double k) {
  final rec = ui.PictureRecorder();
  final g = Canvas(rec)..scale(k);
  final w = f.width, h = f.height;
  final p = Paint();
  final line = Paint()..style = PaintingStyle.stroke;
  final rng = math.Random(f.i * 31 + 7);

  void fill(double x, double y, double rw, double rh, int col) {
    p.color = Color(col);
    g.drawRect(Rect.fromLTWH(x, y, rw, rh), p);
  }

  fill(0, 0, w, h, 0xFF9A978D);
  const mats = {
    'tile': (0xFFD6D1C3, 0xFFCBC5B5),
    'concrete': (0xFF8E8B82, 0xFF85827A),
    'carpet': (0xFF4A5A6A, 0xFF46566A),
    'wood': (0xFF8A6A4A, 0xFF7D5F42),
    'stairs': (0xFF6F6E68, 0xFF6F6E68),
  };
  for (final r in f.rooms) {
    final m = mats[r.kind] ?? mats['concrete']!;
    fill(r.x, r.y, r.w, r.h, m.$1);
    if (r.kind == 'tile') {
      for (var y = r.y, j = 0; y < r.bottom; y += 50, j++) {
        for (var x = r.x, i = 0; x < r.right; x += 50, i++) {
          if ((i + j).isOdd) fill(x, y, 50, 50, m.$2);
        }
      }
    }
    if (r.kind == 'wood') {
      line
        ..color = const Color(0x1F000000)
        ..strokeWidth = 1;
      for (var y = r.y; y < r.bottom; y += 22) {
        g.drawLine(Offset(r.x, y), Offset(r.right, y), line);
      }
    }
    if (r.kind == 'concrete') {
      p.color = const Color(0x14000000);
      for (var n = 0; n < 300; n++) {
        g.drawRect(Rect.fromLTWH(r.x + rng.nextDouble() * r.w, r.y + rng.nextDouble() * r.h, 2, 2), p);
      }
    }
  }
  // corridor runner
  fill(40, 430, w - 80, 40, 0xFF7A3F36);
  line
    ..color = const Color(0xFFC9A227)
    ..strokeWidth = 2;
  g.drawRect(Rect.fromLTWH(46, 436, w - 92, 28), line);
  // stairs
  fill(stair.x, stair.y, stair.w, stair.h, 0xFF5B5F63);
  for (var y = stair.y + 10; y < stair.bottom - 10; y += 18) {
    fill(stair.x + 10, y, stair.w - 20, 7, 0x29FFFFFF);
  }
  const gold = Color(0xFFC9A227);
  final scx = stair.x + stair.w / 2;
  drawCentredText(g, f.i < 2 ? 'UP ${f.i + 2}F' : 'ROOF LOCKED', scx, stair.y + 40, 18, FontWeight.w800, gold);
  if (f.i > 0) drawCentredText(g, 'DOWN ${f.i}F', scx, stair.bottom - 30, 18, FontWeight.w800, gold);
  if (f.i == 0) drawCentredText(g, 'ENTRY', 50, 412, 13, FontWeight.w700, const Color(0xFF5FD39A));
  for (final s in f.furn) {
    if (s.type == 'bed') {
      fill(s.x + 4, s.y + 6, s.w, s.h, 0x4D000000);
      fill(s.x, s.y, s.w, s.h, 0xFF5C6A7A);
      fill(s.x + 10, s.y + 8, s.w - 20, 30, 0xFFE6E2D6);
    } else if (s.type == 'crate') {
      _crate(g, s, p, line);
    } else {
      drawFurniture(g, s, p, line);
    }
  }
  // walls and windows
  for (final s in f.walls) {
    fill(s.x + 4, s.y + 6, s.w, s.h, 0x4D000000);
  }
  for (final s in f.walls) {
    fill(s.x, s.y, s.w, s.h, 0xFF2B2D2F);
    fill(s.x, s.y, s.w, 4, 0xFF4B4E51);
  }
  for (var x = 100.0; x < w - 100; x += 180) {
    fill(x, 4, 70, 12, 0x8C8FD3FF);
    fill(x, h - 16, 70, 12, 0x8C8FD3FF);
  }
  return rec.endRecording().toImageSync((w * k).ceil(), (h * k).ceil());
}

/// Ash Bay docks at night, baked at [k] times the world size: the yard's grit, painted lanes
/// and bay numbers, the water with the Marisol and the launch, floodlights, crates, crane legs,
/// the gun runners' trucks, the containers and the gantry cranes, under a night tint.
/// Port of `drawDocksBG` (baked at k = 1), with its seeded grit.
ui.Image bakeDocks(RaidFloor f, V2 boat, SpriteAtlas vehicles, Map<String, (double, double)> carSizes, double k) {
  final rec = ui.PictureRecorder();
  final g = Canvas(rec)..scale(k);
  final w = f.width, h = f.height;
  final p = Paint();
  final line = Paint()..style = PaintingStyle.stroke;
  var seed = 11;
  double r() => (seed = (seed * 9301 + 49297) % 233280) / 233280;

  void fill(double x, double y, double rw, double rh, Color c) {
    p.color = c;
    g.drawRect(Rect.fromLTWH(x, y, rw, rh), p);
  }

  fill(0, 0, w, h, const Color(0xFF34363A));
  for (var i = 0; i < 2600; i++) {
    final white = r() < 0.5, a = 0.03 + r() * 0.04;
    final x = r() * w, y = r() * h, rw = 2 + r() * 3, rh = 2 + r() * 3;
    fill(x, y, rw, rh, (white ? const Color(0xFFFFFFFF) : const Color(0xFF000000)).withValues(alpha: a));
  }
  // painted lanes and bay numbers
  line
    ..color = const Color(0x73D6B44A)
    ..strokeWidth = 4;
  for (final y in const [540.0, 730.0, 930.0, 1120.0]) {
    for (var x = 40.0; x < w - 40; x += 52) {
      g.drawLine(Offset(x, y), Offset(math.min(x + 30, w - 40), y), line);
    }
  }
  const bays = ['A', 'B', 'C', 'D', 'E'];
  for (var i = 0; i < bays.length; i++) {
    final tp = TextPainter(
      text: TextSpan(
        text: 'BAY ${bays[i]}',
        style: const TextStyle(color: Color(0x2EF1EFE6), fontSize: 34, fontWeight: FontWeight.w800),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    g.save();
    g.translate(40, 520.0 + i * 190 - tp.computeDistanceToActualBaseline(TextBaseline.alphabetic));
    g.scale(0.82, 1); // the web game's Arial Narrow
    tp.paint(g, Offset.zero);
    g.restore();
    tp.dispose();
  }
  // water and quay edge
  p.shader = ui.Gradient.linear(Offset.zero, const Offset(0, 150), const [Color(0xFF0B1A26), Color(0xFF14303F)]);
  g.drawRect(Rect.fromLTWH(0, 0, w, 150), p);
  p.shader = null;
  line
    ..color = const Color(0x298FD3FF)
    ..strokeWidth = 2;
  for (var i = 0; i < 70; i++) {
    final x = r() * w, y = 10 + r() * 120;
    g.drawPath(
      Path()
        ..moveTo(x, y)
        ..quadraticBezierTo(x + 14, y - 4, x + 28, y),
      line,
    );
  }
  fill(0, 146, w, 10, const Color(0xFF8A8478));
  for (var x = 0.0; x < w; x += 60) {
    fill(x, 150, 30, 5, const Color(0xFFE0B23A));
  }
  p.color = const Color(0xFF1A1C1E);
  for (var x = 120.0; x < w; x += 260) {
    g.drawCircle(Offset(x, 166), 7, p);
  }
  // the Marisol (cargo ship) to the east
  const cols = ['#a8322a', '#2f5d8a', '#4d6b3a', '#c47a2a', '#6f7478', '#7a3a5a', '#2a6a6a'];
  g.save();
  g.translate(1900, 70);
  p.color = const Color(0xFF1E2124);
  g.drawPath(
    Path()
      ..moveTo(-500, -58)
      ..lineTo(380, -58)
      ..quadraticBezierTo(470, 0, 380, 58)
      ..lineTo(-500, 58)
      ..close(),
    p,
  );
  fill(-490, -50, 860, 100, const Color(0xFF7A3A2A));
  for (var i = 0; i < 6; i++) {
    fill(-460.0 + i * 120, -40, 110, 36, _hex(cols[(i * 3) % cols.length]));
    fill(-460.0 + i * 120, 4, 110, 36, _hex(cols[(i * 3 + 2) % cols.length]));
  }
  fill(260, -44, 90, 88, const Color(0xFFE6E2D6));
  for (var i = 0; i < 4; i++) {
    fill(272.0 + i * 19, -30, 12, 8, const Color(0xFF2F5D8A));
  }
  final ship = TextPainter(
    text: const TextSpan(
      text: 'MARISOL',
      style: TextStyle(color: Color(0xD9F1EFE6), fontSize: 22, fontWeight: FontWeight.w800),
    ),
    textDirection: TextDirection.ltr,
  )..layout();
  g.save();
  g.translate(-470, 52 - ship.computeDistanceToActualBaseline(TextBaseline.alphabetic));
  g.scale(0.82, 1);
  ship.paint(g, Offset.zero);
  g.restore();
  ship.dispose();
  g.restore();
  // the launch at the west gangway
  g.save();
  g.translate(boat.x, 90);
  p.color = const Color(0xFFD8D4C8);
  g.drawPath(
    Path()
      ..moveTo(-90, -28)
      ..lineTo(70, -28)
      ..quadraticBezierTo(120, 0, 70, 28)
      ..lineTo(-90, 28)
      ..close(),
    p,
  );
  fill(-60, -18, 70, 36, const Color(0xFF2F5D8A));
  fill(-10, -14, 16, 28, const Color(0xFF99AADD));
  fill(-14, 28, 28, 60, const Color(0xFF6A5A42));
  p.color = const Color(0x40FFFFFF);
  g.drawPath(
    Path()
      ..moveTo(-90, -20)
      ..lineTo(-160, -36)
      ..lineTo(-160, 36)
      ..lineTo(-90, 20)
      ..close(),
    p,
  );
  g.restore();
  drawCentredText(g, 'LAUNCH', boat.x, 132, 16, FontWeight.w700, const Color(0xFFF0C060));
  // floodlight pools
  const lamps = [
    (600.0, 250.0),
    (1400.0, 250.0),
    (1800.0, 330.0),
    (300.0, 720.0),
    (1100.0, 720.0),
    (1900.0, 720.0),
    (600.0, 1120.0),
    (1400.0, 1120.0),
    (2150.0, 1120.0),
    (180.0, 1300.0),
  ];
  for (final (x, y) in lamps) {
    p.shader = ui.Gradient.radial(Offset(x, y), 260, const [Color(0x47FFE6AA), Color(0x00FFE6AA)], const [10 / 260, 1]);
    g.drawRect(Rect.fromLTWH(x - 260, y - 260, 520, 520), p);
    p.shader = null;
    p.color = const Color(0xFF1A1C1E);
    g.drawCircle(Offset(x, y), 7, p);
    p.color = const Color(0xFFFFE9B0);
    g.drawCircle(Offset(x, y), 3, p);
  }
  // the gate's sign is left-aligned at x 140 in the web game
  final gate = TextPainter(
    text: const TextSpan(
      text: 'GATE 3',
      style: TextStyle(color: Color(0xFF5FD39A), fontSize: 16, fontWeight: FontWeight.w700),
    ),
    textDirection: TextDirection.ltr,
  )..layout();
  gate.paint(g, Offset(140, 1372 - gate.computeDistanceToActualBaseline(TextBaseline.alphabetic)));
  gate.dispose();
  // crates, crane legs, trucks
  for (final s in f.furn) {
    switch (s.type) {
      case 'crate':
        _crate(g, s, p, line, shadow: 0x59000000, sx: 5, sy: 7);
      case 'leg':
        fill(s.x, s.y, s.w, s.h, const Color(0xFFC9A227));
        fill(s.x + 6, s.y + 6, s.w - 12, s.h - 12, const Color(0xFF1A1C1E));
      case 'truck':
        final size = carSizes[s.key];
        if (size == null) break;
        final scale = s.h / size.$2 * 1.02;
        drawShadowedSprite(
          g,
          vehicles,
          s.key!,
          s.x + s.w / 2,
          s.y + s.h / 2,
          math.pi,
          size.$1 * scale,
          dx: 4,
          dy: 6,
          blur: 8,
        );
    }
  }
  // containers with corrugation, stacked look
  for (final s in f.walls) {
    final c = s.color;
    if (c == null) {
      fill(s.x, s.y, s.w, s.h, const Color(0xFF4A4C48));
      for (var i = 0.0; i < math.max(s.w, s.h); i += 14) {
        if (s.w > s.h) {
          fill(s.x + i, s.y, 2, s.h, const Color(0xFF6A6C66));
        } else {
          fill(s.x, s.y + i, s.w, 2, const Color(0xFF6A6C66));
        }
      }
      continue;
    }
    fill(s.x + 7, s.y + 9, s.w, s.h, const Color(0x66000000));
    fill(s.x, s.y, s.w, s.h, _hex(c));
    if (s.w > s.h) {
      for (var x = s.x + 8; x < s.right - 4; x += 10) {
        fill(x, s.y + 3, 3, s.h - 6, const Color(0x2E000000));
      }
    } else {
      for (var y = s.y + 8; y < s.bottom - 4; y += 10) {
        fill(s.x + 3, y, s.w - 6, 3, const Color(0x2E000000));
      }
    }
    line
      ..color = const Color(0x73000000)
      ..strokeWidth = 3;
    g.drawRect(Rect.fromLTWH(s.x + 1.5, s.y + 1.5, s.w - 3, s.h - 3), line);
    fill(s.x, s.y, s.w, 5, const Color(0x14FFFFFF));
  }
  // gantry cranes overhead
  for (final cx in const [600.0, 1400.0]) {
    const leg = Color(0x8CC9A227);
    fill(cx - 130, 158, 18, 184, leg);
    fill(cx + 112, 158, 18, 184, leg);
    fill(cx - 130, 158, 260, 16, leg);
    fill(cx - 130, 326, 260, 16, leg);
    fill(cx - 10, 20, 20, 300, const Color(0x66C9A227));
  }
  // night tint
  fill(0, 0, w, h, const Color(0x520A1428));
  return rec.endRecording().toImageSync((w * k).ceil(), (h * k).ceil());
}
