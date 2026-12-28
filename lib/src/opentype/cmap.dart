import 'reader.dart';

/// Character to glyph mapping from the `cmap` table (formats 4 and 12).
class Cmap {
  Cmap._(this._map);

  final Map<int, int> _map;

  /// A mapping built from [map]; mainly for tests.
  Cmap.fromMap(Map<int, int> map) : _map = Map.of(map);

  /// Parses the `cmap` table at [offset], preferring the (3,10), (3,1) and
  /// then (0,*) encodings.
  factory Cmap.parse(FontReader r, int offset) {
    final n = r.u16(offset + 2);
    int? best;
    var bestRank = -1;
    for (var i = 0; i < n; i++) {
      final rec = offset + 4 + i * 8;
      final platform = r.u16(rec), encoding = r.u16(rec + 2);
      final sub = offset + r.u32(rec + 4);
      final format = r.u16(sub);
      if (format != 4 && format != 12) continue;
      final rank = platform == 3 && encoding == 10
          ? 3
          : platform == 3 && encoding == 1
              ? 2
              : platform == 0
                  ? 1
                  : 0;
      if (rank > bestRank) {
        bestRank = rank;
        best = sub;
      }
    }
    final map = <int, int>{};
    if (best != null) {
      r.u16(best) == 4
          ? _parseFormat4(r, best, map)
          : _parseFormat12(r, best, map);
    }
    return Cmap._(map);
  }

  static void _parseFormat4(FontReader r, int o, Map<int, int> map) {
    final segX2 = r.u16(o + 6);
    final ends = o + 14,
        starts = ends + segX2 + 2,
        deltas = starts + segX2,
        rangeOffsets = deltas + segX2;
    for (var s = 0; s < segX2; s += 2) {
      final end = r.u16(ends + s), start = r.u16(starts + s);
      final delta = r.u16(deltas + s), rangeOffset = r.u16(rangeOffsets + s);
      if (start == 0xFFFF) continue;
      for (var c = start; c <= end; c++) {
        int g;
        if (rangeOffset == 0) {
          g = (c + delta) & 0xFFFF;
        } else {
          final addr = rangeOffsets + s + rangeOffset + (c - start) * 2;
          if (addr + 2 > r.length) continue;
          g = r.u16(addr);
          if (g != 0) g = (g + delta) & 0xFFFF;
        }
        if (g != 0) map[c] = g;
      }
    }
  }

  static void _parseFormat12(FontReader r, int o, Map<int, int> map) {
    final groups = r.u32(o + 12);
    for (var i = 0; i < groups; i++) {
      final g = o + 16 + i * 12;
      final start = r.u32(g), end = r.u32(g + 4), startGlyph = r.u32(g + 8);
      for (var c = start; c <= end && c - start < 0x10000; c++) {
        map[c] = startGlyph + (c - start);
      }
    }
  }

  /// Glyph id for [codePoint], 0 when the font has none.
  int glyphFor(int codePoint) => _map[codePoint] ?? 0;

  /// Whether the font has a glyph for [codePoint].
  bool has(int codePoint) => _map.containsKey(codePoint);
}
