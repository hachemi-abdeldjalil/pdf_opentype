import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:pdf_opentype/pdf_opentype.dart';
import 'package:test/test.dart';

import '../helpers.dart';

void main() {
  final amiri = ShapedFont.ttf(loadFont('Amiri-Regular.ttf'));
  final style = testStyle(amiri);
  final themed = testContext().inheritFrom(pw.ThemeData.base());

  test('draws words in order and exports ltr()', () async {
    final f = RecordingFont(loadFont('Amiri-Regular.ttf'));
    await renderPdf([
      ArabicText('اتصل على ${ArabicText.ltr('+213 555 12')}',
          style: pw.TextStyle(font: f))
    ]);
    expect(f.drawn, ['+213', '555', '12', 'على', 'اتصل']);
  });

  test('direction: given, else rtl around it, else from the text', () async {
    Future<List<double>> x(String s,
            {pw.TextDirection? own, pw.TextDirection? around}) async =>
        wordX(await renderPdf([
          pw.SizedBox(
              width: 300,
              child: ArabicText(s, style: style, textDirection: own))
        ], textDirection: around));
    expect((await x('abc')).single, closeTo(0, 0.1));
    expect((await x('نص')).single, greaterThan(200));
    expect((await x('abc', around: pw.TextDirection.rtl)).single,
        greaterThan(200));
    expect(
        (await x('نص', around: pw.TextDirection.ltr)).single, greaterThan(200));
    expect((await x('نص', own: pw.TextDirection.ltr)).single, closeTo(0, 0.1));
  });

  test('size: longest line, full width once wrapped, never under minWidth', () {
    PdfRect? box(String s, pw.BoxConstraints c) =>
        (ArabicText(s, style: style)..layout(themed, c)).box;
    final w = box('نص', const pw.BoxConstraints())!.width;
    expect(box('نص', const pw.BoxConstraints(maxWidth: 300))!.width,
        closeTo(w, 0.01));
    expect(
        box('نص', const pw.BoxConstraints(minWidth: 120, maxWidth: 300))!.width,
        120);
    expect(box('نص ' * 50, const pw.BoxConstraints(maxWidth: 300))!.width, 300);
  });

  test('one object laid out at two widths fits the last one', () {
    final t = ArabicText('نص ' * 50, style: style)
      ..layout(themed, const pw.BoxConstraints());
    final oneLine = t.box!.height;
    t.layout(themed, const pw.BoxConstraints(maxWidth: 100));
    expect(t.box!.width, 100);
    expect(t.box!.height, greaterThan(oneLine * 3));
  });

  test('justify fills wrapped lines only', () async {
    Future<List<List<double>>> lines(pw.TextAlign align) async =>
        rows(await renderPdf([
          ArabicText(List.filled(6, 'نص عربي طويل').join(' '),
              style: style, textAlign: align)
        ], width: 200));
    final j = await lines(pw.TextAlign.justify);
    final s = await lines(pw.TextAlign.start);
    expect(j.length, greaterThan(1));
    for (var i = 0; i < j.length - 1; i++) {
      // Both edges: the last word drawn does not move, the first one does.
      expect(s[i].first, greaterThan(1));
      expect(j[i].first, closeTo(0, 0.5));
      expect(j[i].last, closeTo(s[i].last, 0.5));
    }
    expect(j.last, s.last);
  });

  test('justify leaves a line of one word at its side', () async {
    Future<List<double>> x(pw.TextAlign align) async => wordX(await renderPdf([
          ArabicText('المستخدمين والاستراتيجيات للمستندات',
              style: style, textAlign: align)
        ], width: 130));
    final start = await x(pw.TextAlign.start);
    expect(start, hasLength(3));
    expect(await x(pw.TextAlign.justify), start);
  });

  test('line spacing and scale', () async {
    Future<double> gap({double spacing = 0, double scale = 1}) async {
      final p = wordPositions(await renderPdf([
        ArabicText('ا\nب\nت',
            style: style.copyWith(lineSpacing: spacing),
            textScaleFactor: scale),
        ArabicText('ث', style: style),
      ]));
      expect(p[0].y - p[1].y, closeTo(p[1].y - p[2].y, 0.01));
      if (scale == 1) {
        // The last line has no space below it.
        expect(p[2].y - p[3].y, closeTo(p[0].y - p[1].y - spacing, 0.01));
      }
      return p[0].y - p[1].y;
    }

    final plain = await gap();
    expect(await gap(spacing: 7), closeTo(plain + 7, 0.01));
    expect(await gap(spacing: 7, scale: 2), closeTo(2 * plain + 14, 0.01));
  });

  test('theme gives style, align and maxLines', () {
    final theme = pw.ThemeData.base()
        .copyWith(maxLines: 1, defaultTextStyle: testStyle(amiri, size: 30));
    final t = ArabicText('ا\nب')
      ..layout(testContext().inheritFrom(theme), const pw.BoxConstraints());
    final one = ArabicText('ا', style: pw.TextStyle(fontSize: 30))
      ..layout(testContext().inheritFrom(theme), const pw.BoxConstraints());
    expect(t.box!.height, closeTo(one.box!.height, 0.01));
  });

  test('a box shorter than a line still shows the text', () async {
    for (final child in [
      pw.SizedBox(height: 10, child: ArabicText('نص', style: style)),
      pw.Container(
          height: 10,
          alignment: pw.Alignment.center,
          child: ArabicText('نص', style: style)),
    ]) {
      expect(wordX(await renderPdf([child])), hasLength(1));
    }
  });

  test('one object drawn twice, and in two documents', () async {
    final f = RecordingFont(loadFont('Amiri-Regular.ttf'));
    final t = ArabicText('نص', style: pw.TextStyle(font: f));
    await renderPdf([t]);
    await renderPdf([t]);
    expect(f.drawn, ['نص', 'نص']);
  });

  test('alignment follows the direction of each paragraph', () async {
    final pdf = await renderPdf([
      ArabicText('نص\nabcdefgh', style: style),
      ArabicText('نص\nabcdefgh', style: style, textAlign: pw.TextAlign.left)
    ]);
    final x = wordX(pdf);
    // As wide as the longest line, abcdefgh.
    expect(x[0], greaterThan(1));
    expect([x[1], x[2], x[3]], everyElement(closeTo(0, 0.1)));
  });

  test('a font is needed whatever the text is', () {
    final t =
        ArabicText('Order 5', style: pw.TextStyle(font: pw.Font.helvetica()));
    expect(
        () => t.layout(themed, const pw.BoxConstraints()), throwsArgumentError);
  });
}
