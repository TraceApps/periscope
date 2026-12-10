import 'dart:math' as math;
import 'dart:ui' show DisplayFeature, DisplayFeatureState, DisplayFeatureType;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../theme/tokens.dart';
import 'page_parts.dart';

/// The window widths the layouts change at (Material's size classes): a
/// phone below [medium], an unfolded foldable or an upright tablet below
/// [expanded], a computer or a tablet on its side above.
abstract final class Breakpoints {
  static const double medium = 600;
  static const double expanded = 840;
  static const double large = 1200;
}

/// The narrowest a column of a page gets before the page goes back to one:
/// a settings row's title, a line of its explanation and its control side
/// by side, or a card of the same.
const double pageColumnWidth = 460;

/// One width for every dialog's content: a page column's, and wider on a
/// large window where a fixed narrow box looks lost; never more than the
/// window leaves (AlertDialog keeps its insets).
class DialogWidth extends StatelessWidget {
  const DialogWidth({required this.child, super.key});
  final Widget child;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: MediaQuery.sizeOf(context).width >= Breakpoints.large
        ? 540
        : pageColumnWidth,
    child: child,
  );
}

/// Where a book-style foldable folds, as a distance from the left of the
/// window, when it's folding vertically; null on anything else. Two panes
/// split there rather than putting content across the crease.
double? verticalHingeX(BuildContext context) {
  for (final f in MediaQuery.displayFeaturesOf(context)) {
    if (f.type == DisplayFeatureType.cutout) continue;
    final b = f.bounds;
    if (b.height > b.width && b.left > 0) return b.left;
  }
  return null;
}

/// Dialogs, bottom sheets and menus on a book-style foldable open on one
/// side of the crease rather than across it. Flutter keeps them off a hinge
/// or a half-open fold, but lets a fold that's open flat be spanned, which
/// puts a centered dialog on the crease; so the app's routes are told any
/// fold is half open. Wraps the app's navigator.
class HingeAwareDialogs extends StatelessWidget {
  const HingeAwareDialogs({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final features = MediaQuery.displayFeaturesOf(context);
    if (!features.any(_flatFold)) return child;
    return MediaQuery(
      data: MediaQuery.of(context).copyWith(
        displayFeatures: <DisplayFeature>[
          for (final f in features)
            _flatFold(f)
                ? DisplayFeature(
                    bounds: f.bounds,
                    type: f.type,
                    state: DisplayFeatureState.postureHalfOpened,
                  )
                : f,
        ],
      ),
      child: child,
    );
  }

  static bool _flatFold(DisplayFeature f) =>
      f.type == DisplayFeatureType.fold &&
      f.state != DisplayFeatureState.postureHalfOpened &&
      f.bounds.shortestSide == 0;
}

/// A page's blocks (settings groups, cards of rows) in as many columns as
/// fit at [minColumnWidth] or more, up to [maxColumns]: one on a phone, more
/// on a wide window, so a big screen shows more at once rather than one
/// stretched or centered column. Each block goes in whichever column is
/// shortest so far, keeping the columns' ends level and the reading order
/// close to the list's. A block wrapped in [FullWidth] spans every column.
class BalancedColumns extends MultiChildRenderObjectWidget {
  const BalancedColumns({
    required super.children,
    this.minColumnWidth = pageColumnWidth,
    this.maxColumns = 4,
    this.spacing = Tk.s5,
    this.runSpacing = Tk.s5,
    this.splitAt,
    super.key,
  });

  final double minColumnWidth;
  final int maxColumns;

  /// Where a foldable's crease crosses the blocks, from their left edge:
  /// then there are two columns, one each side, with the gap on it. Blocks
  /// that would span every column keep to the left one.
  final double? splitAt;

  /// Between columns, and between blocks in a column.
  final double spacing;
  final double runSpacing;

  /// How many columns [width] fits.
  static int columnsFor(
    double width, {
    double minColumnWidth = pageColumnWidth,
    int maxColumns = 4,
    double spacing = Tk.s5,
  }) => ((width + spacing) / (minColumnWidth + spacing)).floor().clamp(
    1,
    maxColumns,
  );

  @override
  RenderObject createRenderObject(BuildContext context) =>
      RenderBalancedColumns(
        minColumnWidth: minColumnWidth,
        maxColumns: maxColumns,
        spacing: spacing,
        runSpacing: runSpacing,
        splitAt: splitAt,
      );

  @override
  void updateRenderObject(
    BuildContext context,
    RenderBalancedColumns renderObject,
  ) {
    renderObject
      ..minColumnWidth = minColumnWidth
      ..maxColumns = maxColumns
      ..spacing = spacing
      ..runSpacing = runSpacing
      ..splitAt = splitAt;
  }
}

/// A block of [BalancedColumns] that spans all its columns, starting below
/// everything before it.
class FullWidth extends ParentDataWidget<BalancedColumnsParentData> {
  const FullWidth({required super.child, super.key});

  @override
  void applyParentData(RenderObject renderObject) {
    final data = renderObject.parentData! as BalancedColumnsParentData;
    if (!data.fullWidth) {
      data.fullWidth = true;
      renderObject.parent?.markNeedsLayout();
    }
  }

  @override
  Type get debugTypicalAncestorWidgetClass => BalancedColumns;
}

/// Where a block of [BalancedColumns] sits, and whether it spans them all.
class BalancedColumnsParentData extends ContainerBoxParentData<RenderBox> {
  bool fullWidth = false;
}

/// Lays out [BalancedColumns].
class RenderBalancedColumns extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, BalancedColumnsParentData>,
        RenderBoxContainerDefaultsMixin<RenderBox, BalancedColumnsParentData> {
  RenderBalancedColumns({
    required this._minColumnWidth,
    required this._maxColumns,
    required this._spacing,
    required this._runSpacing,
    this._splitAt,
  });

  double? _splitAt;
  set splitAt(double? v) {
    if (v == _splitAt) return;
    _splitAt = v;
    markNeedsLayout();
  }

  double _minColumnWidth;
  set minColumnWidth(double v) {
    if (v == _minColumnWidth) return;
    _minColumnWidth = v;
    markNeedsLayout();
  }

  int _maxColumns;
  set maxColumns(int v) {
    if (v == _maxColumns) return;
    _maxColumns = v;
    markNeedsLayout();
  }

  double _spacing;
  set spacing(double v) {
    if (v == _spacing) return;
    _spacing = v;
    markNeedsLayout();
  }

  double _runSpacing;
  set runSpacing(double v) {
    if (v == _runSpacing) return;
    _runSpacing = v;
    markNeedsLayout();
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! BalancedColumnsParentData) {
      child.parentData = BalancedColumnsParentData();
    }
  }

  @override
  void performLayout() {
    final width = constraints.maxWidth;
    final split = _splitAt;
    final hinged =
        split != null &&
        split > 160 + _spacing &&
        width - split > 160 + _spacing;
    final count = hinged
        ? 2
        : BalancedColumns.columnsFor(
            width,
            minColumnWidth: _minColumnWidth,
            maxColumns: _maxColumns,
            spacing: _spacing,
          );
    final evenWidth = (width - (count - 1) * _spacing) / count;
    // Each column's left edge and width: even, or either side of the crease.
    double columnLeft(int i) => hinged
        ? (i == 0 ? 0 : split + _spacing / 2)
        : i * (evenWidth + _spacing);
    double columnWidthOf(int i) => hinged
        ? (i == 0 ? split - _spacing / 2 : width - split - _spacing / 2)
        : evenWidth;
    // Where each column's next block goes.
    final tops = List<double>.filled(count, 0);
    var child = firstChild;
    while (child != null) {
      final data = child.parentData! as BalancedColumnsParentData;
      if (data.fullWidth) {
        final top = tops.reduce(math.max);
        child.layout(
          BoxConstraints.tightFor(width: hinged ? columnWidthOf(0) : width),
          parentUsesSize: true,
        );
        data.offset = Offset(0, top);
        tops.fillRange(0, count, top + child.size.height + _runSpacing);
      } else {
        var shortest = 0;
        for (var i = 1; i < count; i++) {
          if (tops[i] < tops[shortest] - 0.5) shortest = i;
        }
        child.layout(
          BoxConstraints.tightFor(width: columnWidthOf(shortest)),
          parentUsesSize: true,
        );
        data.offset = Offset(columnLeft(shortest), tops[shortest]);
        tops[shortest] += child.size.height + _runSpacing;
      }
      child = data.nextSibling;
    }
    final height = childCount == 0
        ? 0.0
        : math.max(0.0, tops.reduce(math.max) - _runSpacing);
    size = constraints.constrain(Size(width, height));
  }

  @override
  void paint(PaintingContext context, Offset offset) =>
      defaultPaint(context, offset);

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);

  @override
  double computeMinIntrinsicHeight(double width) => _dryHeight(width);

  @override
  double computeMaxIntrinsicHeight(double width) => _dryHeight(width);

  double _dryHeight(double width) {
    // One column's worth, as the tallest it could be: good enough for the
    // rare parent that asks.
    var h = 0.0;
    var child = firstChild;
    while (child != null) {
      h += child.getMaxIntrinsicHeight(width) + _runSpacing;
      child = childAfter(child);
    }
    return math.max(0, h - _runSpacing);
  }
}

/// How wide a two-pane layout's list pane should be, for a layout
/// [available] wide that reaches the window's right edge (beside the app's
/// rail, say): [preferred], or, on a book-style foldable, whatever puts the
/// divider on the hinge, so neither pane straddles it.
double listPaneWidth(
  BuildContext context,
  double available, {
  double preferred = 280,
  double min = 220,
  double minDetail = 320,
}) {
  final hinge = verticalHingeX(context);
  if (hinge == null) return preferred;
  final left = MediaQuery.sizeOf(context).width - available;
  final atHinge = hinge - left;
  if (atHinge < min || available - atHinge < minDetail) return preferred;
  return atHinge;
}

/// A page of blocks (settings groups, cards) under an optional [intro], that
/// uses the width it gets: one column on a phone, and on a wider window the
/// blocks side by side in [BalancedColumns], so a big screen shows more at
/// once rather than one column lost in the middle or rows stretched from
/// edge to edge. The intro, a paragraph, keeps a readable line length.
class AdaptivePage extends StatelessWidget {
  const AdaptivePage({
    required this.children,
    this.header,
    this.intro,
    this.footer,
    this.minColumnWidth = pageColumnWidth,
    this.runSpacing = 0,
    this.bottomPadding = Tk.s7,
    super.key,
  });

  final List<Widget> children;

  /// The page's [PageHeader], when it's a place of its own (not a page
  /// under an app bar): the page then has a place's margins, and the
  /// status bar's room on top.
  final Widget? header;
  final Widget? intro;

  /// Below every column, the width of the page.
  final Widget? footer;
  final double minColumnWidth;

  /// Between blocks in a column; settings groups space themselves.
  final double runSpacing;

  /// Room at the end, as for a floating button.
  final double bottomPadding;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        // A foldable's crease across the page (which runs to the screen's
        // right edge): the columns split on it, and text keeps left of it.
        final hinge = verticalHingeX(context);
        final left = MediaQuery.sizeOf(context).width - constraints.maxWidth;
        final splitAt = hinge == null ? null : hinge - left - Tk.s4;
        final textWidth = splitAt != null && splitAt > 200
            ? math.min(720.0, splitAt - Tk.s5 / 2)
            : 720.0;
        return _page(
          splitAt,
          textWidth,
          header == null
              ? EdgeInsets.fromLTRB(Tk.s4, Tk.s3, Tk.s5, bottomPadding)
              : pagePadding(
                  context,
                  constraints.maxWidth,
                  bottom: bottomPadding,
                ),
        );
      },
    );
  }

  Widget _page(double? splitAt, double textWidth, EdgeInsets padding) {
    return Align(
      alignment: Alignment.topLeft,
      child: SingleChildScrollView(
        padding: padding,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            ?header,
            if (intro case final intro?) ...<Widget>[
              Align(
                alignment: Alignment.topLeft,
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: textWidth),
                  child: intro,
                ),
              ),
              const SizedBox(height: Tk.s4),
            ],
            BalancedColumns(
              minColumnWidth: minColumnWidth,
              runSpacing: runSpacing,
              splitAt: splitAt,
              children: children,
            ),
            if (footer case final footer?) ...<Widget>[
              const SizedBox(height: Tk.s3),
              Align(
                alignment: Alignment.topLeft,
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: textWidth),
                  child: footer,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
