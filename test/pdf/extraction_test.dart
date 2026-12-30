import 'dart:convert';
import 'dart:typed_data';

import 'package:bidi/bidi.dart' as bidi;
import 'package:pdf/pdf.dart';
import 'package:pdf_opentype/pdf_opentype.dart';
import 'package:test/test.dart';

import '../helpers.dart';

class _FakeStream {
  final bytes = <int>[];
  void putBytes(List<int> b) => bytes.addAll(b);
  Uint8List output() => Uint8List.fromList(bytes);
}

/// What a reader extracts for each of the rtl [words]: characters in drawing
/// order from the saved ToUnicode, then reversed.
List<String> _extract(ShapedTtfFont font, List<String> words) {
  final drawn = [
    for (final w in words)
      () {
        final s = _FakeStream();
        font.putText(s, String.fromCharCodes(bidi.logicalToVisual(w)));
        return [
          for (final m in RegExp('[0-9a-f]{4}(?=[0-9a-f]*>)')
              .allMatches(latin1.decode(s.bytes)))
            int.parse(m.group(0)!, radix: 16)
        ];
      }()
  ];
  font.prepare();
  return [
    for (final w in drawn)
      String.fromCharCodes(w.reversed.map((c) => font.unicodeCMap.cmap[c]))
  ];
}

void main() {
  const fonts = [
    'Amiri-Regular',
    'Cairo-VF',
    'IBMPlexSansArabic-Regular',
    'NotoKufiArabic-VF',
    'NotoNaskhArabic-VF',
    'NotoSansArabic-VF',
    'Tajawal-Regular',
  ];
  // Letters sharing a dotless glyph in fonts that draw the dots apart.
  // Shadda is written before its vowel, the order shaping puts them in.
  const words = [
    'السلام', 'عليكم', 'بيت', 'تثبيت', 'نبي', 'إله', 'لا', 'الله', //
    'محمد', 'بَيْت', 'مُحَم\u0651\u064Eد', 'خجح', 'پچگ',
  ];
  for (final name in fonts) {
    test('$name words extract in reading order', () {
      final font = ShapedTtfFont(PdfDocument(), loadFont('$name.ttf'));
      expect(_extract(font, words), words);
    });
  }

  test('saving twice keeps the text', () {
    final font =
        ShapedTtfFont(PdfDocument(), loadFont('NotoNaskhArabic-VF.ttf'));
    expect(_extract(font, words), words);
    expect(_extract(font, words), words);
  });

  test('protect hides the text', () async {
    final doc = PdfDocument(compress: false);
    final font =
        ShapedTtfFont(doc, loadFont('NotoNaskhArabic-VF.ttf'), protect: true);
    final page = PdfPage(doc);
    page.getGraphics().drawString(font, 12, 'بيت', 10, 10);
    final pdf = latin1.decode(await doc.save());
    expect(pdf, isNot(contains('ActualText')));
    expect(RegExp('<000[1-9]> <(....)>').allMatches(pdf).map((m) => m.group(1)),
        ['0020', '0020', '0020']);
  });
}
