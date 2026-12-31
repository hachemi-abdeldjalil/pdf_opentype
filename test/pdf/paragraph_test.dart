import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:pdf_opentype/pdf_opentype.dart';
import 'package:pdf_opentype/src/pdf/paragraph.dart';
import 'package:test/test.dart';

import '../helpers.dart';

String text(SourceText t) => String.fromCharCodes(t.chars);

void main() {
  final naskh = ShapedFont.ttf(loadFont('NotoNaskhArabic-VF.ttf'));
  final cairo = ShapedFont.ttf(loadFont('Cairo-VF.ttf'));
  final amiri = ShapedFont.ttf(loadFont('Amiri-Regular.ttf'));
  final helv = pw.Font.helvetica();

  group('collectText', () {
    test('splits paragraphs and keeps styles', () {
      final red = pw.TextStyle(color: PdfColors.red);
      final p = collectText(
          pw.TextSpan(
              text: 'a\n\nb', children: [pw.TextSpan(text: 'c', style: red)]),
          testStyle(naskh));
      expect(p.map(text), ['a', '', 'bc']);
      expect(p[2].spans[0].style.color, PdfColors.black);
      expect(p[2].spans[1].style.color, PdfColors.red);
    });
    test('a Windows line end split between two spans', () {
      final p = collectText(
          const pw.TextSpan(
              text: 'a\r', children: [pw.TextSpan(text: '\nb\rc')]),
          testStyle(naskh));
      expect(p.map(text), ['a', 'b\rc']);
    });
    test('presentation forms become letters, U+FDFA stays', () {
      // meem-initial, hah-medial, meem-medial, dal-final; then lam-alef
      final p = collectText(
          const pw.TextSpan(text: '\uFEE3\uFEA4\uFEE4\uFEAA \uFEFB \uFDFA'),
          testStyle(naskh));
      expect(text(p.single), 'محمد لا \uFDFA');
    });
    test('a mark takes the style of its letter', () {
      final p = collectText(
              pw.TextSpan(text: 'ب', children: [
                pw.TextSpan(
                    text: '\u064Eت', style: pw.TextStyle(color: PdfColors.red))
              ]),
              testStyle(naskh))
          .single;
      expect(identical(p.spans[1], p.spans[0]), isTrue);
      expect(p.spans[2].style.color, PdfColors.red);
    });
    test('WidgetSpan is refused', () {
      expect(
          () => collectText(
              pw.WidgetSpan(child: pw.SizedBox()), testStyle(naskh)),
          throwsA(isA<UnsupportedError>()
              .having((e) => e.message, 'message', contains('pw.RichText'))));
    });
  });

  group('FontPicker', () {
    FontPicker picker(pw.TextStyle s) => FontPicker(
        testContext(), collectText(const pw.TextSpan(text: 'x'), s), s);
    pw.Font pick(pw.TextStyle s, String run) =>
        picker(s).styleFor(run.runes.toList(), s).font!;

    test('Arabic goes to the shaped fallback, Latin to the base', () {
      final s =
          testStyle(helv).copyWith(fontFallback: [pw.Font.courier(), naskh]);
      expect(pick(s, 'محمد'), same(naskh));
      expect(pick(s, 'Order'), same(helv));
    });
    test(
        'a run with a character missing from an Arabic base goes to the fallback',
        () {
      expect(pick(testStyle(naskh).copyWith(fontFallback: [helv]), 'x±y'),
          same(helv));
    });
    test('bold with only a regular ShapedFont uses it', () {
      final s = pw.TextStyle.defaultStyle().merge(
          pw.TextStyle(fontNormal: naskh, fontWeight: pw.FontWeight.bold));
      expect(pick(s, 'محمد'), same(naskh));
    });
    test('no ShapedFont throws, even for Latin text', () {
      expect(
          () => picker(testStyle(helv)),
          throwsA(isA<ArgumentError>()
              .having((e) => '$e', 'message', contains('ShapedFont'))));
    });
    test('word ligature needs the glyph itself', () {
      final s = testStyle(cairo).copyWith(fontFallback: [amiri]);
      expect(pick(s, '\uFDFA'), same(amiri));
      expect(picker(testStyle(cairo)).isSupported([0xFDFA], testStyle(cairo)),
          isFalse);
    });
    test('same style and font give the same object', () {
      final s = testStyle(helv).copyWith(fontFallback: [naskh]);
      final p = picker(s);
      expect(p.styleFor([0x628], s), same(p.styleFor([0x62A], s)));
    });
    test('unsupported text keeps its style', () {
      final s = testStyle(naskh);
      expect(picker(s).styleFor([0x1F600], s), same(s));
    });
  });
}
