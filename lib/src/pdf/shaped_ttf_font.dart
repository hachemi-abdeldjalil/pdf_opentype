import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:pdf/pdf.dart';

import '../opentype/font.dart';
import '../shaper/script.dart';
import '../shaper/shaped_glyph.dart';
import '../shaper/shaper.dart';
import '../shaper/unicode_data.dart';
import 'composed_font.dart';
import 'pdf_word.dart';
import 'stream_tail.dart';

/// Glyphs drawn for one cluster, and the characters they stand for, both in
/// visual order.
typedef _Cluster = ({List<ShapedGlyph> glyphs, List<int> text});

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
  }

  /// The OpenType tables used for shaping.
  final OpenTypeFont openType;

  ComposedTtf? _font;

  @override
  ComposedTtf get font => _font ??= ComposedTtf(super.font.bytes);

  // CID by glyph and text; the code point of each CID in readers; glyphs
  // embedded as they are (the subset writer loses a glyph used twice).
  final _cids = <String, int>{};
  final _text = <int>[0];
  final _direct = <int>{0};

  final _cache = <String, List<_Cluster>>{};
  static const _cacheSize = 512;

  /// Glyphs of [text] in visual order, from an LRU cache.
  List<ShapedGlyph> shaped(String text) =>
      [for (final c in _clusters(text)) ...c.glyphs];

  List<_Cluster> _clusters(String text) {
    final hit = _cache.remove(text);
    if (hit != null) return _cache[text] = hit;
    final entry = _cache[text] = _shape(normalizePdfWord(text));
    if (_cache.length > _cacheSize) _cache.remove(_cache.keys.first);
    return entry;
  }

  static List<_Cluster> _byCluster(ShapeResult result) {
    final out = <_Cluster>[];
    int? cluster;
    for (final g in result.glyphs) {
      if (g.cluster != cluster) out.add((glyphs: [], text: []));
      cluster = g.cluster;
      out.last.glyphs.add(g);
      out.last.text.addAll(result.rtl ? g.sourceChars.reversed : g.sourceChars);
    }
    return out;
  }

  List<_Cluster> _shape(PdfWord w) {
    if (!w.fromVisual && !w.logical.any(isArabicLetter)) {
      // Numbers, Latin and punctuation: pdf already put them in drawing order.
      return _byCluster(
          shapeCodePoints(openType, w.logical, script: Script.other));
    }
    // Number and Latin runs keep their reading order inside the RTL word.
    final runs = splitRuns(w.logical).reversed;
    return [
      for (final run in runs)
        ..._byCluster(shapeCodePoints(openType, run.chars,
            script: run.ltr ? Script.other : Script.arabic)),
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

  /// The CID drawing [parts] and read as [text]. A single part keeps its own
  /// advance unless [advance] is given.
  int _cid(List<({int gid, int x, int y})> parts, int text, [int? advance]) =>
      _cids.putIfAbsent('$parts/$text/$advance', () {
        final gid = advance == null ? parts.single.gid : null;
        final glyph = gid != null && _direct.add(gid)
            ? gid
            : font.add(parts, advance: advance ?? openType.hmtx.advance(gid!));
        final cid = _text.length;
        // Outside Unicode, so it never hides a character of the font.
        font.charToGlyphIndexMap[0x110000 + cid] = glyph;
        unicodeCMap.cmap.add(0x110000 + cid);
        _text.add(text);
        return cid;
      });

  @override
  void prepare() {
    font.seal();
    final cmap = unicodeCMap.cmap;
    cmap.setAll(1, [for (var i = 1; i < cmap.length; i++) 0x110000 + i]);
    super.prepare();
    // The subset is built; what is left to write is ToUnicode.
    cmap.setAll(0, _text);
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
  ///
  /// Every character gets one CID in drawing order, like in any other font,
  /// so copy and search work wherever they do for `PdfTtfFont`.
  @override
  void putText(Object stream, String text) {
    final s = stream as dynamic;
    final upem = unitsPerEm.toDouble();
    double? spacing;
    final buf = StringBuffer();
    var open = false;
    void hex(int cid) {
      if (!open) buf.write('<');
      open = true;
      buf.write(cid.toRadixString(16).padLeft(4, '0'));
    }

    for (final c in _clusters(text)) {
      final chars = c.text.isEmpty ? const [0x200B] : c.text;
      final parts = <({int gid, int x, int y})>[];
      var pen = 0, spaced = 0;
      for (final g in c.glyphs) {
        parts.add((gid: g.gid, x: pen + g.xOffset, y: g.yOffset));
        pen += g.xAdvance;
        if (g.xAdvance != 0) spaced++;
      }
      var back = 0.0;
      if (chars.length == 1 &&
          parts.length == 1 &&
          parts[0].x == 0 &&
          parts[0].y == 0) {
        hex(_cid(parts, chars[0]));
        back = (openType.hmtx.advance(parts[0].gid) - pen) * 1000 / upem;
      } else {
        // The first CID draws the cluster; empty ones carry the other
        // characters of a ligature and share its width.
        final share = pen ~/ chars.length;
        hex(_cid(parts, chars[0], pen - share * (chars.length - 1)));
        for (final ch in chars.skip(1)) {
          hex(_cid(const [], ch, share));
        }
      }
      if (chars.length != spaced) {
        // pdf's letter spacing follows every CID; keep it to the glyphs that
        // advance, as stringMetrics counts it.
        if (spacing == null) {
          final Uint8List out = s.output();
          final state =
              readTextState(out.sublist(math.max(0, out.length - 200)));
          spacing = state.fontSize > 0
              ? state.charSpacing * 1000 / state.fontSize
              : 0;
        }
        back += (chars.length - spaced) * spacing;
      }
      if (back != 0) {
        buf.write('> ${_num(back)} ');
        open = false;
      }
    }
    if (open) buf.write('>');
    s.putBytes(latin1.encode(buf.toString()));
  }
}
