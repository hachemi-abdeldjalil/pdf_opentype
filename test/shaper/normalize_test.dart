import 'package:pdf_opentype/src/opentype/cmap.dart';
import 'package:pdf_opentype/src/opentype/font.dart';
import 'package:pdf_opentype/src/shaper/normalize.dart';
import 'package:test/test.dart';

import '../helpers.dart';

void main() {
  late Cmap naskh;
  setUpAll(() => naskh = OpenTypeFont.parse(loadFont('NotoNaskhArabic-VF.ttf')).cmap);

  test('reorders marks by combining class, keeping equal classes stable', () {
    expect(normalizeArabic([0x0628, 0x0651, 0x064E], naskh), [0x0628, 0x064E, 0x0651]);
    expect(normalizeArabic([0x0628, 0x064E, 0x0651, 0x0633], naskh), [0x0628, 0x064E, 0x0651, 0x0633]);
  });

  test('composes alef + madda when the font has alef madda', () {
    expect(normalizeArabic([0x0627, 0x0653], naskh), [0x0622]);
    expect(normalizeArabic([0x0648, 0x0654, 0x064E], naskh), [0x0624, 0x064E]);
  });

  test('leaves the pair decomposed when the font lacks the composed glyph', () {
    final fake = Cmap.fromMap({0x0627: 5, 0x0653: 6});
    expect(normalizeArabic([0x0627, 0x0653], fake), [0x0627, 0x0653]);
  });
}
