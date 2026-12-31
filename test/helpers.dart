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
