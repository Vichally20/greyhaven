import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';

import '../../sim/world/map_data.dart';
import '../grayhaven_game.dart' show carScale;
import '../sprites/sprite_atlas.dart';
import 'scenery.dart';

/// The bank's floor, furniture, walls and the street out front with two police cars,
/// baked once into an image [k] times the world size. Port of the web game's
/// `buildBankBG`, `drawFurniture` and `drawTreeOn`, which bake at k = 1.25.
ui.Image bakeBank(MapData map, SpriteAtlas vehicles, double k) {
  final rec = ui.PictureRecorder();
  final g = Canvas(rec)..scale(k);
  final bw = map.width, bh = map.height, out = map.worldHeight;
  final p = Paint();
  final line = Paint()..style = PaintingStyle.stroke;

  void zone(double x, double y, double w, double h, int col) {
    p.color = Color(col);
    g.drawRect(Rect.fromLTWH(x, y, w, h), p);
  }

  // street outside
  zone(0, bh, bw, out - bh, 0xFF85827A);
  zone(0, bh + 60, bw, out - bh - 60, 0xFF2C2D2F);
  // floors
  zone(0, 0, bw, bh, 0xFFD6D1C3);
  for (var j = 0, y = 630.0; y < bh; y += 80, j++) {
    for (var i = 0, x = 520.0; x < 1480; x += 80, i++) {
      if ((i + j) % 2 == 0) zone(x, y, 80, 80, 0xFFC6BFAE);
    }
  }
  zone(520, 380, 960, 220, 0xFF8A6A4A);
  line
    ..color = const Color(0x1F000000)
    ..strokeWidth = 1;
  for (var y = 380.0; y < 600; y += 22) {
    g.drawLine(Offset(520, y), Offset(1480, y), line);
  }
  zone(20, 380, 480, 420, 0xFF4A5A6A);
  zone(20, 820, 480, 400, 0xFF556274);
  zone(1500, 380, 480, 420, 0xFF5C4A5E);
  zone(1500, 820, 480, 400, 0xFFA9B2A4);
  for (var j = 0, y = 820.0; y < bh; y += 40, j++) {
    for (var i = 0, x = 1500.0; x < 1980; x += 40, i++) {
      if ((i + j) % 2 == 0) zone(x, y, 40, 40, 0xFF98A194);
    }
  }
  zone(20, 260, 1960, 100, 0xFF9A978D);
  zone(20, 20, 620, 220, 0xFF3F4448);
  zone(660, 20, 680, 220, 0xFF6F757B);
  zone(1360, 20, 620, 220, 0xFFB5AA92);
  line.color = const Color(0x14FFFFFF);
  for (var x = 660.0; x < 1340; x += 16) {
    g.drawLine(Offset(x, 20), Offset(x + 16, 240), line);
  }

  // entrance mat, glass doors and the name on the pavement
  zone(930, 1150, 140, 60, 0xFF3A3B3C);
  zone(940, bh - 20, 120, 20, 0x598FD3FF);
  drawCentredText(g, 'GRAYHAVEN SAVINGS', 1000, bh + 40, 22, FontWeight.w800, const Color(0xFFE8E4D8));

  // queue ropes in the lobby
  line
    ..color = const Color(0xFFA8322A)
    ..strokeWidth = 3;
  const posts = [880.0, 960.0, 1040.0, 1120.0];
  for (final x in posts) {
    g.drawLine(Offset(x, 660), Offset(x, 760), line);
  }
  p.color = const Color(0xFFC9A227);
  for (final x in posts) {
    for (final y in const [660.0, 760.0]) {
      g.drawCircle(Offset(x, y), 5, p);
    }
  }

  // the vault door, swung open against the hallway wall
  g.save();
  g.translate(1000, 250);
  p.color = const Color(0x59000000);
  g.drawCircle(const Offset(8, 10), 62, p);
  // the web game's gradient is centred 130 px away, so the whole door gets its last stop
  p.color = const Color(0xFF7D8489);
  g.drawCircle(const Offset(-130, 0), 58, p);
  line
    ..color = const Color(0xFF4F555A)
    ..strokeWidth = 6;
  g.drawCircle(const Offset(-130, 0), 58, line);
  line.strokeWidth = 5;
  for (var a = 0; a < 6; a++) {
    g.drawLine(const Offset(-130, 0), Offset(-130 + math.cos(a) * 40, math.sin(a) * 40), line);
  }
  g.restore();

  for (final f in map.furniture) {
    drawFurniture(g, f, p, line);
  }

  // walls with a light top edge, shadows first
  p.color = const Color(0x4D000000);
  for (final s in map.walls) {
    g.drawRect(Rect.fromLTWH(s.x + 4, s.y + 6, s.w, s.h), p);
  }
  for (final s in map.walls) {
    zone(s.x, s.y, s.w, s.h, 0xFF2B2D2F);
    zone(s.x, s.y, s.w, 4, 0xFF4B4E51);
  }

  // police cars waiting outside, with a soft drop shadow. The web game's canvas shadow
  // ignores its 1.25x bake scale, so in world units it is 6 / 1.25 by 8 / 1.25, blur 5 / 1.25.
  const cars = [(820.0, 50.0, -math.pi / 2 + 0.15), (1190.0, 52.0, math.pi / 2 - 0.12)];
  for (final (x, dy, a) in cars) {
    drawShadowedSprite(g, vehicles, 'car_police', x, bh + dy, a, 48 * carScale, dx: 4.8, dy: 6.4, blur: 4);
  }

  return rec.endRecording().toImageSync((bw * k).ceil(), (out * k).ceil());
}

/// One piece of furniture with its shadow. Port of `drawFurniture`.
void drawFurniture(Canvas g, Furniture s, Paint p, Paint line) {
  final x0 = s.x, y0 = s.y, w = s.w, h = s.h;
  void rect(double x, double y, double rw, double rh, int col) {
    p.color = Color(col);
    g.drawRect(Rect.fromLTWH(x, y, rw, rh), p);
  }

  rect(x0 + 4, y0 + 6, w, h, 0x4D000000); // shadow
  switch (s.type) {
    case 'counter':
      rect(x0, y0, w, h, 0xFFB9B6AB);
      rect(x0, y0, w, 8, 0xFFE2DFD5);
      for (var x = x0 + 20; x < x0 + w - 40; x += 140) {
        rect(x, y0 + 10, 90, 6, 0x598FD3FF);
      }
    case 'pillar':
      final c = Offset(x0 + w / 2, y0 + h / 2);
      p.color = const Color(0xFFE8E4D8);
      g.drawCircle(c, w / 2, p);
      line
        ..color = const Color(0xFFB9B6AB)
        ..strokeWidth = 3;
      g.drawCircle(c, w / 2, line);
    case 'bench':
      rect(x0, y0, w, h, 0xFF6B4E36);
      for (var x = x0 + 4; x < x0 + w; x += 14) {
        rect(x, y0 + 3, 8, h - 6, 0xFF8A6A4A);
      }
    case 'plant':
      drawTree(g, x0 + w / 2, y0 + h / 2, 18);
    case 'atm':
      rect(x0, y0, w, h, 0xFF3A3F46);
      rect(x0 + 18, y0 + 10, 8, 14, 0xFF5FD39A);
    case 'desk' || 'table':
      final desk = s.type == 'desk';
      rect(x0, y0, w, h, desk ? 0xFF6B4E36 : 0xFF9A8F74);
      rect(x0, y0, w, 5, 0x1FFFFFFF);
      if (desk) {
        rect(x0 + w / 2 - 18, y0 + 6, 36, 8, 0xFF1E2226);
        rect(x0 + 12, y0 + 20, 22, 16, 0xFFE8E4D8);
      }
    case 'cabinet':
      rect(x0, y0, w, h, 0xFF7A7F84);
      line
        ..color = const Color(0xFF5B5F63)
        ..strokeWidth = 2;
      for (var y = y0 + 20; y < y0 + h; y += 22) {
        g.drawLine(Offset(x0, y), Offset(x0 + w, y), line);
      }
    case 'sofa':
      rect(x0, y0, w, h, 0xFF7D4B3C);
      rect(x0 + 8, y0 + 6, w - 12, h - 12, 0xFF8F5A48);
    case 'vending':
      rect(x0, y0, w, h, 0xFFA8322A);
      rect(x0 + 6, y0 + 6, w - 12, 30, 0x808FD3FF);
    case 'monitors':
      rect(x0, y0, w, h, 0xFF4A4C4F);
      for (var x = x0 + 10; x < x0 + w - 30; x += 52) {
        rect(x, y0 + 6, 44, 22, 0xFF1E2226);
        rect(x + 4, y0 + 10, 36, 14, 0x995FD39A);
      }
    case 'gold':
      rect(x0, y0, w, h, 0xFF5B5F63);
      for (var y = y0 + 8; y < y0 + h - 12; y += 18) {
        for (var x = x0 + 6; x < x0 + w - 10; x += 20) {
          rect(x, y, 16, 10, 0xFFE0B23A);
          rect(x, y, 16, 3, 0xFFF4D77A);
        }
      }
    case 'cart':
      rect(x0, y0, w, h, 0xFF8D8F92);
      for (final (dx, dy) in const [(16.0, 14.0), (36.0, 22.0), (54.0, 14.0)]) {
        p.color = const Color(0xFFB49A64);
        g.drawCircle(Offset(x0 + dx, y0 + dy), 10, p);
        drawCentredText(g, r'$', x0 + dx, y0 + dy + 4, 10, FontWeight.w700, const Color(0xFF5A4A2A));
      }
    case 'boxes':
      rect(x0, y0, w, h, 0xFF9A8A6A);
      line
        ..color = const Color(0xFF6B5F45)
        ..strokeWidth = 1.5;
      for (var x = x0; x < x0 + w; x += 24) {
        g.drawRect(Rect.fromLTWH(x + 2, y0 + 3, 20, 15), line);
        g.drawRect(Rect.fromLTWH(x + 2, y0 + 21, 20, 15), line);
      }
  }
}
