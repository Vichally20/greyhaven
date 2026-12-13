import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';

import '../../sim/missions/subway.dart';
import 'scenery.dart';

/// The station's floors, track, stairs, signs and fixtures, baked once into an image [k]
/// times the world size. Port of the web game's `buildSubwayBG` (which bakes at k = 1.25).
ui.Image bakeSubway(SubwayLayout l, double k) {
  final rec = ui.PictureRecorder();
  final g = Canvas(rec)..scale(k);
  final w = l.width, h = l.height, ty = l.turnY, pe = l.platEdge;
  final p = Paint();
  final line = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 1;

  void rect(double x, double y, double rw, double rh, int col) {
    p.color = Color(col);
    g.drawRect(Rect.fromLTWH(x, y, rw, rh), p);
  }

  // concourse tiles
  rect(0, 0, w, ty, 0xFFC9C6BC);
  line.color = const Color(0x14000000);
  for (var x = 0.0; x < w; x += 60) {
    g.drawLine(Offset(x, 0), Offset(x, ty), line);
  }
  for (var y = 0.0; y < ty; y += 60) {
    g.drawLine(Offset(0, y), Offset(w, y), line);
  }
  // platform concrete, speckled (a fixed seed, so it looks the same every time)
  rect(0, ty, w, pe - ty + 6, 0xFF8E8B82);
  final r = math.Random(4);
  for (var i = 0; i < 1800; i++) {
    rect(r.nextDouble() * w, ty + r.nextDouble() * 410, 2, 2, r.nextBool() ? 0x0DFFFFFF : 0x12000000);
  }
  // tactile strip at the platform edge
  rect(20, pe - 26, w - 40, 22, 0xFFE0B23A);
  p.color = const Color(0xFFB8901C);
  for (var x = 26.0; x < w - 26; x += 10) {
    for (var y = pe - 22; y < pe - 6; y += 8) {
      g.drawCircle(Offset(x, y), 1.6, p);
    }
  }
  rect(20, pe - 4, w - 40, 6, 0xFFD8D4C8);
  // track bed and rails
  rect(20, pe + 2, w - 40, h - pe - 22, 0xFF2A2622);
  for (var x = 24.0; x < w - 20; x += 26) {
    rect(x, 930, 14, 130, 0xFF4A3B2C);
  }
  rect(20, 950, w - 40, 6, 0xFF9A9690);
  rect(20, 1034, w - 40, 6, 0xFF9A9690);
  rect(20, 992, w - 40, 4, 0xFF6B6B66);
  // stairs to the street
  for (final e in l.exits) {
    final x0 = e.x - 90, y0 = 20.0;
    rect(x0, y0, 180, 160, 0xFF6F6E68);
    for (var y = y0 + 8; y < y0 + 150; y += 14) {
      rect(x0 + 6, y, 168, 6, 0x24FFFFFF);
    }
    rect(x0, y0 + 160, 12, 20, 0xFF2B2D2F);
    rect(x0 + 168, y0 + 160, 12, 20, 0xFF2B2D2F);
    drawCentredText(g, 'EXIT', e.x, y0 + 196, 15, FontWeight.w800, const Color(0xFF5FD39A));
  }
  // signs
  rect(860, 500, 480, 36, 0xFF1F2A44);
  drawCentredText(g, 'PLATFORM 1  ·  DOWNTOWN  →', 1100, 524, 18, FontWeight.w800, const Color(0xFFF1EFE6));
  rect(260, 150, 200, 30, 0xFF1F2A44);
  rect(1740, 150, 200, 30, 0xFF1F2A44);
  drawCentredText(g, 'TRAINS  ↓', 360, 170, 13, FontWeight.w700, const Color(0xFFF1EFE6));
  drawCentredText(g, 'TRAINS  ↓', 1840, 170, 13, FontWeight.w700, const Color(0xFFF1EFE6));
  // fixtures
  for (final s in l.solids) {
    if (s.type == 'wall') {
      rect(s.x, s.y, s.w, s.h, 0xFF2B2D2F);
      continue;
    }
    if (s.type == 'track') continue;
    rect(s.x + 4, s.y + 6, s.w, s.h, 0x4D000000);
    switch (s.type) {
      case 'turnstile':
        rect(s.x, s.y, s.w, s.h, 0xFF8D9297);
        rect(s.x, s.y, s.w, 5, 0xFFB8BCC0);
      case 'machine':
        rect(s.x, s.y, s.w, s.h, 0xFF2F5D8A);
        rect(s.x + 10, s.y + 8, s.w - 20, 14, 0xFF8FD3FF);
      case 'kiosk':
        rect(s.x, s.y, s.w, s.h, 0xFFA8322A);
        for (var x = s.x + 8; x < s.x + s.w - 8; x += 22) {
          rect(x, s.y + s.h - 18, 16, 12, 0xFFE6E2D6);
        }
        drawCentredText(g, 'NEWS', s.x + s.w / 2, s.y + 26, 13, FontWeight.w800, const Color(0xFFF1EFE6));
      case 'bench':
        rect(s.x, s.y, s.w, s.h, 0xFF6B4E36);
        for (var x = s.x + 4; x < s.x + s.w; x += 14) {
          rect(x, s.y + 3, 8, s.h - 6, 0xFF8A6A4A);
        }
      case 'pillar':
        rect(s.x, s.y, s.w, s.h, 0xFFE8E4D8);
        rect(s.x, s.y + 14, s.w, 8, 0xFF2F5D8A);
    }
  }
  // gate paddles
  for (final x in l.gates) {
    rect(x - 25, ty + 2, 6, 16, 0xFF5FD39A);
    rect(x + 19, ty + 2, 6, 16, 0xFF5FD39A);
  }
  return rec.endRecording().toImageSync((w * k).ceil(), (h * k).ceil());
}

/// Draws the four train cars on screen, doors open or shut. Port of `drawTrain`.
class TrainPainter {
  final Paint _p = Paint();
  final Paint _line = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 1
    ..color = const Color(0x26000000);

  void _rect(Canvas c, double x, double y, double w, double h, int col) {
    _p.color = Color(col);
    c.drawRect(Rect.fromLTWH(x, y, w, h), _p);
  }

  void paint(Canvas c, SubwaySim sim, double camX, double viewW) {
    final t = sim.train, l = sim.layout, len = l.carLen;
    if (t.state == TrainState.away) return;
    for (var car = 0; car < 4; car++) {
      final x = t.x + car * (len + l.carGap);
      const y = 912.0;
      if (x > camX + viewW + 40 || x + len < camX - 40) continue;
      _rect(c, x + 6, y + 8, len, 150, 0x66000000);
      _rect(c, x, y, len, 150, 0xFFB9BDC0);
      _rect(c, x + 6, y + 6, len - 12, 138, 0xFFD8DCDF);
      _rect(c, x, y, len, 10, 0xFF2F5D8A);
      _rect(c, x, y + 140, len, 10, 0xFF2F5D8A);
      for (final ax in const [90.0, 230.0, 370.0]) {
        _rect(c, x + ax - 24, y + 50, 48, 50, 0xFF9DA2A6);
      }
      for (var k = 20.0; k < len; k += 20) {
        c.drawLine(Offset(x + k, y + 16), Offset(x + k, y + 40), _line);
        c.drawLine(Offset(x + k, y + 110), Offset(x + k, y + 134), _line);
      }
      for (final o in l.doorOffs) {
        final open = t.doors;
        _rect(c, x + o - (open ? 22 : 18), y - 2, open ? 44 : 36, 10, open ? 0xFF1E2226 : 0xFF6F757B);
      }
    }
  }
}
