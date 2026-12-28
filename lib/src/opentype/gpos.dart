import 'buffer.dart';
import 'context.dart';
import 'layout_common.dart';

/// The glyph positioning table. Advances in the buffer are full advances
/// (seeded from `hmtx` by the caller); offsets start at zero.
class Gpos extends LayoutTable {
  /// Parses the `GPOS` table at [offset].
  Gpos(super.r, super.offset) : super(extensionType: 9);

  /// Applies lookup [index] over the whole buffer, left to right.
  void applyLookup(int index, GlyphBuffer buf) {
    final lookup = this.lookup(index);
    var i = 0;
    while (i < buf.glyphs.length) {
      final g = buf.glyphs[i];
      if (!buf.skips(g, lookup)) {
        final next = _applyAt(lookup, buf, i);
        if (next >= 0) {
          i = next;
          continue;
        }
      }
      i++;
    }
  }

  /// Tries every subtable of [lookup] at [pos]; true when one applied.
  bool applyAt(LookupTable lookup, GlyphBuffer buf, int pos) =>
      _applyAt(lookup, buf, pos) >= 0;

  /// Returns the next index to process, or -1 when no subtable applied.
  int _applyAt(LookupTable lookup, GlyphBuffer buf, int pos) {
    for (final sub in lookup.subtableOffsets) {
      try {
        final next = _applySubtable(lookup, sub, buf, pos);
        if (next >= 0) return next;
      } on RangeError {
        continue; // malformed subtable: skip it
      }
    }
    return -1;
  }

  int _applySubtable(LookupTable lookup, int sub, GlyphBuffer buf, int pos) {
    final g = buf.glyphs[pos];
    switch (lookup.type) {
      case 1:
        final ci = Coverage.parse(r, sub + r.u16(sub + 2)).indexOf(g.gid);
        if (ci < 0) return -1;
        final format = r.u16(sub), vf = r.u16(sub + 4);
        if (format == 1) {
          _applyValue(g, ValueRecord.read(r, sub + 6, vf));
          return pos + 1;
        }
        if (format == 2 && ci < r.u16(sub + 6)) {
          _applyValue(
              g, ValueRecord.read(r, sub + 8 + ci * ValueRecord.size(vf), vf));
          return pos + 1;
        }
        return -1;
      case 2:
        return _applyPair(lookup, sub, buf, pos);
      case 3:
        return _applyCursive(lookup, sub, buf, pos);
      case 4:
        return _applyMarkToBase(lookup, sub, buf, pos);
      case 5:
        return _applyMarkToLigature(lookup, sub, buf, pos);
      case 6:
        return _applyMarkToMark(lookup, sub, buf, pos);
      case 7:
        final m = matchContext(r, sub, buf, pos, lookup, maskAll);
        if (m == null) return -1;
        applyRecords(m, buf, maskAll, _nested);
        return pos + 1;
      case 8:
        final m = matchChainContext(r, sub, buf, pos, lookup, maskAll);
        if (m == null) return -1;
        applyRecords(m, buf, maskAll, _nested);
        return pos + 1;
      default:
        return -1;
    }
  }

  int _depth = 0;

  bool _nested(int lookupIndex, GlyphBuffer buf, int pos, int mask) {
    if (lookupIndex >= lookupCount || _depth >= 64) return false;
    _depth++;
    try {
      return _applyAt(lookup(lookupIndex), buf, pos) >= 0;
    } finally {
      _depth--;
    }
  }

  static void _applyValue(GlyphInfo g, ValueRecord v) {
    g.xOffset += v.xPlacement;
    g.yOffset += v.yPlacement;
    g.xAdvance += v.xAdvance;
  }

  int _applyPair(LookupTable lookup, int sub, GlyphBuffer buf, int pos) {
    final first = buf.glyphs[pos];
    final ci = Coverage.parse(r, sub + r.u16(sub + 2)).indexOf(first.gid);
    if (ci < 0) return -1;
    final next = buf.next(pos, lookup);
    if (next < 0) return -1;
    final second = buf.glyphs[next];
    final format = r.u16(sub), vf1 = r.u16(sub + 4), vf2 = r.u16(sub + 6);
    final size1 = ValueRecord.size(vf1), size2 = ValueRecord.size(vf2);
    int? recordOffset;
    if (format == 1) {
      if (ci >= r.u16(sub + 8)) return -1;
      final set = sub + r.u16(sub + 10 + ci * 2);
      final count = r.u16(set);
      final recordSize = 2 + size1 + size2;
      for (var i = 0; i < count; i++) {
        final rec = set + 2 + i * recordSize;
        if (r.u16(rec) == second.gid) {
          recordOffset = rec + 2;
          break;
        }
      }
    } else if (format == 2) {
      final class1 = ClassDef.parse(r, sub + r.u16(sub + 8)).classOf(first.gid);
      final class2 =
          ClassDef.parse(r, sub + r.u16(sub + 10)).classOf(second.gid);
      final class1Count = r.u16(sub + 12), class2Count = r.u16(sub + 14);
      if (class1 >= class1Count || class2 >= class2Count) return -1;
      final recordSize = size1 + size2;
      recordOffset = sub + 16 + (class1 * class2Count + class2) * recordSize;
    }
    if (recordOffset == null) return -1;
    _applyValue(first, ValueRecord.read(r, recordOffset, vf1));
    _applyValue(second, ValueRecord.read(r, recordOffset + size1, vf2));
    // HarfBuzz skips the second glyph when it received an adjustment.
    return vf2 != 0 ? next + 1 : next;
  }

  int _applyCursive(LookupTable lookup, int sub, GlyphBuffer buf, int pos) {
    final cov = Coverage.parse(r, sub + r.u16(sub + 2));
    final count = r.u16(sub + 4);
    final thisIndex = cov.indexOf(buf.glyphs[pos].gid);
    if (thisIndex < 0 || thisIndex >= count) return -1;
    final exitOffset = r.u16(sub + 6 + thisIndex * 4 + 2);
    if (exitOffset == 0) return -1;
    final next = buf.next(pos, lookup);
    if (next < 0) return -1;
    final nextIndex = cov.indexOf(buf.glyphs[next].gid);
    if (nextIndex < 0 || nextIndex >= count) return -1;
    final entryOffset = r.u16(sub + 6 + nextIndex * 4);
    if (entryOffset == 0) return -1;
    final exit = Anchor.read(r, sub + exitOffset);
    final entry = Anchor.read(r, sub + entryOffset);
    final i = buf.glyphs[pos], j = buf.glyphs[next];
    if (lookup.rightToLeft) {
      final d = exit.x + i.xOffset;
      i.xAdvance -= d;
      i.xOffset -= d;
      j.xAdvance = entry.x + j.xOffset;
    } else {
      i.xAdvance = exit.x + i.xOffset;
      final d = entry.x + j.xOffset;
      j.xAdvance -= d;
      j.xOffset -= d;
    }
    var child = pos, parent = next;
    var yOffset = entry.y - exit.y;
    if (!lookup.rightToLeft) {
      child = next;
      parent = pos;
      yOffset = -yOffset;
    }
    final c = buf.glyphs[child];
    if (c.attachType == 2) _reverseCursiveMinorOffset(buf, child, parent);
    c
      ..attachType = 2
      ..attachChain = parent - child
      ..yOffset = yOffset;
    final p = buf.glyphs[parent];
    if (p.attachChain == -c.attachChain) p.attachChain = 0;
    return pos + 1;
  }

  static void _reverseCursiveMinorOffset(
      GlyphBuffer buf, int i, int newParent) {
    final g = buf.glyphs[i];
    final chain = g.attachChain, type = g.attachType;
    if (chain == 0 || type != 2) return;
    g.attachChain = 0;
    final j = i + chain;
    if (j == newParent || j < 0 || j >= buf.glyphs.length) return;
    _reverseCursiveMinorOffset(buf, j, newParent);
    buf.glyphs[j]
      ..yOffset = -g.yOffset
      ..attachChain = -chain
      ..attachType = type;
  }

  /// Positions the mark at [pos] on the anchor of class [markClass] in
  /// record [recordIndex] of an anchor matrix at [matrixOffset] (BaseArray,
  /// LigatureAttach or Mark2Array layout) attached to the glyph at [target].
  bool _attach(GlyphBuffer buf, int pos, int target, int markArray,
      int markIndex, int matrixOffset, int recordIndex, int classCount) {
    final markRecord = markArray + 2 + markIndex * 4;
    final markClass = r.u16(markRecord);
    final markAnchorOffset = r.u16(markRecord + 2);
    if (markClass >= classCount || markAnchorOffset == 0) return false;
    final anchorOffset =
        r.u16(matrixOffset + 2 + (recordIndex * classCount + markClass) * 2);
    if (anchorOffset == 0) return false;
    final markAnchor = Anchor.read(r, markArray + markAnchorOffset);
    final baseAnchor = Anchor.read(r, matrixOffset + anchorOffset);
    buf.glyphs[pos]
      ..xOffset = baseAnchor.x - markAnchor.x
      ..yOffset = baseAnchor.y - markAnchor.y
      ..attachType = 1
      ..attachChain = target - pos;
    return true;
  }

  /// Nearest preceding non-mark glyph, as HarfBuzz searches for it.
  static int _previousBase(GlyphBuffer buf, int pos) {
    for (var j = pos - 1; j >= 0; j--) {
      if (buf.glyphs[j].glyphClass != 3) return j;
    }
    return -1;
  }

  int _applyMarkToBase(LookupTable lookup, int sub, GlyphBuffer buf, int pos) {
    final markIndex =
        Coverage.parse(r, sub + r.u16(sub + 2)).indexOf(buf.glyphs[pos].gid);
    if (markIndex < 0) return -1;
    final base = _previousBase(buf, pos);
    if (base < 0) return -1;
    final baseIndex =
        Coverage.parse(r, sub + r.u16(sub + 4)).indexOf(buf.glyphs[base].gid);
    if (baseIndex < 0) return -1;
    final classCount = r.u16(sub + 6);
    final markArray = sub + r.u16(sub + 8), baseArray = sub + r.u16(sub + 10);
    if (baseIndex >= r.u16(baseArray)) return -1;
    return _attach(buf, pos, base, markArray, markIndex, baseArray, baseIndex,
            classCount)
        ? pos + 1
        : -1;
  }

  int _applyMarkToLigature(
      LookupTable lookup, int sub, GlyphBuffer buf, int pos) {
    final mark = buf.glyphs[pos];
    final markIndex = Coverage.parse(r, sub + r.u16(sub + 2)).indexOf(mark.gid);
    if (markIndex < 0) return -1;
    final lig = _previousBase(buf, pos);
    if (lig < 0) return -1;
    final ligGlyph = buf.glyphs[lig];
    final ligIndex =
        Coverage.parse(r, sub + r.u16(sub + 4)).indexOf(ligGlyph.gid);
    if (ligIndex < 0) return -1;
    final classCount = r.u16(sub + 6);
    final markArray = sub + r.u16(sub + 8), ligArray = sub + r.u16(sub + 10);
    if (ligIndex >= r.u16(ligArray)) return -1;
    final attach = ligArray + r.u16(ligArray + 2 + ligIndex * 2);
    final compCount = r.u16(attach);
    if (compCount == 0) return -1;
    final comp =
        ligGlyph.ligId != 0 && ligGlyph.ligId == mark.ligId && mark.ligComp > 0
            ? (mark.ligComp < compCount ? mark.ligComp : compCount) - 1
            : compCount - 1;
    return _attach(
            buf, pos, lig, markArray, markIndex, attach, comp, classCount)
        ? pos + 1
        : -1;
  }

  int _applyMarkToMark(LookupTable lookup, int sub, GlyphBuffer buf, int pos) {
    final mark1 = buf.glyphs[pos];
    final mark1Index =
        Coverage.parse(r, sub + r.u16(sub + 2)).indexOf(mark1.gid);
    if (mark1Index < 0) return -1;
    // Skip only by mark filtering set / attachment type, never by IgnoreMarks.
    final relaxed = LookupTable(
      type: lookup.type,
      flag: lookup.flag &
          ~(lookupFlagIgnoreBaseGlyphs |
              lookupFlagIgnoreLigatures |
              lookupFlagIgnoreMarks),
      subtableOffsets: lookup.subtableOffsets,
      markFilteringSet: lookup.markFilteringSet,
    );
    final j = buf.prev(pos, relaxed);
    if (j < 0) return -1;
    final mark2 = buf.glyphs[j];
    if (mark2.glyphClass != 3) return -1;
    final sameBase = mark1.ligId == mark2.ligId
        ? (mark1.ligId == 0 || mark1.ligComp == mark2.ligComp)
        : (mark1.ligId > 0 && mark1.ligComp == 0) ||
            (mark2.ligId > 0 && mark2.ligComp == 0);
    if (!sameBase) return -1;
    final mark2Index =
        Coverage.parse(r, sub + r.u16(sub + 4)).indexOf(mark2.gid);
    if (mark2Index < 0) return -1;
    final classCount = r.u16(sub + 6);
    final mark1Array = sub + r.u16(sub + 8), mark2Array = sub + r.u16(sub + 10);
    if (mark2Index >= r.u16(mark2Array)) return -1;
    return _attach(buf, pos, j, mark1Array, mark1Index, mark2Array, mark2Index,
            classCount)
        ? pos + 1
        : -1;
  }

  /// Adds each parent's offsets to the glyphs attached to it, following
  /// attachment chains (HarfBuzz `propagate_attachment_offsets`). Advances
  /// must be final (mark advances already zeroed) when this runs.
  static void finishOffsets(GlyphBuffer buf, {bool rtl = true}) {
    final glyphs = buf.glyphs;
    final done = List<bool>.filled(glyphs.length, false);
    void propagate(int i, int depth) {
      if (done[i]) return;
      done[i] = true;
      final g = glyphs[i];
      final chain = g.attachChain;
      if (chain == 0 || depth == 0) return;
      final j = i + chain;
      if (j < 0 || j >= glyphs.length) return;
      propagate(j, depth - 1);
      final p = glyphs[j];
      if (g.attachType == 2) {
        g.yOffset += p.yOffset;
      } else {
        g.xOffset += p.xOffset;
        g.yOffset += p.yOffset;
        if (j < i) {
          if (rtl) {
            for (var k = j + 1; k <= i; k++) {
              g.xOffset += glyphs[k].xAdvance;
              g.yOffset += glyphs[k].yAdvance;
            }
          } else {
            for (var k = j; k < i; k++) {
              g.xOffset -= glyphs[k].xAdvance;
              g.yOffset -= glyphs[k].yAdvance;
            }
          }
        }
      }
    }

    for (var i = 0; i < glyphs.length; i++) {
      propagate(i, 64);
    }
  }
}
