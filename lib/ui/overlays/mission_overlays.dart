import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../../app/session.dart';
import '../../app/theme.dart';
import '../widgets/menu_kit.dart';
import '../../sim/combat/weapons.dart';
import '../../sim/missions/crew_sim.dart';

/// Top-right buttons during a mission: weapon switch, sound, pause (same row as the web game).
class HudButtons extends StatelessWidget {
  const HudButtons({super.key, required this.session, required this.onWeapon, required this.onPause, this.onBulletin});

  final Session session;
  final VoidCallback onWeapon;
  final VoidCallback onPause;

  /// The subway's wanted-bulletin button, left of the weapon; null elsewhere.
  final VoidCallback? onBulletin;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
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
              ValueListenableBuilder<Weapon>(
                valueListenable: session.held,
                builder: (context, w, _) => _HudButton(
                  onTap: onWeapon,
                  tooltip: 'Switch weapon, current: ${_weaponName(w).toLowerCase()}',
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SvgPicture.asset('assets/weapons/${w == Weapon.gun ? session.firearm.value.name : w.name}.svg', height: 22, width: 58),
                      const SizedBox(width: 8),
                      Text(_weaponName(w), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 8),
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
  }

  String _weaponName(Weapon w) => w == Weapon.gun ? session.firearm.value.label : w.label;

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
