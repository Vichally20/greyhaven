import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../app/session.dart';
import '../../app/theme.dart';
import '../widgets/menu_kit.dart';
import 'howto_panel.dart';
import 'loadout_panel.dart';
import 'scene_select.dart';

/// The main menu, over the self-driving chase: the brand and nav on the left, and the
/// selected panel (Select scene, Loadout, How to play) on the right. Port of the web game's
/// `#mainMenu`, without story mode (not in version 1).
class MainMenu extends StatelessWidget {
  const MainMenu({super.key, required this.session, required this.thumbs, required this.onStart});

  final Session session;
  final ValueListenable<Map<String, ui.Image>> thumbs;

  /// Starts a mission by id ('standoff' ... 'docks').
  final ValueChanged<String> onStart;

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final short = isShort(context);
    final leftW = (size.width * 0.3).clamp(250.0, 360.0);
    final vPad = (size.height * 0.04).clamp(16.0, 40.0), hPad = (size.width * 0.026).clamp(18.0, 36.0);
    final gap = (size.height * 0.016).clamp(6.0, 14.0);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // left: brand and nav
        Container(
          width: leftW,
          decoration: const BoxDecoration(
            color: Color(0xE60C0E0A),
            border: Border(right: BorderSide(color: MenuColors.line)),
          ),
          child: SafeArea(
            right: false,
            child: SingleChildScrollView(
              padding: EdgeInsets.symmetric(vertical: vPad, horizontal: hPad),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    'GRAYHAVEN PD',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, letterSpacing: 2.4, color: GhColors.green),
                  ),
                  SizedBox(height: gap),
                  Semantics(
                    header: true,
                    child: Text(
                      'HEIST ON\nROUTE 9',
                      style: headline((size.height * 0.08).clamp(38.0, 72.0), spacing: 0.01).copyWith(height: 0.92),
                    ),
                  ),
                  if (!short) ...[
                    SizedBox(height: gap),
                    const Text('Six scenes, one crew. Bring them in.', style: TextStyle(fontSize: 15, color: MenuColors.soft)),
                  ],
                  SizedBox(height: gap + (short ? 0 : 4)),
                  _Nav(session: session, onCampaign: () => onStart(Session.missions.first)),
                ],
              ),
            ),
          ),
        ),
        // right: the selected panel, over the chase
        Expanded(
          child: SafeArea(
            left: false,
            child: Padding(
              padding: EdgeInsets.symmetric(
                vertical: (size.height * 0.03).clamp(12.0, 36.0),
                horizontal: (size.width * 0.025).clamp(12.0, 40.0),
              ),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 980),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: MenuColors.panel,
                      border: Border.all(color: MenuColors.line),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: SingleChildScrollView(
                        padding: EdgeInsets.all((size.height * 0.026).clamp(12.0, 24.0)),
                        child: ValueListenableBuilder<MenuPanel>(
                          valueListenable: session.menuPanel,
                          builder: (context, panel, _) => switch (panel) {
                            MenuPanel.scenes => SceneSelect(session: session, thumbs: thumbs, onStart: onStart),
                            MenuPanel.loadout => LoadoutPanel(session: session),
                            MenuPanel.howto => const HowtoPanel(),
                          },
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _Nav extends StatelessWidget {
  const _Nav({required this.session, required this.onCampaign});

  final Session session;
  final VoidCallback onCampaign;

  @override
  Widget build(BuildContext context) {
    final gap = (MediaQuery.sizeOf(context).height * 0.012).clamp(6.0, 10.0);
    return ValueListenableBuilder<MenuPanel>(
      valueListenable: session.menuPanel,
      builder: (context, panel, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _NavButton('Play campaign', primary: true, onTap: onCampaign),
          for (final (p, label) in const [(MenuPanel.scenes, 'Select scene'), (MenuPanel.loadout, 'Loadout')]) ...[
            SizedBox(height: gap),
            _NavButton(label, pressed: panel == p, onTap: () => session.menuPanel.value = p),
          ],
          SizedBox(height: gap),
          Row(
            children: [
              Expanded(
                child: _NavButton('How to play',
                    compact: true, pressed: panel == MenuPanel.howto, onTap: () => session.menuPanel.value = MenuPanel.howto),
              ),
              SizedBox(width: gap),
              // full screen, so the controls sit where they will in a mission
              Expanded(child: _NavButton('Controls', compact: true, onTap: () => session.screen.value = Screen.controls)),
            ],
          ),
          SizedBox(height: gap),
          Row(
            children: [
              Expanded(
                child: ValueListenableBuilder<bool>(
                  valueListenable: session.muted,
                  builder: (context, muted, _) => _NavButton(muted ? 'Sound: off' : 'Sound: on', compact: true, onTap: session.toggleMute),
                ),
              ),
              SizedBox(width: gap),
              Expanded(
                child: ValueListenableBuilder<bool>(
                  valueListenable: session.vibrate,
                  builder: (context, on, _) => _NavButton(on ? 'Vibrate: on' : 'Vibrate: off', compact: true, onTap: session.toggleVibrate),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _NavButton extends StatelessWidget {
  const _NavButton(this.label, {required this.onTap, this.primary = false, this.pressed, this.compact = false});

  final String label;
  final VoidCallback onTap;
  final bool primary;

  /// Half-width, side by side: less padding, and the label shrinks to fit.
  final bool compact;

  /// For panel buttons: whether this panel is showing.
  final bool? pressed;

  @override
  Widget build(BuildContext context) {
    final on = pressed ?? false;
    final bg = primary
        ? GhColors.green
        : on
            ? const Color(0x295FD39A)
            : const Color(0x0FF1EFE6);
    final border = primary || on ? GhColors.green : const Color(0x24F1EFE6);
    return Semantics(
      toggled: pressed,
      child: Material(
        color: bg,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8), side: BorderSide(color: border)),
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: onTap,
          child: Container(
            constraints: const BoxConstraints(minHeight: 44),
            padding: EdgeInsets.symmetric(horizontal: compact ? 12 : 16),
            alignment: Alignment.centerLeft,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                label,
                style: TextStyle(
                  fontSize: primary ? 17 : 16,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.3,
                  color: primary ? const Color(0xFF0D1A12) : GhColors.paper,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

