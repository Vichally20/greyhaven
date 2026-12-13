import 'dart:math' as math;
import 'dart:typed_data';

import '../core/geometry.dart';
import '../core/v2.dart';

/// Walkability grid for A*, built from a map's solid boxes.
///
/// Port of the web game's `buildNav` / `refreshFloor` + `findPath` / `rPath`. Cells are
/// [cs] px square (20 in every map); a cell is blocked when its centre lies within [pad]
/// px (15) of a solid, so a character of radius 14 fits through any free cell.
class NavGrid {
  NavGrid._(this.cs, this.gw, this.gh, this.grid);

  /// Builds the grid for a [width] x [height] map.
  factory NavGrid.build(double width, double height, List<Box> solids, {int cs = 20, double pad = 15}) {
    final gw = width ~/ cs, gh = height ~/ cs;
    final grid = Uint8List(gw * gh);
    for (var j = 0; j < gh; j++) {
      for (var i = 0; i < gw; i++) {
        final x = i * cs + cs / 2, y = j * cs + cs / 2;
        for (final s in solids) {
          if (x > s.x - pad && x < s.right + pad && y > s.y - pad && y < s.bottom + pad) {
            grid[j * gw + i] = 1;
            break;
          }
        }
      }
    }
    return NavGrid._(cs, gw, gh, grid);
  }

  /// Cell size in px.
  final int cs;

  /// Grid width and height in cells.
  final int gw, gh;

  /// 1 = blocked, 0 = free; row-major.
  final Uint8List grid;

  bool free(int i, int j) => i >= 0 && j >= 0 && i < gw && j < gh && grid[j * gw + i] == 0;

  /// Marks the cells i0..i1, j0..j1 (inclusive) walkable, like the bank's front door.
  void clear(int i0, int i1, int j0, int j1) {
    for (var j = j0; j <= j1; j++) {
      for (var i = i0; i <= i1; i++) {
        if (i >= 0 && j >= 0 && i < gw && j < gh) grid[j * gw + i] = 0;
      }
    }
  }

  /// True when the world point is inside the map and on a free cell.
  bool freeAt(double x, double y) => free((x / cs).floor(), (y / cs).floor());

  /// The nearest free cell to (i, j), searching rings up to [reach] - 1 cells out.
  /// The bank uses 8, raid floors and the docks 6. Returns (i, j) unchanged if none is free.
  (int, int) nearestFree(int i, int j, {int reach = 8}) {
    if (free(i, j)) return (i, j);
    for (var r = 1; r < reach; r++) {
      for (var dj = -r; dj <= r; dj++) {
        for (var di = -r; di <= r; di++) {
          if (free(i + di, j + dj)) return (i + di, j + dj);
        }
      }
    }
    return (i, j);
  }

  /// True when every point sampled each 8 px along the segment is on a free cell.
  /// Port of `navLine` / `rLine`; used to smooth paths.
  bool lineClear(double x1, double y1, double x2, double y2) {
    final n = (math.sqrt((x2 - x1) * (x2 - x1) + (y2 - y1) * (y2 - y1)) / 8).ceil();
    // A zero-length segment gives t = 0/0 = NaN in JavaScript, which is never a free cell.
    if (n == 0) return false;
    for (var k = 0; k <= n; k++) {
      final t = k / n;
      if (!free(((x1 + (x2 - x1) * t) / cs).floor(), ((y1 + (y2 - y1) * t) / cs).floor())) return false;
    }
    return true;
  }

  /// A* from (sx, sy) to (tx, ty) with 8-way moves (no corner cutting), then string-pulled
  /// so the path skips points that can be walked to directly. Returns waypoints at cell
  /// centres, not including the start; empty when there is no path within [maxIter] expansions.
  ///
  /// The bank uses reach 8 and 8000 iterations; raid floors and the docks use 6 and 6000.
  List<V2> findPath(double sx, double sy, double tx, double ty, {int reach = 8, int maxIter = 8000}) {
    final (si, sj) = nearestFree((sx / cs).floor(), (sy / cs).floor(), reach: reach);
    final (ti, tj) = nearestFree((tx / cs).floor(), (ty / cs).floor(), reach: reach);
    final start = sj * gw + si, goal = tj * gw + ti, n = gw * gh;
    // Float32, like the web game's Float32Array, so ties break the same way.
    final gS = Float32List(n)..fillRange(0, n, 1e9);
    final from = Int32List(n)..fillRange(0, n, -1);
    final closed = Uint8List(n);
    final heap = _Heap();
    double h(int k) {
      final i = k % gw, j = k ~/ gw;
      final dx = (i - ti).abs(), dy = (j - tj).abs();
      return dx + dy - 0.59 * math.min(dx, dy);
    }

    gS[start] = 0;
    heap.push(start, h(start));
    var found = false, iter = 0;
    while (heap.isNotEmpty && iter++ < maxIter) {
      final k = heap.pop();
      if (closed[k] == 1) continue;
      closed[k] = 1;
      if (k == goal) {
        found = true;
        break;
      }
      final i = k % gw, j = k ~/ gw;
      for (var dj = -1; dj <= 1; dj++) {
        for (var di = -1; di <= 1; di++) {
          if (di == 0 && dj == 0) continue;
          final ni = i + di, nj = j + dj;
          if (!free(ni, nj)) continue;
          if (di != 0 && dj != 0 && (!free(i + di, j) || !free(i, j + dj))) continue;
          final nk = nj * gw + ni;
          final ng = gS[k] + (di != 0 && dj != 0 ? 1.414 : 1);
          if (ng < gS[nk]) {
            gS[nk] = ng;
            from[nk] = k;
            heap.push(nk, ng + h(nk));
          }
        }
      }
    }
    if (!found) return [];
    final pts = <V2>[];
    for (var k = goal; k != -1 && k != start; k = from[k]) {
      pts.add(V2((k % gw) * cs + cs / 2, (k ~/ gw) * cs + cs / 2));
    }
    final rev = pts.reversed.toList();
    // String-pull: from the current point, jump to the furthest waypoint in a clear line.
    final out = <V2>[];
    var cx = sx, cy = sy, idx = 0;
    while (idx < rev.length) {
      var far = idx;
      for (var k = rev.length - 1; k > idx; k--) {
        if (lineClear(cx, cy, rev[k].x, rev[k].y)) {
          far = k;
          break;
        }
      }
      out.add(rev[far]);
      cx = rev[far].x;
      cy = rev[far].y;
      idx = far + 1;
    }
    return out;
  }
}

/// Binary min-heap on f, written exactly like the web game's inline heap so equal f values
/// pop in the same order.
class _Heap {
  final List<double> _f = [];
  final List<int> _k = [];

  bool get isNotEmpty => _f.isNotEmpty;

  void _swap(int a, int b) {
    final f = _f[a], k = _k[a];
    _f[a] = _f[b];
    _k[a] = _k[b];
    _f[b] = f;
    _k[b] = k;
  }

  void push(int k, double f) {
    _f.add(f);
    _k.add(k);
    var i = _f.length - 1;
    while (i > 0) {
      final p = (i - 1) >> 1;
      if (_f[p] <= _f[i]) break;
      _swap(p, i);
      i = p;
    }
  }

  int pop() {
    final top = _k[0];
    final lastF = _f.removeLast(), lastK = _k.removeLast();
    if (_f.isNotEmpty) {
      _f[0] = lastF;
      _k[0] = lastK;
      var i = 0;
      for (;;) {
        final l = 2 * i + 1, r = l + 1;
        var m = i;
        if (l < _f.length && _f[l] < _f[m]) m = l;
        if (r < _f.length && _f[r] < _f[m]) m = r;
        if (m == i) break;
        _swap(m, i);
        i = m;
      }
    }
    return top;
  }
}
