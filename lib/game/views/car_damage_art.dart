import 'dart:math' as math;

import 'package:flutter/painting.dart';

import '../../sim/vehicles/damage.dart';

/// Draws car damage over a car's sprite: dents, a darker, scorched body as it gets worse,
/// a flicker of fire while it burns, and a burnt-out shell once wrecked. Shared by the
/// chase and the standoff. Views only read the sim.
class CarDamageArt {
  final Paint _fill = Paint();
  final Paint _glow = Paint()..maskFilter = const MaskFilter.blur(BlurStyle.normal, 10);

  /// Dent marks in the car's own frame (x across, y along, front at -1), as fractions of
  /// half its width and half its length. The first two show when dented, the rest when
  /// it smokes.
  static const _dents = [(-0.7, -0.75), (0.6, 0.7), (0.75, -0.3), (-0.6, 0.35), (0.1, -0.85), (-0.2, 0.85)];

  /// [h] on a car at ([x], [y]) facing [ang] (0 is up the screen), [len] long and [wid]
  /// wide; [time] drives the fire's flicker.
  void draw(Canvas canvas, Hull h, double x, double y, double ang, double len, double wid, double time) {
    final stage = h.stage;
    if (stage == CarStage.fine && h.flats == 0) return;
    canvas.save();
    canvas.translate(x, y);
    canvas.rotate(ang);
    final body = RRect.fromRectAndRadius(
      Rect.fromCenter(center: Offset.zero, width: wid, height: len),
      Radius.circular(wid * 0.28),
    );
    switch (stage) {
      case CarStage.fine || CarStage.dented:
        break;
      case CarStage.smoking:
        _fill.color = const Color(0x2E140F0A);
        canvas.drawRRect(body, _fill);
      case CarStage.burning:
        _fill.color = const Color(0x52140F0A);
        canvas.drawRRect(body, _fill);
      case CarStage.wreck:
        _fill.color = const Color(0xC21A1512);
        canvas.drawRRect(body, _fill);
        // scorch streaks along the burnt shell
        _fill.color = const Color(0x66000000);
        for (final sx in const [-0.35, 0.0, 0.35]) {
          canvas.drawRect(Rect.fromCenter(center: Offset(sx * wid, 0), width: wid * 0.1, height: len * 0.7), _fill);
        }
    }
    // dents
    final n = switch (stage) {
      CarStage.fine => 0,
      CarStage.dented => 2,
      CarStage.smoking => 4,
      _ => 6,
    };
    _fill.color = const Color(0x8C000000);
    for (var i = 0; i < n; i++) {
      final (dx, dy) = _dents[i];
      canvas.drawOval(
        Rect.fromCenter(center: Offset(dx * wid / 2, dy * len / 2), width: wid * 0.22, height: wid * 0.14),
        _fill,
      );
    }
    // flat tyres: dark blobs at the wheels
    if (h.flats > 0) {
      _fill.color = const Color(0xCC0A0A0A);
      const wheels = [(-1.0, -0.62), (1.0, -0.62), (-1.0, 0.62), (1.0, 0.62)];
      for (var i = 0; i < h.flats; i++) {
        final (dx, dy) = wheels[i];
        canvas.drawOval(Rect.fromCenter(center: Offset(dx * wid / 2, dy * len / 2), width: 7, height: 11), _fill);
      }
    }
    // the engine burning, at the front
    if (stage == CarStage.burning) {
      final f = 0.75 + 0.25 * math.sin(time * 23) * math.sin(time * 7.3);
      _glow.color = Color.fromRGBO(255, 120, 30, 0.55 * f);
      canvas.drawCircle(Offset(0, -len * 0.3), wid * 0.55 * f, _glow);
      _glow.color = Color.fromRGBO(255, 210, 90, 0.7 * f);
      canvas.drawCircle(Offset(0, -len * 0.3), wid * 0.25 * f, _glow);
    }
    canvas.restore();
  }

  /// Smoke puffs: grey, black off burning and burnt-out cars, and flame.
  void smoke(Canvas canvas, List<Smoke> puffs) {
    for (final s in puffs) {
      final a = s.t.clamp(0, 1).toDouble();
      if (s.fire) {
        _glow.color = Color.fromRGBO(255, 150, 40, 0.6 * a);
        canvas.drawCircle(Offset(s.x, s.y), s.r, _glow);
      } else {
        _fill.color = s.dark ? Color.fromRGBO(38, 35, 32, 0.45 * a) : Color.fromRGBO(190, 188, 180, 0.35 * a);
        canvas.drawCircle(Offset(s.x, s.y), s.r, _fill);
      }
    }
  }
}
