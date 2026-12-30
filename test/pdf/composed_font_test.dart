import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf_opentype/src/pdf/composed_font.dart';
import 'package:test/test.dart';

import '../helpers.dart';

void main() {
  late ComposedTtf font;
  late int beh, fatha;
  setUp(() {
    font = ComposedTtf(loadFont('Tajawal-Regular.ttf'));
    beh = font.charToGlyphIndexMap[0x0628]!;
    fatha = font.charToGlyphIndexMap[0x064E]!;
  });

  /// The four bounds of a glyph header.
  List<int> bounds(int gid) {
    final d = font.readGlyph(gid).data;
    final b = ByteData.sublistView(d);
    return [for (var i = 0; i < 4; i++) b.getInt16(2 + i * 2)];
  }

  test('an added glyph draws its parts where they were placed', () {
    final i = font.add([(gid: fatha, x: -30, y: 200)], advance: 0);
    expect(i, font.numGlyphs);
    final [x0, y0, x1, y1] = bounds(fatha);
    expect(bounds(i), [x0 - 30, y0 + 200, x1 - 30, y1 + 200]);
    expect(font.readGlyph(i).compounds, [fatha]);
    expect(font.glyphInfoMap[i]!.advanceWidth, 0);
  });

  test('the bounds of several parts enclose them all', () {
    final i = font.add([(gid: beh, x: 0, y: 0), (gid: fatha, x: 10, y: 300)],
        advance: 500);
    expect(bounds(i)[1], bounds(beh)[1]);
    expect(bounds(i)[3], bounds(fatha)[3] + 300);
  });

  test('seal gives real and added glyphs their metrics', () {
    int metric(int gid, int at) => font.bytes
        .getInt16(font.tableOffsets[TtfParser.hmtx_table]! + gid * 4 + at);
    final behMetrics = [metric(beh, 0), metric(beh, 2)];
    final i = font.add([(gid: fatha, x: -30, y: 200)], advance: 7);
    for (var pass = 0; pass < 2; pass++) {
      font.seal();
      expect([metric(beh, 0), metric(beh, 2)], behMetrics);
      expect([metric(i, 0), metric(i, 2)], [7, bounds(i)[0]]);
      expect(font.numOfLongHorMetrics, i + 1);
    }
  });

  test('empty glyphs stay empty', () {
    final space = font.charToGlyphIndexMap[0x20]!;
    expect(font.readGlyph(space).data, isEmpty);
    final i = font.add([(gid: space, x: 5, y: 5)], advance: 100);
    expect(font.readGlyph(i).data, isEmpty);
  });
}
