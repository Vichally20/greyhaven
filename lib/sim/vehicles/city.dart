import 'dart:collection';
import 'dart:math' as math;

import '../core/geometry.dart';
import '../core/rng.dart';

/// Pixels per metre in the chase.
const double pxm = 20;

/// Road centre spacing, road half-width and sidewalk width, in px.
const double cell = 720, roadHalf = 100, sidewalk = 36;

/// The buildable square inside each block.
const double lot = cell - 2 * (roadHalf + sidewalk);

/// Inner and outer lane offsets from the centre line.
const List<double> laneOff = [25, 75];

const List<int> roofCols = [
  0xFF6F6A63, 0xFF5F646B, 0xFF7A7064, 0xFF8A8F94, 0xFF6B6B66, 0xFFB9B6AB, 0xFF5D6266, 0xFF7D4B3C, //
];

const List<String> trafficKeys = ['car_sedan_red', 'car_sedan_blue', 'car_taxi', 'car_hatch_white', 'car_suv_grey'];

/// Scale of car sprites in the chase, same as the web game's `CAR_SCALE`.
const double carScale = 0.9;

/// Car sprite sizes in px, unscaled, by sprite key.
typedef CarSizes = Map<String, ({double w, double h})>;

/// Something solid in a block: a building, a tree trunk, a parked car or a lamp post.
class Solid extends Box {
  const Solid(super.x, super.y, super.w, super.h, {this.lamp = false, this.car = false});

  final bool lamp;

  /// A parked car: cover for someone on foot.
  final bool car;
}

enum BlockKind { bld, park, lot }

class Building {
  Building(this.x, this.y, this.w, this.h, this.col);

  final double x, y, w, h;

  /// Roof colour, ARGB.
  final int col;

  /// Air-conditioning units on the roof (top-left corners, 14 px squares).
  final List<({double x, double y})> ac = [];

  /// A skylight strip across the roof.
  ({double x, double y, double w})? sky;
}

/// One city block between four roads: buildings, a park or a car park, with lamp posts
/// on its sidewalks.
class Block {
  Block(this.bi, this.bj, this.x0, this.y0);

  final int bi, bj;

  /// Top-left of the buildable square, which is [lot] px wide.
  final double x0, y0;
  BlockKind kind = BlockKind.bld;
  final List<Building> blds = [];
  final List<({double x, double y, double r})> trees = [];
  final List<Solid> solids = [];
  final List<({String key, double x, double y, double ang})> parked = [];
  final List<({double x, double y})> lamps = [];
}

/// The endless city grid of the chase. Each block is generated from a hash of its grid
/// position, so the city is the same every time and matches the web game's. Port of
/// `block`, `solidsAt`, `lineClear` and `pointBlocked`.
class CityGrid {
  CityGrid(this.carSizes);

  final CarSizes carSizes;
  final LinkedHashMap<int, Block> _cache = LinkedHashMap();

  static int _key(int bi, int bj) => (bi + 0x8000) << 16 | (bj + 0x8000) & 0xFFFF;

  Block block(int bi, int bj) {
    final key = _key(bi, bj);
    final hit = _cache[key];
    if (hit != null) return hit;
    final b = _build(bi, bj);
    _cache[key] = b;
    if (_cache.length > 700) _cache.remove(_cache.keys.first);
    return b;
  }

  void clear() => _cache.clear();

  Block _build(int bi, int bj) {
    // JS: mulberry((bi * 73856093) ^ (bj * 19349663) ^ 0x2545F491); only the low 32 bits matter
    final rng = Rng((bi * 73856093) ^ (bj * 19349663) ^ 0x2545F491);
    double r() => rng.next();
    final x0 = bi * cell + roadHalf + sidewalk, y0 = bj * cell + roadHalf + sidewalk;
    const s = lot;
    final b = Block(bi, bj, x0, y0);
    final t = r();
    if (t < 0.14 && !(bi == 0 && bj == 0)) {
      b.kind = BlockKind.park;
      final n = 7 + (r() * 6).floor();
      for (var k = 0; k < n; k++) {
        var tx = x0 + 30 + r() * (s - 60), ty = y0 + 30 + r() * (s - 60);
        if ((tx - (x0 + s / 2)).abs() < 26) tx += 60;
        if ((ty - (y0 + s / 2)).abs() < 26) ty += 60;
        final rad = 14 + r() * 8;
        b.trees.add((x: tx, y: ty, r: rad));
        b.solids.add(Solid(tx - 6, ty - 6, 12, 12));
      }
    } else if (t < 0.26) {
      b.kind = BlockKind.lot;
      for (var row = 0; row < 2; row++) {
        for (var k = 0; k < 8; k++) {
          if (r() < 0.45) continue;
          final key = trafficKeys[(r() * trafficKeys.length).floor()], a = carSizes[key]!;
          final cx = x0 + 40 + k * 52, cy = y0 + (row == 1 ? s - 70 : 70);
          b.parked.add((key: key, x: cx, y: cy, ang: row == 1 ? math.pi : 0.0));
          final w = a.w * carScale - 6, h = a.h * carScale - 6;
          b.solids.add(Solid(cx - w / 2, cy - h / 2, w, h, car: true));
        }
      }
    } else {
      final mode = (r() * 4).floor();
      final gap = r() < 0.5 ? 0.0 : 28.0;
      final h2 = (s - gap) / 2;
      final subs = <List<double>>[
        if (mode == 0) [x0, y0, s, s],
        if (mode == 1) ...[
          [x0, y0, h2, s],
          [x0 + h2 + gap, y0, h2, s],
        ],
        if (mode == 2) ...[
          [x0, y0, s, h2],
          [x0, y0 + h2 + gap, s, h2],
        ],
        if (mode == 3) ...[
          [x0, y0, h2, h2],
          [x0 + h2 + gap, y0, h2, h2],
          [x0, y0 + h2 + gap, h2, h2],
          [x0 + h2 + gap, y0 + h2 + gap, h2, h2],
        ],
      ];
      for (final sub in subs) {
        final sx = sub[0], sy = sub[1], sw = sub[2], sh = sub[3];
        final sb = r() < 0.35 ? 10 + r() * 16 : 0.0;
        final bd = Building(sx + sb, sy + sb, sw - 2 * sb, sh - 2 * sb, roofCols[(r() * roofCols.length).floor()]);
        // the loop bound draws a new number on every check, as in the web game
        for (var k = 0; k < 2 + (r() * 4).floor(); k++) {
          final ax = bd.x + 12 + r() * (bd.w - 38);
          bd.ac.add((x: ax, y: bd.y + 12 + r() * (bd.h - 38)));
        }
        if (r() < 0.35 && bd.w > 120) bd.sky = (x: bd.x + 20, y: bd.y + bd.h / 2 - 12, w: bd.w - 40);
        b.blds.add(bd);
        b.solids.add(Solid(bd.x, bd.y, bd.w, bd.h));
        if (sb > 18 && r() < 0.6) b.trees.add((x: bd.x - sb / 2, y: bd.y + 20 + r() * (bd.h - 40), r: 9));
      }
    }
    // lamp posts on the sidewalks
    for (final (lx, ly) in [
      (x0 + s * 0.3, y0 - 8),
      (x0 + s * 0.7, y0 + s + 8),
      (x0 - 8, y0 + s * 0.6),
      (x0 + s + 8, y0 + s * 0.4),
    ]) {
      if (r() < 0.55) {
        b.lamps.add((x: lx, y: ly));
        b.solids.add(Solid(lx - 3.5, ly - 3.5, 7, 7, lamp: true));
      }
    }
    return b;
  }

  /// Solids of the blocks within [rad] of the block holding (x, y).
  List<Solid> solidsAt(double x, double y, [int rad = 1]) {
    final bi = (x / cell).floor(), bj = (y / cell).floor();
    return [
      for (var i = bi - rad; i <= bi + rad; i++)
        for (var j = bj - rad; j <= bj + rad; j++) ...block(i, j).solids,
    ];
  }

  /// Nothing solid between the two points, checked every 18 px.
  bool lineClear(double x1, double y1, double x2, double y2) {
    final solids = solidsAt((x1 + x2) / 2, (y1 + y2) / 2);
    final dx = x2 - x1, dy = y2 - y1;
    final n = (_hyp(dx, dy) / 18).ceil();
    for (var i = 1; i < n; i++) {
      final t = i / n;
      if (pointBlocked(x1 + dx * t, y1 + dy * t, 0, solids)) return false;
    }
    return true;
  }
}

/// True when (x, y) is within [m] px of any of [solids] (strictly inside the grown box).
bool pointBlocked(double x, double y, double m, List<Box> solids) {
  for (final s in solids) {
    if (x > s.x - m && x < s.x + s.w + m && y > s.y - m && y < s.y + s.h + m) return true;
  }
  return false;
}

double _hyp(double x, double y) => math.sqrt(x * x + y * y);
