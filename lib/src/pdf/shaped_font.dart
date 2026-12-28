import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import 'shaped_ttf_font.dart';

/// A drop-in replacement for `pw.Font.ttf` that shapes Arabic-family text
/// with the font's OpenType tables.
class ShapedFont extends pw.Font {
  /// Wraps TrueType font [data]; [protect] is passed to `pdf` as for
  /// `pw.Font.ttf`.
  ShapedFont.ttf(this.data, {this.protect = false});

  /// The font file.
  final ByteData data;

  /// Whether the embedded font should be marked as protected.
  final bool protect;

  ShapedTtfFont? _built;

  @override
  PdfFont buildFont(PdfDocument pdfDocument) =>
      _built = ShapedTtfFont(pdfDocument, data, protect: protect);

  @override
  String get fontName => _built?.fontName ?? TtfParser(data).fontName;

  @override
  String toString() => '<ShapedFont "$fontName">';
}
