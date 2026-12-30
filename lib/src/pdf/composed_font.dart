import 'dart:math' as math;
import 'dart:typed_data';

import 'package:pdf/pdf.dart';

/// A `pdf` font parser that can be given extra glyphs built from its own,
/// so a mark placed by GPOS or a letter drawn in parts is one glyph on the
/// baseline and readers see an ordinary run of text.
class ComposedTtf extends TtfParser {
  /// Parses the font in [bytes].
  ComposedTtf(super.bytes);

  final _added = <int, ({TtfGlyphInfo glyph, int advance, int xMin})>{};
  ByteData? _sealed;
  late final _hmtx = tableOffsets[TtfParser.hmtx_table]!;

  @override
  ByteData get bytes => _sealed ?? super.bytes;

  /// Adds a glyph drawing each of [parts] moved by its x and y, and returns
  /// its index. All values are in font units.
  int add(List<({int gid, int x, int y})> parts, {required int advance}) {
    final index = glyphOffsets.length;
    final drawn = parts.where((p) => glyphSizes[p.gid] != 0).toList();
    final data = ByteData(drawn.isEmpty ? 0 : 10 + drawn.length * 8);
    var xMin = 0;
    if (drawn.isNotEmpty) {
      // Glyph header: -1 contours for a composite, then the bounds.
      final boxes = [
        for (final p in drawn)
          [
            for (var i = 0; i < 4; i++)
              super.bytes.getInt16(tableOffsets[TtfParser.glyf_table]! +
                      glyphOffsets[p.gid] +
                      2 +
                      i * 2) +
                  (i.isEven ? p.x : p.y)
          ]
      ];
      data.setInt16(0, -1);
      for (var i = 0; i < 4; i++) {
        data.setInt16(2 + i * 2,
            boxes.map((b) => b[i]).reduce(i < 2 ? math.min : math.max));
      }
      xMin = data.getInt16(2);
      for (final (i, p) in drawn.indexed) {
        // Arguments are words (1) and offsets (2); 0x20 when more follow.
        data
          ..setUint16(10 + i * 8, i < drawn.length - 1 ? 0x23 : 0x03)
          ..setUint16(12 + i * 8, p.gid)
          ..setInt16(14 + i * 8, p.x)
          ..setInt16(16 + i * 8, p.y);
      }
    }
    _added[index] = (
      glyph: TtfGlyphInfo(
          index, data.buffer.asUint8List(), [for (final p in drawn) p.gid]),
      advance: advance,
      xMin: xMin,
    );
    glyphOffsets.add(0);
    glyphSizes.add(data.lengthInBytes);
    glyphInfoMap[index] = PdfFontMetrics(
        left: 0,
        top: 0,
        right: 0,
        bottom: 0,
        advanceWidth: advance / unitsPerEm);
    return index;
  }

  @override
  TtfGlyphInfo readGlyph(int index) {
    final added = _added[index];
    if (added != null) return added.glyph;
    // The base class reads the following glyph for an empty one.
    if (glyphSizes[index] == 0) return TtfGlyphInfo(index, Uint8List(0), []);
    return super.readGlyph(index);
  }

  /// Gives the added glyphs horizontal metrics; call before embedding. The
  /// left side bearing has to match the outline or renderers shift it.
  void seal() {
    _sealed = null;
    tableOffsets[TtfParser.hmtx_table] = _hmtx;
    final source = super.bytes;
    final longs = numOfLongHorMetrics, real = numGlyphs;
    final start = (source.lengthInBytes + 3) & ~3;
    final out = Uint8List(start + glyphOffsets.length * 4)
      ..setAll(
          0,
          source.buffer
              .asUint8List(source.offsetInBytes, source.lengthInBytes));
    final data = out.buffer.asByteData();
    for (var i = 0; i < glyphOffsets.length; i++) {
      final added = _added[i];
      final advance = added?.advance ??
          source.getUint16(_hmtx + math.min(i, longs - 1) * 4);
      final bearing = added?.xMin ??
          (i < longs
              ? source.getInt16(_hmtx + i * 4 + 2)
              : source.getInt16(_hmtx + longs * 4 + (i - longs) * 2));
      data
        ..setUint16(start + i * 4, advance)
        ..setInt16(start + i * 4 + 2, bearing);
    }
    assert(glyphOffsets.length - _added.length == real);
    data.setUint16(
        tableOffsets[TtfParser.hhea_table]! + 34, glyphOffsets.length);
    tableOffsets[TtfParser.hmtx_table] = start;
    _sealed = data;
  }
}
