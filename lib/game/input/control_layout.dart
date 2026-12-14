import 'dart:math' as math;

/// A point in logical screen px.
typedef Pt = ({double x, double y});

/// One on-screen control the player can move and resize (phase 1 "Movable buttons").
enum ControlId {
  move('Move stick', 56, ControlMode.both),
  aim('Aim stick', 56, ControlMode.foot),
  shout('Shout', 34, ControlMode.foot),
  breath('Breath', 38, ControlMode.foot),
  blind('Blind fire', 34, ControlMode.foot),
  bandage('Bandage', 34, ControlMode.foot),
  weapon('Weapon', 24, ControlMode.both),
  enter('Car', 34, ControlMode.foot),
  brake('Brake', 46, ControlMode.car),
  exit('Get out', 36, ControlMode.car),

  /// The walkie-talkie that opens the radio (phase 2 "Radio panel").
  radio('Radio', 26, ControlMode.both);

  const ControlId(this.label, this.radius, this.mode);

  final String label;

  /// Radius in logical px at size 100% (for the weapon button: half its height).
  final double radius;

  /// Shown on foot, in the car, or both.
  final ControlMode mode;

  /// The smallest size, so the control is never under [ControlLayout.minSize] px across.
  double get minScale => math.max(ControlLayout.minScaleAll, ControlLayout.minSize / 2 / radius);
}

enum ControlMode { foot, car, both }

/// Where a moved control sits: its centre as a share of the screen (so it survives a
/// change of screen size), and its size as a share of the default.
typedef ControlSpot = ({double fx, double fy, double scale});

/// The player's control layout: only the controls they moved or resized are stored;
/// every other control sits at its default spot. Positions are logical screen px.
class ControlLayout {
  const ControlLayout([this.spots = const {}]);

  final Map<ControlId, ControlSpot> spots;

  /// Nothing may be smaller than this many px across (thumb-sized).
  static const double minSize = 44;
  static const double minScaleAll = 0.75, maxScale = 1.6;

  /// The weapon button's full size at 100%: the art and label plus padding.
  static const double weaponW = 202, weaponH = 48;

  bool get isDefault => spots.isEmpty;
  bool moved(ControlId id) => spots.containsKey(id);

  /// Where [id] sits by default on a [w] x [h] screen. The weapon button's default is
  /// the top-right corner, left of the sound and pause buttons.
  static Pt defaultCenter(ControlId id, double w, double h) => switch (id) {
        ControlId.move => (x: 96, y: h - 96),
        ControlId.aim => (x: w - 96, y: h - 96),
        ControlId.shout => (x: 96, y: h - 238),
        ControlId.breath => (x: 188, y: h - 196),
        ControlId.blind => (x: w - 206, y: h - 206),
        ControlId.bandage => (x: 196, y: h - 300),
        ControlId.weapon => (x: w - 10 - 48 - 8 - 48 - 8 - weaponW / 2, y: 10 + weaponH / 2),
        ControlId.enter => (x: w - 74, y: h - 252),
        ControlId.brake => (x: w - 84, y: h - 84),
        ControlId.exit => (x: w - 196, y: h - 78),
        ControlId.radio => (x: w / 2, y: h - 40),
      };

  /// Where [id] sits on a [w] x [h] screen.
  Pt center(ControlId id, double w, double h) {
    final s = spots[id];
    if (s == null) return defaultCenter(id, w, h);
    return _clampIn(id, s.fx * w, s.fy * h, w, h, s.scale);
  }

  double scale(ControlId id) => spots[id]?.scale ?? 1;

  /// [id]'s radius in px now (for the weapon button: half its height).
  double radius(ControlId id) => id.radius * scale(id);

  /// [id] moved so its centre is at ([x], [y]), kept fully on a [w] x [h] screen.
  ControlLayout moveTo(ControlId id, double x, double y, double w, double h) {
    final sc = scale(id), p = _clampIn(id, x, y, w, h, sc);
    return ControlLayout({...spots, id: (fx: p.x / w, fy: p.y / h, scale: sc)});
  }

  /// [id] at [scale] of its default size, between its smallest and [maxScale].
  ControlLayout resize(ControlId id, double scale, double w, double h) {
    final c = center(id, w, h);
    final sc = scale.clamp(id.minScale, maxScale).toDouble();
    return ControlLayout({...spots, id: (fx: c.x / w, fy: c.y / h, scale: sc)});
  }

  /// [id] back at its default spot and size.
  ControlLayout reset(ControlId id) => ControlLayout({...spots}..remove(id));

  /// Half the width and height [id] takes up at [sc].
  static ({double hw, double hh}) halfSize(ControlId id, double sc) => id == ControlId.weapon
      ? (hw: weaponW / 2 * sc, hh: weaponH / 2 * sc)
      : (hw: id.radius * sc, hh: id.radius * sc);

  static Pt _clampIn(ControlId id, double x, double y, double w, double h, double sc) {
    final s = halfSize(id, sc);
    double fit(double v, double half, double max) => half * 2 >= max ? max / 2 : v.clamp(half, max - half).toDouble();
    return (x: fit(x, s.hw, w), y: fit(y, s.hh, h));
  }

  Map<String, dynamic> toJson() => {
        for (final e in spots.entries) e.key.name: {'x': e.value.fx, 'y': e.value.fy, 's': e.value.scale},
      };

  /// Reads a saved layout; anything unreadable is skipped, so a bad save never breaks
  /// the controls.
  factory ControlLayout.fromJson(Map<String, dynamic> j) {
    final ids = ControlId.values.asNameMap();
    final out = <ControlId, ControlSpot>{};
    for (final e in j.entries) {
      final id = ids[e.key], v = e.value;
      if (id == null || v is! Map) continue;
      final x = v['x'], y = v['y'], s = v['s'];
      if (x is! num || y is! num || s is! num) continue;
      out[id] = (
        fx: x.toDouble().clamp(0.0, 1.0),
        fy: y.toDouble().clamp(0.0, 1.0),
        scale: s.toDouble().clamp(id.minScale, maxScale),
      );
    }
    return ControlLayout(out);
  }
}
