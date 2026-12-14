import 'dart:math' as math;

import '../core/angles.dart';
import '../core/geometry.dart';
import 'city.dart';
import 'damage.dart';

/// A grid direction: one of (1, 0), (-1, 0), (0, 1), (0, -1).
class Heading {
  const Heading(this.dx, this.dy);

  final int dx, dy;

  /// The heading to the right of this one (screen y grows downward).
  Heading get right => Heading(-dy, dx);

  /// Facing angle (0 = north, clockwise).
  double get ang => angTo(0, 0, dx.toDouble(), dy.toDouble());

  @override
  bool operator ==(Object other) => other is Heading && other.dx == dx && other.dy == dy;

  @override
  int get hashCode => dx * 3 + dy;

  @override
  String toString() => '[$dx, $dy]';
}

enum Axis { h, v }

/// Straight on, left or right at the next crossing.
enum Turn { s, l, r }

/// Heading after taking [t] from [h]. Port of `turnHeading`.
Heading turnHeading(Heading h, Turn t) {
  final rt = h.right;
  return switch (t) {
    Turn.r => rt,
    Turn.l => Heading(-rt.dx, -rt.dy),
    Turn.s => h,
  };
}

/// A lane: the road along [axis] (h: the road at y = k * cell, v: at x = k * cell),
/// driven toward [h], in the inner (0) or outer (1) lane.
class Route {
  Route(this.axis, this.k, this.h, this.lane);

  final Axis axis;
  final int k;
  final Heading h;
  int lane;

  /// The lane's centre line: a y for an h road, an x for a v road. Port of `laneCoord`.
  double get coord {
    final rt = h.right, off = laneOff[lane];
    return k * cell + (axis == Axis.h ? rt.dy : rt.dx) * off;
  }

  /// Index of the next crossing ahead of (x, y), skipping one that is too close to
  /// turn into. Port of `nextCross`.
  int nextCross(double x, double y) {
    final along = axis == Axis.h ? x : y, d = axis == Axis.h ? h.dx : h.dy;
    var m = d > 0 ? (along / cell).floor() + 1 : (along / cell).ceil() - 1;
    if ((m * cell - along) * d < roadHalf + 20) m += d;
    return m;
  }
}

enum CarRole { player, getaway, traffic }

/// A car in the chase: the police car, the getaway car or traffic. Port of `makeCar`
/// plus the AI fields the web game adds later.
class Car {
  Car(this.key, this.x, this.y, this.ang, this.role, CarSizes sizes, [double speed = 0])
    : vx = math.sin(ang) * speed,
      vy = -math.cos(ang) * speed,
      len = sizes[key]!.h * carScale - 4,
      wid = sizes[key]!.w * carScale - 6,
      mass = role == CarRole.getaway
          ? 1.5
          : role == CarRole.player
          ? 1.2
          : 1;

  final String key;
  final CarRole role;
  double x, y, ang, vx, vy, av = 0;

  /// Body length and width in px; the body is two circles of diameter [wid].
  final double len, wid;
  final double mass;

  /// Seconds of lost grip after a hit (it slides).
  double gripT = 0;

  /// Driver input: throttle -1..1, steer -1..1, brake 0..1, handbrake.
  double throttle = 0, steer = 0, brake = 0;
  bool hand = false;

  /// Its body: health by weight, flat tyres (phase 2 "Destructible cars").
  late final Hull hull = Hull(mass);

  /// Once wrecked, the box it fills: it stays where it is, as cover.
  Box? coverBox;

  /// The box around its two body circles.
  Box get bounds {
    final cs = circles(), r = wid / 2;
    final x0 = math.min(cs[0][0], cs[1][0]) - r, y0 = math.min(cs[0][1], cs[1][1]) - r;
    final x1 = math.max(cs[0][0], cs[1][0]) + r, y1 = math.max(cs[0][1], cs[1][1]) + r;
    return Box(x0, y0, x1 - x0, y1 - y0);
  }

  // ---- the getaway car
  double control = 100;
  bool spin = false, crashed = false, escaped = false;
  double stuckT = 0, revT = 0, revSteer = 0, laneT = 0;

  /// Top speed the getaway driver is aiming for, set from the gap to you.
  double? top;

  // ---- traffic
  /// Seconds left yielding after being hit.
  double bump = 0;
  double cruise = 0, waitT = 0, creepT = 0, horn = 0;
  bool dead = false;

  /// Rear wheel position last step, while laying a skid mark.
  (double, double)? skidPrev;

  Route? route;

  /// Index of the next crossing on the route, and the turn chosen for it.
  int cross = 0;
  Turn? turn;

  double get speed => math.sqrt(vx * vx + vy * vy);

  /// Unit vector the nose points along.
  double get fx => math.sin(ang);
  double get fy => -math.cos(ang);

  /// Centres of the two circles that make up the body.
  List<List<double>> circles() {
    final o = len / 2 - wid / 2;
    return [
      [x + fx * o, y + fy * o],
      [x - fx * o, y - fy * o],
    ];
  }

  void setRoute(Axis axis, int k, Heading h, int lane) {
    final r = Route(axis, k, h, lane);
    route = r;
    cross = r.nextCross(x, y);
    turn = null;
  }
}

/// A skid mark segment.
typedef Skid = (double, double, double, double);

/// One physics step: throttle, brakes and drag along the car, tyre grip across it, and
/// steering that needs speed. Lays skid marks into [skids] while sliding or braking hard.
/// Line-for-line port of `stepCar`.
void stepCar(Car c, double dt, double maxSpeed, double accel, List<Skid> skids) {
  final fx = c.fx, fy = c.fy, rx = math.cos(c.ang), ry = math.sin(c.ang);
  var sf = c.vx * fx + c.vy * fy, sl = c.vx * rx + c.vy * ry;
  if (c.throttle > 0 && sf < maxSpeed) sf += accel * c.throttle * dt;
  if (c.throttle < 0) {
    sf += (sf > 0 ? -accel * 2.4 : -accel * 0.7) * (-c.throttle) * dt;
    sf = math.max(sf, -maxSpeed * 0.3);
  }
  if (c.brake > 0) {
    final d = accel * 2.6 * dt * c.brake;
    sf = sf.abs() <= d ? 0 : sf - sf.sign * d;
  }
  sf *= 1 - 0.22 * dt;
  final grip = c.gripT > 0
      ? 1.1
      : c.hand
      ? 2.2
      : 9.0;
  sl *= math.max(0, 1 - grip * dt);
  c.vx = fx * sf + rx * sl;
  c.vy = fy * sf + ry * sl;
  final sp = sf.abs();
  final turn =
      c.steer *
      2.8 *
      clampTo(sp / (4 * pxm), 0, 1) *
      (sf == 0 ? 1 : sf.sign) *
      (1 - 0.4 * clampTo(sp / (36 * pxm), 0, 1)) *
      (c.hand ? 1.5 : 1);
  c.av += (turn - c.av) * math.min(1, (c.gripT > 0 ? 1.2 : 10) * dt);
  c.ang = wrapAng(c.ang + c.av * dt);
  c.x += c.vx * dt;
  c.y += c.vy * dt;
  c.gripT = math.max(0, c.gripT - dt);
  if (sl.abs() > 5 * pxm || (c.brake > 0.5 && sp > 12 * pxm) || (c.hand && sp > 8 * pxm) || c.gripT > 0) {
    final rear = (c.x - fx * c.len * 0.35, c.y - fy * c.len * 0.35);
    final prev = c.skidPrev;
    if (prev != null) skids.add((prev.$1, prev.$2, rear.$1, rear.$2));
    c.skidPrev = rear;
    if (skids.length > 600) skids.removeRange(0, 60);
  } else {
    c.skidPrev = null;
  }
}

/// Steers [c] along its route, choosing a turn with [chooseTurn] 260 px before the
/// next crossing and switching to the new road once level with its lane. Returns how far
/// off the lane's direction it is pointing (radians). Port of `followRoute`.
double followRoute(Car c, Turn Function(Car c) chooseTurn) {
  var r = c.route!;
  final along = r.axis == Axis.h ? c.x : c.y, d = r.axis == Axis.h ? r.h.dx : r.h.dy;
  final dist = (c.cross * cell - along) * d;
  if (c.turn == null && dist < 260) c.turn = chooseTurn(c);
  final t = c.turn;
  if (t != null && t != Turn.s) {
    final nh = turnHeading(r.h, t);
    final nr = Route(r.axis == Axis.h ? Axis.v : Axis.h, c.cross, nh, t == Turn.r ? 1 : 0);
    final line = nr.coord, lead = t == Turn.r ? 60 : 95;
    if ((line - along) * d <= lead) {
      c.setRoute(nr.axis, nr.k, nr.h, nr.lane);
      r = c.route!;
    }
  } else if (dist < -roadHalf) {
    c.cross += d;
    c.turn = null;
  }
  final lc = r.coord;
  final px = r.axis == Axis.h ? c.x : lc, py = r.axis == Axis.h ? lc : c.y;
  final tx = px + r.h.dx * 110, ty = py + r.h.dy * 110;
  final diff = wrapAng(angTo(c.x, c.y, tx, ty) - c.ang);
  c.steer = clampTo(diff * 2.6, -1, 1);
  return diff.abs();
}
