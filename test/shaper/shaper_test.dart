import 'dart:typed_data';

import 'package:pdf_opentype/pdf_opentype.dart';
import 'package:test/test.dart';

import '../helpers.dart';

/// A copy of [data] whose `GSUB` table directory entry is renamed so the
/// parser no longer finds it.
ByteData withoutGsub(ByteData data) {
  final copy = Uint8List.fromList(
      data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes));
  final view = ByteData.sublistView(copy);
  final n = view.getUint16(4);
  for (var i = 0; i < n; i++) {
    final rec = 12 + i * 16;
    if (String.fromCharCodes(copy.sublist(rec, rec + 4)) == 'GSUB') {
      copy.setAll(rec, 'XXXX'.codeUnits);
    }
  }
  return view;
}

void main() {
  late OpenTypeFont naskh;
  setUpAll(
      () => naskh = OpenTypeFont.parse(loadFont('NotoNaskhArabic-VF.ttf')));

  test('a character the font lacks shapes to glyph 0 without throwing', () {
    final r = naskh.shape('ب\u{1F600}');
    expect(r.glyphs.length, greaterThanOrEqualTo(2));
    expect(r.glyphs.map((g) => g.gid), contains(0));
    expect(r.rtl, isTrue);
  });

  test('empty text shapes to nothing', () {
    expect(naskh.shape('').glyphs, isEmpty);
    expect(naskh.shape('').totalAdvance, 0);
  });

  test('Latin text is shaped left to right with hmtx advances', () {
    final r = naskh.shape('Ta');
    expect(r.rtl, isFalse);
    expect(r.glyphs.map((g) => g.gid),
        [naskh.cmap.glyphFor(0x54), naskh.cmap.glyphFor(0x61)]);
    expect(r.totalAdvance, greaterThan(0));
  });

  test('source characters and forms follow the logical text', () {
    final r = naskh.shape('با');
    // Visual order: alef first, then the beh glyphs.
    expect(r.glyphs.first.sourceChars, [0x0627]);
    expect(r.glyphs.first.form, ArabicForm.fina);
    expect(r.glyphs.last.form, ArabicForm.init);
    expect(r.glyphs.expand((g) => g.sourceChars).toSet(), {0x0628, 0x0627});
  });

  test('a font without GSUB falls back to presentation forms', () {
    final font =
        OpenTypeFont.parse(withoutGsub(loadFont('NotoNaskhArabic-VF.ttf')));
    expect(font.gsub, isNull);
    final r = font.shape('بسم');
    expect(r.glyphs.map((g) => g.gid),
        [0xFEE2, 0xFEB4, 0xFE91].map(font.cmap.glyphFor));
    expect(font.shape('لا').glyphs.map((g) => g.gid),
        [font.cmap.glyphFor(0xFEFB)]);
  });

  test('exports are reachable from the package library', () {
    expect(packageVersion, isNotEmpty);
    expect(Script.values, contains(Script.arabic));
    expect(() => OpenTypeFont.parse(ByteData(4)),
        throwsA(isA<UnsupportedFontError>()));
  });

  test('brackets are mirrored in right-to-left runs', () {
    final font = OpenTypeFont.parse(loadFont('Amiri-Regular.ttf'));
    final gs = font.shape('(سلام)').glyphs;
    expect(gs.first.gid, font.cmap.glyphFor(0x28));
    expect(gs.last.gid, font.cmap.glyphFor(0x29));
  });
}
