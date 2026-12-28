import 'buffer.dart';
import 'context.dart';
import 'layout_common.dart';

/// The glyph substitution table.
class Gsub extends LayoutTable {
  /// Parses the `GSUB` table at [offset].
  Gsub(super.r, super.offset) : super(extensionType: 7);

  int _nextLigId = 1;

  /// Applies lookup [index] over the whole buffer, left to right, to glyphs
  /// whose mask intersects [mask].
  void applyLookup(int index, GlyphBuffer buf, {int mask = maskAll}) {
    final lookup = this.lookup(index);
    var i = 0;
    while (i < buf.glyphs.length && buf.glyphs.length <= buf.maxLen) {
      final g = buf.glyphs[i];
      if (g.mask & mask != 0 && !buf.skips(g, lookup)) {
        final before = buf.glyphs.length;
        if (_applyAt(lookup, buf, i, mask)) {
          // A multiple substitution inserted glyphs: step past them.
          final grown = buf.glyphs.length - before;
          i += grown > 0 ? grown + 1 : 1;
          continue;
        }
      }
      i++;
    }
  }

  /// Tries every subtable of [lookup] at [pos]; true when one applied.
  bool applyAt(LookupTable lookup, GlyphBuffer buf, int pos,
          {int mask = maskAll}) =>
      _applyAt(lookup, buf, pos, mask);

  bool _applyAt(LookupTable lookup, GlyphBuffer buf, int pos, int mask) {
    for (final sub in lookup.subtableOffsets) {
      try {
        if (_applySubtable(lookup, sub, buf, pos, mask)) return true;
      } on RangeError {
        // Malformed subtable: skip it rather than fail the whole run.
        continue;
      }
    }
    return false;
  }

  bool _applySubtable(
      LookupTable lookup, int sub, GlyphBuffer buf, int pos, int mask) {
    final gid = buf.glyphs[pos].gid;
    switch (lookup.type) {
      case 1:
        final ci = Coverage.parse(r, sub + r.u16(sub + 2)).indexOf(gid);
        if (ci < 0) return false;
        final format = r.u16(sub);
        if (format == 1) {
          buf.replace(pos, (gid + r.i16(sub + 4)) & 0xFFFF);
          return true;
        }
        if (format == 2 && ci < r.u16(sub + 4)) {
          buf.replace(pos, r.u16(sub + 6 + ci * 2));
          return true;
        }
        return false;
      case 2:
        final ci = Coverage.parse(r, sub + r.u16(sub + 2)).indexOf(gid);
        if (ci < 0 || ci >= r.u16(sub + 4)) return false;
        final seq = sub + r.u16(sub + 6 + ci * 2);
        final n = r.u16(seq);
        buf.replaceRange(
            pos, 1, [for (var i = 0; i < n; i++) r.u16(seq + 2 + i * 2)]);
        return true;
      case 3:
        final ci = Coverage.parse(r, sub + r.u16(sub + 2)).indexOf(gid);
        if (ci < 0 || ci >= r.u16(sub + 4)) return false;
        final set = sub + r.u16(sub + 6 + ci * 2);
        if (r.u16(set) == 0) return false;
        buf.replace(pos, r.u16(set + 2));
        return true;
      case 4:
        return _applyLigature(lookup, sub, buf, pos, mask);
      case 5:
        final m = matchContext(r, sub, buf, pos, lookup, mask);
        if (m == null) return false;
        applyRecords(m, buf, mask, _nested);
        return true;
      case 6:
        final m = matchChainContext(r, sub, buf, pos, lookup, mask);
        if (m == null) return false;
        applyRecords(m, buf, mask, _nested);
        return true;
      default:
        return false;
    }
  }

  int _depth = 0;

  bool _nested(int lookupIndex, GlyphBuffer buf, int pos, int mask) {
    // HB_MAX_NESTING_LEVEL guards against lookups that recurse into themselves.
    if (lookupIndex >= lookupCount || _depth >= 64) return false;
    _depth++;
    try {
      return _applyAt(lookup(lookupIndex), buf, pos, mask);
    } finally {
      _depth--;
    }
  }

  bool _applyLigature(
      LookupTable lookup, int sub, GlyphBuffer buf, int pos, int mask) {
    final gid = buf.glyphs[pos].gid;
    final ci = Coverage.parse(r, sub + r.u16(sub + 2)).indexOf(gid);
    if (ci < 0 || ci >= r.u16(sub + 4)) return false;
    final set = sub + r.u16(sub + 6 + ci * 2);
    final ligCount = r.u16(set);
    for (var li = 0; li < ligCount; li++) {
      final lig = set + r.u16(set + 2 + li * 2);
      final ligGlyph = r.u16(lig), compCount = r.u16(lig + 2);
      final matched = [pos];
      var i = pos;
      var ok = true;
      for (var k = 1; k < compCount; k++) {
        i = nextInput(buf, i, lookup, mask);
        if (i == -1 || buf.glyphs[i].gid != r.u16(lig + 4 + (k - 1) * 2)) {
          ok = false;
          break;
        }
        matched.add(i);
      }
      if (!ok) continue;
      final ligId = _nextLigId++;
      final first = buf.glyphs[pos];
      var minCluster = first.cluster;
      for (final m in matched) {
        if (buf.glyphs[m].cluster < minCluster) {
          minCluster = buf.glyphs[m].cluster;
        }
      }
      // Skipped glyphs (marks) between components stay, tagged with the
      // component they follow; the matched components are removed.
      final keep = <GlyphInfo>[];
      for (var k = 1; k < matched.length; k++) {
        for (var j = matched[k - 1] + 1; j < matched[k]; j++) {
          keep.add(buf.glyphs[j]
            ..ligId = ligId
            ..ligComp = k
            ..cluster = minCluster);
        }
      }
      // Marks after the last component belong to it as well.
      final afterLast = matched.last + 1;
      var j = afterLast;
      while (j < buf.glyphs.length &&
          buf.skips(buf.glyphs[j], lookup) &&
          buf.glyphs[j].glyphClass == 3) {
        buf.glyphs[j]
          ..ligId = ligId
          ..ligComp = matched.length;
        j++;
      }
      first
        ..gid = ligGlyph
        ..cluster = minCluster
        ..ligId = ligId
        ..ligComp = 0
        ..glyphClass = buf.font.gdef?.glyphClass(ligGlyph) ?? 2;
      buf.glyphs.replaceRange(pos + 1, afterLast, keep);
      return true;
    }
    return false;
  }
}
