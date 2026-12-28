import 'package:pdf_opentype/src/opentype/buffer.dart';
import 'package:pdf_opentype/src/opentype/font.dart';
import 'package:pdf_opentype/src/opentype/layout_common.dart';
import 'package:test/test.dart';

import '../helpers.dart';

void main() {
  late OpenTypeFont font;
  late int beh, fatha, alef;
  setUpAll(() {
    font = OpenTypeFont.parse(loadFont('NotoNaskhArabic-VF.ttf'));
    beh = font.cmap.glyphFor(0x0628);
    fatha = font.cmap.glyphFor(0x064E);
    alef = font.cmap.glyphFor(0x0627);
  });

  group('Gdef', () {
    test('classifies marks and bases', () {
      expect(font.gdef, isNotNull);
      expect(font.gdef!.glyphClass(fatha), 3);
      expect(font.gdef!.glyphClass(alef), 1);
      // Fonts may leave some bases unclassified (Noto Naskh does for beh).
      expect(font.gdef!.glyphClass(beh), isNot(3));
    });
  });

  group('GlyphBuffer', () {
    GlyphBuffer buffer() => GlyphBuffer(font, [
          GlyphInfo(beh, 0),
          GlyphInfo(fatha, 1),
          GlyphInfo(alef, 2),
        ]);

    test('fills glyph classes from GDEF', () {
      expect(buffer().glyphs[1].glyphClass, 3);
    });

    test('skips marks when the lookup ignores them', () {
      final lookup = LookupTable(
          type: 1, flag: lookupFlagIgnoreMarks, subtableOffsets: const []);
      final b = buffer();
      expect(b.next(0, lookup), 2);
      expect(b.prev(2, lookup), 0);
      expect(b.next(2, lookup), -1);
      expect(b.prev(0, lookup), -1);
    });

    test('does not skip when the flag is clear', () {
      final lookup = LookupTable(type: 1, flag: 0, subtableOffsets: const []);
      expect(buffer().next(0, lookup), 1);
    });

    test('merge sets every cluster in the range to the minimum', () {
      final b = buffer()..merge(0, 3);
      expect(b.glyphs.map((g) => g.cluster), [0, 0, 0]);
    });

    test('replaceRange keeps the first cluster and refreshes classes', () {
      final b = buffer()..replaceRange(0, 2, [alef]);
      expect(b.glyphs.length, 2);
      expect(b.glyphs[0].gid, alef);
      expect(b.glyphs[0].cluster, 0);
      expect(b.glyphs[0].glyphClass, 1);
      expect(b.glyphs[1].gid, alef);
    });

    test('replace swaps a glyph and its class', () {
      final b = buffer()..replace(1, alef);
      expect(b.glyphs[1].gid, alef);
      expect(b.glyphs[1].glyphClass, 1);
      expect(b.glyphs[1].cluster, 1);
    });
  });
}
