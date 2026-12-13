import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../sim/missions/subway.dart';

/// '#c68a5e' to a Color.
Color hexColor(String hex) => Color(0xFF000000 | int.parse(hex.substring(1), radix: 16));

/// Darkens ([f] < 1) or lightens toward white ([f] > 1). Port of the web game's `adjHex`.
Color adjHex(String hex, double f) {
  final n = int.parse(hex.substring(1), radix: 16);
  var r = (n >> 16).toDouble(), g = ((n >> 8) & 255).toDouble(), b = (n & 255).toDouble();
  if (f < 1) {
    r *= f;
    g *= f;
    b *= f;
  } else {
    r += (255 - r) * (f - 1);
    g += (255 - g) * (f - 1);
    b += (255 - b) * (f - 1);
  }
  return Color.fromARGB(255, r.toInt(), g.toInt(), b.toInt());
}

/// An ID or wanted-poster photo drawn from a [Face]: shoulders, hair, head, beard,
/// eyes, brows, nose, mouth, glasses and scar. A [wanted] photo has a lined grey
/// background and the [record] number along the bottom. Port of the web game's `drawFace`,
/// which draws on a 120 x 150 canvas; this scales that box to the widget's size.
class FacePainter extends CustomPainter {
  const FacePainter(this.face, {this.wanted = false, this.record = ''});

  final Face face;
  final bool wanted;
  final String record;

  @override
  void paint(Canvas canvas, Size size) {
    const w = 120.0, h = 150.0;
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    canvas.scale(size.width / w, size.height / h);
    final f = face;
    final p = Paint();
    final s = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.butt;
    void ellipse(double cx, double cy, double rx, double ry) =>
        canvas.drawOval(Rect.fromCenter(center: Offset(cx, cy), width: rx * 2, height: ry * 2), p);

    p.color = wanted ? const Color(0xFFCFCAC0) : const Color(0xFFB9C7D2);
    canvas.drawRect(const Rect.fromLTWH(0, 0, w, h), p);
    if (wanted) {
      s
        ..color = const Color(0x26000000)
        ..strokeWidth = 1;
      for (var y = 30.0; y < h; y += 12) {
        canvas.drawLine(Offset(0, y), Offset(w, y), s);
      }
    }
    // shoulders and neck
    p.color = hexColor(f.shirt);
    ellipse(60, 160, 58, 46);
    p.color = adjHex(f.skin, 0.88);
    canvas.drawRect(const Rect.fromLTWH(50, 96, 20, 24), p);
    // hair behind
    p.color = hexColor(f.hair);
    if (f.style == 'long') ellipse(60, 78, 34, 44);
    if (f.style == 'bun') canvas.drawCircle(const Offset(60, 26), 12, p);
    // head and ears
    p.color = hexColor(f.skin);
    ellipse(60, 68, 28, 35);
    p.color = adjHex(f.skin, 0.92);
    ellipse(33, 70, 5, 8);
    ellipse(87, 70, 5, 8);
    // hair on top
    p.color = hexColor(f.hair);
    if (f.style == 'short' || f.style == 'bun' || f.style == 'long') {
      canvas.drawArc(Rect.fromCenter(center: const Offset(60, 46), width: 58, height: 36), math.pi, math.pi, true, p);
      canvas.drawRect(const Rect.fromLTWH(31, 44, 58, 6), p);
    }
    if (f.style == 'curly') {
      for (var a = 0; a < 9; a++) {
        canvas.drawCircle(Offset(36 + a * 6.0, 38 + math.sin(a) * 3), 8, p);
      }
    }
    if (f.style == 'bald') {
      p.color = const Color(0x2EFFFFFF);
      canvas.save();
      canvas.translate(52, 44);
      canvas.rotate(-0.3);
      canvas.drawOval(Rect.fromCenter(center: Offset.zero, width: 20, height: 10), p);
      canvas.restore();
    }
    // beard
    if (f.beard) {
      p.color = hexColor(f.hair).withValues(alpha: 0.85);
      canvas.drawArc(Rect.fromCenter(center: const Offset(60, 90), width: 48, height: 30), 0, math.pi, true, p);
      canvas.drawRect(const Rect.fromLTWH(36, 80, 48, 10), p);
    }
    // eyes
    p.color = const Color(0xFF1E1A16);
    canvas.drawCircle(const Offset(49, 66), 3, p);
    canvas.drawCircle(const Offset(71, 66), 3, p);
    // brows (grey hair gets darker brows)
    s
      ..color = adjHex(f.hair == '#a9a59a' ? '#6b6b66' : f.hair, 1)
      ..strokeWidth = 2.2;
    canvas.drawLine(const Offset(43, 58), const Offset(54, 57), s);
    canvas.drawLine(const Offset(66, 57), const Offset(77, 58), s);
    // nose
    s
      ..color = adjHex(f.skin, 0.7)
      ..strokeWidth = 1.8;
    canvas.drawPath(
        Path()
          ..moveTo(60, 68)
          ..lineTo(57, 80)
          ..lineTo(62, 80),
        s);
    // mouth
    s
      ..color = f.beard ? const Color(0xFF3A2A22) : const Color(0xFF8A4A3A)
      ..strokeWidth = 2;
    canvas.drawPath(
        Path()
          ..moveTo(52, 88)
          ..quadraticBezierTo(60, 91, 68, 88),
        s);
    if (f.glasses) {
      s.color = const Color(0xFF1E1A16);
      canvas.drawCircle(const Offset(49, 66), 8, s);
      canvas.drawCircle(const Offset(71, 66), 8, s);
      canvas.drawLine(const Offset(57, 66), const Offset(63, 66), s);
    }
    if (f.scar) {
      s.color = const Color(0xFF8A3B3B);
      canvas.drawLine(const Offset(76, 72), const Offset(82, 84), s);
      canvas.drawLine(const Offset(77, 76), const Offset(80, 75), s);
      canvas.drawLine(const Offset(79, 80), const Offset(82, 79), s);
    }
    if (wanted) {
      p.color = const Color(0x8C000000);
      canvas.drawRect(const Rect.fromLTWH(0, h - 18, w, 18), p);
      final tp = TextPainter(
        text: TextSpan(
          text: record,
          style: const TextStyle(color: Color(0xFFF1EFE6), fontSize: 10, fontWeight: FontWeight.w700),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(60 - tp.width / 2, h - 6 - tp.computeDistanceToActualBaseline(TextBaseline.alphabetic)));
      tp.dispose();
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(FacePainter old) => old.face != face || old.wanted != wanted || old.record != record;
}
