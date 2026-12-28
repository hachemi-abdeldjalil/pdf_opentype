import 'dart:typed_data';

import 'cmap.dart';
import 'gdef.dart';
import 'gpos.dart';
import 'gsub.dart';
import '../shaper/script.dart';
import '../shaper/shaped_glyph.dart';
import '../shaper/shaper.dart';
import 'hmtx.dart';
import 'reader.dart';

/// Thrown when a font file cannot be used by this package.
class UnsupportedFontError extends Error {
  /// Creates the error with a human-readable [message].
  UnsupportedFontError(this.message);

  /// Why the font was refused.
  final String message;

  @override
  String toString() => 'UnsupportedFontError: $message';
}

/// A parsed TrueType font with its OpenType layout tables.
class OpenTypeFont {
  OpenTypeFont._(this.reader, this.tables, this.unitsPerEm, this.numGlyphs,
      this.cmap, this.hmtx);

  /// Parses [data]; TrueType outlines only.
  factory OpenTypeFont.parse(ByteData data) {
    final r = FontReader(data);
    if (r.length < 12) {
      throw UnsupportedFontError('Not a font file');
    }
    final version = r.u32(0);
    if (r.tag(0) == 'OTTO') {
      throw UnsupportedFontError(
          'CFF outlines are not supported yet; use a TrueType (.ttf) font');
    }
    if (version != 0x00010000 && r.tag(0) != 'true') {
      throw UnsupportedFontError(
          'Not a TrueType font (sfnt version ${version.toRadixString(16)})');
    }
    final numTables = r.u16(4);
    final tables = <String, ({int offset, int length})>{};
    for (var i = 0; i < numTables; i++) {
      final rec = 12 + i * 16;
      if (rec + 16 > r.length) {
        throw UnsupportedFontError('Truncated table directory');
      }
      final offset = r.u32(rec + 8), length = r.u32(rec + 12);
      if (offset + length > r.length) {
        throw UnsupportedFontError('Truncated font file');
      }
      tables[r.tag(rec)] = (offset: offset, length: length);
    }
    final head = tables['head'], maxp = tables['maxp'], hhea = tables['hhea'];
    final cmap = tables['cmap'], hmtx = tables['hmtx'];
    if (head == null ||
        maxp == null ||
        hhea == null ||
        cmap == null ||
        hmtx == null) {
      throw UnsupportedFontError('Missing required table');
    }
    if (tables.containsKey('CFF ')) {
      throw UnsupportedFontError(
          'CFF outlines are not supported yet; use a TrueType (.ttf) font');
    }
    final OpenTypeFont font;
    try {
      font = OpenTypeFont._(
        r,
        tables,
        r.u16(head.offset + 18),
        r.u16(maxp.offset + 4),
        Cmap.parse(r, cmap.offset),
        Hmtx(r, hmtx.offset, r.u16(hhea.offset + 34)),
      );
    } on RangeError {
      throw UnsupportedFontError('Truncated or damaged font file');
    }
    // A damaged layout table is treated as absent, like HarfBuzz's sanitizer.
    T? layout<T>(String tag, T Function(int offset) parse) {
      final t = tables[tag];
      if (t == null) return null;
      try {
        return parse(t.offset);
      } on RangeError {
        return null;
      }
    }

    font.gdef = layout('GDEF', (o) => Gdef(r, o));
    font.gsub = layout('GSUB', (o) => Gsub(r, o));
    font.gpos = layout('GPOS', (o) => Gpos(r, o));
    return font;
  }

  /// Reader over the whole file.
  final FontReader reader;

  /// Table directory: tag to absolute offset and length.
  final Map<String, ({int offset, int length})> tables;

  /// Font units per em.
  final int unitsPerEm;

  /// Number of glyphs.
  final int numGlyphs;

  /// Character to glyph mapping.
  final Cmap cmap;

  /// Horizontal metrics.
  final Hmtx hmtx;

  /// Glyph definitions, when the font has a `GDEF` table.
  Gdef? gdef;

  /// Glyph substitutions, when the font has a `GSUB` table.
  Gsub? gsub;

  /// Glyph positioning, when the font has a `GPOS` table.
  Gpos? gpos;

  /// Shapes [text]; see [shapeCodePoints].
  ShapeResult shape(String text, {Script? script, String language = 'dflt'}) =>
      shapeCodePoints(this, text.runes.toList(),
          script: script, language: language);
}
