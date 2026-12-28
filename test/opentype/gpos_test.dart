import 'dart:typed_data';

import 'package:pdf_opentype/src/opentype/buffer.dart';
import 'package:pdf_opentype/src/opentype/font.dart';
import 'package:pdf_opentype/src/opentype/gpos.dart';
import 'package:pdf_opentype/src/opentype/reader.dart';
import 'package:test/test.dart';

import '../helpers.dart';

FontReader _words(List<int> w) {
  final b = ByteData(w.length * 2);
  for (var i = 0; i < w.length; i++) {
    b.setUint16(i * 2, w[i]);
  }
  return FontReader(b);
}

/// A GPOS with empty script/feature lists and a lookup list at byte 14.
FontReader _gpos(List<int> lookupListWords) =>
    _words([0x0001, 0x0000, 10, 12, 14, 0, 0, ...lookupListWords]);

void main() {
  test('mark lookups attach fatha to the initial beh skeleton (Noto Naskh)',
      () {
    final font = OpenTypeFont.parse(loadFont('NotoNaskhArabic-VF.ttf'));
    final gpos = font.gpos!;
    // 19 is the init form of the beh skeleton (see gsub_test).
    final buf = GlyphBuffer(
        font, [GlyphInfo(19, 0), GlyphInfo(font.cmap.glyphFor(0x064E), 1)]);
    for (final i in gpos.lookupIndices(
        script: 'arab', language: 'dflt', feature: 'mark')) {
      gpos.applyLookup(i, buf);
    }
    Gpos.finishOffsets(buf);
    final fatha = buf.glyphs[1];
    expect(fatha.attachType, 1);
    expect(fatha.attachChain, -1);
    expect(fatha.yOffset, isNot(0));
    expect(buf.glyphs[0].attachType, 0);
  });

  test('kern makes AV tighter (Cairo)', () {
    final font = OpenTypeFont.parse(loadFont('Cairo-VF.ttf'));
    final gpos = font.gpos!;
    final buf = GlyphBuffer(font, [
      GlyphInfo(font.cmap.glyphFor(0x41), 0),
      GlyphInfo(font.cmap.glyphFor(0x56), 1)
    ]);
    for (final i in gpos.lookupIndices(
        script: 'latn', language: 'dflt', feature: 'kern')) {
      gpos.applyLookup(i, buf);
    }
    expect(buf.glyphs[0].xAdvance, lessThan(0));
  });

  test('single adjustment format 1 adds xAdvance to covered glyphs', () {
    // lookup 0 at 18: type 1, 1 subtable at 26: format 1, coverage at +8,
    // valueFormat 0x0004, xAdvance -50. coverage (34): format 1, [7].
    final r = _gpos([1, 4, 1, 0, 1, 8, 1, 8, 0x0004, 0xFFCE, 1, 1, 7]);
    final gpos = Gpos(r, 0);
    final font = OpenTypeFont.parse(loadFont('Tajawal-Regular.ttf'));
    final buf = GlyphBuffer(font,
        [GlyphInfo(7, 0)..xAdvance = 600, GlyphInfo(8, 1)..xAdvance = 600]);
    gpos.applyLookup(0, buf);
    expect(buf.glyphs[0].xAdvance, 550);
    expect(buf.glyphs[1].xAdvance, 600);
  });

  test('a truncated subtable is skipped without throwing', () {
    // Same lookup, but the coverage offset points past the end of the data.
    final r = _gpos([1, 4, 1, 0, 1, 8, 1, 0x7000, 0x0004, 0xFFCE]);
    final gpos = Gpos(r, 0);
    final font = OpenTypeFont.parse(loadFont('Tajawal-Regular.ttf'));
    final buf = GlyphBuffer(font, [GlyphInfo(7, 0)..xAdvance = 600]);
    expect(() => gpos.applyLookup(0, buf), returnsNormally);
    expect(buf.glyphs[0].xAdvance, 600);
  });

  test('finishOffsets carries a base offset onto its attached mark', () {
    final font = OpenTypeFont.parse(loadFont('Tajawal-Regular.ttf'));
    final base = GlyphInfo(7, 0)
      ..xOffset = 30
      ..yOffset = -20;
    final mark = GlyphInfo(8, 1)
      ..attachType = 1
      ..attachChain = -1
      ..xOffset = 5
      ..yOffset = 100;
    final buf = GlyphBuffer(font, [base, mark]);
    Gpos.finishOffsets(buf);
    expect(mark.xOffset, 35);
    expect(mark.yOffset, 80);
  });
}
