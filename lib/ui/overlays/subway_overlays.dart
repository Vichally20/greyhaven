import 'package:flutter/material.dart';

import '../../app/theme.dart';
import '../../sim/missions/subway.dart';
import '../../game/grayhaven_game.dart' show SubwayUi;
import 'face_painter.dart';

/// The subway's Flutter overlays over the game: the Talk button, the talk dialog, the ID
/// card beside the wanted bulletin, and the bulletin itself. Port of the web game's
/// `#btnTalk`, `#dialog`, `#idOverlay` and `#bulletinOverlay`. Every button calls the sim,
/// then [onChanged] so the overlays update at once.
class SubwayOverlays extends StatelessWidget {
  const SubwayOverlays({super.key, required this.sim, required this.ui, required this.onChanged});

  final SubwaySim sim;
  final SubwayUi ui;
  final VoidCallback onChanged;

  void _do(void Function() f) {
    f();
    onChanged();
  }

  @override
  Widget build(BuildContext context) {
    final small = MediaQuery.sizeOf(context).height <= 480;
    final talk = ui.talkTo;
    final id = ui.idFor;
    return Stack(
      fit: StackFit.expand,
      children: [
        if (ui.near != null && talk == null && !ui.over && !ui.bulletin && id == null)
          Positioned(
            right: 24 + MediaQuery.paddingOf(context).right,
            bottom: small ? 170 : 190,
            child: _TalkButton(onTap: () => _do(() => sim.openTalk(sim.near))),
          ),
        if (talk != null && id == null && !ui.over)
          Positioned(
            left: 0,
            right: 0,
            bottom: 14,
            child: Center(
              child: _TalkDialog(
                who: ui.talkNamed ? talk.ident.name : 'Commuter',
                onSay: (k) => _do(() => sim.sayChoice(k)),
                onBack: () => _do(sim.closeTalk),
              ),
            ),
          ),
        if (id != null)
          _Scrim(
            child: _IdCard(
              person: id,
              subject: sim.subject,
              wantedFace: sim.kane.face,
              small: small,
              onArrest: () => _do(() => sim.idDecision(true)),
              onRelease: () => _do(() => sim.idDecision(false)),
            ),
          ),
        if (ui.bulletin)
          _Scrim(
            child: _Bulletin(
              subject: sim.subject,
              wantedFace: sim.kane.face,
              start: ui.bulletinStart,
              small: small,
              onGo: () => _do(sim.hideBulletin),
            ),
          ),
      ],
    );
  }
}

const _line = Color(0xFF2C3027);
const _side = Color(0xFF171A14);

/// Paper-coloured pill with a speech icon.
class _TalkButton extends StatelessWidget {
  const _TalkButton({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: 'Talk to this person',
      child: Material(
        color: GhColors.paper,
        elevation: 6,
        shadowColor: Colors.black,
        shape: const StadiumBorder(),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onTap,
          child: const SizedBox(
            height: 56,
            child: Padding(
              padding: EdgeInsets.fromLTRB(16, 0, 20, 0),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.chat_bubble_outline, size: 22, color: GhColors.ink),
                  SizedBox(width: 8),
                  Text('Talk', style: TextStyle(color: GhColors.ink, fontSize: 17, fontWeight: FontWeight.w700)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Who you are talking to and the three things to say, numbered 1 to 3 for the keyboard.
class _TalkDialog extends StatelessWidget {
  const _TalkDialog({required this.who, required this.onSay, required this.onBack});

  final String who;
  final void Function(String kind) onSay;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    Widget choice(int n, String text, String kind) => FilledButton(
          style: _solid,
          onPressed: () => onSay(kind),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                margin: const EdgeInsets.only(right: 6),
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(color: const Color(0x2E000000), borderRadius: BorderRadius.circular(4)),
                child: Text('$n', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
              ),
              Text(text),
            ],
          ),
        );
    return Container(
      constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width - 24),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xF00E100C),
        border: Border.all(color: _line),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 2, 4, 8),
            child: Text(who.toUpperCase(),
                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, letterSpacing: 1.7, color: GhColors.muted)),
          ),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              choice(1, 'Freeze!', 'freeze'),
              choice(2, "Let's see some ID", 'id'),
              choice(3, 'Show your hands', 'hands'),
              OutlinedButton(style: _ghost, onPressed: onBack, child: const Text('Back')),
            ],
          ),
        ],
      ),
    );
  }
}

final ButtonStyle _solid = FilledButton.styleFrom(
  backgroundColor: GhColors.green,
  foregroundColor: const Color(0xFF0D1A12),
  minimumSize: const Size(0, 48),
  padding: const EdgeInsets.symmetric(horizontal: 16),
  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
  textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, letterSpacing: 0.6),
);

final ButtonStyle _ghost = OutlinedButton.styleFrom(
  foregroundColor: GhColors.paper,
  minimumSize: const Size(0, 48),
  padding: const EdgeInsets.symmetric(horizontal: 16),
  side: const BorderSide(color: Color(0x59F1EFE6)),
  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
  textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, letterSpacing: 0.6),
);

/// The dark full-screen backdrop the ID card and bulletin sit on; it takes every touch.
class _Scrim extends StatelessWidget {
  const _Scrim({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: const Color(0xD60A0C09),
      child: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: child,
          ),
        ),
      ),
    );
  }
}

/// A photo with a white border and rounded corners.
class _Photo extends StatelessWidget {
  const _Photo({required this.face, required this.w, required this.h, this.wanted = false, this.record = ''});

  final Face face;
  final double w, h;
  final bool wanted;
  final String record;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: w,
      height: h,
      decoration: BoxDecoration(border: Border.all(color: Colors.white, width: 2), borderRadius: BorderRadius.circular(6)),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(4),
        child: CustomPaint(painter: FacePainter(face, wanted: wanted, record: record)),
      ),
    );
  }
}

/// Label / value rows, like the web game's `dl.idfields`.
class _Fields extends StatelessWidget {
  const _Fields({required this.rows, this.dark = false, this.small = false});

  final List<(String, String)> rows;
  final bool dark, small;

  @override
  Widget build(BuildContext context) {
    final label = TextStyle(
      fontSize: 10,
      height: 1.6,
      fontWeight: FontWeight.w700,
      letterSpacing: 1,
      color: dark ? GhColors.muted : const Color(0xFF5B5F63),
    );
    final value = TextStyle(
      fontSize: small ? 13 : 14,
      fontWeight: dark ? FontWeight.w500 : FontWeight.w700,
      color: dark ? GhColors.paper : GhColors.ink,
    );
    return Table(
      columnWidths: const {0: IntrinsicColumnWidth(), 1: FlexColumnWidth()},
      defaultVerticalAlignment: TableCellVerticalAlignment.top,
      children: [
        for (final (k, v) in rows)
          TableRow(children: [
            Padding(
              padding: EdgeInsets.only(right: 10, bottom: small ? 2 : 4),
              child: Text(k.toUpperCase(), style: label),
            ),
            Padding(
              padding: EdgeInsets.only(bottom: small ? 2 : 4),
              child: Text(v, style: value),
            ),
          ]),
      ],
    );
  }
}

/// The commuter's identity card, and the wanted bulletin beside it with Arrest and
/// Let them go.
class _IdCard extends StatelessWidget {
  const _IdCard({
    required this.person,
    required this.subject,
    required this.wantedFace,
    required this.small,
    required this.onArrest,
    required this.onRelease,
  });

  final Commuter person;
  final Subject subject;
  final Face wantedFace;
  final bool small;
  final VoidCallback onArrest, onRelease;

  @override
  Widget build(BuildContext context) {
    final id = person.ident;
    final card = Container(
      constraints: const BoxConstraints(maxWidth: 440),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: const Color(0xFFE9EEF0),
        borderRadius: BorderRadius.circular(14),
        boxShadow: const [BoxShadow(color: Color(0x80000000), blurRadius: 30, offset: Offset(0, 10))],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            color: const Color(0xFF1F2A44),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: const Text.rich(
              TextSpan(children: [
                TextSpan(
                  text: 'GRAYHAVEN STATE ',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, letterSpacing: 1.2, color: GhColors.paper),
                ),
                TextSpan(
                  text: '  IDENTIFICATION CARD',
                  style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, letterSpacing: 1.4, color: GhColors.blue),
                ),
              ]),
            ),
          ),
          Padding(
            padding: small ? const EdgeInsets.fromLTRB(12, 8, 12, 4) : const EdgeInsets.fromLTRB(14, 12, 14, 6),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _Photo(face: person.face, w: small ? 80 : 96, h: small ? 100 : 120),
                const SizedBox(width: 14),
                Expanded(
                  child: _Fields(small: small, rows: [
                    ('Name', id.name),
                    ('Date of birth', id.dob),
                    ('ID number', id.no),
                    ('Address', id.addr),
                    ('Expires', id.exp),
                  ]),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 6, 14, 12),
            child: Row(
              children: [
                Container(
                  width: 26,
                  height: 26,
                  decoration: const BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: SweepGradient(colors: [
                      Color(0xB38FD3FF),
                      Color(0xB3F0A050),
                      Color(0xB35FD39A),
                      Color(0xB3C49A3A),
                      Color(0xB38FD3FF),
                    ]),
                  ),
                ),
                const SizedBox(width: 10),
                const Text('Signature on file',
                    style: TextStyle(fontStyle: FontStyle.italic, fontSize: 13, color: Color(0xFF5B5F63), fontFamily: 'serif')),
              ],
            ),
          ),
        ],
      ),
    );
    final side = Container(
      constraints: const BoxConstraints(maxWidth: 300),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(color: _side, border: Border.all(color: _line), borderRadius: BorderRadius.circular(12)),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text('WANTED BULLETIN',
              style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: 1.8, color: GhColors.red)),
          const SizedBox(height: 10),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _Photo(face: wantedFace, w: 72, h: 90, wanted: true, record: subject.record),
              const SizedBox(width: 10),
              Expanded(
                child: Text.rich(
                  TextSpan(
                    style: const TextStyle(fontSize: 13, height: 1.45, color: Color(0xFFC4C6B9)),
                    children: [
                      TextSpan(
                        text: '${subject.name}\n',
                        style: const TextStyle(color: GhColors.paper, fontSize: 15, fontWeight: FontWeight.w700),
                      ),
                      TextSpan(text: 'Born ${subject.dob}\nAliases: ${subject.aka.join(', ')}\n${subject.brief}'),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: FilledButton(
                  style: _solid.copyWith(backgroundColor: const WidgetStatePropertyAll(GhColors.red)),
                  onPressed: onArrest,
                  child: const Text('Arrest'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(child: OutlinedButton(style: _ghost, onPressed: onRelease, child: const Text('Let them go'))),
            ],
          ),
        ],
      ),
    );
    return Wrap(
      spacing: 16,
      runSpacing: 16,
      alignment: WrapAlignment.center,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [card, side],
    );
  }
}

/// The wanted bulletin: photo, name, birth date, aliases, last seen and notes.
class _Bulletin extends StatelessWidget {
  const _Bulletin({
    required this.subject,
    required this.wantedFace,
    required this.start,
    required this.small,
    required this.onGo,
  });

  final Subject subject;
  final Face wantedFace;
  final bool start, small;
  final VoidCallback onGo;

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: const BoxConstraints(maxWidth: 640),
      padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
      decoration: BoxDecoration(color: _side, border: Border.all(color: _line), borderRadius: BorderRadius.circular(12)),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text('GRAYHAVEN PD · WANTED',
              style: TextStyle(fontSize: 11, letterSpacing: 2, color: GhColors.muted, fontWeight: FontWeight.w600)),
          Padding(
            padding: const EdgeInsets.only(top: 10, bottom: 14),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _Photo(face: wantedFace, w: small ? 80 : 96, h: small ? 100 : 120, wanted: true, record: subject.record),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        subject.title.toUpperCase(),
                        style: TextStyle(
                          fontSize: small ? 24 : 30,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 1,
                          height: 1,
                          color: GhColors.paper,
                        ),
                      ),
                      const SizedBox(height: 8),
                      _Fields(dark: true, small: small, rows: [
                        ('Born', subject.dob),
                        ('Known aliases', subject.aka.join(', ')),
                        ('Last seen', subject.lastSeen),
                        ('Notes', subject.notes),
                      ]),
                    ],
                  ),
                ),
              ],
            ),
          ),
          FilledButton(
            style: _solid.copyWith(textStyle: const WidgetStatePropertyAll(TextStyle(fontSize: 16, fontWeight: FontWeight.w700))),
            onPressed: onGo,
            child: Text(start ? 'Start the search' : 'Back to the search'),
          ),
        ],
      ),
    );
  }
}
