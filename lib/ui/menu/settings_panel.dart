import 'package:flutter/material.dart';

import '../../app/session.dart';
import '../widgets/menu_kit.dart';

/// Sound, vibration and screen shake, each on or off; saved as soon as it changes.
class SettingsPanel extends StatelessWidget {
  const SettingsPanel({super.key, required this.session});

  final Session session;

  @override
  Widget build(BuildContext context) {
    final short = isShort(context);
    return ListenableBuilder(
      listenable: Listenable.merge([session.muted, session.vibrate, session.shake]),
      builder: (context, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(header: true, child: Text('SETTINGS', style: headline(short ? 22 : 26))),
          SizedBox(height: short ? 10 : 14),
          _Row(
            name: 'Sound',
            blurb: 'Gunfire, sirens, radio and the rest. Also the speaker button during a scene.',
            on: !session.muted.value,
            onPick: (on) {
              if (on == session.muted.value) session.toggleMute();
            },
          ),
          _Row(
            name: 'Vibrate',
            blurb: 'Buzz the phone when you are hit or go down.',
            on: session.vibrate.value,
            onPick: (on) {
              if (on != session.vibrate.value) session.toggleVibrate();
            },
          ),
          _Row(
            name: 'Screen shake',
            blurb: 'Shake the view when your car crashes and when rounds crack past you.',
            on: session.shake.value,
            onPick: (on) {
              if (on != session.shake.value) session.toggleShake();
            },
          ),
        ],
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({required this.name, required this.blurb, required this.on, required this.onPick});

  final String name, blurb;
  final bool on;
  final ValueChanged<bool> onPick;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
      decoration: BoxDecoration(
        color: MenuColors.card,
        border: Border.all(color: MenuColors.line),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(name.toUpperCase(), style: headline(18, spacing: 0)),
                const SizedBox(height: 3),
                Text(blurb, style: const TextStyle(fontSize: 13, height: 1.35, color: MenuColors.soft)),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Seg<bool>(label: name, values: const [true, false], selected: on, name: (v) => v ? 'On' : 'Off', onPick: onPick),
        ],
      ),
    );
  }
}
