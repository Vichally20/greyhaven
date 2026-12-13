import 'package:flutter/material.dart';

import '../../app/theme.dart';
import '../widgets/menu_kit.dart';

/// Controls and tips, in three columns. Port of the web game's `#pHowto`, with a line for the
/// docks.
class HowtoPanel extends StatelessWidget {
  const HowtoPanel({super.key});

  static const _cols = [
    (
      'Phone',
      [
        'Left thumb: move, or steer and accelerate in a car.',
        'Right thumb: aim. You fire while aiming.',
        'In the car: Brake and Get out buttons on the right.',
        'Weapon button, top right: gun, taser or baton.',
      ],
    ),
    (
      'Keyboard & mouse',
      [
        'WASD or arrows: move or drive.',
        'Mouse: aim. Click or hold to fire.',
        'Space: handbrake. E: get in or out of the car.',
        'Q or 1, 2, 3: switch weapon. P: pause.',
        'Raid: F follow, H hold, B breach, K kick, E open or go up, Z go down.',
      ],
    ),
    (
      'Tips',
      [
        'Your gun is lethal: shoot someone and they die. The taser and baton take people alive.',
        'Criminals surrender when they are outnumbered, surrounded or hurt. A yellow ? means one is wavering. A red bar means they are out for blood and will fight to the end.',
        'Robbers shoot back. Rifles reach further and fire longer bursts. Keep moving and use cover.',
        'Tased robbers can be cuffed by walking into them.',
        "In the bank, robbers who haven't seen you can be arrested silently from behind.",
        'Gunfire in the bank sets off the alarm.',
        'In the subway, walk up to people and tap Talk (or press T). Compare their ID with the wanted bulletin (B).',
        'In the raid, stand by a closed door and tap Breach: your team stacks up, throws a flashbang and clears the room. Stand next to a downed teammate to revive them.',
        'On the docks, Kovač runs for his launch once things go wrong. Cut him off before he reaches it.',
      ],
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final short = isShort(context);
    final text = TextStyle(fontSize: short ? 13 : 14, height: 1.5, color: MenuColors.soft);
    Widget col((String, List<String>) c) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(c.$1.toUpperCase(), style: headline(18, color: GhColors.green, spacing: 0)),
            const SizedBox(height: 6),
            for (final line in c.$2)
              Padding(
                padding: const EdgeInsets.only(bottom: 2),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('•  ', style: text),
                    Expanded(child: Text(line, style: text)),
                  ],
                ),
              ),
          ],
        );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(header: true, child: Text('HOW TO PLAY', style: headline(short ? 22 : 26))),
        SizedBox(height: short ? 8 : 10),
        LayoutBuilder(
          builder: (context, box) => box.maxWidth < 560
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final c in _cols) ...[col(c), const SizedBox(height: 14)],
                  ],
                )
              : Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (var i = 0; i < _cols.length; i++) ...[
                      if (i > 0) const SizedBox(width: 14),
                      Expanded(child: col(_cols[i])),
                    ],
                  ],
                ),
        ),
      ],
    );
  }
}
