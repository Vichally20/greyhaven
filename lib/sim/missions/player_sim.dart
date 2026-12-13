import '../combat/combat_sim.dart';
import '../entities/character.dart';
import '../input.dart';
import 'mission_stats.dart';

/// A combat mission with a player on foot: every mission except the setup check.
/// Holds the player, the input the game layer fills in before each step, and the
/// end-screen result.
abstract class PlayerSim extends CombatSim {
  PlayerSim({super.difficulty, super.firearm, super.seed});

  late final Character player;

  /// Filled by the game layer before each step.
  final PlayerInput input = PlayerInput();

  /// Set when the mission ends, for the end screen.
  MissionStats? result;

  /// Reads the one-shot weapon requests from [input].
  void handleWeaponInput() {
    final sel = input.selectWeapon;
    if (sel != null) {
      setWeapon(player, sel);
    } else if (input.cycleWeapon) {
      setWeapon(player, player.weapon.next);
    }
  }
}
