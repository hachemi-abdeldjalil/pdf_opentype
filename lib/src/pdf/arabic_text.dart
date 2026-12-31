import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import 'paragraph.dart';

/// A paragraph that keeps the right word order, line breaks and fonts when
/// Arabic is mixed with Latin text, numbers or brackets.
///
/// Use it instead of `pw.Text` with a `ShapedFont`, given as the style's
/// `font`, in its `fontFallback` or in the theme:
///
/// ```dart
/// ArabicText('اشتريت هاتف Samsung Galaxy Ultra جديد', style: style)
/// ```
///
/// Numbers written in groups, such as phone numbers, keep their order when
/// wrapped in [ltr]. As a child of `pw.MultiPage`, or in a `pw.Container` or
/// `pw.Padding` that is one, it continues on the next page when it is too tall.
class ArabicText extends pw.Widget with pw.SpanningWidget {
  /// A paragraph in one [style], merged with the theme's.
  ArabicText(
    String text, {
    pw.TextStyle? style,
    this.textAlign,
    this.textDirection,
    this.maxLines,
    this.textScaleFactor = 1.0,
  }) : text = pw.TextSpan(text: text, style: style);

  /// A paragraph with several styles or links. `pw.WidgetSpan` is not
  /// supported.
  ArabicText.rich(
    this.text, {
    this.textAlign,
    this.textDirection,
    this.maxLines,
    this.textScaleFactor = 1.0,
  });

  /// The text and its styles.
  final pw.InlineSpan text;

  /// Alignment of the lines. By default the theme's, else the start side of
  /// each paragraph.
  final pw.TextAlign? textAlign;

  /// Direction of the text. By default right to left inside a right-to-left
  /// page or `pw.Directionality`; elsewhere the first letter of each paragraph
  /// decides.
  final pw.TextDirection? textDirection;

  /// Lines after this many are left out. By default the theme's value.
  final int? maxLines;

  /// Multiplies the font sizes.
  final double textScaleFactor;

  /// [text] as a left-to-right unit inside right-to-left text, for phone
  /// numbers, account numbers and formulas:
  ///
  /// ```dart
  /// ArabicText('اتصل على ${ArabicText.ltr('+213 555 12 34 56')}')
  /// ```
  static String ltr(String text) => '\u2066$text\u2069';

  final _shown = _ShownLines();

  // Kept for the width and document they were made for.
  double? _maxWidth;
  PdfDocument? _document;
  late pw.TextAlign _align;
  late List<ParagraphLine> _lines;
  late List<pw.RichText?> _texts;

  void _build(pw.Context context, double maxWidth) {
    final theme = pw.Theme.of(context);
    final base = theme.defaultTextStyle;
    final source = collectText(text, base);
    final direction = textDirection ??
        // Left to right is what `pdf` reports when nobody chose a direction.
        (pw.Directionality.of(context) == pw.TextDirection.rtl
            ? pw.TextDirection.rtl
            : null);
    _align = textAlign ?? theme.textAlign ?? pw.TextAlign.start;
    _lines = layoutParagraphs(
      source,
      context: context,
      fonts: FontPicker(context, source, base),
      maxWidth: maxWidth,
      rtl: direction == null ? null : direction == pw.TextDirection.rtl,
      textScaleFactor: textScaleFactor,
      maxLines: maxLines ?? theme.maxLines,
    );
    _texts = [
      for (final line in _lines)
        line.pieces.isEmpty
            ? null
            : (pw.RichText(
                text: line.toSpan(fill: _isJustified(line) ? maxWidth : null),
                textAlign: pw.TextAlign.left,
                textDirection: pw.TextDirection.ltr,
                softWrap: false,
                textScaleFactor: textScaleFactor,
              )..layout(context, const pw.BoxConstraints())),
    ];
    _maxWidth = maxWidth;
    _document = context.document;
  }

  bool _isJustified(ParagraphLine line) =>
      line.wrapped && _align == pw.TextAlign.justify;

  double _heightOf(int line) =>
      _texts[line]?.box!.height ?? _lines[line].emptyHeight;

  @override
  void layout(
    pw.Context context,
    pw.BoxConstraints constraints, {
    bool parentUsesSize = false,
  }) {
    if (_maxWidth != constraints.maxWidth ||
        !identical(_document, context.document)) {
      _build(context, constraints.maxWidth);
    }
    final splits = _shown.startLayout();
    var height = 0.0, end = _shown.first;
    while (end < _lines.length) {
      final next = height + _heightOf(end);
      // Between pages only whole lines count. In a small box the text runs
      // over its edge instead of disappearing, as with `pw.Text`.
      if (splits
          ? next > constraints.maxHeight + 0.00001
          : height > constraints.maxHeight) {
        break;
      }
      height = next + _lines[end].lineSpacing;
      end++;
    }
    _shown.endLayout(end);

    var width = constraints.minWidth;
    for (final line in _lines) {
      final needed = line.wrapped ? constraints.maxWidth : line.width;
      if (needed > width) width = needed;
    }
    box = PdfRect.fromPoints(
        PdfPoint.zero, constraints.constrain(PdfPoint(width, height)));
  }

  @override
  void paint(pw.Context context) {
    super.paint(context);
    final PdfRect(:left, :top, :width) = box!;
    var y = top;
    for (var i = _shown.first; i < _shown.end; i++) {
      final line = _lines[i];
      final height = _heightOf(i);
      y -= height;
      if (_texts[i] case final text?) {
        final x = _isJustified(line) ? 0 : lineOffset(line, width, _align);
        text
          ..box = PdfRect(left + x, y, text.box!.width, height)
          ..paint(context);
      }
      y -= line.lineSpacing;
    }
    _shown.endPaint();
  }

  @override
  bool get canSpan => true;

  @override
  bool get hasMoreWidgets => _shown.end < _lines.length;

  @override
  pw.WidgetContext saveContext() => _shown;

  @override
  // ignore: library_private_types_in_public_api
  void restoreContext(_ShownLines context) =>
      _shown.apply(_ShownLines()..first = context.end);
}

/// The lines on the current page.
///
/// `pw.MultiPage` always saves or restores this before a layout; every other
/// parent just lays out. That tells apart a page to fill, a box that may be
/// too small, and a new use of a widget that was split before.
class _ShownLines extends pw.WidgetContext {
  int first = 0;
  int end = 0;

  var _positioned = false;
  var _justLaidOut = false;

  /// Whether the next layout fills a page. If not, it starts at line 0.
  bool startLayout() {
    if (!_positioned) first = 0;
    return _positioned;
  }

  void endLayout(int end) {
    this.end = end;
    _positioned = false;
    _justLaidOut = true;
  }

  void endPaint() => _positioned = _justLaidOut = false;

  @override
  void apply(_ShownLines other) {
    first = other.first;
    end = other.end;
    _positioned = true;
  }

  @override
  pw.WidgetContext clone() {
    if (!_justLaidOut && !_positioned) {
      first = 0;
      _positioned = true;
    }
    _justLaidOut = false;
    return _ShownLines()
      ..first = first
      ..end = end;
  }
}
