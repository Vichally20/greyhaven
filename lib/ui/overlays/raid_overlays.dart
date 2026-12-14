import 'package:flutter/material.dart';

import '../../app/theme.dart';
import '../../game/grayhaven_game.dart';
import '../../sim/missions/raid.dart';

/// The raid's buttons: squad orders at the bottom centre, and the door or stairs actions
/// on the right when you stand by one. Port of the web game's `#raidSquad` and `#raidCtx`.
class RaidOverlays extends StatelessWidget {
  const RaidOverlays({super.key, required this.ui, required this.onAction});

  final RaidUi ui;
  final void Function(String what) onAction;

  @override
  Widget build(BuildContext context) {
    final short = MediaQuery.sizeOf(context).height <= 480;
    final actions = <Widget>[
      if (ui.panel == RaidPanel.door) ...[
        _CtxButton('Breach (flash)', () => onAction('breach'), style: _Style.warn, short: short),
        _CtxButton('Kick', () => onAction('kick'), short: short),
        _CtxButton('Open', () => onAction('open'), style: _Style.ghost, short: short),
      ] else if (ui.panel == RaidPanel.stairs) ...[
        if (ui.cur < ui.floors - 1) _CtxButton('Up to ${ui.cur + 2}F', () => onAction('up'), short: short),
        if (ui.cur > 0) _CtxButton('Down to ${ui.cur}F', () => onAction('down'), style: _Style.ghost, short: short),
      ],
    ];
    final gap = SizedBox(width: short ? 8 : 0, height: short ? 0 : 8);
    return SafeArea(
      child: Stack(
        children: [
          Align(
            alignment: Alignment.bottomCenter,
            child: Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _SquadButton('Follow (F)', () => onAction('follow')),
                  // room in the middle for the radio's walkie-talkie
                  const SizedBox(width: 68),
                  _SquadButton('Hold (H)', () => onAction('hold')),
                ],
              ),
            ),
          ),
          if (actions.isNotEmpty)
            Positioned(
              right: 24,
              bottom: short ? 165 : 190,
              child: Semantics(
                container: true,
                label: 'Door and stairs actions',
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minWidth: 150),
                  child: Flex(
                    direction: short ? Axis.horizontal : Axis.vertical,
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: short ? CrossAxisAlignment.center : CrossAxisAlignment.stretch,
                    children: [
                      for (var i = 0; i < actions.length; i++) ...[if (i > 0) gap, actions[i]],
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _SquadButton extends StatelessWidget {
  const _SquadButton(this.label, this.onTap);

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: const Color(0xD10E100C),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(6),
        side: const BorderSide(color: Color(0x38F1EFE6)),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(6),
        highlightColor: const Color(0xFF2C3027),
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Center(
              widthFactor: 1,
              heightFactor: 1,
              child: Text(label, style: const TextStyle(color: GhColors.paper, fontWeight: FontWeight.w700, fontSize: 14, letterSpacing: 0.4)),
            ),
          ),
        ),
      ),
    );
  }
}

enum _Style { plain, warn, ghost }

class _CtxButton extends StatelessWidget {
  const _CtxButton(this.label, this.onTap, {this.style = _Style.plain, required this.short});

  final String label;
  final VoidCallback onTap;
  final _Style style;
  final bool short;

  @override
  Widget build(BuildContext context) {
    final ghost = style == _Style.ghost;
    final bg = switch (style) {
      _Style.plain => GhColors.paper,
      _Style.warn => GhColors.amber,
      _Style.ghost => const Color(0xD10E100C),
    };
    final h = short ? 44.0 : 50.0;
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(h / 2),
        boxShadow: const [BoxShadow(color: Color(0x66000000), blurRadius: 14, offset: Offset(0, 4))],
      ),
      child: Material(
        color: bg,
        shape: StadiumBorder(side: ghost ? const BorderSide(color: Color(0x4DF1EFE6)) : BorderSide.none),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onTap,
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: h),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Center(
                widthFactor: 1,
                heightFactor: 1,
                child: Text(
                  label,
                  style: TextStyle(color: ghost ? GhColors.paper : GhColors.ink, fontWeight: FontWeight.w700, fontSize: short ? 15 : 16),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
