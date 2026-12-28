import 'package:pdf/pdf.dart';
import 'package:pdf_opentype/src/pdf/synthetic_cmap.dart';
import 'package:pdf_opentype/src/shaper/joining.dart';
import 'package:test/test.dart';

import '../helpers.dart';

void main() {
  late TtfParser parser;
  late SyntheticCmap cmap;
  setUp(() {
    parser = TtfParser(loadFont('Tajawal-Regular.ttf'));
    cmap = SyntheticCmap(parser);
  });

  test('a letter in a positional form gets its presentation form', () {
    expect(cmap.codePointFor(441, [0x0628], ArabicForm.init), 0xFE91);
    expect(parser.charToGlyphIndexMap[0xFE91], 441);
  });

  test('lam-alef gets the ligature presentation form', () {
    expect(cmap.codePointFor(463, [0x0644, 0x0627], ArabicForm.isol), 0xFEFB);
    expect(parser.charToGlyphIndexMap[0xFEFB], 463);
  });

  test('a second glyph for the same form goes to the private use area', () {
    expect(cmap.codePointFor(100, [0x0628], ArabicForm.medi), 0xFE92);
    final pua = cmap.codePointFor(101, [0x0628], ArabicForm.medi);
    expect(pua, inInclusiveRange(0xE000, 0xF8FF));
    expect(cmap.codePointFor(101, [0x0628], ArabicForm.medi), pua);
    expect(parser.charToGlyphIndexMap[pua], 101);
  });

  test('a glyph the cmap already maps from its source keeps that code point',
      () {
    final space = parser.charToGlyphIndexMap[0x20]!;
    expect(cmap.codePointFor(space, [0x20], ArabicForm.none), 0x20);
    final fatha = parser.charToGlyphIndexMap[0x064E]!;
    expect(cmap.codePointFor(fatha, [0x064E], ArabicForm.none), 0x064E);
  });

  test('glyphs without source characters go to the private use area', () {
    final a = cmap.codePointFor(900, [], ArabicForm.init);
    final b = cmap.codePointFor(901, [], ArabicForm.init);
    expect(a, inInclusiveRange(0xE000, 0xF8FF));
    expect(b, a + 1);
  });
}
