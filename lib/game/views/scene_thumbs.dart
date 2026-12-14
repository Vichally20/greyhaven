import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';

import '../../sim/missions/bank.dart';
import '../../sim/missions/raid.dart';
import '../../sim/missions/standoff.dart';
import '../../sim/missions/subway.dart';
import '../grayhaven_game.dart';
import 'bank_art.dart';
import 'raid_art.dart';
import 'standoff_art.dart';
import 'subway_art.dart';

/// The scene cards' 16:9 pictures, keyed by mission id. Each is a crop of that mission's baked
/// background with a few sprites on top, 320 x 180 drawn at 2x. Port of the web game's
/// `drawThumbs`; the docks, which have no card in the web game, get one in the same style.
/// Bakes one scene per frame so the menu stays responsive while they build.
Future<Map<String, ui.Image>> buildSceneThumbs(GrayhavenGame game) async {
  const k = 2.0, tw = 320.0, th = 180.0;
  final out = <String, ui.Image>{};
  final rnd = math.Random(5);

  /// Draws [paint] into a fresh thumb.
  ui.Image thumb(void Function(Canvas g) paint) {
    final rec = ui.PictureRecorder();
    final g = Canvas(rec)
      ..scale(k)
      ..clipRect(const Rect.fromLTWH(0, 0, tw, th));
    paint(g);
    return rec.endRecording().toImageSync((tw * k).round(), (th * k).round());
  }

  /// The world rectangle [src] of a background baked at [bk] times world size, filling the thumb.
  void crop(Canvas g, ui.Image bg, double bk, Rect src) => g.drawImageRect(
    bg,
    Rect.fromLTWH(src.left * bk, src.top * bk, src.width * bk, src.height * bk),
    const Rect.fromLTWH(0, 0, tw, th),
    Paint()..filterQuality = FilterQuality.medium,
  );

  /// A sprite at the web game's `drawSprite(key, x, y, a, scale)`.
  void sprite(Canvas g, String key, double x, double y, double a, double scale) =>
      game.characters.draw(g, key, x, y, a, 80 * scale);

  Future<void> next() => Future<void>.delayed(const Duration(milliseconds: 16));

  // 1: the standoff street
  final so = StandoffSim.fromJson(game.standoffMap);
  final soBg = bakeStandoff(so.layout, game.vehicles, 1);
  out['standoff'] = thumb((g) => crop(g, soBg, 1, const Rect.fromLTWH(300, 100, 680, 382)));
  soBg.dispose();
  await next();

  // 2: the chase, drawn from scratch: a crossroads with the truck, the police car and a taxi
  out['chase'] = thumb((g) {
    final p = Paint();
    void fill(double x, double y, double w, double h, int c) {
      p.color = Color(c);
      g.drawRect(Rect.fromLTWH(x, y, w, h), p);
    }

    fill(0, 0, 320, 180, 0xFF85827A);
    for (final r in const [
      (0.0, 0.0, 120.0, 58.0),
      (170.0, 0.0, 150.0, 58.0),
      (0.0, 118.0, 120.0, 62.0),
      (170.0, 118.0, 150.0, 62.0),
    ]) {
      fill(r.$1, r.$2, r.$3, r.$4, 0xFF6F6E68);
    }
    fill(8, 6, 104, 46, 0xFF5F646B);
    fill(178, 6, 134, 46, 0xFF7A7064);
    fill(0, 126, 112, 54, 0xFF4F6136);
    fill(178, 126, 134, 54, 0xFF8A8F94);
    fill(0, 66, 320, 46, 0xFF2C2D2F);
    fill(128, 0, 34, 180, 0xFF2C2D2F);
    final line = Paint()
      ..color = const Color(0xFFD6B44A)
      ..strokeWidth = 1.5;
    g.drawLine(const Offset(0, 89), const Offset(126, 89), line);
    g.drawLine(const Offset(164, 89), const Offset(320, 89), line);
    final shadow = Paint()
      ..colorFilter = const ColorFilter.mode(Color(0x73000000), BlendMode.srcIn)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 1.5);
    for (final (key, x, y, a) in [
      ('car_armored', 235.0, 78.0, math.pi / 2 - 0.12),
      ('car_police', 150.0, 98.0, math.pi / 2 + 0.05),
      ('car_taxi', 60.0, 78.0, -math.pi / 2),
    ]) {
      final w = (game.vehicles.frames[key]?.sw ?? 96) / 2 * 0.5; // atlas frames are 2x
      game.vehicles.draw(g, key, x + 2, y + 3, a, w, paint: shadow);
      game.vehicles.draw(g, key, x, y, a, w);
    }
    p
      ..blendMode = BlendMode.plus
      ..shader = ui.Gradient.radial(
        const Offset(150, 98),
        26,
        const [Color(0xB32E6BD2), Color(0x002E6BD2)],
        const [1 / 26, 1],
      );
    g.drawRect(const Rect.fromLTWH(120, 70, 60, 56), p);
  });
  await next();

  // 3: the bank lobby
  final bank = BankSim.fromJson(game.bankMap);
  final bankBg = bakeBank(bank.map, game.vehicles, 1);
  out['bank'] = thumb((g) => crop(g, bankBg, 1, const Rect.fromLTWH(560, 560, 900, 506)));
  bankBg.dispose();
  await next();

  // 4: the subway platform, with a train edge and a few commuters
  final sub = SubwaySim.fromJson(game.subwayMap);
  final subBg = bakeSubway(sub.layout, 0.75);
  out['subway'] = thumb((g) {
    crop(g, subBg, 0.75, const Rect.fromLTWH(700, 420, 1000, 562));
    final p = Paint()..color = const Color(0xFFD8DCDF);
    g.drawRect(const Rect.fromLTWH(0, 158, 320, 22), p);
    p.color = const Color(0xFF2F5D8A);
    g.drawRect(const Rect.fromLTWH(0, 158, 320, 3), p);
    p.color = const Color(0xFF1E2226);
    for (final x in const [40.0, 120.0, 200.0, 280.0]) {
      g.drawRect(Rect.fromLTWH(x, 156, 16, 4), p);
    }
    for (final (x, y, key) in const [
      (90.0, 60.0, 'civ1/idle_1'),
      (150.0, 95.0, 'civ4/walk_3'),
      (230.0, 70.0, 'civ2/idle_1'),
      (190.0, 120.0, 'police/walk_2'),
    ]) {
      sprite(g, key, x, y, rnd.nextDouble() * 6, 0.55);
    }
  });
  subBg.dispose();
  await next();

  // 5: the raid's second floor, Bravo coming through a door
  final raid = RaidSim.raid(game.raidMap);
  final raidBg = bakeRaidFloor(raid.floors[1], raid.stair!, 0.75);
  out['raid'] = thumb((g) {
    crop(g, raidBg, 0.75, const Rect.fromLTWH(380, 140, 800, 450));
    for (final (x, y, key, a) in const [
      (120.0, 92.0, 'swat/aimwalk_3', 1.6),
      (86.0, 80.0, 'swat/walk_2', 1.4),
      (80.0, 112.0, 'swat/aim', 1.9),
      (250.0, 60.0, 'robber/aim', -1.5),
    ]) {
      sprite(g, key, x, y, a, 0.6);
    }
  });
  raidBg.dispose();
  await next();

  // 6: the docks: Kovač's trucks on the north quay, his crew on guard
  final docks = RaidSim.docks(game.docksMap);
  final sizes = <String, (double, double)>{
    for (final e in (game.docksMap['carSizes'] as Map<String, dynamic>).entries)
      e.key: ((e.value[0] as num).toDouble(), (e.value[1] as num).toDouble()),
  };
  final docksBg = bakeDocks(docks.floors[0], docks.boat!, game.vehicles, sizes, 0.5);
  out['docks'] = thumb((g) {
    const src = Rect.fromLTWH(1380, 140, 760, 428);
    crop(g, docksBg, 0.5, src);
    final s = tw / src.width;
    for (final e in docks.floors[0].people) {
      if (!src.contains(Offset(e.x, e.y))) continue;
      sprite(g, e.boss ? 'robber/aim' : 'robber/idle_1', (e.x - src.left) * s, (e.y - src.top) * s, e.look, 0.55);
    }
  });
  docksBg.dispose();
  return out;
}
