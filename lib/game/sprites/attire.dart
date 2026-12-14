import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flame/components.dart';

import '../../sim/combat/faction.dart';
import 'sprite_atlas.dart';

/// What a faction wears: colours for the clothes ([dark] body, [light] the old stripes),
/// the [vest], the [head] (hood, hair, helmet, mask) and an optional left armband.
class Attire {
  const Attire({required this.dark, required this.light, required this.vest, required this.head, this.band});

  final (int, int, int) dark, light, vest, head;
  final (int, int, int)? band;

  /// Each faction's clothes (phase 2 "Criminal skill tiers": the user asked for different
  /// attire, no marks). The street crew keeps the striped robber art.
  static const Map<Faction, Attire> of = {
    // dark suits and balaclavas
    Faction.veteran: Attire(dark: (34, 36, 48), light: (52, 55, 70), vest: (40, 42, 55), head: (20, 20, 22)),
    // cream shirts, tan vests
    Faction.cartel: Attire(dark: (196, 184, 156), light: (228, 218, 192), vest: (150, 118, 74), head: (45, 32, 24)),
    // olive work clothes, shaved heads, a white armband
    Faction.cult: Attire(
      dark: (78, 84, 50),
      light: (98, 104, 66),
      vest: (66, 70, 44),
      head: (196, 146, 110),
      band: (236, 236, 228),
    ),
    // black tactical gear, olive helmets, plate carriers
    Faction.mercs: Attire(dark: (24, 24, 26), light: (58, 58, 60), vest: (52, 56, 44), head: (88, 92, 74)),
    // grey fatigues, gas-mask face covers
    Faction.terror: Attire(dark: (92, 94, 98), light: (122, 124, 128), vest: (70, 72, 76), head: (58, 64, 56)),
  };

  /// Reference brightness of each part in the original art, to keep its shading.
  static const _refDark = 40.0, _refLight = 185.0, _refVest = 50.0, _refHead = 28.0;

  /// Recolours the criminals' frames (robber/, gunman/) in [base] for every faction, from
  /// the atlas [image]. Other frames are shared. Runs once at load.
  static Future<Map<Faction, SpriteAtlas>> build(SpriteAtlas base, ui.Image image) async {
    final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    if (data == null) return const {};
    final src = data.buffer.asUint8List();
    final crims = {
      for (final e in base.frames.entries)
        if (e.key.startsWith('robber/') || e.key.startsWith('gunman/')) e.key: e.value,
    };
    final out = <Faction, SpriteAtlas>{};
    for (final MapEntry(key: faction, value: a) in of.entries) {
      final px = Uint8List.fromList(src);
      for (final f in crims.values) {
        a._paint(px, image.width, f);
      }
      final recoloured = await _decode(px, image.width, image.height);
      out[faction] = SpriteAtlas({
        for (final e in base.frames.entries) e.key: crims.containsKey(e.key) ? _swap(e.value, recoloured) : e.value,
      });
    }
    return out;
  }

  static AtlasFrame _swap(AtlasFrame f, ui.Image image) => AtlasFrame(
    Sprite(image, srcPosition: f.sprite.srcPosition.clone(), srcSize: f.sprite.srcSize.clone()),
    f.ox,
    f.oy,
    f.w,
    f.h,
    f.sw,
    f.sh,
  );

  static Future<ui.Image> _decode(Uint8List px, int w, int h) {
    final done = Completer<ui.Image>();
    ui.decodeImageFromPixels(px, w, h, ui.PixelFormat.rgba8888, done.complete);
    return done.future;
  }

  /// Recolours one frame's pixels in place. Skin, the money bag and other warm colours,
  /// outlines and the darkest metal (guns) stay as drawn.
  void _paint(Uint8List px, int stride, AtlasFrame f) {
    final x0 = f.sprite.srcPosition.x.round(), y0 = f.sprite.srcPosition.y.round();
    final w = f.w.round(), h = f.h.round();
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        final i = ((y0 + y) * stride + x0 + x) * 4;
        if (px[i + 3] < 10) continue;
        final r = px[i], g = px[i + 1], b = px[i + 2];
        if (r - b > 40) continue; // skin, the money bag
        final l = (r + g + b) / 3;
        if (l < 12) continue; // outline
        final u = f.ox + x - f.sw / 2, v = f.oy + y - f.sh / 2;
        (int, int, int) to;
        double k;
        if (g >= r + 3 && g > b + 2) {
          to = vest;
          k = l / _refVest;
        } else if (u * u + v * v < 225 && l <= 120) {
          to = head;
          k = (l / _refHead).clamp(0.5, 1.2);
        } else if (l < 30) {
          continue; // guns and the darkest folds
        } else if (band != null && u < -17 && v.abs() < 3) {
          to = band!;
          k = 1;
        } else if (l > 120) {
          to = light;
          k = l / _refLight;
        } else {
          to = dark;
          k = l / _refDark;
        }
        k = k.clamp(0.5, 1.8);
        px[i] = (to.$1 * k).round().clamp(0, 255);
        px[i + 1] = (to.$2 * k).round().clamp(0, 255);
        px[i + 2] = (to.$3 * k).round().clamp(0, 255);
      }
    }
  }
}
