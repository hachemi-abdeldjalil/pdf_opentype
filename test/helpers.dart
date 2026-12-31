import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:pdf_opentype/pdf_opentype.dart';

/// Every font in `test/fonts/`, by file name.
const fontFiles = [
  'NotoNaskhArabic-VF.ttf',
  'NotoSansArabic-VF.ttf',
  'NotoKufiArabic-VF.ttf',
  'Amiri-Regular.ttf',
  'Cairo-VF.ttf',
  'Tajawal-Regular.ttf',
  'IBMPlexSansArabic-Regular.ttf',
];

/// Reads `test/fonts/[fileName]`.
ByteData loadFont(String fileName) =>
    File('test/fonts/$fileName').readAsBytesSync().buffer.asByteData();

/// A [ShapedFont] that logs every word `pdf` draws with it, in drawing order.
class RecordingFont extends ShapedFont {
  RecordingFont(super.data) : super.ttf();

  final drawn = <String>[];

  @override
  PdfFont buildFont(PdfDocument pdfDocument) =>
      _RecordingTtfFont(pdfDocument, data, drawn);
}

class _RecordingTtfFont extends ShapedTtfFont {
  _RecordingTtfFont(super.pdfDocument, super.bytes, this._drawn);

  final List<String> _drawn;

  @override
  void putText(Object stream, String text) {
    _drawn.add(text);
    super.putText(stream, text);
  }
}

/// A context to measure text in, without a page.
pw.Context testContext() => pw.Context(document: PdfDocument());

/// A complete style with [font] in every slot.
pw.TextStyle testStyle(pw.Font font, {double size = 20}) =>
    pw.TextStyle.defaultStyle().merge(pw.TextStyle(
        fontNormal: font,
        fontBold: font,
        fontItalic: font,
        fontBoldItalic: font,
        fontSize: size));

/// [children] below each other on one page without margins, as the text of an
/// uncompressed PDF.
Future<String> renderPdf(List<pw.Widget> children,
    {pw.TextDirection? textDirection, double width = 300}) async {
  final doc = pw.Document(compress: false)
    ..addPage(pw.Page(
        pageFormat: PdfPageFormat(width, 800),
        textDirection: textDirection,
        build: (_) => pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: children)));
  return latin1.decode(await doc.save());
}

/// Where each word of a [renderPdf] page starts, in drawing order.
List<({double x, double y})> wordPositions(String pdf) {
  final out = <({double x, double y})>[];
  final stack = <(double, double)>[];
  var (x, y) = (0.0, 0.0);
  const n = r'(-?[\d.]+)';
  final operators = RegExp('$n $n $n $n $n $n cm|$n $n Td|\\b(q|Q)\\b');
  for (final m in operators.allMatches(pdf)) {
    if (m[9] == 'q') {
      stack.add((x, y));
    } else if (m[9] == 'Q') {
      if (stack.isNotEmpty) (x, y) = stack.removeLast();
    } else if (m[7] != null) {
      out.add((x: x + double.parse(m[7]!), y: y + double.parse(m[8]!)));
    } else {
      x += double.parse(m[5]!);
      y += double.parse(m[6]!);
    }
  }
  return out;
}

/// The left edges of [wordPositions].
List<double> wordX(String pdf) => [for (final p in wordPositions(pdf)) p.x];

/// [wordX] by line, top to bottom.
List<List<double>> rows(String pdf) {
  final lines = <double, List<double>>{};
  for (final p in wordPositions(pdf)) {
    (lines[p.y] ??= []).add(p.x);
  }
  return [
    for (final y in lines.keys.toList()..sort((a, b) => b.compareTo(a)))
      lines[y]!
  ];
}
