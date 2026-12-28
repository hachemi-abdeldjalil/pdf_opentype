import 'dart:math';
import 'dart:typed_data';

import 'package:pdf_opentype/src/opentype/font.dart';
import 'package:test/test.dart';

import '../helpers.dart';

void main() {
  for (final file in fontFiles) {
    group(file, () {
      late OpenTypeFont font;
      setUpAll(() => font = OpenTypeFont.parse(loadFont(file)));

      test('has sane header values', () {
        expect(font.unitsPerEm, anyOf(1000, 2048));
        expect(font.numGlyphs, greaterThan(100));
        expect(font.tables.containsKey('GSUB'), isTrue);
      });

      test('cmap maps beh and not emoji', () {
        expect(font.cmap.glyphFor(0x0628), isNot(0));
        expect(font.cmap.has(0x0628), isTrue);
        expect(font.cmap.glyphFor(0x1F600), 0);
        expect(font.cmap.has(0x1F600), isFalse);
      });

      test('hmtx gives the space an advance', () {
        expect(font.hmtx.advance(font.cmap.glyphFor(0x0020)), greaterThan(0));
      });
    });
  }

  test('CFF fonts are refused with a clear message', () {
    final bytes = Uint8List(64)..setAll(0, 'OTTO'.codeUnits);
    expect(
      () => OpenTypeFont.parse(bytes.buffer.asByteData()),
      throwsA(isA<UnsupportedFontError>()
          .having((e) => e.message, 'message', contains('CFF'))),
    );
  });

  test('garbage is refused', () {
    final bytes = Uint8List.fromList(List.generate(12, (i) => i * 7 + 3));
    expect(() => OpenTypeFont.parse(bytes.buffer.asByteData()),
        throwsA(isA<UnsupportedFontError>()));
  });

  test('a truncated font throws UnsupportedFontError', () {
    final b = loadFont('Tajawal-Regular.ttf');
    final half = b.buffer.asUint8List(b.offsetInBytes, b.lengthInBytes ~/ 2);
    expect(
        () => OpenTypeFont.parse(Uint8List.fromList(half).buffer.asByteData()),
        throwsA(isA<UnsupportedFontError>()));
  });

  test('damaged layout tables never throw and never explode', () {
    final b = loadFont('Tajawal-Regular.ttf');
    final good = OpenTypeFont.parse(b);
    final ranges = [
      for (final t in ['GDEF', 'GSUB', 'GPOS']) good.tables[t]!,
    ];
    final rng = Random(1);
    const text = 'السلام عليكم ورحمة الله';
    for (var v = 0; v < 120; v++) {
      final bytes = Uint8List.fromList(b.buffer.asUint8List(b.offsetInBytes));
      for (var k = 0; k < 4; k++) {
        final t = ranges[rng.nextInt(ranges.length)];
        bytes[t.offset + rng.nextInt(t.length)] = rng.nextInt(256);
      }
      final OpenTypeFont font;
      try {
        font = OpenTypeFont.parse(bytes.buffer.asByteData());
      } on UnsupportedFontError {
        continue;
      }
      final glyphs = font.shape(text).glyphs;
      expect(glyphs.length, lessThanOrEqualTo(16384), reason: 'variant $v');
    }
  });
}
