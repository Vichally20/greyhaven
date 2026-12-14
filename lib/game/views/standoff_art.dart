import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';

import '../../sim/missions/standoff.dart';
import '../sprites/sprite_atlas.dart';
import 'scenery.dart';

/// The standoff street: the bank's roof and front, pavements, the road with its markings,
/// the car park, planters, barriers, trees, the parked cars and the police tape, baked
/// once into an image [k] times the view size. Port of the web game's `buildBackground`.
ui.Image bakeStandoff(StandoffLayout layout, SpriteAtlas vehicles, double k) {
  final rec = ui.PictureRecorder();
  final g = Canvas(rec)..scale(k);
  final w = layout.map.width, h = layout.map.height;
  final top = layout.roadTop, bottom = layout.roadBottom;
  final p = Paint();
  final line = Paint()..style = PaintingStyle.stroke;

  void rect(double x, double y, double rw, double rh, int col) {
    p.color = Color(col);
    g.drawRect(Rect.fromLTWH(x, y, rw, rh), p);
  }

  void stroke(int col, double width) => line
    ..color = Color(col)
    ..strokeWidth = width;

  // plaza / lot
  rect(0, 0, w, h, 0xFF5D5D58);
  // buildings
  for (final (x, y, rw, rh, col) in const [
    (0.0, 0.0, 372.0, 120.0, 0xFF6F6A63),
    (380.0, 0.0, 520.0, 120.0, 0xFFB9B6AB),
    (908.0, 0.0, 372.0, 120.0, 0xFF5F646B),
  ]) {
    rect(x, y, rw, rh, col);
    stroke(0x2EFFFFFF, 3);
    g.drawRect(Rect.fromLTWH(x + 4, y + 4, rw - 8, rh - 12), line);
  }
  rect(0, 120, w, 14, 0x59000000);
  // roof vents
  for (final (x, y) in const [
    (60.0, 30.0), (86.0, 30.0), (300.0, 64.0), (980.0, 34.0), (1006.0, 34.0), //
    (1200.0, 70.0), (420.0, 24.0), (446.0, 24.0), (850.0, 24.0),
  ]) {
    rect(x, y, 16, 16, 0xFFC9C6BC);
    p.color = const Color(0xFF6F706B);
    g.drawCircle(Offset(x + 8, y + 8), 5, p);
  }
  rect(120, 40, 160, 30, 0xFF4A6370);
  stroke(0xFFA8A69D, 2);
  for (var x = 120.0; x <= 280; x += 20) {
    g.drawLine(Offset(x, 40), Offset(x, 70), line);
  }
  drawCentredText(
    g,
    'GRAYHAVEN SAVINGS',
    640,
    62,
    54,
    FontWeight.w800,
    const Color(0xBF282826),
    maxWidth: 470,
    middle: true,
  );

  // pavements
  rect(0, 120, w, top - 120, 0xFF85827A);
  rect(0, bottom, w, 552 - bottom, 0xFF85827A);
  rect(0, 120, w, 8, 0x59000000);
  stroke(0x1F000000, 1);
  for (var x = 0.0; x < w; x += 40) {
    g.drawLine(Offset(x, 128), Offset(x, top), line);
    g.drawLine(Offset(x, bottom), Offset(x, 552), line);
  }
  rect(0, top - 4, w, 4, 0xFFA9A59A);
  rect(0, bottom, w, 4, 0xFFA9A59A);

  // road, with grit
  rect(0, top, w, bottom - top, 0xFF2C2D2F);
  final grit = math.Random(1);
  final light = Paint()..color = const Color(0x0DFFFFFF), dark = Paint()..color = const Color(0x2E000000);
  for (var i = 0; i < 2600; i++) {
    final paint = grit.nextDouble() < 0.5 ? light : dark;
    g.drawRect(Rect.fromLTWH(grit.nextDouble() * w, top + grit.nextDouble() * (bottom - top), 2, 2), paint);
  }
  stroke(0xFFD6B44A, 2.5);
  for (final y in const [357.0, 363.0]) {
    g.drawLine(Offset(0, y), Offset(w, y), line);
  }
  stroke(0xBFDCD8CD, 2.5);
  for (final y in const [296.0, 424.0]) {
    for (var x = 0.0; x < w; x += 48) {
      g.drawLine(Offset(x, y), Offset(math.min(w, x + 26), y), line);
    }
  }
  for (var y = top + 8; y < bottom - 8; y += 16) {
    rect(1100, y, 44, 8, 0xB3DCD8CD);
  }
  stroke(0xFF17181A, 1.3);
  for (final pts in const [
    [(140.0, 250.0), (152.0, 262.0), (148.0, 276.0), (162.0, 286.0)],
    [(760.0, 440.0), (772.0, 432.0), (786.0, 438.0), (794.0, 426.0)],
    [(300.0, 470.0), (312.0, 462.0), (318.0, 476.0)],
  ]) {
    final path = Path()..moveTo(pts[0].$1, pts[0].$2);
    for (final (x, y) in pts.skip(1)) {
      path.lineTo(x, y);
    }
    g.drawPath(path, line);
  }
  p.color = const Color(0xFF1C1D1E);
  for (final (x, y, rx, ry) in const [(220.0, 336.0, 9.0, 5.0), (980.0, 402.0, 8.0, 5.0), (520.0, 276.0, 6.0, 4.0)]) {
    g.drawOval(Rect.fromCenter(center: Offset(x, y), width: rx * 2, height: ry * 2), p);
  }

  // car park below
  rect(0, 552, w, h - 552, 0xFF55554F);
  stroke(0x8CC9C6BC, 2);
  for (var x = 20.0; x < 360; x += 44) {
    g.drawLine(Offset(x, 640), Offset(x, 712), line);
  }
  for (var x = 940.0; x < w; x += 44) {
    g.drawLine(Offset(x, 640), Offset(x, 712), line);
  }
  p.color = const Color(0xFF3A3B3A);
  g.drawCircle(const Offset(640, 600), 12, p);
  stroke(0xFF5A5B58, 2);
  g.drawCircle(const Offset(640, 600), 12, line);

  // planters and barriers
  for (final s in layout.map.furniture) {
    if (s.type == 'planter') {
      rect(s.x + 4, s.y + 5, s.w, s.h, 0x59000000);
      rect(s.x, s.y, s.w, s.h, 0xFF9A978D);
      rect(s.x + 5, s.y + 5, s.w - 10, s.h - 10, 0xFF5A4A36);
      drawTree(g, s.x + s.w / 2, s.y + s.h / 2, 17, sx: 5, sy: 6);
    } else if (s.type == 'barrier') {
      rect(s.x + 3, s.y + 4, s.w, s.h, 0x59000000);
      rect(s.x, s.y, s.w, s.h, 0xFFC9C6BC);
      for (var x = s.x + 4; x < s.x + s.w - 6; x += 14) {
        rect(x, s.y + 2, 7, s.h - 4, 0xFFC0392B);
      }
    }
  }
  for (final (x, y, r) in const [
    (30.0, 180.0, 22.0), (1250.0, 176.0, 22.0), (40.0, 600.0, 26.0), //
    (1240.0, 610.0, 26.0), (300.0, 590.0, 18.0), (980.0, 590.0, 18.0),
  ]) {
    drawTree(g, x, y, r, sx: 5, sy: 6);
  }

  // parked vehicles; the web game's canvas shadow ignores its 2x bake scale
  for (final c in layout.parked) {
    final size = layout.carSizes[c.key]!;
    drawShadowedSprite(g, vehicles, c.key, c.x, c.y, c.ang, size.w * StandoffSim.carScale, dx: 3, dy: 4, blur: 2.5);
  }

  // police tape
  stroke(0xFFE0B23A, 3);
  for (final (x0, x1) in const [(0.0, 380.0), (900.0, 1280.0)]) {
    for (var x = x0; x < x1; x += 16) {
      g.drawLine(Offset(x, 545), Offset(math.min(x1, x + 10), 545), line);
    }
  }

  return rec.endRecording().toImageSync((w * k).ceil(), (h * k).ceil());
}
