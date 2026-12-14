import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../sim/combat/weapons.dart';
import '../../sim/core/follow_cam.dart';
import '../../sim/input.dart';
import 'control_layout.dart';

/// One floating touch stick: it appears where the thumb lands, and its centre is dragged
/// along when the thumb goes past the rim. Positions are logical screen px.
class Stick {
  Stick(this.id, this.ox, this.oy)
      : x = ox,
        y = oy;

  final int id;
  double ox, oy, x, y;
}

/// A round on-screen button drawn by the HUD (the chase's BRAKE, GET OUT and CAR, and
/// SHOUT and BREATH on foot), in logical screen px. It reacts to touches within [r] + 8 px of its centre.
class TouchButton {
  const TouchButton(this.id, this.x, this.y, this.r, this.label);

  final String id, label;
  final double x, y, r;

  bool hit(Offset p) {
    final dx = p.dx - x, dy = p.dy - y;
    return dx * dx + dy * dy < (r + 8) * (r + 8);
  }
}

/// Where the 1280 x 720 view sits on the screen: scale and letterbox offset.
class ViewRect {
  const ViewRect(this.s, this.ox, this.oy);

  final double s, ox, oy;

  factory ViewRect.fit(Size screen) {
    if (screen.isEmpty) return const ViewRect(1, 0, 0);
    final s = math.min(screen.width / viewW, screen.height / viewH);
    return ViewRect(s, (screen.width - viewW * s) / 2, (screen.height - viewH * s) / 2);
  }

  Rect get rect => Rect.fromLTWH(ox, oy, viewW * s, viewH * s);
}

/// Turns touches, the keyboard and the mouse into [PlayerInput] for the sim.
///
/// Left half of the screen: move stick. Right half: aim stick; past halfway it fires.
/// WASD / arrows move (Shift sprints, or holds breath with a scope up; walk into furniture to take cover, hold F to fire blind from it), the mouse aims and fires, Q or 1 to 3 pick weapons, R reloads,
/// P or Escape pause. Port of the web game's pointer and key handlers and `stickVec`.
class Controls extends ChangeNotifier {
  /// Stick radius in logical px at 100% size, same as the web game's `STICK_R`.
  static const double stickR = 56;

  /// Where the player put and how they sized the controls (the Controls screen).
  ControlLayout layout = const ControlLayout();

  /// The sticks' radii now: a bigger stick needs a longer push for the same speed.
  double get moveR => layout.radius(ControlId.move);
  double get aimR => layout.radius(ControlId.aim);

  /// Where an idle stick rests: it still appears wherever the thumb lands on its half.
  Pt rest(ControlId id) => layout.center(id, screen.width, screen.height);

  /// Off while menus are up, so stray touches do not start sticks.
  bool enabled = false;

  Size screen = Size.zero;
  ViewRect view = const ViewRect(1, 0, 0);

  Stick? move, aim;
  bool touchUsed = false;

  bool mouseActive = false, mouseDown = false;
  double mouseX = 0, mouseY = 0;

  Weapon? _select;
  bool _cycle = false, _toggleCar = false, _reload = false, _shout = false;

  /// Buttons on screen this frame, set by the game; touches on them do not start sticks.
  List<TouchButton> buttons = const [];

  /// Buttons held down, by id, with the pointer holding each.
  final Map<String, int> pressed = {};

  /// False while driving: the right half of the screen does not start an aim stick.
  bool aimAllowed = true;

  /// Called on P / Escape.
  VoidCallback? onPause;

  /// The mission's own keys, tried first (the subway's T, 1 to 3, B and Escape).
  /// Returns true when it used the key.
  bool Function(LogicalKeyboardKey key)? missionKey;

  void resize(Size s) {
    if (s == screen) return;
    screen = s;
    view = ViewRect.fit(s);
  }

  /// Drops held sticks and the mouse button; called when a mission starts or pauses.
  void reset() {
    move = null;
    aim = null;
    mouseDown = false;
    _select = null;
    _cycle = false;
    _toggleCar = false;
    _reload = false;
    _shout = false;
    pressed.clear();
    notifyListeners();
  }

  void requestWeapon(Weapon w) => _select = w;

  void requestCycle() => _cycle = true;

  void requestReload() => _reload = true;

  // ------------------------------------------------------------------ pointers

  void pointerDown(PointerDownEvent e) {
    if (!enabled) return;
    if (e.kind == PointerDeviceKind.mouse) {
      mouseDown = true;
      _mouseAt(e.localPosition);
      return;
    }
    touchUsed = true;
    final p = e.localPosition;
    for (final b in buttons) {
      if (b.hit(p)) {
        pressed[b.id] = e.pointer;
        if (b.id == 'exit' || b.id == 'enter') _toggleCar = true;
        if (b.id == 'shout') _shout = true;
        notifyListeners();
        return;
      }
    }
    if (p.dx < screen.width / 2) {
      move ??= Stick(e.pointer, p.dx, p.dy);
    } else if (aimAllowed) {
      aim ??= Stick(e.pointer, p.dx, p.dy);
    }
    notifyListeners();
  }

  void pointerMove(PointerEvent e) {
    if (e.kind == PointerDeviceKind.mouse) {
      _mouseAt(e.localPosition);
      return;
    }
    for (final s in [move, aim]) {
      if (s != null && s.id == e.pointer) {
        s.x = e.localPosition.dx;
        s.y = e.localPosition.dy;
      }
    }
    notifyListeners();
  }

  void pointerUp(PointerEvent e) {
    if (e.kind == PointerDeviceKind.mouse) {
      mouseDown = false;
      return;
    }
    if (move?.id == e.pointer) move = null;
    if (aim?.id == e.pointer) aim = null;
    pressed.removeWhere((_, id) => id == e.pointer);
    notifyListeners();
  }

  void _mouseAt(Offset p) {
    mouseActive = true;
    mouseX = (p.dx - view.ox) / view.s;
    mouseY = (p.dy - view.oy) / view.s;
  }

  // ------------------------------------------------------------------ keys

  /// One-shot keys. Returns true when the key was used.
  bool key(KeyEvent e) {
    if (!enabled || e is! KeyDownEvent) return false;
    final k = e.logicalKey;
    if (missionKey?.call(k) ?? false) return true;
    if (k == LogicalKeyboardKey.keyP || k == LogicalKeyboardKey.escape) {
      onPause?.call();
    } else if (k == LogicalKeyboardKey.keyQ) {
      _cycle = true;
    } else if (k == LogicalKeyboardKey.digit1) {
      _select = Weapon.gun;
    } else if (k == LogicalKeyboardKey.digit2) {
      _select = Weapon.taser;
    } else if (k == LogicalKeyboardKey.digit3) {
      _select = Weapon.baton;
    } else if (k == LogicalKeyboardKey.keyE) {
      _toggleCar = true;
    } else if (k == LogicalKeyboardKey.keyR) {
      _reload = true;
    } else if (k == LogicalKeyboardKey.keyG) {
      _shout = true;
    } else {
      return false;
    }
    return true;
  }

  static bool _held(Set<LogicalKeyboardKey> keys, LogicalKeyboardKey a, LogicalKeyboardKey b) =>
      keys.contains(a) || keys.contains(b);

  // ------------------------------------------------------------------ to the sim

  /// The stick's push as (x, y, magnitude), each axis -1..1. Drags the stick's centre
  /// along once the thumb is past the rim, like the web game.
  static (double, double, double) stickVec(Stick? s, [double r = stickR]) {
    if (s == null) return (0, 0, 0);
    var dx = s.x - s.ox, dy = s.y - s.oy;
    final d = math.sqrt(dx * dx + dy * dy);
    if (d > r) {
      s.ox = s.x - dx / d * r;
      s.oy = s.y - dy / d * r;
      dx = s.x - s.ox;
      dy = s.y - s.oy;
    }
    final m = math.min(1.0, math.sqrt(dx * dx + dy * dy) / r);
    return (dx / r, dy / r, m);
  }

  /// Writes this frame's input into [input]. One-shot requests are handed over once.
  void fill(PlayerInput input) {
    final keys = HardwareKeyboard.instance.logicalKeysPressed;
    final left = _held(keys, LogicalKeyboardKey.keyA, LogicalKeyboardKey.arrowLeft),
        right = _held(keys, LogicalKeyboardKey.keyD, LogicalKeyboardKey.arrowRight),
        up = _held(keys, LogicalKeyboardKey.keyW, LogicalKeyboardKey.arrowUp),
        down = _held(keys, LogicalKeyboardKey.keyS, LogicalKeyboardKey.arrowDown);
    var mx = 0.0, my = 0.0;
    if (left) mx--;
    if (right) mx++;
    if (up) my--;
    if (down) my++;
    final (sx, sy, sm) = stickVec(move, moveR);
    if (sm > 0.15) {
      mx = sx;
      my = sy;
    }
    final (ax, ay, am) = stickVec(aim, aimR);
    input
      ..moveX = mx
      ..moveY = my
      ..aimX = ax
      ..aimY = ay
      ..aimM = am
      ..touchUsed = touchUsed
      ..mouseActive = mouseActive
      ..mouseDown = mouseDown
      ..mouseX = mouseX
      ..mouseY = mouseY
      ..keyUp = up
      ..keyDown = down
      ..keyLeft = left
      ..keyRight = right
      ..handbrake = keys.contains(LogicalKeyboardKey.space)
      ..stickX = sx
      ..stickY = sy
      ..stickM = sm
      ..brake = pressed.containsKey('brake')
      // hold breath: the on-screen button or Shift (a steady aim cannot sprint anyway)
      ..holdBreath = pressed.containsKey('breath') || _held(keys, LogicalKeyboardKey.shiftLeft, LogicalKeyboardKey.shiftRight)
      // fire blind over cover: the on-screen button or F
      ..blind = pressed.containsKey('blind') || _held(keys, LogicalKeyboardKey.keyF, LogicalKeyboardKey.keyF)
      // put on a bandage: the on-screen button or V, held
      ..bandage = pressed.containsKey('bandage') || _held(keys, LogicalKeyboardKey.keyV, LogicalKeyboardKey.keyV)
      // sprint: the move stick pushed all the way, or Shift with the keys
      ..sprint = sm >= Handling.sprintPush || _held(keys, LogicalKeyboardKey.shiftLeft, LogicalKeyboardKey.shiftRight);
    if (_select != null) input.selectWeapon = _select;
    if (_cycle) input.cycleWeapon = true;
    if (_toggleCar) input.toggleCar = true;
    if (_reload) input.reload = true;
    if (_shout) input.shout = true;
    _select = null;
    _cycle = false;
    _toggleCar = false;
    _reload = false;
    _shout = false;
  }
}
