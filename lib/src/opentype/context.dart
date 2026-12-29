import 'buffer.dart';
import 'layout_common.dart';
import 'reader.dart';

/// Applies nested lookup [lookupIndex] at [pos]; returns whether it changed the buffer.
typedef NestedApply = bool Function(
    int lookupIndex, GlyphBuffer buf, int pos, int mask);

/// A successful context match: the input glyph positions and the nested records.
class ContextMatch {
  /// Creates a match.
  ContextMatch(this.inputPositions, this.records);

  /// Buffer indices of the matched input glyphs, in order.
  final List<int> inputPositions;

  /// `(sequenceIndex, lookupIndex)` pairs to apply, in order.
  final List<(int, int)> records;
}

typedef _Matcher = bool Function(int index, int gid);

List<int>? _matchInput(GlyphBuffer buf, int pos, LookupTable lookup, int mask,
    int count, _Matcher m) {
  final positions = [pos];
  var i = pos;
  for (var k = 1; k < count; k++) {
    i = nextInput(buf, i, lookup, mask);
    if (i == -1 || !m(k, buf.glyphs[i].gid)) return null;
    positions.add(i);
  }
  return positions;
}

/// Next glyph after [i] that [lookup] does not skip, or -1 when there is
/// none or when its mask does not intersect [mask] (HarfBuzz fails the
/// match rather than skipping such a glyph).
int nextInput(GlyphBuffer buf, int i, LookupTable lookup, int mask) {
  final j = buf.next(i, lookup);
  if (j == -1 || buf.glyphs[j].mask & mask == 0) return -1;
  return j;
}

bool _matchBacktrack(
    GlyphBuffer buf, int pos, LookupTable lookup, int count, _Matcher m) {
  var i = pos;
  for (var k = 0; k < count; k++) {
    i = buf.prev(i, lookup);
    if (i == -1 || !m(k, buf.glyphs[i].gid)) return false;
  }
  return true;
}

bool _matchLookahead(
    GlyphBuffer buf, int last, LookupTable lookup, int count, _Matcher m) {
  var i = last;
  for (var k = 0; k < count; k++) {
    i = buf.next(i, lookup);
    if (i == -1 || !m(k, buf.glyphs[i].gid)) return false;
  }
  return true;
}

List<(int, int)> _records(FontReader r, int o, int count) =>
    [for (var i = 0; i < count; i++) (r.u16(o + i * 4), r.u16(o + i * 4 + 2))];

List<int> _u16s(FontReader r, int o, int count) =>
    [for (var i = 0; i < count; i++) r.u16(o + i * 2)];

/// Matches a (GSUB 5 / GPOS 7) context subtable at [sub] against [pos].
ContextMatch? matchContext(FontReader r, int sub, GlyphBuffer buf, int pos,
    LookupTable lookup, int mask) {
  final format = r.u16(sub);
  final gid = buf.glyphs[pos].gid;
  switch (format) {
    case 1:
      final ci = Coverage.parse(r, sub + r.u16(sub + 2)).indexOf(gid);
      if (ci < 0) return null;
      final setCount = r.u16(sub + 4);
      if (ci >= setCount) return null;
      final set = sub + r.u16(sub + 6 + ci * 2);
      final ruleCount = r.u16(set);
      for (var ri = 0; ri < ruleCount; ri++) {
        final rule = set + r.u16(set + 2 + ri * 2);
        final glyphCount = r.u16(rule), substCount = r.u16(rule + 2);
        final input = _u16s(r, rule + 4, glyphCount - 1);
        final positions = _matchInput(
            buf, pos, lookup, mask, glyphCount, (k, g) => input[k - 1] == g);
        if (positions != null) {
          return ContextMatch(positions,
              _records(r, rule + 4 + (glyphCount - 1) * 2, substCount));
        }
      }
      return null;
    case 2:
      if (Coverage.parse(r, sub + r.u16(sub + 2)).indexOf(gid) < 0) return null;
      final classDef = ClassDef.parse(r, sub + r.u16(sub + 4));
      final cls = classDef.classOf(gid);
      final setCount = r.u16(sub + 6);
      if (cls >= setCount) return null;
      final setOffset = r.u16(sub + 8 + cls * 2);
      if (setOffset == 0) return null;
      final set = sub + setOffset;
      final ruleCount = r.u16(set);
      for (var ri = 0; ri < ruleCount; ri++) {
        final rule = set + r.u16(set + 2 + ri * 2);
        final glyphCount = r.u16(rule), substCount = r.u16(rule + 2);
        final classes = _u16s(r, rule + 4, glyphCount - 1);
        final positions = _matchInput(buf, pos, lookup, mask, glyphCount,
            (k, g) => classDef.classOf(g) == classes[k - 1]);
        if (positions != null) {
          return ContextMatch(positions,
              _records(r, rule + 4 + (glyphCount - 1) * 2, substCount));
        }
      }
      return null;
    case 3:
      final glyphCount = r.u16(sub + 2), substCount = r.u16(sub + 4);
      final coverages = [
        for (var i = 0; i < glyphCount; i++)
          Coverage.parse(r, sub + r.u16(sub + 6 + i * 2))
      ];
      if (coverages.isEmpty || coverages[0].indexOf(gid) < 0) return null;
      final positions = _matchInput(buf, pos, lookup, mask, glyphCount,
          (k, g) => coverages[k].indexOf(g) >= 0);
      if (positions == null) return null;
      return ContextMatch(
          positions, _records(r, sub + 6 + glyphCount * 2, substCount));
    default:
      return null;
  }
}

/// Matches a (GSUB 6 / GPOS 8) chaining context subtable at [sub] against [pos].
ContextMatch? matchChainContext(FontReader r, int sub, GlyphBuffer buf, int pos,
    LookupTable lookup, int mask) {
  final format = r.u16(sub);
  final gid = buf.glyphs[pos].gid;
  switch (format) {
    case 1:
      final ci = Coverage.parse(r, sub + r.u16(sub + 2)).indexOf(gid);
      if (ci < 0) return null;
      final setCount = r.u16(sub + 4);
      if (ci >= setCount) return null;
      final set = sub + r.u16(sub + 6 + ci * 2);
      final ruleCount = r.u16(set);
      for (var ri = 0; ri < ruleCount; ri++) {
        var o = set + r.u16(set + 2 + ri * 2);
        final backCount = r.u16(o);
        final back = _u16s(r, o + 2, backCount);
        o += 2 + backCount * 2;
        final inputCount = r.u16(o);
        final input = _u16s(r, o + 2, inputCount - 1);
        o += 2 + (inputCount - 1) * 2;
        final aheadCount = r.u16(o);
        final ahead = _u16s(r, o + 2, aheadCount);
        o += 2 + aheadCount * 2;
        final substCount = r.u16(o);
        final positions = _matchInput(
            buf, pos, lookup, mask, inputCount, (k, g) => input[k - 1] == g);
        if (positions == null) continue;
        if (!_matchBacktrack(
            buf, pos, lookup, backCount, (k, g) => back[k] == g)) {
          continue;
        }
        if (!_matchLookahead(
            buf, positions.last, lookup, aheadCount, (k, g) => ahead[k] == g)) {
          continue;
        }
        return ContextMatch(positions, _records(r, o + 2, substCount));
      }
      return null;
    case 2:
      if (Coverage.parse(r, sub + r.u16(sub + 2)).indexOf(gid) < 0) return null;
      final backDef = ClassDef.parse(r, sub + r.u16(sub + 4));
      final inputDef = ClassDef.parse(r, sub + r.u16(sub + 6));
      final aheadDef = ClassDef.parse(r, sub + r.u16(sub + 8));
      final cls = inputDef.classOf(gid);
      final setCount = r.u16(sub + 10);
      if (cls >= setCount) return null;
      final setOffset = r.u16(sub + 12 + cls * 2);
      if (setOffset == 0) return null;
      final set = sub + setOffset;
      final ruleCount = r.u16(set);
      for (var ri = 0; ri < ruleCount; ri++) {
        var o = set + r.u16(set + 2 + ri * 2);
        final backCount = r.u16(o);
        final back = _u16s(r, o + 2, backCount);
        o += 2 + backCount * 2;
        final inputCount = r.u16(o);
        final input = _u16s(r, o + 2, inputCount - 1);
        o += 2 + (inputCount - 1) * 2;
        final aheadCount = r.u16(o);
        final ahead = _u16s(r, o + 2, aheadCount);
        o += 2 + aheadCount * 2;
        final substCount = r.u16(o);
        final positions = _matchInput(buf, pos, lookup, mask, inputCount,
            (k, g) => inputDef.classOf(g) == input[k - 1]);
        if (positions == null) continue;
        if (!_matchBacktrack(buf, pos, lookup, backCount,
            (k, g) => backDef.classOf(g) == back[k])) {
          continue;
        }
        if (!_matchLookahead(buf, positions.last, lookup, aheadCount,
            (k, g) => aheadDef.classOf(g) == ahead[k])) {
          continue;
        }
        return ContextMatch(positions, _records(r, o + 2, substCount));
      }
      return null;
    case 3:
      var o = sub + 2;
      final backCount = r.u16(o);
      final back = [
        for (var i = 0; i < backCount; i++)
          Coverage.parse(r, sub + r.u16(o + 2 + i * 2))
      ];
      o += 2 + backCount * 2;
      final inputCount = r.u16(o);
      final input = [
        for (var i = 0; i < inputCount; i++)
          Coverage.parse(r, sub + r.u16(o + 2 + i * 2))
      ];
      o += 2 + inputCount * 2;
      final aheadCount = r.u16(o);
      final ahead = [
        for (var i = 0; i < aheadCount; i++)
          Coverage.parse(r, sub + r.u16(o + 2 + i * 2))
      ];
      o += 2 + aheadCount * 2;
      final substCount = r.u16(o);
      if (input.isEmpty || input[0].indexOf(gid) < 0) return null;
      final positions = _matchInput(buf, pos, lookup, mask, inputCount,
          (k, g) => input[k].indexOf(g) >= 0);
      if (positions == null) return null;
      if (!_matchBacktrack(
          buf, pos, lookup, backCount, (k, g) => back[k].indexOf(g) >= 0)) {
        return null;
      }
      if (!_matchLookahead(buf, positions.last, lookup, aheadCount,
          (k, g) => ahead[k].indexOf(g) >= 0)) {
        return null;
      }
      return ContextMatch(positions, _records(r, o + 2, substCount));
    default:
      return null;
  }
}

/// Applies the nested lookup records of [m] in order, shifting later input
/// positions when an earlier nested lookup changes the buffer length.
void applyRecords(
    ContextMatch m, GlyphBuffer buf, int mask, NestedApply apply) {
  final positions = List<int>.of(m.inputPositions);
  for (final (seq, lookupIndex) in m.records) {
    if (seq >= positions.length) continue;
    final pos = positions[seq];
    if (pos >= buf.glyphs.length) continue;
    final before = buf.glyphs.length;
    apply(lookupIndex, buf, pos, mask);
    final delta = buf.glyphs.length - before;
    if (delta != 0) {
      for (var i = 0; i < positions.length; i++) {
        if (positions[i] > pos) positions[i] += delta;
      }
    }
  }
}
