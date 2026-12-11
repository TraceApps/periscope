// Draw's own bar, floating at the bottom of the picture (the tools, the
// color, Undo, Clear and Keep), and the hint under the toolbar that says
// clicks don't reach the computer. The browser viewer's and the web
// console's look the same (next4-design.html, section 2).
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:periscope/core/theme/ps_icons.g.dart';

import '../../../core/theme/tokens.dart';
import '../../../l10n/l10n.dart';
import '../../draw/draw_logic.dart';
import '../../draw/draw_session.dart';
import 'draw_layer.dart';

/// The bar's and the hint's glass: the surface, mostly opaque.
Color _glass(PsColors c, double alpha) => c.surface.withValues(alpha: alpha);

class DrawBar extends StatelessWidget {
  const DrawBar({required this.draw, required this.touch, required this.onColor, this.onKeepOn, this.maxWidth, super.key});

  final DrawSession draw;

  /// A touch screen's: each button a finger's size where there's room.
  final bool touch;

  /// A color picked (remembered on this device).
  final ValueChanged<String> onColor;

  /// Keep turned on (the session says what it does).
  final VoidCallback? onKeepOn;

  /// Its icons, as the session bar's: 20 with a mouse, 22 on a touch
  /// screen (the browser viewer's the same).
  static double iconSize(bool touch) => touch ? 22 : 20;

  /// The room there is across.
  final double? maxWidth;

  static const int _cells = 9;
  static const double _pad = 5;
  /// Between buttons with a mouse; on a touch screen their hit areas meet
  /// (the 34 px squares inside them still stand apart).
  double get _gap => touch ? 0 : 2;
  static const double _button = 34;

  /// Each button's hit area across: 34 with a mouse; on a touch screen as
  /// near a finger's size (44) as the room allows (a 390-wide phone: 40).
  double cellWidth() {
    if (!touch) return _button;
    final room = maxWidth;
    if (room == null) return Tk.minTap;
    final fit = (room - 2 * _pad - 2 - (_cells - 1) * _gap) / _cells;
    return fit.clamp(_button, Tk.minTap).toDouble();
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final c = PsColors.of(context);
    final cell = cellWidth();
    final height = touch ? Tk.minTap : _button;
    Widget tool(DrawTool t, IconData icon, String label) => _DrawButton(
      key: ValueKey<String>('draw-${t.name}'),
      label: label,
      selected: draw.tool == t,
      width: cell,
      height: height,
      touch: touch,
      onTap: () => draw.setTool(t),
      child: Icon(icon),
    );
    final buttons = <Widget>[
      tool(DrawTool.laser, PsIcons.crosshairSimple, l.drawLaser),
      tool(DrawTool.pen, PsIcons.pen, l.drawPen),
      tool(DrawTool.highlighter, PsIcons.highlighter, l.drawHighlighter),
      tool(DrawTool.arrow, PsIcons.arrowLineUpRight, l.drawArrow),
      tool(DrawTool.box, PsIcons.boundingBox, l.drawBox),
      _DrawButton(
        key: const ValueKey<String>('draw-color'),
        label: l.drawColor,
        selected: false,
        width: cell,
        height: height,
        touch: touch,
        onTap: () => draw.setPicking(!draw.picking),
        onLongPress: () => draw.setPicking(true),
        child: _Swatch(color: DrawPainter.colorOf(draw.color), ring: c.accent, edge: c.surface),
      ),
      _DrawButton(
        key: const ValueKey<String>('draw-undo'),
        label: l.drawUndo,
        selected: false,
        width: cell,
        height: height,
        touch: touch,
        onTap: draw.undo,
        child: const Icon(PsIcons.arrowUUpLeft),
      ),
      _DrawButton(
        key: const ValueKey<String>('draw-clear'),
        label: l.drawClear,
        selected: false,
        width: cell,
        height: height,
        touch: touch,
        onTap: draw.clear,
        child: const Icon(PsIcons.xCircle),
      ),
      _DrawButton(
        key: const ValueKey<String>('draw-keep'),
        label: l.drawKeep,
        hint: l.drawKeepHint,
        selected: draw.keep,
        toggle: true,
        width: cell,
        height: height,
        touch: touch,
        onTap: () {
          final keep = !draw.keep;
          draw.setKeep(keep);
          if (keep) onKeepOn?.call();
        },
        child: Icon(draw.keep ? PsIcons.pushPinSimpleFill : PsIcons.pushPinSimple),
      ),
    ];
    final bar = _Glass(
      radius: 14,
      alpha: 0.9,
      blur: 12,
      child: Padding(
        padding: const EdgeInsets.all(_pad),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            for (final (i, b) in buttons.indexed) ...<Widget>[if (i > 0) SizedBox(width: _gap), b],
          ],
        ),
      ),
    );
    // The picker hangs over the swatch (the sixth button).
    final swatchCenter = 1 + _pad + 5 * (cell + _gap) + cell / 2;
    final pickerWidth = _ColorPicker.widthFor(touch: touch);
    // Kept within the bar's width, so it never widens the bar's column.
    final barWidth = 2 + 2 * _pad + _cells * cell + (_cells - 1) * _gap;
    final pickerLeft = (swatchCenter - pickerWidth / 2).clamp(0.0, math.max(0.0, barWidth - pickerWidth)).toDouble();
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        if (draw.picking)
          Padding(
            padding: EdgeInsets.only(left: pickerLeft, bottom: Tk.s2),
            child: _ColorPicker(
              touch: touch,
              current: draw.color,
              title: l.drawColorPick,
              onPick: (color) {
                draw.setColor(color);
                onColor(color);
              },
            ),
          ),
        bar,
      ],
    );
  }
}

/// The six colors, the current one ringed: 34 px each with a mouse, a
/// finger's size (44, the disc 26) on a touch screen, as the viewer's.
class _ColorPicker extends StatelessWidget {
  const _ColorPicker({required this.current, required this.title, required this.onPick, this.touch = false});

  final String current;
  final String title;
  final ValueChanged<String> onPick;
  final bool touch;

  static double swatchFor({required bool touch}) => touch ? Tk.minTap : 34;
  static double widthFor({required bool touch}) => 6 * swatchFor(touch: touch) + 5 * 4 + 2 * 10 + 2;

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    final swatch = swatchFor(touch: touch);
    return _Glass(
      radius: 14,
      alpha: 0.95,
      blur: 12,
      child: SizedBox(
        width: widthFor(touch: touch) - 2,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.only(left: 2, bottom: 6),
                child: Text(title, style: TypeRoles.caption.style(c.textSecondary)),
              ),
              Row(
                children: <Widget>[
                  for (final (i, hex) in drawPalette.indexed) ...<Widget>[
                    if (i > 0) const SizedBox(width: 4),
                    Semantics(
                      button: true,
                      selected: hex == current,
                      label: hex,
                      child: InkResponse(
                        key: ValueKey<String>('draw-color-$hex'),
                        onTap: () => onPick(hex),
                        radius: swatch / 2,
                        child: SizedBox.square(
                          dimension: swatch,
                          child: Center(
                            child: _Swatch(
                              color: DrawPainter.colorOf(hex),
                              ring: hex == current ? c.accent : null,
                              edge: c.surface,
                              size: touch ? 26 : 22,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A color disc: a 2 px edge of the surface, and a 2 px ring around it.
class _Swatch extends StatelessWidget {
  const _Swatch({required this.color, required this.edge, this.ring, this.size = 18});

  final Color color;
  final Color edge;
  final Color? ring;
  final double size;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      color: color,
      shape: BoxShape.circle,
      border: Border.all(color: edge, width: 2),
      boxShadow: ring == null ? null : <BoxShadow>[BoxShadow(color: ring!, spreadRadius: 2)],
    ),
  );
}

/// One of the bar's buttons: 34 px, rounded 8, the accent on its muted
/// fill while selected; its hit area [width] by [height].
class _DrawButton extends StatelessWidget {
  const _DrawButton({
    required this.label,
    required this.selected,
    required this.width,
    required this.height,
    required this.onTap,
    required this.child,
    this.onLongPress,
    this.hint,
    this.toggle = false,
    this.touch = false,
    super.key,
  });

  final bool touch;

  final String label;
  final String? hint;
  final bool selected;
  final bool toggle;
  final double width;
  final double height;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    return Tooltip(
      message: hint == null ? label : '$label\n$hint',
      child: Semantics(
        button: true,
        toggled: toggle ? selected : null,
        selected: toggle ? null : selected,
        label: label,
        excludeSemantics: true,
        child: SizedBox(
          width: width,
          height: height,
          child: Center(
            child: Material(
              type: MaterialType.transparency,
              child: InkWell(
                onTap: onTap,
                onLongPress: onLongPress,
                borderRadius: BorderRadius.circular(8),
                hoverColor: c.surfaceHigh,
                child: Ink(
                  width: DrawBar._button,
                  height: math.min(height, DrawBar._button),
                  decoration: BoxDecoration(
                    color: selected ? c.accentMuted : null,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: IconTheme.merge(
                    data: IconThemeData(size: DrawBar.iconSize(touch), color: selected ? c.accent : c.textPrimary),
                    child: Center(child: child),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The bar's glass: the surface (mostly opaque), blurred behind, a strong
/// 1 px edge and a soft shadow.
class _Glass extends StatelessWidget {
  const _Glass({required this.radius, required this.alpha, required this.blur, required this.child});

  final double radius;
  final double alpha;
  final double blur;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        boxShadow: const <BoxShadow>[BoxShadow(color: Color(0x66000000), offset: Offset(0, 8), blurRadius: 24)],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: BackdropFilter(
          filter: ui.ImageFilter.blur(sigmaX: blur, sigmaY: blur),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: _glass(c, alpha),
              borderRadius: BorderRadius.circular(radius),
              border: Border.all(color: c.borderStrong),
            ),
            child: child,
          ),
        ),
      ),
    );
  }
}

/// "Drawing. Your clicks don't reach the computer." under the toolbar,
/// with a muted "Esc to stop" where there's a keyboard to press it on.
class DrawHint extends StatelessWidget {
  const DrawHint({required this.touch, super.key});

  final bool touch;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final c = PsColors.of(context);
    final style = TypeRoles.caption.style(c.textPrimary);
    return IgnorePointer(
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: _glass(c, 0.84),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: c.border),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
          child: Text.rich(
            TextSpan(
              children: <InlineSpan>[
                TextSpan(text: touch ? l.drawHintTouch : l.drawHint),
                if (!touch) TextSpan(text: ' ${l.drawHintEsc}', style: TextStyle(color: c.textFaint)),
              ],
            ),
            style: style,
            textAlign: TextAlign.center,
          ),
        ),
      ),
    );
  }
}
