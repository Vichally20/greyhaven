import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../app/session.dart';
import '../../app/theme.dart';
import '../../sim/config/difficulty.dart';
import '../widgets/menu_kit.dart';

/// One scene card's wording (the web game's `#pScenes` cards, plus the docks).
typedef SceneInfo = ({String id, int n, String title, String blurb});

const List<SceneInfo> scenes = [
  (id: 'standoff', n: 1, title: 'The standoff', blurb: 'Robbers are pinned outside the bank. Hold the line and catch them when they peek out.'),
  (id: 'chase', n: 2, title: 'The chase', blurb: 'Ram the getaway truck off the road, then run the crew down before they get 700 m away.'),
  (id: 'bank', n: 3, title: 'The bank heist', blurb: 'Go inside. Free the hostages and stop the vault crew before the timer runs out.'),
  (id: 'subway', n: 4, title: 'The subway', blurb: "The heist's mastermind is hiding in the crowd. Check IDs and stop him before he slips onto a train."),
  (id: 'raid', n: 5, title: 'The raid', blurb: 'Lead a SWAT team through a 3-story stash house. Stack on doors, breach and cuff the Lions crew.'),
  (id: 'docks', n: 6, title: 'Ash Bay docks', blurb: 'Clear the container yard with Bravo team and stop Dutch Kovač before he reaches his launch.'),
];

/// `m:ss`, like the web game's `fmtTime`.
String fmtTime(double t) {
  final s = t.floor();
  return '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
}

/// The launcher: difficulty, then a card per scene with its picture, saved result and Play.
/// Port of the web game's `#pScenes` panel with `refreshProgress` and `refreshDifficulty`.
class SceneSelect extends StatelessWidget {
  const SceneSelect({super.key, required this.session, required this.thumbs, required this.onStart});

  final Session session;
  final ValueListenable<Map<String, ui.Image>> thumbs;
  final ValueChanged<String> onStart;

  static Color _diffColor(Difficulty d) => switch (d) {
        Difficulty.easy => GhColors.blue,
        Difficulty.mid => GhColors.green,
        Difficulty.hard => GhColors.red,
      };

  @override
  Widget build(BuildContext context) {
    final short = isShort(context);
    final clears = session.clears();
    return ValueListenableBuilder<Difficulty>(
      valueListenable: session.difficulty,
      builder: (context, diff, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 8,
            children: [
              Semantics(header: true, child: Text('SELECT SCENE', style: headline(short ? 22 : 26))),
              Seg<Difficulty>(
                label: 'Difficulty',
                values: Difficulty.values,
                selected: diff,
                name: (d) => d.label,
                colorFor: _diffColor,
                onPick: session.setDifficulty,
              ),
            ],
          ),
          SizedBox(height: short ? 8 : 10),
          if (!short)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text('${diff.label}: ${diff.blurb}', style: const TextStyle(fontSize: 14, color: Color(0xFFB9B7AC), height: 1.4)),
            ),
          LayoutBuilder(
            builder: (context, box) {
              final w = box.maxWidth;
              final cols = w >= 780
                  ? 6
                  : w >= 420
                      ? 3
                      : 1;
              return ValueListenableBuilder<Map<String, ui.Image>>(
                valueListenable: thumbs,
                builder: (context, pics, _) => Column(
                  children: [
                    for (var r = 0; r < scenes.length; r += cols) ...[
                      if (r > 0) const SizedBox(height: 12),
                      IntrinsicHeight(
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            for (var c = 0; c < cols; c++) ...[
                              if (c > 0) const SizedBox(width: 12),
                              Expanded(
                                child: r + c < scenes.length
                                    ? _SceneCard(
                                        info: scenes[r + c],
                                        thumb: pics[scenes[r + c].id],
                                        clear: clears[scenes[r + c].id],
                                        short: short,
                                        onPlay: () => onStart(scenes[r + c].id),
                                      )
                                    : const SizedBox.shrink(),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}

class _SceneCard extends StatelessWidget {
  const _SceneCard({required this.info, required this.thumb, required this.clear, required this.short, required this.onPlay});

  final SceneInfo info;
  final ui.Image? thumb;
  final Clear? clear;
  final bool short;
  final VoidCallback onPlay;

  @override
  Widget build(BuildContext context) {
    final c = clear;
    final status = c == null ? 'Not cleared' : 'Cleared${c.diff != null ? ' on ${c.diff!.label}' : ''} · best ${fmtTime(c.best)}';
    final pic = thumb;
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: MenuColors.card,
        border: Border.all(color: MenuColors.line),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AspectRatio(
            aspectRatio: 16 / 9,
            child: ColoredBox(
              color: const Color(0xFF22251F),
              child: pic == null ? null : RawImage(image: pic, fit: BoxFit.cover, filterQuality: FilterQuality.medium),
            ),
          ),
          Expanded(
            child: Padding(
              padding: short ? const EdgeInsets.fromLTRB(10, 8, 10, 10) : const EdgeInsets.fromLTRB(12, 10, 12, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'SCENE ${info.n}',
                    style: TextStyle(fontSize: short ? 10 : 11, fontWeight: FontWeight.w700, letterSpacing: 1.5, color: GhColors.muted),
                  ),
                  SizedBox(height: short ? 5 : 6),
                  Text(info.title.toUpperCase(), style: headline(short ? 17 : 21, spacing: 0)),
                  if (!short) ...[
                    const SizedBox(height: 6),
                    Text(info.blurb, style: const TextStyle(fontSize: 13, height: 1.4, color: MenuColors.soft)),
                  ],
                  SizedBox(height: short ? 5 : 6),
                  Text(
                    status,
                    style: TextStyle(fontSize: short ? 11 : 12, fontWeight: FontWeight.w600, height: 1.2, color: c != null ? GhColors.green : GhColors.muted),
                  ),
                  const Spacer(),
                  SizedBox(height: short ? 5 : 6),
                  Semantics(
                    label: 'Play ${info.title}',
                    excludeSemantics: true,
                    button: true,
                    child: GhButton('Play', onPressed: onPlay, minHeight: 44, padding: 14, fontSize: 15),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
