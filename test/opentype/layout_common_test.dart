import 'dart:typed_data';

import 'package:pdf_opentype/src/opentype/font.dart';
import 'package:pdf_opentype/src/opentype/layout_common.dart';
import 'package:pdf_opentype/src/opentype/reader.dart';
import 'package:test/test.dart';

import '../helpers.dart';

FontReader _bytes(List<int> words) {
  final b = ByteData(words.length * 2);
  for (var i = 0; i < words.length; i++) {
    b.setUint16(i * 2, words[i]);
  }
  return FontReader(b);
}

class _Gsub extends LayoutTable {
  _Gsub(super.r, super.tableOffset);
}

void main() {
  group('Coverage', () {
    test('format 1 lists glyphs', () {
      final c = Coverage.parse(_bytes([1, 3, 5, 9, 12]), 0);
      expect(c.indexOf(9), 1);
      expect(c.indexOf(12), 2);
      expect(c.indexOf(6), -1);
    });
    test('format 2 uses ranges with a start coverage index', () {
      final c = Coverage.parse(_bytes([2, 1, 10, 20, 3]), 0);
      expect(c.indexOf(15), 8);
      expect(c.indexOf(10), 3);
      expect(c.indexOf(21), -1);
    });
  });

  group('ClassDef', () {
    test('format 1 assigns classes from a start glyph', () {
      final d = ClassDef.parse(_bytes([1, 10, 3, 2, 0, 5]), 0);
      expect(d.classOf(10), 2);
      expect(d.classOf(11), 0);
      expect(d.classOf(12), 5);
      expect(d.classOf(13), 0);
    });
    test('format 2 assigns classes by range', () {
      final d = ClassDef.parse(_bytes([2, 1, 100, 110, 4]), 0);
      expect(d.classOf(105), 4);
      expect(d.classOf(111), 0);
    });
    test('empty class def is all zero', () {
      expect(ClassDef.empty.classOf(42), 0);
    });
  });

  group('LayoutTable over Noto Naskh Arabic GSUB', () {
    late _Gsub gsub;
    setUpAll(() {
      final font = OpenTypeFont.parse(loadFont('NotoNaskhArabic-VF.ttf'));
      gsub = _Gsub(font.reader, font.tables['GSUB']!.offset);
    });

    test('has the arab script', () {
      expect(gsub.hasScript('arab'), isTrue);
      expect(gsub.hasScript('zzzz'), isFalse);
    });

    test('init feature has ascending lookup indices', () {
      final l =
          gsub.lookupIndices(script: 'arab', language: 'dflt', feature: 'init');
      expect(l, isNotEmpty);
      expect(l, orderedEquals(l.toList()..sort()));
      expect(l.every((i) => i < gsub.lookupCount), isTrue);
    });

    test('unknown feature yields nothing', () {
      expect(
          gsub.lookupIndices(script: 'arab', language: 'dflt', feature: 'zzzz'),
          isEmpty);
    });

    test('unknown script falls back to DFLT or nothing without throwing', () {
      expect(
          () => gsub.lookupIndices(
              script: 'zzzz', language: 'dflt', feature: 'init'),
          returnsNormally);
    });

    test('lookups have valid types and subtables', () {
      final lk = gsub.lookup(0);
      expect(lk.type, inInclusiveRange(1, 8));
      expect(lk.subtableOffsets, isNotEmpty);
    });
  });

  test('ValueRecord reads only the fields its format names', () {
    final v = ValueRecord.read(
        _bytes([0xFFF6, 0x0014]), 0, 0x0005); // xPlacement + xAdvance
    expect(v.xPlacement, -10);
    expect(v.yPlacement, 0);
    expect(v.xAdvance, 20);
    expect(ValueRecord.size(0x0005), 4);
    expect(ValueRecord.size(0x000F), 8);
  });

  test('Anchor formats 1 to 3 read x and y', () {
    expect(Anchor.read(_bytes([1, 100, 0xFF9C]), 0).y, -100);
    expect(Anchor.read(_bytes([2, 7, 9, 1]), 0).x, 7);
    expect(Anchor.read(_bytes([3, 5, 6, 0, 0]), 0).y, 6);
  });
}
