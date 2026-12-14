import 'package:flutter/material.dart';

import '../../app/session.dart';
import '../../app/theme.dart';
import '../../game/input/control_layout.dart';
import '../widgets/menu_kit.dart';

/// The Controls screen (phase 1 "Movable buttons"): every thumb control drawn where it
/// sits in a mission, full screen. Drag one to move it; tap one, then use the slider, to
/// size it. Two tabs, on foot and in the car, since the chase's BRAKE sits where the aim
/// stick does. Saved on the phone as soon as a drag or a slide ends.
class ControlsEditor extends StatefulWidget {
  const ControlsEditor({super.key, required this.session, required this.onDone});

  final Session session;
  final VoidCallback onDone;

  @override
  State<ControlsEditor> createState() => _ControlsEditorState();
}

class _ControlsEditorState extends State<ControlsEditor> {
  late ControlLayout _layout = widget.session.controls.value;
  bool _car = false;
  ControlId? _picked;

  static String _label(ControlId id, bool car) => switch (id) {
        ControlId.move => car ? 'DRIVE' : 'MOVE',
        ControlId.aim => 'AIM + FIRE',
        ControlId.enter => 'CAR',
        ControlId.exit => 'GET OUT',
        ControlId.blind => 'BLIND',
        _ => id.label.toUpperCase(),
      };

  bool _shows(ControlId id) => switch (id.mode) {
        ControlMode.both => true,
        ControlMode.foot => !_car,
        ControlMode.car => _car,
      };

  void _save() => widget.session.setControls(_layout);

  @override
  Widget build(BuildContext context) {
    // the phone's back button closes the screen, like Done
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) widget.onDone();
      },
      child: _body(),
    );
  }

  Widget _body() {
    return ColoredBox(
      color: const Color(0xF20C0E0A),
      child: LayoutBuilder(builder: (context, box) {
        final w = box.maxWidth, h = box.maxHeight;
        final ids = [for (final id in ControlId.values) if (_shows(id)) id];
        return Stack(children: [
          // the sound and pause buttons stay in the corner: shown so nothing is put on them
          Positioned(
            right: 10,
            top: 10,
            child: Row(children: [
              for (final icon in [Icons.volume_up, Icons.pause]) ...[
                const SizedBox(width: 8),
                Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    border: Border.all(color: const Color(0x33F1EFE6)),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Icon(icon, size: 22, color: const Color(0x66F1EFE6)),
                ),
              ],
            ]),
          ),
          Center(child: _panel(w, h)),
          for (final id in ids) _control(id, w, h),
        ]);
      }),
    );
  }

  /// The middle panel: the tabs, a hint or the picked control's size slider, and the
  /// Reset and Done buttons.
  Widget _panel(double w, double h) {
    final p = _picked;
    final short = h < 420;
    return Container(
      width: (w * 0.46).clamp(300.0, 460.0),
      padding: EdgeInsets.all(short ? 12 : 16),
      decoration: BoxDecoration(
        color: MenuColors.card,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: MenuColors.line),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(header: true, child: Text('CONTROLS', textAlign: TextAlign.center, style: headline(short ? 22 : 26))),
          SizedBox(height: short ? 6 : 10),
          Row(children: [
            for (final (car, label) in const [(false, 'On foot'), (true, 'In the car')]) ...[
              if (car) const SizedBox(width: 8),
              Expanded(
                child: _Tab(
                  label: label,
                  on: _car == car,
                  onTap: () => setState(() {
                    _car = car;
                    if (p != null && !_shows(p)) _picked = null;
                  }),
                ),
              ),
            ],
          ]),
          SizedBox(height: short ? 6 : 10),
          if (p == null)
            Text(
              _car
                  ? 'Drag a control to move it. Tap one to change its size.'
                  : 'Drag a control to move it. Tap one to change its size. The sticks appear wherever your thumb lands on their half of the screen; this sets where they rest and how big they are. Breath shows with the sniper rifle, Blind when you are in cover, Car next to the chase car.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: short ? 12 : 13, color: MenuColors.soft),
            )
          else ...[
            Text('${_label(p, _car)}: size ${(_layout.scale(p) * 100).round()}%',
                textAlign: TextAlign.center, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
            Slider(
              value: _layout.scale(p),
              min: p.minScale,
              max: ControlLayout.maxScale,
              activeColor: GhColors.green,
              label: '${(_layout.scale(p) * 100).round()}%',
              onChanged: (v) => setState(() => _layout = _layout.resize(p, v, w, h)),
              onChangeEnd: (_) => _save(),
            ),
          ],
          SizedBox(height: short ? 4 : 8),
          Wrap(alignment: WrapAlignment.center, spacing: 8, runSpacing: 8, children: [
            if (p != null)
              GhButton('Reset this', style: GhButtonStyle.ghost, padding: 16, onPressed: _layout.moved(p) ? () => setState(() {
                _layout = _layout.reset(p);
                _save();
              }) : null),
            GhButton('Reset all', style: GhButtonStyle.ghost, padding: 16, onPressed: _layout.isDefault ? null : () => setState(() {
              _layout = const ControlLayout();
              _picked = null;
              _save();
            })),
            GhButton('Done', padding: 22, autofocus: true, onPressed: widget.onDone),
          ]),
        ],
      ),
    );
  }

  /// One control, drawn like in a mission, that can be dragged or tapped.
  Widget _control(ControlId id, double w, double h) {
    final c = _layout.center(id, w, h), sc = _layout.scale(id);
    final half = ControlLayout.halfSize(id, sc);
    final picked = _picked == id;
    return Positioned(
      left: c.x - half.hw,
      top: c.y - half.hh,
      width: half.hw * 2,
      height: half.hh * 2,
      child: Semantics(
        button: true,
        selected: picked,
        label: '${id.label}, size ${(sc * 100).round()} percent. Drag to move.',
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => setState(() => _picked = id),
          onPanStart: (_) => setState(() => _picked = id),
          onPanUpdate: (d) => setState(() {
            final now = _layout.center(id, w, h);
            _layout = _layout.moveTo(id, now.x + d.delta.dx, now.y + d.delta.dy, w, h);
          }),
          onPanEnd: (_) => _save(),
          child: CustomPaint(painter: _ControlPainter(id, _label(id, _car), sc, picked)),
        ),
      ),
    );
  }
}

class _Tab extends StatelessWidget {
  const _Tab({required this.label, required this.on, required this.onTap});

  final String label;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      selected: on,
      button: true,
      child: Material(
        color: on ? const Color(0x295FD39A) : const Color(0x0FF1EFE6),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(8),
          side: BorderSide(color: on ? GhColors.green : const Color(0x24F1EFE6)),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44),
            child: Center(child: Text(label, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15))),
          ),
        ),
      ),
    );
  }
}

/// A control as the mission draws it: a stick's ring and knob, a round button, or the
/// weapon button's box. Green outline when picked.
class _ControlPainter extends CustomPainter {
  _ControlPainter(this.id, this.label, this.scale, this.picked);

  final ControlId id;
  final String label;
  final double scale;
  final bool picked;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final fill = Paint();
    final edge = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = picked ? 3 : 1.5
      ..color = picked ? GhColors.green : const Color(0x80F1EFE6);
    final r = size.shortestSide / 2;
    switch (id) {
      case ControlId.move || ControlId.aim:
        fill.color = const Color(0x1AF1EFE6);
        canvas.drawCircle(c, r, fill);
        canvas.drawCircle(c, r, edge);
        fill.color = const Color(0x73F1EFE6);
        canvas.drawCircle(c, 24 * scale, fill);
      case ControlId.weapon:
        final box = RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(8 * scale));
        fill.color = const Color(0xD90E100C);
        canvas.drawRRect(box, fill);
        canvas.drawRRect(box, edge);
      default:
        fill.color = switch (id) {
          ControlId.shout => const Color(0x4DF0A050),
          ControlId.breath => const Color(0x4D8FD3FF),
          ControlId.brake => const Color(0x40FF7A6B),
          ControlId.blind => const Color(0x40D8D4C4),
          ControlId.bandage => const Color(0x4DF4F1E8),
          ControlId.radio => const Color(0x4DF0C060),
          _ => const Color(0x4D5FD39A),
        };
        canvas.drawCircle(c, r, fill);
        canvas.drawCircle(c, r, edge);
    }
    final tp = TextPainter(
      text: TextSpan(text: label, style: TextStyle(color: GhColors.paper, fontSize: 11 * scale.clamp(0.9, 1.3), fontWeight: FontWeight.w800)),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout(maxWidth: size.width);
    tp.paint(canvas, c - Offset(tp.width / 2, tp.height / 2));
  }

  @override
  bool shouldRepaint(_ControlPainter old) => old.id != id || old.label != label || old.scale != scale || old.picked != picked;
}
