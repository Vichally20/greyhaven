import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../../app/theme.dart';

/// Pieces shared by the menus, styled after the web game's CSS.

/// The web game's headline face is Barlow Condensed; Android's condensed Roboto stands in.
const String condensed = 'sans-serif-condensed';

/// Short screens (most phones held sideways) get the web game's `max-height: 480px` layout.
bool isShort(BuildContext context) => MediaQuery.sizeOf(context).height <= 480;

/// Panel and card colours.
abstract final class MenuColors {
  static const line = Color(0xFF2C3027);
  static const card = Color(0xFF1A1D16);
  static const soft = Color(0xFFC4C6B9);
  static const panel = Color(0xD10C0E0A);
}

/// An uppercase condensed heading.
TextStyle headline(double size, {Color color = GhColors.paper, double spacing = 0.04}) => TextStyle(
      fontFamily: condensed,
      fontWeight: FontWeight.w800,
      fontSize: size,
      height: 1,
      letterSpacing: size * spacing,
      color: color,
    );

enum GhButtonStyle { primary, next, ghost }

/// The web game's buttons: green, amber (Next) or ghost outline.
class GhButton extends StatelessWidget {
  const GhButton(this.label, {super.key, required this.onPressed, this.style = GhButtonStyle.primary, this.minHeight = 48, this.padding = 28, this.fontSize = 16, this.autofocus = false});

  final String label;
  final VoidCallback? onPressed;
  final GhButtonStyle style;
  final double minHeight, padding, fontSize;
  final bool autofocus;

  @override
  Widget build(BuildContext context) {
    final (bg, fg, border) = switch (style) {
      GhButtonStyle.primary => (GhColors.green, const Color(0xFF0D1A12), null),
      GhButtonStyle.next => (GhColors.amber, const Color(0xFF1E1206), null),
      GhButtonStyle.ghost => (Colors.transparent, GhColors.paper, const BorderSide(color: Color(0x4DF1EFE6))),
    };
    return Material(
      color: onPressed == null ? bg.withValues(alpha: 0.4) : bg,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8), side: border ?? BorderSide.none),
      child: InkWell(
        autofocus: autofocus,
        borderRadius: BorderRadius.circular(8),
        onTap: onPressed,
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: minHeight, minWidth: 48),
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: padding),
            child: Center(
              widthFactor: 1,
              heightFactor: 1,
              child: Text(label, style: TextStyle(color: fg, fontWeight: FontWeight.w700, fontSize: fontSize, letterSpacing: 0.6)),
            ),
          ),
        ),
      ),
    );
  }
}

/// A segmented radio row with a small label on the left, like the web game's `.seg`.
class Seg<T> extends StatelessWidget {
  const Seg({super.key, required this.label, required this.values, required this.selected, required this.name, required this.onPick, this.colorFor});

  final String label;
  final List<T> values;
  final T selected;
  final String Function(T) name;
  final ValueChanged<T> onPick;

  /// The selected option's colour (green unless given).
  final Color Function(T)? colorFor;

  @override
  Widget build(BuildContext context) {
    final short = isShort(context);
    return Semantics(
      container: true,
      label: label,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: const Color(0xFF171A14),
          border: Border.all(color: const Color(0xFF3A3F35)),
          borderRadius: BorderRadius.circular(8),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(7),
          child: IntrinsicHeight(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 0, 10, 0),
                  child: Center(
                    child: Text(
                      label.toUpperCase(),
                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, letterSpacing: 1, color: GhColors.muted),
                    ),
                  ),
                ),
                for (final v in values)
                  _SegOption(
                    text: name(v),
                    on: v == selected,
                    color: colorFor?.call(v) ?? GhColors.green,
                    minHeight: short ? 36 : 40,
                    minWidth: short ? 54 : 64,
                    onTap: () => onPick(v),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SegOption extends StatelessWidget {
  const _SegOption({required this.text, required this.on, required this.color, required this.minHeight, required this.minWidth, required this.onTap});

  final String text;
  final bool on;
  final Color color;
  final double minHeight, minWidth;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      inMutuallyExclusiveGroup: true,
      checked: on,
      button: true,
      child: Material(
        color: on ? color : Colors.transparent,
        child: InkWell(
          onTap: onTap,
          child: Container(
            constraints: BoxConstraints(minHeight: minHeight, minWidth: minWidth),
            padding: const EdgeInsets.symmetric(horizontal: 14),
            decoration: const BoxDecoration(border: Border(left: BorderSide(color: Color(0xFF3A3F35)))),
            alignment: Alignment.center,
            child: Text(
              text,
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: on ? const Color(0xFF0F120C) : const Color(0xFFD8D6CC)),
            ),
          ),
        ),
      ),
    );
  }
}

/// Labelled bars out of 5, like the loadout cards' `.bars`.
class StatBars extends StatelessWidget {
  const StatBars({super.key, required this.labels, required this.values});

  final List<String> labels;
  final List<int> values;

  @override
  Widget build(BuildContext context) {
    const style = TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: GhColors.muted, height: 1);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Table(
        columnWidths: const {0: IntrinsicColumnWidth(), 1: FlexColumnWidth()},
        defaultVerticalAlignment: TableCellVerticalAlignment.middle,
        children: [
          for (var i = 0; i < labels.length; i++)
            TableRow(
              children: [
                Padding(padding: const EdgeInsets.only(right: 10, top: 2, bottom: 2), child: Text(labels[i], style: style)),
                Semantics(
                  label: '${labels[i]} ${values[i]} out of 5',
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(3),
                    child: LinearProgressIndicator(
                      value: values[i] / 5,
                      minHeight: 6,
                      backgroundColor: MenuColors.line,
                      color: GhColors.green,
                    ),
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }
}

/// A weapon's side-on picture from assets/weapons (the web game's GUN_ART), with a soft
/// drop shadow. [id] is a firearm name, 'taser' or 'baton'.
class WeaponArt extends StatelessWidget {
  const WeaponArt(this.id, {super.key, this.height = 84});

  final String id;
  final double height;

  @override
  Widget build(BuildContext context) {
    final art = SvgPicture.asset('assets/weapons/$id.svg', height: height, fit: BoxFit.contain);
    return Stack(
      alignment: Alignment.center,
      children: [
        Transform.translate(
          offset: const Offset(0, 4),
          child: ColorFiltered(
            colorFilter: const ColorFilter.mode(Color(0x8C000000), BlendMode.srcIn),
            child: ImageFiltered(imageFilter: _blur, child: art),
          ),
        ),
        art,
      ],
    );
  }

  static final _blur = ui.ImageFilter.blur(sigmaX: 2, sigmaY: 2);
}
