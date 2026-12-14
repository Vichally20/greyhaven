import 'dart:ui';

import 'package:flame/components.dart';
import 'package:flame/game.dart';

/// One frame in an atlas built by tools/sprites/build_atlas.py.
/// Frames are trimmed; [ox], [oy] place the trimmed pixels inside the untrimmed
/// [sw] x [sh] frame so it draws exactly where the web game drew it.
class AtlasFrame {
  AtlasFrame(this.sprite, this.ox, this.oy, this.w, this.h, this.sw, this.sh);

  final Sprite sprite;
  final double ox, oy, w, h, sw, sh;
}

class SpriteAtlas {
  SpriteAtlas(this.frames);

  final Map<String, AtlasFrame> frames;

  static final Vector2 _pos = Vector2.zero(), _size = Vector2.zero();
  static final Paint _fade = Paint();

  /// Loads `<dir>/<name>.json` and the PNG it names, from the assets folder.
  static Future<SpriteAtlas> load(FlameGame game, String jsonPath) async {
    final data = await game.assets.readJson(jsonPath);
    final dir = jsonPath.contains('/') ? jsonPath.substring(0, jsonPath.lastIndexOf('/') + 1) : '';
    final image = await game.images.load('$dir${data['image']}');
    double n(Object? v) => (v as num).toDouble();
    final frames = <String, AtlasFrame>{};
    (data['frames'] as Map<String, dynamic>).forEach((key, value) {
      final f = value as Map<String, dynamic>;
      final sprite = Sprite(image, srcPosition: Vector2(n(f['x']), n(f['y'])), srcSize: Vector2(n(f['w']), n(f['h'])));
      frames[key] = AtlasFrame(sprite, n(f['ox']), n(f['oy']), n(f['w']), n(f['h']), n(f['sw']), n(f['sh']));
    });
    return SpriteAtlas(frames);
  }

  bool has(String key) => frames.containsKey(key);

  /// Draws frame [key] centred on (x, y), rotated by [ang] (0 = north, clockwise).
  /// [width] is the untrimmed frame's width in world units, like the web game's
  /// `drawSprite(key, x, y, ang, scale)` where width = 80 * scale for characters.
  /// [paint], when given, draws the frame with it (used for baked drop shadows).
  void draw(
    Canvas canvas,
    String key,
    double x,
    double y,
    double ang,
    double width, {
    double opacity = 1,
    Paint? paint,
  }) {
    final f = frames[key];
    if (f == null) return;
    final k = width / f.sw;
    canvas.save();
    canvas.translate(x, y);
    if (ang != 0) canvas.rotate(ang);
    _pos.setValues((f.ox - f.sw / 2) * k, (f.oy - f.sh / 2) * k);
    _size.setValues(f.w * k, f.h * k);
    if (paint != null) {
      f.sprite.render(canvas, position: _pos, size: _size, overridePaint: paint);
    } else if (opacity < 1) {
      _fade.color = Color.fromRGBO(255, 255, 255, opacity);
      f.sprite.render(canvas, position: _pos, size: _size, overridePaint: _fade);
    } else {
      f.sprite.render(canvas, position: _pos, size: _size);
    }
    canvas.restore();
  }
}
