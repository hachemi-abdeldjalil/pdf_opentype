import 'dart:typed_data';

import 'package:pdf_opentype/src/opentype/buffer.dart';
import 'package:pdf_opentype/src/opentype/font.dart';
import 'package:pdf_opentype/src/opentype/gsub.dart';
import 'package:pdf_opentype/src/opentype/reader.dart';
import 'package:test/test.dart';

import '../helpers.dart';

const maskInit = 1 << 7, maskFina = 1 << 2;

FontReader _words(List<int> w) {
  final b = ByteData(w.length * 2);
  for (var i = 0; i < w.length; i++) {
    b.setUint16(i * 2, w[i]);
  }
  return FontReader(b);
}

/// A GSUB with empty script/feature lists and the given lookup list words,
/// where lookup list offsets are relative to the lookup list at byte 14.
FontReader _gsub(List<int> lookupListWords) =>
    _words([0x0001, 0x0000, 10, 12, 14, 0, 0, ...lookupListWords]);

void main() {
  late OpenTypeFont font;
  late Gsub gsub;
  setUpAll(() {
    font = OpenTypeFont.parse(loadFont('NotoNaskhArabic-VF.ttf'));
    gsub = font.gsub!;
  });

  void applyFeature(String feature, GlyphBuffer buf, int mask) {
    for (final i in gsub.lookupIndices(
        script: 'arab', language: 'dflt', feature: feature)) {
      gsub.applyLookup(i, buf, mask: mask);
    }
  }

  // Expected glyph ids below come from hb-shape 15.2 on the same font files.
  test('ccmp then init and fina shape beh-beh like hb-shape', () {
    final beh = font.cmap.glyphFor(0x0628);
    final buf = GlyphBuffer(font,
        [GlyphInfo(beh, 0, mask: maskInit), GlyphInfo(beh, 1, mask: maskFina)]);
    applyFeature('ccmp', buf, maskAll);
    applyFeature('init', buf, maskInit);
    applyFeature('fina', buf, maskFina);
    expect(buf.glyphs.map((g) => g.gid), [19, 323, 15, 323]);
    expect(buf.glyphs.map((g) => g.cluster), [0, 0, 1, 1]);
  });

  test('init does not touch a glyph without the init mask', () {
    final beh = font.cmap.glyphFor(0x0628);
    final buf = GlyphBuffer(font, [GlyphInfo(beh, 0, mask: maskFina)]);
    applyFeature('ccmp', buf, maskAll);
    applyFeature('init', buf, maskInit);
    expect(buf.glyphs.map((g) => g.gid), [14, 323]);
  });

  test('rlig joins lam and alef into one ligature glyph (Tajawal)', () {
    final tajawal = OpenTypeFont.parse(loadFont('Tajawal-Regular.ttf'));
    final g = tajawal.gsub!;
    final buf = GlyphBuffer(tajawal, [
      GlyphInfo(tajawal.cmap.glyphFor(0x0644), 0, mask: maskInit),
      GlyphInfo(tajawal.cmap.glyphFor(0x0627), 1, mask: maskFina),
    ]);
    for (final (f, m) in [
      ('init', maskInit),
      ('fina', maskFina),
      ('rlig', maskAll)
    ]) {
      for (final i
          in g.lookupIndices(script: 'arab', language: 'dflt', feature: f)) {
        g.applyLookup(i, buf, mask: m);
      }
    }
    expect(buf.glyphs.map((x) => x.gid), [463]);
    expect(buf.glyphs[0].cluster, 0);
    expect(buf.glyphs[0].ligId, isNot(0));
  });

  test('every subtable of an extension lookup is resolved', () {
    const a = 10, b = 11;
    // lookup 0 at 18: type 7, 2 extension subtables at 28 and 36, each
    // wrapping a single-substitution format 1 (delta 100) at 44 and 50,
    // whose coverages sit at 56 and 62.
    final r = _gsub([
      1, 4, // lookup list
      7, 0, 2, 10, 18, // lookup 0
      1, 1, 0, 16, // extension 1 -> 44
      1, 1, 0, 14, // extension 2 -> 50
      1, 12, 100, // single subst at 44, coverage at 56
      1, 12, 100, // single subst at 50, coverage at 62
      1, 1, a, // coverage at 56
      1, 1, b, // coverage at 62
    ]);
    final g = Gsub(r, 0);
    expect(g.lookup(0).type, 1);
    final buf = GlyphBuffer(font, [GlyphInfo(a, 0), GlyphInfo(b, 1)]);
    g.applyLookup(0, buf);
    expect(buf.glyphs.map((x) => x.gid), [a + 100, b + 100]);
  });

  test('a malformed subtable is skipped without throwing', () {
    // lookup 0 at 18: type 1, flag 0, 1 subtable at +8 → subtable at 26:
    // format 2 with a coverage offset far past the end of the data.
    final r = _gsub([1, 4, 1, 0, 1, 8, 2, 0x7FF0, 1, 99]);
    final g = Gsub(r, 0);
    final buf = GlyphBuffer(font, [GlyphInfo(5, 0)]);
    expect(() => g.applyLookup(0, buf), returnsNormally);
    expect(buf.glyphs[0].gid, 5);
  });

  test('chaining context format 3 substitutes only in context', () {
    const a = 10, b = 11, c = 12, d = 13;
    // lookup list at 14: 2 lookups at 20 and 28.
    // lookup 0 (20): type 6, subtable at 48.  lookup 1 (28): type 1, subtable at 36.
    // subtable 1 (36): format 1, coverage at 42 (rel 6), delta 2.  coverage (42): [1,1,b].
    // chain (48): fmt 3, 1 backtrack cov (rel 20 → 68), 1 input cov (rel 26 → 74),
    // 1 lookahead cov (rel 32 → 80), 1 record (seq 0, lookup 1).
    final r = _gsub([
      2, 6, 14, // lookup list
      6, 0, 1, 28, // lookup 0
      1, 0, 1, 8, // lookup 1
      1, 6, 2, // single subst fmt 1 at 36
      1, 1, b, // coverage at 42
      3, 1, 20, 1, 26, 1, 32, 1, 0, 1, // chain fmt 3 at 48
      1, 1, a, // 68
      1, 1, b, // 74
      1, 1, c, // 80
    ]);
    final g = Gsub(r, 0);
    final inContext =
        GlyphBuffer(font, [GlyphInfo(a, 0), GlyphInfo(b, 1), GlyphInfo(c, 2)]);
    g.applyLookup(0, inContext);
    expect(inContext.glyphs.map((x) => x.gid), [a, d, c]);

    final noBacktrack = GlyphBuffer(font, [GlyphInfo(b, 0), GlyphInfo(c, 1)]);
    g.applyLookup(0, noBacktrack);
    expect(noBacktrack.glyphs.map((x) => x.gid), [b, c]);
  });
}
