import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../../app/session.dart';
import '../../game/input/control_layout.dart';
import '../../app/theme.dart';
import '../widgets/menu_kit.dart';
import '../../sim/combat/weapons.dart';
import '../../sim/missions/crew_sim.dart';

/// Top-right buttons during a mission: weapon, sound, pause (same row as the web game).
/// Tapping the weapon button reloads the gun; swiping across it switches weapons.
class HudButtons extends StatelessWidget {
  const HudButtons({
    super.key,
    required this.session,
    required this.onSwitch,
    required this.onReload,
    required this.onPause,
    this.onBulletin,
  });

  final Session session;

  /// Switch to this weapon (a swipe on the weapon button).
  final void Function(Weapon w) onSwitch;

  /// Reload the gun (a tap on the weapon button while holding it).
  final VoidCallback onReload;
  final VoidCallback onPause;

  /// The subway's wanted-bulletin button, left of the weapon; null elsewhere.
  final VoidCallback? onBulletin;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ControlLayout>(
      valueListenable: session.controls,
      builder: (context, layout, _) {
        final moved = layout.moved(ControlId.weapon);
        final corner = SafeArea(
          child: Align(
            alignment: Alignment.topRight,
            child: Padding(
              padding: const EdgeInsets.all(10),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (onBulletin != null) ...[
                    _HudButton(
                      onTap: onBulletin!,
                      tooltip: 'Open the wanted bulletin',
                      child: const Text('Bulletin', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
                    ),
                    const SizedBox(width: 8),
                  ],
                  if (!moved) ...[_weapon(), const SizedBox(width: 8)],
                  ValueListenableBuilder<bool>(
                    valueListenable: session.muted,
                    builder: (context, muted, _) => _HudButton(
                      onTap: session.toggleMute,
                      tooltip: muted ? 'Turn sound on' : 'Mute sound',
                      child: Icon(muted ? Icons.volume_off : Icons.volume_up, size: 22),
                    ),
                  ),
                  const SizedBox(width: 8),
                  _HudButton(onTap: onPause, tooltip: 'Pause', child: const Icon(Icons.pause, size: 22)),
                ],
              ),
            ),
          ),
        );
        if (!moved) return corner;
        // moved or resized on the Controls screen: centred where the player put it
        return LayoutBuilder(builder: (context, box) {
          final c = layout.center(ControlId.weapon, box.maxWidth, box.maxHeight);
          return Stack(children: [
            corner,
            Positioned(
              left: c.x,
              top: c.y,
              child: FractionalTranslation(
                translation: const Offset(-0.5, -0.5),
                child: Transform.scale(scale: layout.scale(ControlId.weapon), child: _weapon()),
              ),
            ),
          ]);
        });
      },
    );
  }

  /// The weapon button with its art, name and rounds.
  Widget _weapon() {
    return ValueListenableBuilder<Weapon>(
        valueListenable: session.held,
        builder: (context, w, _) => ValueListenableBuilder<AmmoCount?>(
          valueListenable: session.ammo,
          builder: (context, ammo, _) {
            final gun = w == Weapon.gun && ammo != null;
            return Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _WeaponButton(
                  // tap: reload the gun (the taser and baton have nothing to
                  // reload, so a tap moves on to the next weapon); swipe: switch
                  onTap: gun ? onReload : () => onSwitch(w.next),
                  onSwipe: (forward) => onSwitch(forward ? w.next : w.previous),
                  tooltip: gun
                      ? '${_weaponName(w)}. Tap to reload, swipe to switch weapon'
                      : '${_weaponName(w)}. Tap or swipe to switch weapon',
                  // a fixed width, so the button does not jump about when the label
                  // changes (reloading, or a switch to the shorter taser and baton)
                  // and a swipe always starts on it
                  child: SizedBox(
                    width: _WeaponButton.contentWidth,
                    child: Row(
                      children: [
                        SvgPicture.asset('assets/weapons/${w == Weapon.gun ? session.firearm.value.name : w.name}.svg', height: 22, width: 58),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(_weaponName(w),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
                              if (gun) _AmmoLine(ammo: ammo),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      );
  }

  String _weaponName(Weapon w) => w == Weapon.gun ? session.firearm.value.label : w.label;

}

/// "18 / 30 · 60 spare" under the gun's name: amber when the magazine is a quarter full
/// or less, red when it is empty.
class _AmmoLine extends StatelessWidget {
  const _AmmoLine({required this.ammo});

  final AmmoCount ammo;

  @override
  Widget build(BuildContext context) {
    final low = ammo.mag * 4 <= ammo.size;
    final color = ammo.mag == 0
        ? GhColors.red
        : low
            ? GhColors.amber
            : const Color(0xCCF1EFE6);
    if (ammo.reloading) {
      return const Text('Reloading…', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: GhColors.amber));
    }
    return Text.rich(
      TextSpan(children: [
        TextSpan(text: '${ammo.mag}', style: TextStyle(color: color, fontWeight: FontWeight.w800)),
        TextSpan(text: ' / ${ammo.size} · ${ammo.spare} spare'),
      ]),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: const TextStyle(fontSize: 12, color: Color(0x99F1EFE6), fontFeatures: [FontFeature.tabularFigures()]),
    );
  }
}

/// The weapon button: a tap and a swipe do different things. A swipe right or down
/// moves to the next weapon, left or up to the one before. A drag shorter than [swipe]
/// px does nothing, so a wobbly tap never switches by accident.
class _WeaponButton extends StatefulWidget {
  const _WeaponButton({required this.onTap, required this.onSwipe, required this.tooltip, required this.child});

  static const double swipe = 18;

  /// Width of the art and label inside the button: fits "30 / 30 · 90 spare".
  static const double contentWidth = 176;

  final VoidCallback onTap;
  final void Function(bool forward) onSwipe;
  final String tooltip;
  final Widget child;

  @override
  State<_WeaponButton> createState() => _WeaponButtonState();
}

class _WeaponButtonState extends State<_WeaponButton> {
  Offset _drag = Offset.zero;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onPanStart: (_) => _drag = Offset.zero,
      onPanUpdate: (d) => _drag += d.delta,
      onPanEnd: (_) {
        final dx = _drag.dx, dy = _drag.dy;
        if (dx.abs() < _WeaponButton.swipe && dy.abs() < _WeaponButton.swipe) return;
        widget.onSwipe(dx.abs() >= dy.abs() ? dx > 0 : dy > 0);
      },
      child: _HudButton(onTap: widget.onTap, tooltip: widget.tooltip, child: widget.child),
    );
  }
}

class _HudButton extends StatelessWidget {
  const _HudButton({required this.onTap, required this.tooltip, required this.child});

  final VoidCallback onTap;
  final String tooltip;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: const Color(0xD90E100C),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(8),
          side: const BorderSide(color: Color(0x33F1EFE6)),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: onTap,
          child: ConstrainedBox(
            // 48 px: comfortable for a thumb mid-fight
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Center(widthFactor: 1, heightFactor: 1, child: child),
            ),
          ),
        ),
      ),
    );
  }
}

/// A centred panel over the dimmed game: eyebrow, headline, content, buttons. Port of the web
/// game's `.overlay` / `.panel`.
class _Panel extends StatelessWidget {
  const _Panel({required this.eyebrow, required this.title, this.children = const [], required this.actions});

  final String eyebrow, title;
  final List<Widget> children;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final short = isShort(context);
    return ColoredBox(
      color: const Color(0xD60A0C09),
      child: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Container(
              constraints: const BoxConstraints(maxWidth: 620),
              padding: short ? const EdgeInsets.symmetric(horizontal: 22, vertical: 16) : const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
              decoration: BoxDecoration(
                color: const Color(0xFF171A14),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: MenuColors.line),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    eyebrow,
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 11, letterSpacing: 2, fontWeight: FontWeight.w600, color: GhColors.muted),
                  ),
                  const SizedBox(height: 6),
                  Semantics(
                    header: true,
                    child: Text(title.toUpperCase(), textAlign: TextAlign.center, style: headline(short ? 30 : 40)),
                  ),
                  const SizedBox(height: 8),
                  ...children,
                  const SizedBox(height: 10),
                  Wrap(alignment: WrapAlignment.center, spacing: 10, runSpacing: 10, children: actions),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Paused: Resume, or back to the main menu.
class PausePanel extends StatelessWidget {
  const PausePanel({super.key, required this.onResume, required this.onQuit});

  final VoidCallback onResume, onQuit;

  @override
  Widget build(BuildContext context) {
    return _Panel(
      eyebrow: 'PAUSED',
      title: 'Hold position',
      actions: [
        GhButton('Resume', onPressed: onResume, autofocus: true),
        GhButton('Main menu', onPressed: onQuit, style: GhButtonStyle.ghost),
      ],
    );
  }
}

/// The end screen: the mission's eyebrow and title, its stats as tiles, then replay, the
/// campaign's next mission, or the menu. Same wording as the web game's `showEnd`.
class EndPanel extends StatelessWidget {
  const EndPanel({super.key, required this.stats, required this.mission, required this.onRestart, required this.onNext, required this.onQuit});

  final MissionStats? stats;
  final String mission;
  final VoidCallback onRestart, onNext, onQuit;

  @override
  Widget build(BuildContext context) {
    final s = stats;
    final win = s?.win ?? false;
    return _Panel(
      eyebrow: s?.eyebrow ?? 'MISSION OVER',
      title: s?.title ?? '',
      actions: [
        GhButton(Session.replayLabel(mission), onPressed: onRestart, autofocus: !win),
        GhButton(Session.nextLabel(mission), onPressed: onNext, style: GhButtonStyle.next, autofocus: win),
        GhButton('Main menu', onPressed: onQuit, style: GhButtonStyle.ghost),
      ],
      children: [
        if (s != null)
          Padding(
            padding: const EdgeInsets.only(top: 4, bottom: 8),
            child: Wrap(
              alignment: WrapAlignment.center,
              spacing: 10,
              runSpacing: 10,
              children: [
                for (final (k, v) in s.rows)
                  Container(
                    constraints: const BoxConstraints(minWidth: 90),
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                    decoration: BoxDecoration(
                      color: const Color(0xFF1F231B),
                      border: Border.all(color: MenuColors.line),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(k.toUpperCase(), style: const TextStyle(fontSize: 11, letterSpacing: 1.3, color: GhColors.muted)),
                        Text(v, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
                      ],
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}
