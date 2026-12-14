import '../combat/weapons.dart';
import '../core/follow_cam.dart';
import '../core/geometry.dart';
import '../core/v2.dart';
import '../entities/character.dart';
import '../world/map_data.dart';
import '../world/movement.dart';
import '../world/nav_grid.dart';
import 'player_sim.dart';

/// Base for missions on a fixed indoor map (bank, raid floors, docks):
/// the map, its nav grid, sight and shot checks and the follow camera.
abstract class IndoorSim extends PlayerSim {
  IndoorSim(
    this.map, {
    super.difficulty,
    super.firearm,
    super.seed,
    this.reach = 8,
    this.maxIter = 8000,
  })  : nav = NavGrid.build(map.width, map.height, map.solids),
        cam = FollowCam(0, 0);

  final MapData map;
  final NavGrid nav;
  final FollowCam cam;

  /// A* settings: the bank uses 8 / 8000, raid floors and the docks 6 / 6000.
  final int reach, maxIter;

  List<V2> findPath(double sx, double sy, double tx, double ty) =>
      nav.findPath(sx, sy, tx, ty, reach: reach, maxIter: maxIter);

  /// Line of sight: walls and tall furniture block it, and the player's cover while
  /// they crouch behind it.
  bool sees(V2 a, V2 b) => coverClear(a, b, map.vision);

  /// A clear shot: anything solid blocks it (the player's cover not while they lean out).
  bool shotClear(V2 a, V2 b) => coverClear(a, b, map.solids);

  @override
  Iterable<Box> get coverBoxes => map.furniture.where((f) => f.cover);

  /// A walkable spot at least 30 px inside the building. Port of `bankFree`.
  bool free(double x, double y) =>
      x > 30 && y > 30 && x < map.width - 30 && y < map.height - 30 && nav.freeAt(x, y);

  /// Pushes [ch] out of solids and keeps it inside the world. Port of `bankCollide`.
  void collide(Character ch) => collideBoxes(ch, map.solids, 24, 24, map.width - 24, map.worldHeight - 20);

  /// How far the camera leads the player's aim: 330 px with a scoped rifle, [base] with
  /// anything else aimed, 40 px when not aiming.
  double aimLead(double base) {
    final p = player;
    if (p.aiming && p.weapon == Weapon.gun && firearm.scope) return 330;
    return p.aiming ? base : 40;
  }

  /// Camera follow with the bank's limits.
  void followCamera(double dt) => cam.follow(
        player.x,
        player.y,
        player.ang,
        aimLead(110),
        dt,
        minX: -40,
        maxX: map.width + 40 - viewW,
        minY: -40,
        maxY: map.worldHeight - viewH,
        zoomTo: scopeZoom,
      );
}
