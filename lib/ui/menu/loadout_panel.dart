import 'package:flutter/material.dart';

import '../../app/session.dart';
import '../../app/theme.dart';
import '../../sim/combat/weapons.dart';
import '../../sim/combat/wounds.dart';
import '../widgets/menu_kit.dart';

/// Pick the firearm you carry, what you start holding and your armour; the taser and baton
/// are always carried. Port of the web game's `#pLoadout` and `buildLoadoutCards`.
class LoadoutPanel extends StatelessWidget {
  const LoadoutPanel({super.key, required this.session});

  final Session session;

  @override
  Widget build(BuildContext context) {
    final short = isShort(context);
    return ListenableBuilder(
      listenable: Listenable.merge([session.firearm, session.weapon, session.armour]),
      builder: (context, _) {
        final gun = session.firearm.value;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(header: true, child: Text('LOADOUT', style: headline(short ? 22 : 26))),
            SizedBox(height: short ? 8 : 10),
            const Text(
              'Pick the firearm you carry. The taser and baton always come with you; switch in a scene with the weapon button or Q.',
              style: TextStyle(fontSize: 14, height: 1.4, color: MenuColors.soft),
            ),
            const SizedBox(height: 12),
            _Section(
              title: 'Firearm',
              trailing: Seg<Weapon>(
                label: 'Start holding',
                values: const [Weapon.gun, Weapon.taser, Weapon.baton],
                selected: session.weapon.value,
                name: (w) => w == Weapon.gun ? 'Firearm' : w.label,
                onPick: (w) => session.weapon.value = w,
              ),
            ),
            _Grid(
              minWidth: 170,
              children: [
                for (final f in Firearm.values)
                  _WeaponCard(
                    art: f.name,
                    name: f.label,
                    blurb: f.blurb,
                    labels: const ['Damage', 'Fire rate', 'Accuracy', 'Range'],
                    bars: f.bars,
                    selected: f == gun,
                    short: short,
                    button: GhButton(
                      f == gun ? 'Equipped' : 'Equip',
                      onPressed: f == gun ? null : () => session.setFirearm(f),
                      minHeight: 44,
                      padding: 14,
                      fontSize: 15,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            _Section(
              title: 'Armour',
              trailing: Seg<Armour>(
                label: 'Armour',
                values: Armour.values,
                selected: session.armour.value,
                name: (a) => a.label,
                onPick: session.setArmour,
              ),
            ),
            Text(
              '${session.armour.value.blurb} You also carry ${Wounds.bandages} bandages: hold BANDAGE (or V) for '
              '${Wounds.bandageTime.round()} seconds, standing still, to clear a leg or arm wound and get some health back.',
              style: const TextStyle(fontSize: 14, height: 1.4, color: MenuColors.soft),
            ),
            const SizedBox(height: 16),
            const _Section(title: 'Always carried'),
            _Grid(
              minWidth: 240,
              children: [
                _WeaponCard(
                  art: 'taser',
                  name: 'Taser',
                  blurb: 'Stuns for 3 seconds from up to 16 m. Walk into a stunned suspect to cuff them. Never lethal, and silent.',
                  labels: const ['Range', 'Takedown', 'Quiet'],
                  bars: const [2, 4, 4],
                  short: short,
                ),
                _WeaponCard(
                  art: 'baton',
                  name: 'Baton',
                  blurb: 'Close range swings. Two hits and they give up. Never lethal, and silent.',
                  labels: const ['Range', 'Takedown', 'Quiet'],
                  bars: const [1, 3, 5],
                  short: short,
                ),
              ],
            ),
          ],
        );
      },
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({required this.title, this.trailing});

  final String title;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 4, bottom: 8),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 10,
        runSpacing: 8,
        children: [
          Text(title.toUpperCase(), style: headline(18, color: MenuColors.soft, spacing: 0.05)),
          ?trailing,
        ],
      ),
    );
  }
}

/// Cards in rows of equal height, as many per row as fit at [minWidth].
class _Grid extends StatelessWidget {
  const _Grid({required this.minWidth, required this.children});

  final double minWidth;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        final cols = ((box.maxWidth + 12) / (minWidth + 12)).floor().clamp(1, children.length);
        return Column(
          children: [
            for (var r = 0; r < children.length; r += cols) ...[
              if (r > 0) const SizedBox(height: 12),
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (var c = 0; c < cols; c++) ...[
                      if (c > 0) const SizedBox(width: 12),
                      Expanded(child: r + c < children.length ? children[r + c] : const SizedBox.shrink()),
                    ],
                  ],
                ),
              ),
            ],
          ],
        );
      },
    );
  }
}

class _WeaponCard extends StatelessWidget {
  const _WeaponCard({
    required this.art,
    required this.name,
    required this.blurb,
    required this.labels,
    required this.bars,
    required this.short,
    this.selected = false,
    this.button,
  });

  final String art, name, blurb;
  final List<String> labels;
  final List<int> bars;
  final bool short, selected;
  final Widget? button;

  @override
  Widget build(BuildContext context) {
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: MenuColors.card,
        border: Border.all(color: selected ? GhColors.green : MenuColors.line, width: selected ? 2 : 1),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            height: short ? 64 : 92,
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
            decoration: const BoxDecoration(
              gradient: RadialGradient(center: Alignment(0, -0.2), radius: 1.1, colors: [Color(0xFF3A3F36), Color(0xFF1A1C17)], stops: [0, 0.75]),
              border: Border(bottom: BorderSide(color: MenuColors.line)),
            ),
            child: WeaponArt(art, height: short ? 56 : 84),
          ),
          Expanded(
            child: Padding(
              padding: short ? const EdgeInsets.fromLTRB(10, 8, 10, 10) : const EdgeInsets.fromLTRB(12, 10, 12, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(name.toUpperCase(), style: headline(18, spacing: 0)),
                  if (!short) ...[
                    const SizedBox(height: 6),
                    Text(blurb, style: const TextStyle(fontSize: 13, height: 1.35, color: MenuColors.soft)),
                  ],
                  const SizedBox(height: 4),
                  StatBars(labels: labels, values: bars),
                  if (button != null) ...[const Spacer(), const SizedBox(height: 6), button!],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
