import 'reader.dart';

/// A glyph set with an index per glyph (OpenType Coverage table).
class Coverage {
  Coverage._(this._single, this._ranges);

  final Map<int, int> _single;
  final List<(int start, int end, int startIndex)> _ranges;

  /// Parses a coverage table at absolute [offset].
  static Coverage parse(FontReader r, int offset) {
    final format = r.u16(offset);
    if (format == 1) {
      final n = r.u16(offset + 2);
      final m = <int, int>{};
      for (var i = 0; i < n; i++) {
        m[r.u16(offset + 4 + i * 2)] = i;
      }
      return Coverage._(m, const []);
    }
    if (format == 2) {
      final n = r.u16(offset + 2);
      final ranges = <(int, int, int)>[];
      for (var i = 0; i < n; i++) {
        final o = offset + 4 + i * 6;
        ranges.add((r.u16(o), r.u16(o + 2), r.u16(o + 4)));
      }
      return Coverage._(const {}, ranges);
    }
    return Coverage._(const {}, const []);
  }

  /// Coverage index of [gid], or -1 when not covered.
  int indexOf(int gid) {
    final s = _single[gid];
    if (s != null) return s;
    for (final (start, end, startIndex) in _ranges) {
      if (gid >= start && gid <= end) return startIndex + gid - start;
    }
    return -1;
  }
}

/// Glyph to class mapping (OpenType ClassDef table); unlisted glyphs are class 0.
class ClassDef {
  ClassDef._(this._startGlyph, this._values, this._ranges);

  final int _startGlyph;
  final List<int> _values;
  final List<(int start, int end, int cls)> _ranges;

  /// A class definition where every glyph is class 0.
  static final ClassDef empty = ClassDef._(0, const [], const []);

  /// Parses a class definition at absolute [offset].
  static ClassDef parse(FontReader r, int offset) {
    final format = r.u16(offset);
    if (format == 1) {
      final start = r.u16(offset + 2), n = r.u16(offset + 4);
      return ClassDef._(start,
          [for (var i = 0; i < n; i++) r.u16(offset + 6 + i * 2)], const []);
    }
    if (format == 2) {
      final n = r.u16(offset + 2);
      return ClassDef._(0, const [], [
        for (var i = 0; i < n; i++)
          (
            r.u16(offset + 4 + i * 6),
            r.u16(offset + 6 + i * 6),
            r.u16(offset + 8 + i * 6)
          ),
      ]);
    }
    return empty;
  }

  /// Class of [gid].
  int classOf(int gid) {
    final i = gid - _startGlyph;
    if (i >= 0 && i < _values.length) return _values[i];
    for (final (start, end, cls) in _ranges) {
      if (gid >= start && gid <= end) return cls;
    }
    return 0;
  }
}

/// Lookup flag bit: process glyphs right to left (cursive attachment).
const int lookupFlagRightToLeft = 0x0001;

/// Lookup flag bit: skip base glyphs.
const int lookupFlagIgnoreBaseGlyphs = 0x0002;

/// Lookup flag bit: skip ligature glyphs.
const int lookupFlagIgnoreLigatures = 0x0004;

/// Lookup flag bit: skip mark glyphs.
const int lookupFlagIgnoreMarks = 0x0008;

/// Lookup flag bit: a mark filtering set index follows the subtable offsets.
const int lookupFlagUseMarkFilteringSet = 0x0010;

/// One lookup: its type, flags and absolute subtable offsets.
class LookupTable {
  /// Creates a lookup description.
  LookupTable(
      {required this.type,
      required this.flag,
      required this.subtableOffsets,
      this.markFilteringSet});

  /// Lookup type (extension lookups are already resolved to the inner type).
  final int type;

  /// Lookup flag word.
  final int flag;

  /// Absolute offsets of the subtables.
  final List<int> subtableOffsets;

  /// GDEF mark glyph set to filter by, when [lookupFlagUseMarkFilteringSet] is set.
  final int? markFilteringSet;

  /// Whether cursive attachment runs right to left.
  bool get rightToLeft => flag & lookupFlagRightToLeft != 0;

  /// Whether base glyphs are skipped.
  bool get ignoreBaseGlyphs => flag & lookupFlagIgnoreBaseGlyphs != 0;

  /// Whether ligature glyphs are skipped.
  bool get ignoreLigatures => flag & lookupFlagIgnoreLigatures != 0;

  /// Whether mark glyphs are skipped.
  bool get ignoreMarks => flag & lookupFlagIgnoreMarks != 0;

  /// GDEF mark attachment class to keep (0 = all marks).
  int get markAttachmentType => flag >> 8;
}

/// Shared structure of GSUB and GPOS: script, feature and lookup lists.
abstract class LayoutTable {
  /// Parses the table header at [tableOffset]; [extensionType] is 7 for GSUB, 9 for GPOS.
  LayoutTable(this.r, this.tableOffset, {int extensionType = 7})
      : _extensionType = extensionType {
    _scriptList = tableOffset + r.u16(tableOffset + 4);
    _featureList = tableOffset + r.u16(tableOffset + 6);
    _lookupList = tableOffset + r.u16(tableOffset + 8);
  }

  /// Reader over the font.
  final FontReader r;

  /// Absolute offset of the table.
  final int tableOffset;

  final int _extensionType;
  late final int _scriptList;
  late final int _featureList;
  late final int _lookupList;
  final _lookups = <int, LookupTable>{};

  /// Number of lookups in the lookup list.
  int get lookupCount => r.u16(_lookupList);

  int? _scriptOffset(String tag) {
    final n = r.u16(_scriptList);
    for (var i = 0; i < n; i++) {
      final rec = _scriptList + 2 + i * 6;
      if (r.tag(rec) == tag) return _scriptList + r.u16(rec + 4);
    }
    return null;
  }

  /// Whether the script list has [tag].
  bool hasScript(String tag) {
    try {
      return _scriptOffset(tag) != null;
    } on RangeError {
      return false;
    }
  }

  /// Lookup indices of [feature] for [script] and [language], ascending;
  /// falls back to `DFLT` and the default language system. Empty when absent.
  List<int> lookupIndices(
      {required String script,
      required String language,
      required String feature}) {
    try {
      return _lookupIndices(script, language, feature);
    } on RangeError {
      return const [];
    }
  }

  List<int> _lookupIndices(String script, String language, String feature) {
    final scriptOffset = _scriptOffset(script) ?? _scriptOffset('DFLT');
    if (scriptOffset == null) return const [];
    int? langSys;
    final n = r.u16(scriptOffset + 2);
    for (var i = 0; i < n; i++) {
      final rec = scriptOffset + 4 + i * 6;
      if (r.tag(rec) == language) langSys = scriptOffset + r.u16(rec + 4);
    }
    if (langSys == null) {
      final def = r.u16(scriptOffset);
      if (def == 0) return const [];
      langSys = scriptOffset + def;
    }
    final indices = <int>{};
    final required = r.u16(langSys + 2);
    final count = r.u16(langSys + 4);
    final featureIndices = [
      if (required != 0xFFFF) required,
      for (var i = 0; i < count; i++) r.u16(langSys + 6 + i * 2),
    ];
    final featureCount = r.u16(_featureList);
    for (final fi in featureIndices) {
      if (fi >= featureCount) continue;
      final rec = _featureList + 2 + fi * 6;
      if (r.tag(rec) != feature) continue;
      final f = _featureList + r.u16(rec + 4);
      final lc = r.u16(f + 2);
      for (var i = 0; i < lc; i++) {
        indices.add(r.u16(f + 4 + i * 2));
      }
    }
    return indices.toList()..sort();
  }

  /// The lookup at [index], with extension subtables resolved.
  LookupTable lookup(int index) => _lookups.putIfAbsent(index, () {
        final o = _lookupList + r.u16(_lookupList + 2 + index * 2);
        final outerType = r.u16(o);
        var type = outerType;
        final flag = r.u16(o + 2);
        final n = r.u16(o + 4);
        final offsets = <int>[];
        for (var i = 0; i < n; i++) {
          var sub = o + r.u16(o + 6 + i * 2);
          if (outerType == _extensionType) {
            type = r.u16(sub + 2);
            sub = sub + r.u32(sub + 4);
          }
          offsets.add(sub);
        }
        final markSet = flag & lookupFlagUseMarkFilteringSet != 0
            ? r.u16(o + 6 + n * 2)
            : null;
        return LookupTable(
            type: type,
            flag: flag,
            subtableOffsets: offsets,
            markFilteringSet: markSet);
      });
}

/// A GPOS value record: placement and advance adjustments in font units.
class ValueRecord {
  /// Creates a record.
  const ValueRecord(
      {this.xPlacement = 0,
      this.yPlacement = 0,
      this.xAdvance = 0,
      this.yAdvance = 0});

  /// Horizontal placement adjustment.
  final int xPlacement;

  /// Vertical placement adjustment.
  final int yPlacement;

  /// Horizontal advance adjustment.
  final int xAdvance;

  /// Vertical advance adjustment.
  final int yAdvance;

  /// Size in bytes of a record with [format].
  static int size(int format) {
    var n = 0;
    for (var f = format & 0xFF; f != 0; f >>= 1) {
      n += f & 1;
    }
    return n * 2;
  }

  /// Reads a record of [format] at [offset].
  static ValueRecord read(FontReader r, int offset, int format) {
    var o = offset;
    int next(int bit) {
      if (format & bit == 0) return 0;
      final v = r.i16(o);
      o += 2;
      return v;
    }

    final xp = next(0x01), yp = next(0x02), xa = next(0x04), ya = next(0x08);
    return ValueRecord(
        xPlacement: xp, yPlacement: yp, xAdvance: xa, yAdvance: ya);
  }
}

/// A GPOS anchor point in font units (device tables ignored).
class Anchor {
  /// Creates an anchor.
  const Anchor(this.x, this.y);

  /// Horizontal coordinate.
  final int x;

  /// Vertical coordinate.
  final int y;

  /// Reads an anchor of any format at [offset].
  static Anchor read(FontReader r, int offset) =>
      Anchor(r.i16(offset + 2), r.i16(offset + 4));
}
