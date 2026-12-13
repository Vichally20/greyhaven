import 'dart:math' as math;

import 'combat/weapons.dart';
import 'core/angles.dart';
import 'entities/character.dart';

/// What the player is asking for this step, already read from the touch sticks, keyboard
/// and mouse by the game layer. The sim never sees raw touches.
class PlayerInput {
  /// Movement: keys or the move stick, length at most 1.
  double moveX = 0, moveY = 0;

  /// The aim stick: direction and how far it is pushed (0..1).
  double aimX = 0, aimY = 0, aimM = 0;

  /// Mouse aiming, used only when no touch has happened yet (like the web game).
  bool mouseActive = false, mouseDown = false, touchUsed = false;

  /// Mouse position in view coordinates (0..1280, 0..720).
  double mouseX = 0, mouseY = 0;

  /// Driving reads the keys and the move stick apart: arrow / WASD keys held, Space
  /// (handbrake), the move stick's push (x, y, magnitude) and the on-screen brake button.
  bool keyUp = false, keyDown = false, keyLeft = false, keyRight = false, handbrake = false;
  double stickX = 0, stickY = 0, stickM = 0;
  bool brake = false;

  /// One-shot requests, cleared by the game layer after each step that reads them.
  Weapon? selectWeapon;
  bool cycleWeapon = false;

  /// Get out of the car, or back in (E or the on-screen button).
  bool toggleCar = false;

  void clearOneShots() {
    selectWeapon = null;
    cycleWeapon = false;
    toggleCar = false;
  }
}

/// Moves and aims the player the way every on-foot mission does. Returns true when the
/// player wants to fire this step. Port of the player block in `update` / `bankUpdate`.
///
/// Move stick input wins over keys once pushed past 15%; the aim stick aims past 25% and
/// fires past 45%; otherwise the mouse aims (camera offset [camX], [camY]); otherwise the
/// player faces the way they walk.
bool steerPlayer(
  Character p,
  PlayerInput input,
  double speed,
  double dt,
  void Function(Character) collide, {
  double camX = 0,
  double camY = 0,
}) {
  var mx = input.moveX, my = input.moveY;
  final ml = math.sqrt(mx * mx + my * my);
  if (ml > 1) {
    mx /= ml;
    my /= ml;
  }
  p.x += mx * speed * dt;
  p.y += my * speed * dt;
  collide(p);
  p.moving = math.sqrt(mx * mx + my * my) > 0.1;
  var aiming = false, firing = false;
  if (input.aimM > 0.25) {
    p.ang = angTo(0, 0, input.aimX, input.aimY);
    aiming = true;
    firing = input.aimM > 0.45;
  } else if (input.mouseActive && !input.touchUsed) {
    p.ang = angTo(p.x, p.y, input.mouseX + camX, input.mouseY + camY);
    aiming = true;
    firing = input.mouseDown;
  } else if (p.moving) {
    p.ang = angTo(0, 0, mx, my);
  }
  p.aiming = aiming;
  return firing;
}
