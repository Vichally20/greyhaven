import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../app/session.dart';
import '../../app/theme.dart';
import '../../game/grayhaven_game.dart';
import '../../game/input/control_layout.dart';
import '../../sim/combat/radio.dart';

/// The walkie-talkie picture (drawn by tools/icon/make_walkie.py), 160 x 256.
const _walkieImage = 'assets/ui/walkie.png';

/// The radio (phase 2 "Radio panel"): a walkie-talkie at the bottom centre that blinks
/// when a message comes in, and opens into a panel with the last messages and a tuning
/// dial carrying the twelve phrases. Turn the dial until the phrase you want sits under
/// the needle, then press Talk. The game keeps running while it is open.
class RadioOverlay extends StatelessWidget {
  const RadioOverlay({
    super.key,
    required this.session,
    required this.ui,
    required this.dial,
    required this.onToggle,
    required this.onTune,
    required this.onPick,
  });

  final Session session;
  final RadioUi ui;

  /// The phrase the dial was left on.
  final int dial;
  final VoidCallback onToggle;
  final void Function(int i) onTune;
  final void Function(Phrase p) onPick;

  /// The channel each phrase sits on, for the readout.
  static String channel(int i) =>
      'CH ${(i + 1).toString().padLeft(2, '0')}  ·  ${(151.025 + i * 0.375).toStringAsFixed(3)} MHz';

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ControlLayout>(
      valueListenable: session.controls,
      builder: (context, layout, _) => LayoutBuilder(
        builder: (context, box) {
          if (ui.open) {
            return _RadioPanel(
              ui: ui,
              dial: dial,
              width: box.maxWidth,
              height: box.maxHeight,
              onClose: onToggle,
              onTune: onTune,
              onPick: onPick,
            );
          }
          final c = layout.center(ControlId.radio, box.maxWidth, box.maxHeight), r = layout.radius(ControlId.radio);
          return Stack(
            children: [
              Positioned(
                left: c.x - r,
                top: c.y - r,
                child: _Walkie(r: r, unread: ui.unread, onTap: onToggle),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// The open radio: the dial on the left; the readout, the last messages and the Talk
/// button on the right.
class _RadioPanel extends StatefulWidget {
  const _RadioPanel({
    required this.ui,
    required this.dial,
    required this.width,
    required this.height,
    required this.onClose,
    required this.onTune,
    required this.onPick,
  });

  final RadioUi ui;
  final int dial;
  final double width, height;
  final VoidCallback onClose;
  final void Function(int i) onTune;
  final void Function(Phrase p) onPick;

  @override
  State<_RadioPanel> createState() => _RadioPanelState();
}

class _RadioPanelState extends State<_RadioPanel> {
  late int _tuned = widget.dial;

  void _tune(int i) {
    setState(() => _tuned = i);
    widget.onTune(i);
  }

  @override
  Widget build(BuildContext context) {
    final ui = widget.ui, p = Phrase.values[_tuned], used = ui.spent.contains(p);
    final dialSize = (widget.height - 110).clamp(150.0, 240.0);
    final width = math.min(widget.width - 24, dialSize + 330);
    return SafeArea(
      child: Align(
        alignment: Alignment.bottomCenter,
        child: Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Semantics(
            container: true,
            label: 'Radio',
            child: Container(
              width: width,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: const Color(0xF00E100C),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0x33F1EFE6)),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _TuningDial(size: dialSize, tuned: _tuned, spent: ui.spent, onTune: _tune),
                  const SizedBox(width: 12),
                  Expanded(
                    child: SizedBox(
                      height: dialSize,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              Image.asset(_walkieImage, width: 14, height: 22, filterQuality: FilterQuality.medium),
                              const SizedBox(width: 8),
                              const Text(
                                'RADIO',
                                style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13, letterSpacing: 1.5),
                              ),
                              const Spacer(),
                              IconButton(
                                onPressed: widget.onClose,
                                tooltip: 'Close the radio',
                                visualDensity: VisualDensity.compact,
                                icon: const Icon(Icons.close, size: 20),
                              ),
                            ],
                          ),
                          // the readout: the channel and the phrase under the needle
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                            decoration: BoxDecoration(
                              color: const Color(0xFF1C2416),
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(color: const Color(0x55B0C48C)),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  RadioOverlay.channel(_tuned),
                                  style: const TextStyle(fontSize: 10, color: Color(0xFF8FA070), letterSpacing: 1),
                                ),
                                Text(
                                  used ? '${p.label}  (used)' : p.label,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 19,
                                    fontWeight: FontWeight.w800,
                                    color: used ? GhColors.muted : const Color(0xFFC8E0A0),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 6),
                          // the last four messages, newest at the bottom
                          Expanded(
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                              decoration: BoxDecoration(
                                color: const Color(0x14F1EFE6),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: ui.lines.isEmpty
                                  ? const Align(
                                      alignment: Alignment.centerLeft,
                                      child: Text(
                                        'Nothing on the air yet.',
                                        style: TextStyle(fontSize: 12, color: GhColors.muted),
                                      ),
                                    )
                                  : ClipRect(
                                      child: OverflowBox(
                                        alignment: Alignment.bottomLeft,
                                        maxHeight: double.infinity,
                                        child: Column(
                                          mainAxisSize: MainAxisSize.min,
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [for (final l in ui.lines) _line(l)],
                                        ),
                                      ),
                                    ),
                            ),
                          ),
                          const SizedBox(height: 6),
                          SizedBox(
                            height: 40,
                            child: FilledButton.icon(
                              onPressed: () => widget.onPick(p),
                              style: FilledButton.styleFrom(
                                backgroundColor: GhColors.amber,
                                foregroundColor: GhColors.ink,
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                              ),
                              icon: const Icon(Icons.settings_input_antenna, size: 18),
                              label: Text(
                                'TALK: ${p.label}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontWeight: FontWeight.w800),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _line(RadioLine l) {
    return Text.rich(
      TextSpan(
        children: [
          TextSpan(
            text: '${l.who}: ',
            style: TextStyle(fontWeight: FontWeight.w800, color: l.mine ? GhColors.muted : GhColors.green),
          ),
          TextSpan(text: l.detail.isEmpty ? '${l.phrase.label}.' : '${l.phrase.label}. ${l.detail}'),
        ],
      ),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(fontSize: 12, color: l.mine ? GhColors.muted : GhColors.paper),
    );
  }
}

/// The tuning dial: the twelve phrases round the rim, a fixed needle at the top. Drag
/// round it to turn it; it clicks onto each phrase it passes and settles on the nearest
/// when let go. Tapping a phrase turns the dial to it.
class _TuningDial extends StatefulWidget {
  const _TuningDial({required this.size, required this.tuned, required this.spent, required this.onTune});

  final double size;
  final int tuned;
  final Set<Phrase> spent;
  final void Function(int i) onTune;

  @override
  State<_TuningDial> createState() => _TuningDialState();
}

class _TuningDialState extends State<_TuningDial> with SingleTickerProviderStateMixin {
  static const n = 12;
  static const step = 2 * math.pi / n;

  /// How far the dial is turned, clockwise. Phrase i sits at i * step + turn from the top.
  late double _turn = -widget.tuned * step;
  double? _grab;
  double _from = 0, _to = 0;
  late final AnimationController _settle = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 180),
  )..addListener(() => setState(() => _turn = _from + (_to - _from) * Curves.easeOut.transform(_settle.value)));

  int get _atNeedle => ((-_turn / step).round() % n + n) % n;

  Offset get _centre => Offset(widget.size / 2, widget.size / 2);

  /// The angle of [local] round the centre, clockwise from the top.
  double _angleOf(Offset local) {
    final d = local - _centre;
    return math.atan2(d.dx, -d.dy);
  }

  static double _wrap(double a) => math.atan2(math.sin(a), math.cos(a));

  void _turnBy(double by) {
    final was = _atNeedle;
    setState(() => _turn += by);
    if (_atNeedle != was) widget.onTune(_atNeedle);
  }

  void _settleTo(double target) {
    _from = _turn;
    _to = target;
    _settle.forward(from: 0);
  }

  @override
  void dispose() {
    _settle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.size;
    return Semantics(
      label: 'Tuning dial, on ${Phrase.values[_atNeedle].label}. Drag round to turn it.',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onPanStart: (d) {
          _settle.stop();
          _grab = _angleOf(d.localPosition);
        },
        onPanUpdate: (d) {
          final g = _grab;
          if (g == null || (d.localPosition - _centre).distance < 8) return;
          final a = _angleOf(d.localPosition);
          _grab = a;
          _turnBy(_wrap(a - g));
        },
        onPanEnd: (_) {
          _grab = null;
          _settleTo(-(-_turn / step).round() * step);
        },
        onTapUp: (d) {
          final r = (d.localPosition - _centre).distance / (s / 2);
          if (r < 0.42 || r > 1) return;
          // the phrase tapped, and the shortest turn that brings it under the needle
          final i = (((_angleOf(d.localPosition) - _turn) / step).round() % n + n) % n;
          _settleTo(_turn + _wrap(-(i * step + _turn)));
          if (i != _atNeedle) widget.onTune(i);
        },
        child: CustomPaint(
          size: Size(s, s),
          painter: _DialPainter(turn: _turn, spent: widget.spent),
        ),
      ),
    );
  }
}

class _DialPainter extends CustomPainter {
  _DialPainter({required this.turn, required this.spent});

  final double turn;
  final Set<Phrase> spent;

  static const n = 12;
  static const step = 2 * math.pi / n;

  /// Two-line labels: "Hold position" becomes "Hold" over "position".
  static String label(Phrase p) {
    final t = p.label, cut = t.lastIndexOf(' ');
    return cut < 0 ? t : '${t.substring(0, cut)}\n${t.substring(cut + 1)}';
  }

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero), r = size.shortestSide / 2;
    final fill = Paint();
    // bezel and face
    canvas.drawCircle(c, r, fill..color = const Color(0xFF1A1D1F));
    canvas.drawCircle(c, r - 3, fill..color = const Color(0xFF2B2F33));
    final turns = -turn / step, atNeedle = (turns.round() % n + n) % n;
    final settled = (turns - turns.round()).abs() < 0.2;
    final textR = r * 0.71, font = (r / 10.5).clamp(9.0, 12.0);
    final notch = Paint()
      ..strokeWidth = 1.5
      ..color = const Color(0x66F1EFE6);
    for (var i = 0; i < n; i++) {
      final a = i * step + turn;
      // a notch between phrases
      final na = a + step / 2, nd = Offset(math.sin(na), -math.cos(na));
      canvas.drawLine(c + nd * (r - 4), c + nd * (r - 12), notch);
      final p = Phrase.values[i], lit = i == atNeedle && settled, used = spent.contains(p);
      final tp = TextPainter(
        text: TextSpan(
          text: label(p),
          style: TextStyle(
            fontSize: font,
            height: 1.05,
            fontWeight: FontWeight.w800,
            color: lit ? GhColors.amber : (used ? const Color(0x66F1EFE6) : GhColors.paper),
          ),
        ),
        textAlign: TextAlign.center,
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: r * 0.62);
      // along the rim, kept upright on the lower half
      final up = math.cos(a) >= -0.01;
      canvas
        ..save()
        ..translate(c.dx, c.dy)
        ..rotate(up ? a : a + math.pi)
        ..translate(0, up ? -textR : textR);
      tp.paint(canvas, Offset(-tp.width / 2, -tp.height / 2));
      canvas.restore();
    }
    // the knob, with ridges that turn with it
    final kr = r * 0.36;
    canvas.drawCircle(c, kr + 3, fill..color = const Color(0xFF0E100C));
    canvas.drawCircle(c, kr, fill..color = const Color(0xFF3C4146));
    final ridge = Paint()
      ..strokeWidth = 2
      ..color = const Color(0xFF24282B);
    for (var k = 0; k < 24; k++) {
      final a = k * math.pi / 12 + turn, d = Offset(math.sin(a), -math.cos(a));
      canvas.drawLine(c + d * (kr * 0.78), c + d * kr, ridge);
    }
    canvas.drawCircle(c, kr * 0.7, fill..color = const Color(0xFF34393D));
    // the knob's pointer turns with the dial
    final pa = turn + atNeedle * step, pd = Offset(math.sin(pa), -math.cos(pa));
    canvas.drawLine(
      c + pd * (kr * 0.2),
      c + pd * (kr * 0.68),
      Paint()
        ..strokeWidth = 3
        ..strokeCap = StrokeCap.round
        ..color = GhColors.amber,
    );
    // the needle: fixed, at the top
    final needle = Path()
      ..moveTo(c.dx - 8, c.dy - r - 1)
      ..lineTo(c.dx + 8, c.dy - r - 1)
      ..lineTo(c.dx, c.dy - r + 12)
      ..close();
    canvas.drawPath(needle, fill..color = GhColors.amber);
  }

  @override
  bool shouldRepaint(_DialPainter old) => old.turn != turn || old.spent != spent;
}

/// The closed radio: a round button with the walkie-talkie that blinks amber when a
/// message has come in since you last looked.
class _Walkie extends StatefulWidget {
  const _Walkie({required this.r, required this.unread, required this.onTap});

  final double r;
  final bool unread;
  final VoidCallback onTap;

  @override
  State<_Walkie> createState() => _WalkieState();
}

class _WalkieState extends State<_Walkie> with SingleTickerProviderStateMixin {
  late final AnimationController _blink = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 700),
  );

  @override
  void initState() {
    super.initState();
    _sync();
  }

  @override
  void didUpdateWidget(_Walkie old) {
    super.didUpdateWidget(old);
    _sync();
  }

  void _sync() {
    if (widget.unread && !_blink.isAnimating) {
      _blink.repeat(reverse: true);
    } else if (!widget.unread && _blink.isAnimating) {
      _blink
        ..stop()
        ..value = 0;
    }
  }

  @override
  void dispose() {
    _blink.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.r;
    return Semantics(
      button: true,
      label: widget.unread ? 'Radio, new message' : 'Radio',
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: AnimatedBuilder(
          animation: _blink,
          builder: (context, child) {
            final glow = widget.unread ? _blink.value : 0.0;
            return Container(
              width: r * 2,
              height: r * 2,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Color.lerp(const Color(0xB30E100C), const Color(0xCC6B4A12), glow),
                border: Border.all(
                  color: Color.lerp(const Color(0x66F1EFE6), GhColors.amber, glow)!,
                  width: 1.5 + glow,
                ),
                boxShadow: glow > 0
                    ? [BoxShadow(color: GhColors.amber.withValues(alpha: 0.5 * glow), blurRadius: 12 * glow)]
                    : null,
              ),
              child: child,
            );
          },
          child: Center(
            child: Image.asset(_walkieImage, height: r * 1.4, filterQuality: FilterQuality.medium),
          ),
        ),
      ),
    );
  }
}
