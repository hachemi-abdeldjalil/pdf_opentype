import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../shaper/joining.dart';
import '../shaper/unicode_data.dart';
import 'pdf_word.dart';
import 'shaped_ttf_font.dart';

const _zwnj = 0x200C, _zwj = 0x200D;

/// Whether [cp] belongs to the letter before it: a mark, ZWNJ or ZWJ.
bool _attaches(int cp) =>
    cp == _zwnj ||
    cp == _zwj ||
    combiningClassTable.containsKey(cp) ||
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
  final paragraphs = [SourceText()];
  root.visitChildren((span, style, annotation) {
    if (span is! pw.TextSpan) {
      throw UnsupportedError(
          'ArabicText cannot hold a ${span.runtimeType}; use pw.RichText for '
          'text with widgets in it.');
    }
    final source = SourceSpan(style!, annotation, span.baseline);
    for (final cp in span.text!.runes) {
      final SourceText(:chars, :spans) = paragraphs.last;
      if (cp == 0x0A) {
        if (chars.isNotEmpty && chars.last == 0x0D) {
          chars.removeLast();
          spans.removeLast();
        }
        paragraphs.add(SourceText());
        continue;
      }
      final letters = isWordLigature(cp)
          ? null
          : presentationFormTable[cp]?.chars.where((c) => c != 0x20);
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
        for (final t in text)
          for (final span in t.spans) span.style,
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
