import 'dart:collection';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';

import '../../sim/vehicles/city.dart';
import 'scenery.dart';

/// The chase city, drawn one grid cell at a time. A cell runs from one road centre line
/// to the next, so it holds one block, its sidewalks, and half of each road around it.
/// Each cell is recorded once into a [ui.Picture] and replayed while it is near the
/// screen. Port of the web game's `drawCity`, `drawBlock` and `roadPattern`, minus the
/// skid marks and parked cars, which the view draws on top each frame.
class CityArt {
  CityArt(this.city) : _road = _roadNoise();

  final CityGrid city;
  final ui.Image _road;
  final LinkedHashMap<(int, int), ui.Picture> _cells = LinkedHashMap();

  late final Paint _asphalt = Paint()..shader = ui.ImageShader(_road, TileMode.repeated, TileMode.repeated, _halfScale);

  /// The noise image is baked at 2x and drawn at half size, so it stays crisp.
  static final Float64List _halfScale = Float64List.fromList([
    0.5, 0, 0, 0, //
    0, 0.5, 0, 0, //
    0, 0, 1, 0, //
    0, 0, 0, 1, //
  ]);

  /// Asphalt: dark grey with 900 light and dark specks per 256 px tile.
  static ui.Image _roadNoise() {
    final rec = ui.PictureRecorder();
    final g = Canvas(rec);
    g.drawRect(const Rect.fromLTWH(0, 0, 512, 512), Paint()..color = const Color(0xFF2C2D2F));
    final r = math.Random(3),
        light = Paint()..color = const Color(0x0DFFFFFF),
        dark = Paint()..color = const Color(0x33000000);
    for (var i = 0; i < 900; i++) {
      g.drawRect(Rect.fromLTWH(r.nextDouble() * 512, r.nextDouble() * 512, 4, 4), r.nextDouble() < 0.5 ? light : dark);
    }
    final pic = rec.endRecording();
    final img = pic.toImageSync(512, 512);
    pic.dispose();
    return img;
  }

  /// Draws every cell overlapping the world rect [x0, x1] x [y0, y1].
  void draw(Canvas canvas, double x0, double y0, double x1, double y1) {
    final i0 = (x0 / cell).floor(), i1 = (x1 / cell).floor(), j0 = (y0 / cell).floor(), j1 = (y1 / cell).floor();
    for (var i = i0; i <= i1; i++) {
      for (var j = j0; j <= j1; j++) {
        canvas.drawPicture(_cell(i, j));
      }
    }
  }

  ui.Picture _cell(int i, int j) {
    final key = (i, j);
    final hit = _cells.remove(key);
    if (hit != null) return _cells[key] = hit; // most recently used last
    final pic = _record(i, j);
    _cells[key] = pic;
    if (_cells.length > 48) _cells.remove(_cells.keys.first)!.dispose();
    return pic;
  }

  void dispose() {
    for (final p in _cells.values) {
      p.dispose();
    }
    _cells.clear();
    _road.dispose();
  }

  ui.Picture _record(int i, int j) {
    final rec = ui.PictureRecorder();
    final g = Canvas(rec);
    final cx0 = i * cell, cy0 = j * cell, area = Rect.fromLTWH(cx0, cy0, cell, cell);
    g.clipRect(area);
    final p = Paint();
    p.color = const Color(0xFF85827A);
    g.drawRect(area, p);
    _block(g, city.block(i, j));

    const rw = roadHalf;
    final xs = [cx0, cx0 + cell], ys = [cy0, cy0 + cell];
    // curbs, then asphalt
    p.color = const Color(0xFFA9A59A);
    for (final x in xs) {
      g.drawRect(Rect.fromLTWH(x - rw - 3, cy0, 2 * rw + 6, cell), p);
    }
    for (final y in ys) {
      g.drawRect(Rect.fromLTWH(cx0, y - rw - 3, cell, 2 * rw + 6), p);
    }
    for (final x in xs) {
      g.drawRect(Rect.fromLTWH(x - rw, cy0, 2 * rw, cell), _asphalt);
    }
    for (final y in ys) {
      g.drawRect(Rect.fromLTWH(cx0, y - rw, cell, 2 * rw), _asphalt);
    }

    // lane markings between crossings: double yellow centre line, dashed white lane lines
    final yellow = Paint()
      ..color = const Color(0xFFD6B44A)
      ..strokeWidth = 2.5
      ..style = PaintingStyle.stroke;
    final white = Paint()
      ..color = const Color(0xBFDCD8CD)
      ..strokeWidth = 2.5
      ..style = PaintingStyle.stroke;
    final a = cx0 + rw + 24, b = cx0 + cell - rw - 24;
    for (final y in ys) {
      for (final o in const [-3.0, 3.0]) {
        g.drawLine(Offset(a, y + o), Offset(b, y + o), yellow);
      }
      for (final o in const [-50.0, 50.0]) {
        _dashes(g, a, y + o, b, y + o, white);
      }
    }
    final c = cy0 + rw + 24, d = cy0 + cell - rw - 24;
    for (final x in xs) {
      for (final o in const [-3.0, 3.0]) {
        g.drawLine(Offset(x + o, c), Offset(x + o, d), yellow);
      }
      for (final o in const [-50.0, 50.0]) {
        _dashes(g, x + o, c, x + o, d, white);
      }
    }

    // crosswalks at the four corners' crossings
    p.color = const Color(0xB3DCD8CD);
    for (final x in xs) {
      for (final y in ys) {
        for (var k = -rw + 8; k < rw - 8; k += 14) {
          g.drawRect(Rect.fromLTWH(x - rw - 22, y + k, 16, 7), p);
          g.drawRect(Rect.fromLTWH(x + rw + 6, y + k, 16, 7), p);
          g.drawRect(Rect.fromLTWH(x + k, y - rw - 22, 7, 16), p);
          g.drawRect(Rect.fromLTWH(x + k, y + rw + 6, 7, 16), p);
        }
      }
    }
    return rec.endRecording();
  }

  /// A straight dashed line, 26 on and 22 off from its start, like `setLineDash([26, 22])`.
  static void _dashes(Canvas g, double x0, double y0, double x1, double y1, Paint paint) {
    final len = math.sqrt((x1 - x0) * (x1 - x0) + (y1 - y0) * (y1 - y0));
    final ux = (x1 - x0) / len, uy = (y1 - y0) / len;
    for (var s = 0.0; s < len; s += 48) {
      final e = math.min(len, s + 26);
      g.drawLine(Offset(x0 + ux * s, y0 + uy * s), Offset(x0 + ux * e, y0 + uy * e), paint);
    }
  }

  void _block(Canvas g, Block b) {
    final x0 = b.x0, y0 = b.y0;
    const s = lot;
    final p = Paint();
    switch (b.kind) {
      case BlockKind.park:
        p.color = const Color(0xFF4F6136);
        g.drawRect(Rect.fromLTWH(x0, y0, s, s), p);
        p.color = const Color(0xFF9A8F74);
        g.drawRect(Rect.fromLTWH(x0 + s / 2 - 9, y0, 18, s), p);
        g.drawRect(Rect.fromLTWH(x0, y0 + s / 2 - 9, s, 18), p);
        p.color = const Color(0xFF7A9AB0);
        g.drawCircle(Offset(x0 + s / 2, y0 + s / 2), 26, p);
        g.drawCircle(
          Offset(x0 + s / 2, y0 + s / 2),
          26,
          Paint()
            ..color = const Color(0xFFC9C6BC)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 4,
        );
      case BlockKind.lot:
        p.color = const Color(0xFF3A3B3C);
        g.drawRect(Rect.fromLTWH(x0, y0, s, s), p);
        final line = Paint()
          ..color = const Color(0x99C9C6BC)
          ..strokeWidth = 2;
        for (var k = 0; k <= 8; k++) {
          final x = x0 + 14 + k * 52;
          g.drawLine(Offset(x, y0 + 20), Offset(x, y0 + 120), line);
          g.drawLine(Offset(x, y0 + s - 120), Offset(x, y0 + s - 20), line);
        }
      case BlockKind.bld:
        p.color = const Color(0xFF6F6E68);
        g.drawRect(Rect.fromLTWH(x0, y0, s, s), p);
        final edge = Paint()
          ..color = const Color(0x29FFFFFF)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3;
        for (final bd in b.blds) {
          p.color = const Color(0x61000000);
          g.drawRect(Rect.fromLTWH(bd.x + 8, bd.y + 10, bd.w, bd.h), p);
          p.color = Color(bd.col);
          g.drawRect(Rect.fromLTWH(bd.x, bd.y, bd.w, bd.h), p);
          g.drawRect(Rect.fromLTWH(bd.x + 5, bd.y + 5, bd.w - 10, bd.h - 10), edge);
          final sky = bd.sky;
          if (sky != null) {
            p.color = const Color(0xFF4A6370);
            g.drawRect(Rect.fromLTWH(sky.x, sky.y, sky.w, 24), p);
          }
          for (final a in bd.ac) {
            p.color = const Color(0xFFC9C6BC);
            g.drawRect(Rect.fromLTWH(a.x, a.y, 14, 14), p);
            p.color = const Color(0xFF6F706B);
            g.drawCircle(Offset(a.x + 7, a.y + 7), 4.5, p);
          }
        }
    }
    for (final t in b.trees) {
      drawTree(g, t.x, t.y, t.r);
    }
    for (final l in b.lamps) {
      p.color = const Color(0x59000000);
      g.drawRect(Rect.fromLTWH(l.x - 1, l.y, 7, 7), p);
      p.color = const Color(0xFF4A4C4F);
      g.drawRect(Rect.fromLTWH(l.x - 3.5, l.y - 3.5, 7, 7), p);
      p.color = const Color(0xFFE6DFAE);
      g.drawCircle(Offset(l.x, l.y), 2, p);
    }
  }
}
