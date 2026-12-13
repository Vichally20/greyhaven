import '../core/geometry.dart';
import '../core/v2.dart';

/// A piece of furniture: blocks movement and shots; [tall] pieces also block sight.
class Furniture extends Box {
  const Furniture(super.x, super.y, super.w, super.h, this.type, this.tall);

  /// What it is (desk, counter, pillar...), for drawing.
  final String type;
  final bool tall;
}

/// An indoor map exported from the web game by tools/export_maps (assets/maps/*.json).
/// The sim gets the decoded JSON from the game layer, so it never touches Flutter assets.
class MapData {
  MapData({
    required this.name,
    required this.width,
    required this.height,
    required this.worldHeight,
    required this.walls,
    required this.furniture,
    required this.exit,
  })  : solids = [...walls, ...furniture],
        vision = [...walls, ...furniture.where((f) => f.tall)];

  factory MapData.fromJson(Map<String, dynamic> j) {
    double n(Object? v) => (v as num).toDouble();
    Box box(List<dynamic> b) => Box(n(b[0]), n(b[1]), n(b[2]), n(b[3]));
    final exit = j['exit'] as List<dynamic>?;
    return MapData(
      name: j['name'] as String,
      width: n(j['width']),
      height: n(j['height']),
      worldHeight: n(j['worldHeight'] ?? j['height']),
      walls: [for (final b in j['walls'] as List<dynamic>) box(b as List<dynamic>)],
      furniture: [
        for (final f in j['furniture'] as List<dynamic>)
          Furniture(n(f[0]), n(f[1]), n(f[2]), n(f[3]), f[4] as String, f[5] as bool),
      ],
      exit: exit == null ? null : V2(n(exit[0]), n(exit[1])),
    );
  }

  final String name;

  /// Size of the building (the nav grid covers this).
  final double width, height;

  /// Height of the whole playable world, including any street outside.
  final double worldHeight;

  final List<Box> walls;
  final List<Furniture> furniture;
  final V2? exit;

  /// Everything that blocks movement and bullets.
  final List<Box> solids;

  /// Everything that blocks sight: walls and tall furniture.
  final List<Box> vision;
}
