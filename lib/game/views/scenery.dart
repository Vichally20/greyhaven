import 'dart:ui' as ui;

import 'package:flutter/painting.dart';

import '../sprites/sprite_atlas.dart';

/// Drawing helpers shared by the baked mission backgrounds.

/// Centred text with its baseline at y, like canvas `fillText` with textAlign centre.
/// [maxWidth] squeezes it horizontally, standing in for the web game's narrow font.
void drawCentredText(
  Canvas g,
  String s,
  double x,
  double y,
  double size,
  FontWeight w,
  Color c, {
  double? maxWidth,
  bool middle = false,
}) {
  final tp = TextPainter(
    text: TextSpan(
      text: s,
      style: TextStyle(color: c, fontSize: size, fontWeight: w),
    ),
    textDirection: TextDirection.ltr,
  )..layout();
  final k = maxWidth != null && tp.width > maxWidth ? maxWidth / tp.width : 1.0;
  final dy = middle ? tp.height / 2 : tp.computeDistanceToActualBaseline(TextBaseline.alphabetic);
  g.save();
  g.translate(x, y);
  g.scale(k, 1);
  tp.paint(g, Offset(-tp.width / 2, -dy));
  g.restore();
  tp.dispose();
}

/// A round tree seen from above, with its shadow offset by (sx, sy). Port of the web
/// game's `drawTreeOn` and the standoff's `tree`.
void drawTree(Canvas g, double x, double y, double r, {double sx = 4, double sy = 5}) {
  g.drawCircle(Offset(x + sx, y + sy), r, Paint()..color = const Color(0x4D000000));
  final leaf = Paint()
    ..shader = ui.Gradient.radial(
      Offset(x, y),
      r,
      const [Color(0xFF7A9A4C), Color(0xFF4B6A2C), Color(0xFF2C401C)],
      const [0, 0.6, 1],
      TileMode.clamp,
      null,
      Offset(x - r / 3, y - r / 3),
      1,
    );
  g.drawCircle(Offset(x, y), r, leaf);
}

final Paint _shadow = Paint()..colorFilter = const ColorFilter.mode(Color(0x6B000000), BlendMode.srcIn);
double _shadowSigma = -1;

/// A sprite with a soft drop shadow, like the web game's canvas shadow (42% black):
/// offset (dx, dy) and a blur of [blur] px, all in world units.
void drawShadowedSprite(
  Canvas g,
  SpriteAtlas atlas,
  String key,
  double x,
  double y,
  double ang,
  double width, {
  required double dx,
  required double dy,
  required double blur,
}) {
  final sigma = blur / 2;
  if (sigma != _shadowSigma) {
    _shadowSigma = sigma;
    _shadow.maskFilter = MaskFilter.blur(BlurStyle.normal, sigma);
  }
  atlas.draw(g, key, x + dx, y + dy, ang, width, paint: _shadow);
  atlas.draw(g, key, x, y, ang, width);
}
