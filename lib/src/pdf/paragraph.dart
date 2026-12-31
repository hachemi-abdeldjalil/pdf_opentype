import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../bidi/bidi.dart';
import '../shaper/joining.dart';
import '../shaper/mirror.dart';
import '../shaper/unicode_data.dart';
import 'pdf_word.dart';
import 'shaped_ttf_font.dart';

const _zwnj = 0x200C, _zwj = 0x200D;

/// Whether [cp] belongs to the letter before it: a mark, ZWNJ or ZWJ.
bool _attaches(int cp) =>
    cp == _zwnj ||
    cp == _zwj ||
    bidiClassOf(cp) == BidiClass.NSM ||
    joiningTypeOf(cp) == JoiningType.T;

/// Text sharing one style, annotation and baseline.
class SourceSpan {
  /// Creates a span; compared by identity.
  SourceSpan(this.style, this.annotation, this.baseline);

  /// The style, merged with its parents.
  final pw.TextStyle style;

  /// A link or another annotation.
  final pw.AnnotationBuilder? annotation;

  /// Vertical offset, as in `pw.TextSpan`.
  final double baseline;
}

/// One paragraph in reading order: `spans[i]` styles `chars[i]`.
class SourceText {
  /// Creates an empty paragraph.
  SourceText(this.style);

  /// The style that gives the paragraph its height when it is empty.
  pw.TextStyle style;

  /// The code points.
  final List<int> chars = [];

  /// The span of each of [chars].
  final List<SourceSpan> spans = [];
}

/// The text of [root], one entry per paragraph. Presentation forms become the
/// letters they stand for, and marks take the style of their letter.
///
/// Throws an [UnsupportedError] on a `pw.WidgetSpan`.
List<SourceText> collectText(pw.InlineSpan root, pw.TextStyle base) {
  final paragraphs = [SourceText(base)];
  var afterLamAlef = false;
  root.visitChildren((span, style, annotation) {
    if (span is! pw.TextSpan) {
      throw UnsupportedError(
          'ArabicText cannot hold a ${span.runtimeType}; use pw.RichText for '
          'text with widgets in it.');
    }
    final source = SourceSpan(style!, annotation, span.baseline);
    if (paragraphs.last.chars.isEmpty) paragraphs.last.style = style;
    for (final cp in span.text!.runes) {
      final SourceText(:chars, :spans) = paragraphs.last;
      if (cp == 0x0A) {
        if (chars.isNotEmpty && chars.last == 0x0D) {
          chars.removeLast();
          spans.removeLast();
        }
        paragraphs.add(SourceText(style));
        continue;
      }
      final letters = isWordLigature(cp)
          ? null
          : presentationFormTable[cp]?.chars.where((c) => c != 0x20);
      if (afterLamAlef &&
          joiningTypeOf(cp) == JoiningType.T &&
          !(cp >= 0x064B && cp <= 0x064D)) {
        // Reshapers write `lam + vowel + alef` as the ligature and the vowel.
        // As in normalizePdfWord, any vowel but a tanween is the lam's.
        chars.insert(chars.length - 1, cp);
        spans.add(spans.last);
        afterLamAlef = false;
        continue;
      }
      afterLamAlef = letters?.length == 2 && letters!.first == 0x0644;
      for (final c in letters ?? [cp]) {
        chars.add(c);
        spans.add(_attaches(c) && spans.isNotEmpty ? spans.last : source);
      }
    }
    return true;
  }, base, null);
  return paragraphs;
}

typedef _Candidate = ({pw.Font font, PdfFont built});

/// Chooses the font of each run of text.
class FontPicker {
  /// Reads the fonts of the styles in [text] and of [base]. Throws an
  /// [ArgumentError] if none of them is a `ShapedFont`.
  FontPicker(this._context, List<SourceText> text, pw.TextStyle base) {
    final styles = Set<pw.TextStyle>.identity()
      ..addAll([
        for (final t in text) ...[
          t.style,
          for (final span in t.spans) span.style,
        ],
        base,
      ]);
    _shaped = styles
        .expand(_ownFonts)
        .where((c) => c.built is ShapedTtfFont)
        .firstOrNull;
    if (_shaped == null) {
      throw ArgumentError(
          'ArabicText needs a ShapedFont: set one as TextStyle.font, in '
          'TextStyle.fontFallback or in the theme, for example '
          'ShapedFont.ttf(fontData).');
    }
  }

  final pw.Context _context;
  late final _Candidate? _shaped;
  final _candidates = Map<pw.TextStyle, List<_Candidate>>.identity();
  final _styles = Map<pw.TextStyle, Map<pw.Font, pw.TextStyle>>.identity();

  Iterable<_Candidate> _ownFonts(pw.TextStyle style) => [
        style.font,
        ...style.fontFallback,
        style.fontNormal,
      ].nonNulls.map((f) => (font: f, built: f.getFont(_context)));

  static bool _draws(PdfFont font, int cp) {
    if (!font.isRuneSupported(cp)) return false;
    // `pdf` draws a bitmap glyph as an image, outside the text.
    if (font is PdfTtfFont && font.font.getBitmap(cp) != null) return false;
    // ShapedTtfFont also accepts a ligature it has only the letters of.
    return font is! ShapedTtfFont ||
        !isWordLigature(cp) ||
        font.openType.cmap.has(cp);
  }

  pw.Font? _fontFor(List<int> run, pw.TextStyle style) {
    final arabic = run.any(isArabicLetter);
    for (final c in _candidates[style] ??= [..._ownFonts(style), _shaped!]) {
      if (arabic && c.built is! ShapedTtfFont) continue;
      // Joiners are left out of the text if the font does not have them.
      if (run.every((cp) => cp == _zwnj || cp == _zwj || _draws(c.built, cp))) {
        return c.font;
      }
    }
    return null;
  }

  /// Whether one font can draw all of [run] as text for [style].
  bool isSupported(List<int> run, pw.TextStyle style) =>
      _fontFor(run, style) != null;

  /// [style] with the font to draw [run] in all four slots: the same object
  /// for the same style and font, since `pdf` joins underlines by identity.
  /// Returns [style] itself if no font can draw [run].
  pw.TextStyle styleFor(List<int> run, pw.TextStyle style) {
    final font = _fontFor(run, style);
    if (font == null) return style;
    return (_styles[style] ??= Map.identity())[font] ??= style.copyWith(
      font: font,
      fontNormal: font,
      fontBold: font,
      fontItalic: font,
      fontBoldItalic: font,
    );
  }
}

/// Text handed to `pdf` as it is: a word, a part of one, or a space.
class LinePiece {
  LinePiece._(this.text, this.style, this.source, this._level, this._width,
      {this.isSpace = false, double spaceUnit = 0, bool alone = false})
      : _spaceUnit = spaceUnit,
        _alone = alone;

  /// The characters, in the order the font expects.
  final String text;

  /// The style, with the font to draw [text].
  final pw.TextStyle style;

  /// Where [text] comes from.
  final SourceSpan source;

  /// Whether this is a space.
  final bool isSpace;

  final int _level;

  /// How far `pdf` moves for this piece.
  final double _width;

  /// Width of a space for a word spacing of 1.
  final double _spaceUnit;

  /// Drawn by `pdf` as something else (an emoji, a missing-glyph box), so it
  /// is a span of its own and [_width] is the width of that span.
  final bool _alone;

  /// Whether `pdf` can draw this and [other], side by side, from one span. Two
  /// words cannot be, since it would take them as one.
  bool _joins(LinePiece other) =>
      (isSpace || other.isSpace) &&
      !_alone &&
      !other._alone &&
      identical(style, other.style) &&
      source.annotation == other.source.annotation &&
      source.baseline == other.source.baseline;
}

/// One line, ready for a left-to-right `pw.RichText`.
class ParagraphLine {
  ParagraphLine._(this.pieces, this._firstStyle,
      {required this.rtl, required this.wrapped})
      : _spans = _group(pieces),
        emptyHeight = 0;

  ParagraphLine._empty(this.emptyHeight, this._firstStyle, {required this.rtl})
      : pieces = const [],
        _spans = const [],
        wrapped = false;

  /// The pieces in drawing order, left to right.
  final List<LinePiece> pieces;

  final List<List<LinePiece>> _spans;

  /// Style of the first character in reading order.
  final pw.TextStyle _firstStyle;

  /// Direction of the paragraph, for alignment.
  final bool rtl;

  /// Whether the line ended because it was full, not at the paragraph's end.
  final bool wrapped;

  /// Height of a line without pieces.
  final double emptyHeight;

  /// Space below the line; 0 for the last one.
  double lineSpacing = 0;

  static List<List<LinePiece>> _group(List<LinePiece> pieces) {
    final spans = <List<LinePiece>>[];
    for (final piece in pieces) {
      if (spans.isEmpty || !spans.last.last._joins(piece)) spans.add([]);
      spans.last.add(piece);
    }
    return spans;
  }

  /// Whether [toSpan] can widen the line.
  bool get hasSpaces => pieces.any((p) => p._spaceUnit > 0);

  /// Width of [toSpan] in a `pw.RichText`.
  late final double width = [
    for (final piece in pieces) piece._width,
    // `pdf` ends every span with twice the letter spacing.
    for (final span in _spans)
      if (!span.first._alone) 2 * span.first.style.letterSpacing!,
  ].fold(0, (a, b) => a + b);

  /// The line as spans in drawing order. With [fill], its spaces are widened
  /// until it has that width.
  pw.TextSpan toSpan({double? fill}) {
    // One copy per style: `pdf` joins underlines by identity.
    final stretched = Map<pw.TextStyle, pw.TextStyle>.identity();
    final spaces = [
      for (final piece in pieces)
        if (piece._spaceUnit > 0) piece,
    ];
    if (fill != null && fill > width) {
      final extra = (fill - width) / spaces.length;
      for (final space in spaces) {
        stretched[space.style] ??= space.style.copyWith(
            wordSpacing: space.style.wordSpacing! + extra / space._spaceUnit);
      }
    }
    return pw.TextSpan(children: [
      for (final span in _spans)
        pw.TextSpan(
          text: span.map((p) => p.text).join(),
          style: stretched[span.first.style] ?? span.first.style,
          annotation: span.first.source.annotation,
          baseline: span.first.source.baseline,
        ),
    ]);
  }
}

/// Breaks [paragraphs] into lines no wider than [maxWidth] and puts each line
/// in drawing order. When [rtl] is null, each paragraph's text decides.
List<ParagraphLine> layoutParagraphs(
  List<SourceText> paragraphs, {
  required pw.Context context,
  required FontPicker fonts,
  required double maxWidth,
  bool? rtl,
  double textScaleFactor = 1,
  int? maxLines,
}) {
  final lines = <ParagraphLine>[];
  for (final text in paragraphs) {
    final paragraph =
        _Paragraph(text, context, fonts, textScaleFactor, rtl: rtl);
    for (final line in paragraph.lines(maxWidth)) {
      if (lines.length == maxLines) return lines;
      if (lines.isNotEmpty) {
        lines.last.lineSpacing =
            line._firstStyle.lineSpacing! * textScaleFactor;
      }
      lines.add(line);
    }
  }
  return lines;
}

/// Left edge of [line] in a box of [width]. A line that `justify` does not
/// widen starts at its paragraph's side.
double lineOffset(ParagraphLine line, double width, pw.TextAlign align) {
  final free = width - line.width;
  return switch (align) {
    pw.TextAlign.left => 0,
    pw.TextAlign.right => free,
    pw.TextAlign.center => free / 2,
    pw.TextAlign.end => line.rtl ? 0 : free,
    pw.TextAlign.start || pw.TextAlign.justify => line.rtl ? free : 0,
  };
}

/// A word or a single white space: the characters from `start` to `end`.
typedef _Token = ({int start, int end, bool isSpace, List<LinePiece> pieces});

bool _isNoBreakSpace(int cp) => cp == 0xA0 || cp == 0x202F || cp == 0x2007;

final _whiteSpace = RegExp(r'^\s$');

class _Paragraph {
  _Paragraph(this._text, this._context, this._fonts, this._scale, {bool? rtl}) {
    // Text without right-to-left letters keeps its order in every document,
    // as with `pw.Text`: '1 250,50 DA' would become 'DA 250,50 1'.
    final hasRtl = _chars.any((cp) =>
        bidiClassOf(cp) == BidiClass.AL || bidiClassOf(cp) == BidiClass.R);
    final levels = resolveLevels(_chars, rtl: hasRtl ? rtl : false);
    _rtl = rtl ?? levels.paragraph.isOdd;
    _levels = lineLevels(_chars, levels, 0, _chars.length);
    for (var i = 0; i < _chars.length; i++) {
      // Rule I1 still raises Arabic-Indic digits above a left-to-right text and
      // reverses their groups: '٠٥٥٥ ١٢' would become '١٢ ٠٥٥٥'.
      if (!hasRtl && _levels[i] > 0) _levels[i] = 0;
      if (_chars[i] == _zwnj || _chars[i] == _zwj) {
        _levels[i] =
            i == 0 || _levels[i - 1] < 0 ? levels.paragraph : _levels[i - 1];
      } else if (_isDirectionMark(_chars[i])) {
        _levels[i] = -1;
      }
    }
  }

  final SourceText _text;

  final pw.Context _context;
  final FontPicker _fonts;
  final double _scale;
  late final bool _rtl;

  /// Level of each character; -1 for those that are not drawn.
  late final List<int> _levels;

  List<int> get _chars => _text.chars;

  static bool _isDirectionMark(int cp) =>
      cp == 0x061C ||
      cp == 0x200E ||
      cp == 0x200F ||
      (cp >= 0x2066 && cp <= 0x2069);

  static bool _isBreakSpace(int cp) =>
      !_isNoBreakSpace(cp) && _whiteSpace.hasMatch(String.fromCharCode(cp));

  Iterable<ParagraphLine> lines(double maxWidth) sync* {
    final tokens = _tokens();
    if (tokens.every((t) => t.isSpace)) {
      final style = _text.style;
      yield ParagraphLine._empty(
          style.font!.getFont(_context).emptyLineHeight *
              style.fontSize! *
              _scale,
          style,
          rtl: _rtl);
      return;
    }
    var start = 0;
    bool fits(int end) =>
        _line(tokens.sublist(start, end)).width <= maxWidth + 0.00001;
    while (start < tokens.length) {
      var end = start;
      for (var i = start; i < tokens.length; i++) {
        if (tokens[i].isSpace) continue;
        if (!fits(i + 1)) break;
        end = i + 1;
      }
      if (end == start) {
        if (tokens[start].isSpace) {
          start++; // white space that leaves no room for the word after it
          continue;
        }
        // A word wider than the line. Its rest is measured only as far as it
        // fits, or a very long word would be shaped again for every line.
        final word = tokens[start];
        var part = _longestPart(word.start, word.end, maxWidth);
        while (part.end < word.end) {
          yield _line([part], wrapped: true);
          part = _longestPart(part.end, word.end, maxWidth);
        }
        tokens[start] = part;
        if (!fits(start + 1)) {
          end = start + 1; // a single letter
        } else {
          continue;
        }
      }
      final wrapped = tokens.skip(end).any((t) => !t.isSpace);
      if (!wrapped && fits(tokens.length)) end = tokens.length;
      yield _line(tokens.sublist(start, end), wrapped: wrapped);
      start = end;
      while (start < tokens.length && tokens[start].isSpace) {
        start++;
      }
    }
  }

  /// The longest part of the word from [start] to [end] that fits [maxWidth],
  /// but at least one letter with its marks.
  _Token _longestPart(int start, int end, double maxWidth) {
    final cuts = [
      for (var i = start + 1; i < end; i++)
        if (_levels[i] >= 0 && !_attaches(_chars[i])) i,
      end,
    ];
    var best = _word(start, cuts.first);
    // Double the length until it is too wide, then halve the difference.
    var low = 0, high = cuts.length, step = 1;
    while (high - low > 1) {
      final at = low + step < high ? low + step : (low + high) >> 1;
      final part = _word(start, cuts[at]);
      if (_line([part]).width <= maxWidth + 0.00001) {
        best = part;
        low = at;
        step *= 2;
      } else {
        high = at;
        step = high;
      }
    }
    return best;
  }

  ParagraphLine _line(List<_Token> tokens, {bool wrapped = false}) {
    final pieces = [for (final token in tokens) ...token.pieces];
    final order = visualOrder([for (final piece in pieces) piece._level]);
    return ParagraphLine._(
        [for (final i in order) pieces[i]], pieces.first.style,
        rtl: _rtl, wrapped: wrapped);
  }

  List<_Token> _tokens() {
    final tokens = <_Token>[];
    var i = 0;
    while (i < _chars.length) {
      if (_levels[i] < 0) {
        i++;
      } else if (_isBreakSpace(_chars[i])) {
        final space = _space(i, tokens.lastOrNull?.pieces.last);
        tokens.add((start: i, end: ++i, isSpace: true, pieces: [space]));
      } else {
        final start = i;
        while (i < _chars.length &&
            (_levels[i] < 0 || !_isBreakSpace(_chars[i]))) {
          i++;
        }
        final word = _word(start, i);
        if (word.pieces.isNotEmpty) tokens.add(word);
      }
    }
    return tokens;
  }

  /// The word from [start] to [end], cut wherever `pdf` would cut it, so that
  /// the order of the parts is ours.
  _Token _word(int start, int end) {
    final pieces = <LinePiece>[];
    var i = start;
    while (i < end) {
      final cp = _chars[i];
      if (_levels[i] < 0) {
        i++;
        continue;
      }
      if (_isNoBreakSpace(cp)) {
        pieces.add(_space(i++, pieces.lastOrNull));
        continue;
      }
      final run = [i++];
      // A word ligature makes ShapedFont read the whole word as reversed.
      while (!isWordLigature(cp) &&
          i < end &&
          (_levels[i] < 0 ||
              _levels[i] == _levels[run.first] &&
                  identical(_text.spans[i], _text.spans[run.first]) &&
                  !_isNoBreakSpace(_chars[i]) &&
                  !isWordLigature(_chars[i]))) {
        if (_levels[i] >= 0) run.add(i);
        i++;
      }
      // Cut again so that one font draws each piece, or none does.
      final style = _text.spans[run.first].style;
      for (var from = 0, to = 0; from < run.length; from = to) {
        to = run.length;
        while (to > from + 1 &&
            !_fonts.isSupported(
                [for (final c in run.getRange(from, to)) _chars[c]], style)) {
          to--;
        }
        final piece = _piece(run.sublist(from, to));
        if (piece.text.isNotEmpty) pieces.add(piece);
      }
    }
    return (start: start, end: end, isSpace: false, pieces: pieces);
  }

  LinePiece _space(int i, LinePiece? previous) {
    final source = _text.spans[i];
    // In the font of the word before it, so that both share a span.
    final style = previous != null &&
            identical(previous.source, source) &&
            !previous._alone
        ? previous.style
        : _fonts.styleFor(const [0x20], source.style);
    final unit = style.font!.getFont(_context).stringMetrics(' ').advanceWidth *
        style.fontSize! *
        _scale;
    return LinePiece._(' ', style, source, _levels[i],
        unit * style.wordSpacing! + style.letterSpacing!,
        isSpace: true, spaceUnit: unit);
  }

  /// The characters at [run], drawn by one font or by none.
  LinePiece _piece(List<int> run) {
    final source = _text.spans[run.first];
    final level = _levels[run.first];
    var chars = [for (final i in run) _chars[i]];
    if (!_fonts.isSupported(chars, source.style)) {
      final text = String.fromCharCodes(chars);
      final alone = pw.RichText(
          text: pw.TextSpan(
              text: text, style: source.style, baseline: source.baseline),
          softWrap: false,
          textDirection: pw.TextDirection.ltr,
          textScaleFactor: _scale)
        ..layout(_context, const pw.BoxConstraints());
      return LinePiece._(text, source.style, source, level, alone.box!.width,
          alone: true);
    }
    final style = _fonts.styleFor(chars, source.style);
    final font = style.font!.getFont(_context);
    if (chars.any(isArabicLetter)) {
      // Letters joined across a cut keep their joined shapes.
      if (chars.first != _zwj && _joinsBefore(run.first)) {
        chars.insert(0, _zwj);
      }
      if (chars.last != _zwj && _joinsBefore(run.last + 1)) chars.add(_zwj);
    } else if (level.isOdd) {
      chars = [for (final cp in chars.reversed) mirrorOf(cp)];
    }
    chars.removeWhere(
        (cp) => (cp == _zwj || cp == _zwnj) && !font.isRuneSupported(cp));
    final text = String.fromCharCodes(chars);
    final size = style.fontSize! * _scale;
    final metrics =
        font.stringMetrics(text, letterSpacing: style.letterSpacing! / size);
    return LinePiece._(text, style, source, level, metrics.advanceWidth * size);
  }

  /// Whether the letters on both sides of a cut before character [i] join.
  bool _joinsBefore(int i) {
    JoiningType type(int from, int step) {
      for (var k = from; k >= 0 && k < _chars.length; k += step) {
        final t = joiningTypeOf(_chars[k]);
        // Isolates break joining; other removed characters do not.
        final skipped = t == JoiningType.T ||
            _levels[k] < 0 && !(_chars[k] >= 0x2066 && _chars[k] <= 0x2069);
        if (!skipped) return t;
      }
      return JoiningType.U;
    }

    const left = {JoiningType.D, JoiningType.L, JoiningType.C};
    const right = {JoiningType.D, JoiningType.R, JoiningType.C};
    return left.contains(type(i - 1, -1)) && right.contains(type(i, 1));
  }
}
