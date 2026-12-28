import 'package:bidi/bidi.dart' as bidi;
import 'package:pdf_opentype/src/pdf/pdf_word.dart';
import 'package:test/test.dart';

/// What `pdf` hands a font for [text]: the bidi visual form, split on spaces.
List<String> pdfWords(String text) =>
    String.fromCharCodes(bidi.logicalToVisual(text)).split(' ');

void main() {
  test('plain words pass through as logical text', () {
    final w = normalizePdfWord('2026');
    expect(w.logical, [0x32, 0x30, 0x32, 0x36]);
    expect(w.fromVisual, isFalse);
    expect(normalizePdfWord('Total').logical, 'Total'.runes.toList());
    expect(normalizePdfWord('٢٠٢٦').fromVisual, isFalse);
  });

  for (final text in [
    'بِسْمِ',
    'بَّا',
    'لا',
    'بلآ',
    'السلام،',
    'مَرْحَبًا',
    'الرَّحْمَٰنِ',
    'بًّ',
    'می\u200cخواهم'
  ]) {
    test('undoes bidi presentation forms and reversal for $text', () {
      final w = normalizePdfWord(pdfWords(text).single);
      expect(w.fromVisual, isTrue);
      expect(w.logical, text.runes.toList());
    });
  }

  test('keeps embedded digit and Latin runs in reading order', () {
    expect(normalizePdfWord(pdfWords('عام2026').single).logical,
        'عام2026'.runes.toList());
    expect(normalizePdfWord(pdfWords('عام٢٠٢٦').single).logical,
        'عام٢٠٢٦'.runes.toList());
    expect(normalizePdfWord(pdfWords('رقمABC').single).logical,
        'رقمABC'.runes.toList());
    expect(normalizePdfWord(pdfWords('سعر12.5').single).logical,
        'سعر12.5'.runes.toList());
  });

  test('drops the space of FE70-series mark forms', () {
    final w = normalizePdfWord('\uFE70\uFE8F');
    expect(w.logical, isNot(contains(0x20)));
    expect(w.logical, contains(0x064B));
  });
}
