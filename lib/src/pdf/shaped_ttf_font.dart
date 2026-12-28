import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:pdf/pdf.dart';

import '../opentype/font.dart';
import '../shaper/script.dart';
import '../shaper/shaped_glyph.dart';
import '../shaper/shaper.dart';
import '../shaper/unicode_data.dart';
import 'pdf_word.dart';
import 'stream_tail.dart';
import 'synthetic_cmap.dart';

/// A `pdf` TrueType font that shapes text with OpenType layout before
/// emitting it, as a Type0 / Identity-H font.
class ShapedTtfFont extends PdfTtfFont {
  /// Parses [bytes] for shaping and registers the font with [pdfDocument].
  ShapedTtfFont(super.pdfDocument, super.bytes, {super.protect})
      : openType = OpenTypeFont.parse(bytes) {
    if (subtype != '/Type0') {
      throw UnsupportedError(
          'ShapedTtfFont needs the Type0 font path; PdfSettings.simpleTrueTypeFonts must be false');
    }
    _synthetic = SyntheticCmap(font);
  }

  /// The OpenType tables used for shaping.
  final OpenTypeFont openType;

  late final SyntheticCmap _synthetic;
  final _cache = <String, ({List<ShapedGlyph> glyphs, List<int> logical})>{};
  static const _cacheSize = 512;

  /// Glyphs of [text] in visual order, from an LRU cache.
  List<ShapedGlyph> shaped(String text) => _entry(text).glyphs;

  ({List<ShapedGlyph> glyphs, List<int> logical}) _entry(String text) {
    final hit = _cache.remove(text);
    if (hit != null) return _cache[text] = hit;
    final w = normalizePdfWord(text);
    final entry = (glyphs: _shape(w), logical: w.logical);
    _cache[text] = entry;
    if (_cache.length > _cacheSize) _cache.remove(_cache.keys.first);
    return entry;
  }

  List<ShapedGlyph> _shape(PdfWord w) {
    if (!w.fromVisual && !w.logical.any(isArabicLetter)) {
      // Numbers, Latin and punctuation: pdf already put them in drawing order.
      return shapeCodePoints(openType, w.logical, script: Script.other).glyphs;
    }
    // Number and Latin runs keep their reading order inside the RTL word.
    final runs = splitRuns(w.logical).reversed;
    return [
      for (final run in runs)
        ...shapeCodePoints(openType, run.chars,
                script: run.ltr ? Script.other : Script.arabic)
            .glyphs,
    ];
  }

  @override
  PdfFontMetrics glyphMetrics(int charCode) {
    final g = font.charToGlyphIndexMap[charCode];
    return g == null
        ? PdfFontMetrics.zero
        : font.glyphInfoMap[g] ?? PdfFontMetrics.zero;
  }

  @override
  bool isRuneSupported(int charCode) {
    if (openType.cmap.has(charCode)) return true;
    if (charCode == 0x200C || charCode == 0x200D) return true;
    final pf = presentationFormTable[charCode];
    return pf != null &&
        pf.chars.every((c) => c == 0x20 || openType.cmap.has(c));
  }

  @override
  PdfFontMetrics stringMetrics(String s, {double letterSpacing = 0}) {
    if (s.isEmpty) return PdfFontMetrics.zero;
    final glyphs = shaped(s);
    final upem = unitsPerEm.toDouble();
    var pen = 0.0, advance = 0.0;
    double? left, right, top, bottom, leftBearing;
    for (final g in glyphs) {
      final m = font.glyphInfoMap[g.gid];
      if (m != null && m.width > 0) {
        final dx = pen + g.xOffset / upem, dy = g.yOffset / upem;
        left = math.min(left ?? double.infinity, dx + m.left);
        right = math.max(right ?? -double.infinity, dx + m.right);
        top = math.min(top ?? double.infinity, dy + m.top);
        bottom = math.max(bottom ?? -double.infinity, dy + m.bottom);
        leftBearing ??= dx + m.leftBearing;
      }
      final a = g.xAdvance / upem + (g.xAdvance != 0 ? letterSpacing : 0);
      pen += a;
      advance += a;
    }
    return PdfFontMetrics(
      left: left ?? 0,
      top: top ?? 0,
      right: right ?? advance,
      bottom: bottom ?? 0,
      ascent: ascent,
      descent: descent,
      advanceWidth: advance,
      leftBearing: leftBearing ?? 0,
    );
  }

  int _cid(ShapedGlyph g) {
    final cp = _synthetic.codePointFor(g.gid, g.sourceChars, g.form);
    var cid = unicodeCMap.cmap.indexOf(cp);
    if (cid == -1) {
      cid = unicodeCMap.cmap.length;
      unicodeCMap.cmap.add(cp);
    }
    return cid;
  }

  static String _num(double v) {
    if (v == v.roundToDouble()) return v.toInt().toString();
    var s = v.toStringAsFixed(4);
    while (s.endsWith('0')) {
      s = s.substring(0, s.length - 1);
    }
    return s;
  }

  /// Writes the shaped glyphs of [text] into the open `[ ... ]TJ` array of
  /// [stream] (a `PdfStream`, untyped because `pdf` does not export it).
  @override
  void putText(Object stream, String text) {
    final s = stream as dynamic;
    final entry = _entry(text);
    final glyphs = entry.glyphs;
    final upem = unitsPerEm.toDouble();
    final needsState = glyphs.any((g) => g.yOffset != 0 || g.xAdvance == 0);
    TextState state = const TextState(fontSize: 0, charSpacing: 0, rise: 0);
    if (needsState) {
      final Uint8List out = s.output();
      state = readTextState(out.sublist(math.max(0, out.length - 200)));
    }
    // ActualText carries the logical word, so copy and search give the
    // text whatever glyph the font chose for it.
    final buf = StringBuffer(']TJ /Span <</ActualText <FEFF');
    for (final cp in entry.logical) {
      for (final u in String.fromCharCode(cp).codeUnits) {
        buf.write(u.toRadixString(16).toUpperCase().padLeft(4, '0'));
      }
    }
    buf.write('>>> BDC [');
    var open = false;
    void number(double v) {
      if (open) {
        buf.write('>');
        open = false;
      }
      buf.write(' ${_num(v)} ');
    }

    void hex(int cid) {
      if (!open) {
        buf.write('<');
        open = true;
      }
      buf.write(cid.toRadixString(16).padLeft(4, '0'));
    }

    for (final g in glyphs) {
      final cid = _cid(g);
      final dx = g.xOffset * 1000 / upem;
      final declared = font.glyphInfoMap[g.gid]?.advanceWidth ?? 0;
      final advanceDiff = declared * 1000 - g.xAdvance * 1000 / upem;
      if (dx != 0) number(-dx);
      if (g.yOffset != 0 && state.fontSize > 0) {
        if (open) buf.write('>');
        open = false;
        final rise = state.rise + g.yOffset * state.fontSize / upem;
        buf.write(
            ']TJ ${_num(rise)} Ts [<${cid.toRadixString(16).padLeft(4, '0')}>]TJ ${_num(state.rise)} Ts [');
      } else {
        hex(cid);
      }
      if (dx != 0) number(dx);
      if (advanceDiff != 0) number(advanceDiff);
      if (g.xAdvance == 0 && state.charSpacing != 0 && state.fontSize > 0) {
        number(state.charSpacing * 1000 / state.fontSize);
      }
    }
    if (open) buf.write('>');
    buf.write(']TJ EMC [');
    s.putBytes(latin1.encode(buf.toString()));
  }
}
