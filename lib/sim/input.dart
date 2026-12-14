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

  /// Sprint: the move stick pushed past [Handling.sprintPush], or Shift held.
  bool sprint = false;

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

  /// Reload the gun (R or the reload button).
  bool reload = false;

  /// Hold breath to steady the scope: the on-screen button or Shift, held.
  bool holdBreath = false;

  /// Shout "Police! Drop it!" (G or the on-screen button).
  bool shout = false;

  /// Fire blind over cover: the on-screen button or F, held.
  bool blind = false;

  /// Held: put on a bandage (the BANDAGE button or V).
  bool bandage = false;

  void clearOneShots() {
    reload = false;
    selectWeapon = null;
    cycleWeapon = false;
    toggleCar = false;
    shout = false;
  }
}

/// Moves and aims the player the way every on-foot mission does. Returns true when the
/// player wants to fire this step. Port of the player block in `update` / `bankUpdate`,
/// plus phase 1 handling: a steady aim slows you and tightens the spread, a full push
/// sprints, and a weapon takes [Handling.raiseTime] to raise after a sprint.
///
/// Move stick input wins over keys once pushed past 15%; the aim stick aims past 25% and
/// fires past 45%; otherwise the mouse aims (camera offset [camX], [camY], and [zoom] when the scope
/// has pulled the camera out); otherwise the
/// player faces the way they walk. A steady aim is the aim stick, or the mouse button held.
/// [canMove] false (stunned) keeps the player in place but lets them aim.
bool steerPlayer(
  Character p,
  PlayerInput input,
  double speed,
  double dt,
  void Function(Character) collide, {
  double camX = 0,
  double camY = 0,
  double zoom = 1,
  bool canMove = true,
}) {
  var mx = input.moveX, my = input.moveY;
  final ml = math.sqrt(mx * mx + my * my);
  if (ml > 1) {
    mx /= ml;
    my /= ml;
  }
  if (!canMove) mx = my = 0;
  final stick = input.aimM > 0.25;
  final mouse = !stick && input.mouseActive && !input.touchUsed;
  final steady = stick || (mouse && input.mouseDown);
  p.moving = math.sqrt(mx * mx + my * my) > 0.1;
  p.sprinting = input.sprint && p.moving && !steady && !p.legHit;
  if (p.sprinting) p.cool = math.max(p.cool, Handling.raiseTime);
  p.steadyT = steady ? math.min(Handling.steadyTime, p.steadyT + dt) : 0;
  final k = steady
      ? Handling.aimSpeed
      : p.sprinting
          ? Handling.sprintSpeed
          : 1.0;
  // wounds and armour slow you
  p.x += mx * speed * k * p.pace * dt;
  p.y += my * speed * k * p.pace * dt;
  collide(p);
  var aiming = false, firing = false;
  if (stick) {
    p.ang = angTo(0, 0, input.aimX, input.aimY);
    aiming = true;
    firing = input.aimM > 0.45;
  } else if (mouse) {
    p.ang = angTo(p.x, p.y, input.mouseX * zoom + camX, input.mouseY * zoom + camY);
    aiming = true;
    firing = input.mouseDown;
  } else if (p.moving) {
    p.ang = angTo(0, 0, mx, my);
  }
  p.aiming = aiming;
  return firing;
}
