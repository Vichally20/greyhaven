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
        'Left thumb: move, or steer and accelerate in a car. Push all the way to sprint.',
        'Right thumb: aim. You fire while aiming. Aiming slows you down but steadies the gun.',
        'In the car: Brake and Get out buttons on the right.',
        'Weapon button, top right: tap to reload, swipe across it to switch between gun, taser and baton.',
        'Shout button, above the left stick: "Police! Drop it!" Sniper rifle: hold the Breath button beside it to steady the scope.',
        'Rounds cracking past rattle you (the view shakes, your aim spreads) and pin criminals down: a down arrow over them means they have ducked and stopped shooting. In the raid your squad moves up on them.',
        'Hits land in the body, legs or arms. A leg wound slows you, an arm wound spoils your aim and reloads: hold Bandage, standing still, to fix them. Armour plates (Loadout) take most of a body hit until they break.',
        'Cover: walk into a desk, counter, car or container to crouch behind it, hidden from the far side. Aim to lean out and shoot (you can be hit); hold Blind to fire over it without looking.',
        'Radio: the walkie-talkie at the bottom centre blinks when a message comes in. Tap it for the last messages and a tuning dial with 12 phrases: turn the dial until the phrase you want is under the needle, then press Talk. Your squad, the officers beside you or dispatch answer, and act on what they can: backup, cover, holding fire, a medic\'s bandage and more.',
        'Controls, in the main menu: drag any button or stick to move it, tap it to change its size.',
      ],
    ),
    (
      'Keyboard & mouse',
      [
        'WASD or arrows: move or drive. Shift: sprint, or hold breath with the sniper rifle.',
        'Mouse: aim. Click or hold to fire; holding steadies your aim.',
        'Space: handbrake. E: get in or out of the car.',
        'Q or 1, 2, 3: switch weapon. R: reload. G: shout. F: fire blind from cover. V (hold): bandage. P: pause.',
        'Raid: F follow, H hold, B breach, K kick, E open or go up, Z go down.',
        'C: open or close the radio; while it is open, 1 to 9, 0, - and = send a phrase.',
      ],
    ),
    (
      'Tips',
      [
        'Your gun is lethal: shoot someone and they die. The taser and baton take people alive.',
        'Criminals surrender when they are outnumbered, surrounded or hurt. A yellow ? means one is wavering. A red bar means they are out for blood and will fight to the end.',
        'Robbers shoot back. Rifles reach further and fire longer bursts. Keep moving and use cover.',
        'Shout "Police! Drop it!" to give armed criminals in earshot a chance to give up before you fire. Ones who have not noticed you, or who are already wavering, give up more often; red-bar fighters never do. Whoever refuses turns to fight.',
        'Once someone has their hands up, cuff them by walking into them. Shooting someone who has surrendered is unauthorized force: it is logged on the end screen.',
        'Tased robbers can be cuffed by walking into them.',
        'An X flashes where your shots land: white for a hit, red for a kill, blue for a stun. A red arc around you points at whoever is shooting at you.',
        'Long bursts kick the gun off target in a set pattern for each gun: pull the aim back against it, or fire short bursts. The faint lines on the aim line show how wide your shots will spread.',
        'Aiming the sniper rifle pulls the camera out so you see further, but the sight sways. Holding your breath steadies it for about 3 seconds; run out and you are winded for a moment.',
        'Guns carry a magazine and three spares; an empty gun reloads when you pull the trigger. Restock at a police car boot, by getting back in your car, or from a SWAT teammate (stand by them). The taser and baton never run out.',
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
