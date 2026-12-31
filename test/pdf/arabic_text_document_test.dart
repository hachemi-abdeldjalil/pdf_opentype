import 'dart:convert';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:pdf_opentype/pdf_opentype.dart';
import 'package:test/test.dart';

import '../helpers.dart';

void main() {
  final amiri = ShapedFont.ttf(loadFont('Amiri-Regular.ttf'));
  final style = testStyle(amiri);
  final themed = testContext().inheritFrom(pw.ThemeData.base());

  for (final wrap in [false, true]) {
    test('40 lines across pages, each once${wrap ? ', in a Container' : ''}',
        () async {
      final f = RecordingFont(loadFont('Amiri-Regular.ttf'));
      pw.Widget text = ArabicText(
          [for (var i = 1; i <= 40; i++) 'سطر $i'].join('\n'),
          style: pw.TextStyle(font: f, fontSize: 20));
      if (wrap) {
        text = pw.Container(padding: const pw.EdgeInsets.all(5), child: text);
      }
      final doc = pw.Document()
        ..addPage(
            pw.MultiPage(pageFormat: PdfPageFormat.a6, build: (_) => [text]));
      await doc.save();
      expect(f.drawn, [
        for (var i = 1; i <= 40; i++) ...['$i', 'سطر']
      ]);
      expect(doc.document.pdfPageList.pages.length, greaterThan(2));
    });
  }

  test('short rtl table cell sits at the right edge', () async {
    final pdf = await renderPdf([
      pw.Table(tableWidth: pw.TableWidth.min, columnWidths: const {
        0: pw.FixedColumnWidth(200)
      }, children: [
        pw.TableRow(children: [ArabicText('نص', style: style)])
      ])
    ]);
    expect(
        wordX(pdf).single,
        closeTo(
            200 -
                (ArabicText('نص', style: style)
                      ..layout(themed, const pw.BoxConstraints()))
                    .box!
                    .width,
            0.5));
  });

  test('TableHelper takes it as a cell', () async {
    final f = RecordingFont(loadFont('Amiri-Regular.ttf'));
    await renderPdf([
      pw.TableHelper.fromTextArray(data: [
        [ArabicText('سعر:100', style: pw.TextStyle(font: f))]
      ], headerCount: 0)
    ]);
    expect(f.drawn, ['100', 'سعر:']);
  });

  test('underline runs across the gaps', () async {
    final pdf = await renderPdf([
      ArabicText('اشتريت هاتف Galaxy',
          style: style.copyWith(decoration: pw.TextDecoration.underline))
    ]);
    expect(RegExp(r' l\s+S').allMatches(pdf).length, 1);
  });

  test('links are kept', () async {
    final pdf = await renderPdf([
      ArabicText.rich(pw.TextSpan(
          text: 'موقع',
          style: style,
          annotation: pw.AnnotationUrl('https://example.com')))
    ]);
    expect(pdf, contains('https://example.com'));
  });

  test('Arabic joins in a fallback font (dart_pdf 1743)', () async {
    final f = RecordingFont(loadFont('Amiri-Regular.ttf'));
    await renderPdf([
      ArabicText('Order محمد',
          style: pw.TextStyle(font: pw.Font.helvetica(), fontFallback: [f]))
    ]);
    expect(f.drawn, ['محمد']);
  });

  test('one object split in two documents and in two places is whole each time',
      () async {
    final f = RecordingFont(loadFont('Amiri-Regular.ttf'));
    final all = [
      for (var i = 1; i <= 40; i++) ...['$i', 'سطر']
    ];
    final t = ArabicText([for (var i = 1; i <= 40; i++) 'سطر $i'].join('\n'),
        style: pw.TextStyle(font: f, fontSize: 20));
    pw.MultiPage pages() =>
        pw.MultiPage(pageFormat: PdfPageFormat.a6, build: (_) => [t]);
    await (pw.Document()..addPage(pages())).save();
    await (pw.Document()
          ..addPage(pages())
          ..addPage(pages()))
        .save();
    await (pw.Document()
          ..addPage(pw.Page(
              pageFormat: const PdfPageFormat(300, 3000), build: (_) => t)))
        .save();
    expect(f.drawn, [...all, ...all, ...all, ...all]);
  });

  test('a paragraph starts on the page where it still has room', () async {
    final f = RecordingFont(loadFont('Amiri-Regular.ttf'));
    final doc = pw.Document()
      ..addPage(pw.MultiPage(
          pageFormat: PdfPageFormat.a6,
          header: (_) => pw.SizedBox(height: 20),
          build: (_) => [
                pw.SizedBox(height: 200),
                ArabicText('سطر 1\nسطر 2\nسطر 3\nسطر 4',
                    style: pw.TextStyle(font: f, fontSize: 20)),
                ArabicText('نهاية', style: pw.TextStyle(font: f)),
              ]));
    await doc.save();
    expect(f.drawn, ['1', 'سطر', '2', 'سطر', '3', 'سطر', '4', 'سطر', 'نهاية']);
    expect(doc.document.pdfPageList.pages.length, 2);
  });

  group('in a widget that is not ready to split at first', () {
    // Container, SizedBox and other stateless widgets say they cannot span
    // until their first layout, so MultiPage lays them out without saving.
    final next = <String, pw.Widget Function(pw.TextStyle)>{
      'a table': (s) => pw.Table(children: [
            pw.TableRow(children: [ArabicText('A1', style: s)])
          ]),
      'a column': (s) => pw.Column(children: [ArabicText('A1', style: s)]),
      'a paragraph': (s) => ArabicText('A1', style: s),
    };
    for (final MapEntry(:key, :value) in next.entries) {
      test('followed by $key', () async {
        final f = RecordingFont(loadFont('Amiri-Regular.ttf'));
        final s = pw.TextStyle(font: f, fontSize: 20);
        await (pw.Document()
              ..addPage(pw.MultiPage(
                  pageFormat: const PdfPageFormat(300, 300, marginAll: 30),
                  build: (_) => [
                        pw.SizedBox(height: 220),
                        pw.Container(child: ArabicText('ملاحظة', style: s)),
                        value(s),
                      ])))
            .save();
        expect(f.drawn, ['ملاحظة', 'A1']);
      });
    }

    test('no line runs into the bottom margin', () async {
      final doc = pw.Document(compress: false)
        ..addPage(pw.MultiPage(
            pageFormat: const PdfPageFormat(300, 300, marginAll: 60),
            build: (_) => [
                  pw.Container(
                      child: ArabicText(List.filled(12, 'abc').join('\n'),
                          style: style)),
                ]));
      final words = wordPositions(latin1.decode(await doc.save()));
      expect(words, hasLength(12));
      // Amiri goes 0.6 em below the baseline.
      expect(words.map((w) => w.y), everyElement(greaterThan(60 + 0.5 * 20)));
    });
  });

  test('partitions of different lengths keep all their lines', () async {
    final f = RecordingFont(loadFont('Amiri-Regular.ttf'));
    final s = pw.TextStyle(font: f, fontSize: 20);
    await (pw.Document()
          ..addPage(pw.MultiPage(
              pageFormat: PdfPageFormat.a6,
              build: (_) => [
                    pw.Partitions(children: [
                      pw.Partition(
                          child: ArabicText(List.filled(40, 'L').join('\n'),
                              style: s)),
                      pw.Partition(child: ArabicText('S\nS', style: s)),
                    ]),
                  ])))
        .save();
    expect(f.drawn.where((w) => w == 'L'), hasLength(40));
    expect(f.drawn.where((w) => w == 'S'), hasLength(2));
  });

  test('a line taller than a page is an error, not an endless document', () {
    final doc = pw.Document();
    expect(
        () => doc.addPage(pw.MultiPage(
            pageFormat: const PdfPageFormat(300, 100),
            build: (_) =>
                [ArabicText('نص', style: testStyle(amiri, size: 80))])),
        throwsA(isA<Exception>().having((e) => '$e', 'message',
            allOf(contains('page'), isNot(contains('TooManyPages'))))));
  });

  test('empty text with the font in its own style', () async {
    for (final s in ['', '\n', ' ']) {
      await renderPdf([
        ArabicText(s, style: pw.TextStyle(font: amiri)),
        ArabicText.rich(pw.TextSpan(text: s, style: pw.TextStyle(font: amiri))),
      ]);
    }
  });
}
