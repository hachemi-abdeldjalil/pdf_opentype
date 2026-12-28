import 'font.dart';
import 'layout_common.dart';

/// Mask that matches every glyph (non-positional features).
const int maskAll = 0xFFFFFFFF;

/// One glyph being shaped: identity, cluster, feature mask and position.
class GlyphInfo {
  /// Creates a glyph for [gid] from the cluster at [cluster].
  GlyphInfo(this.gid, this.cluster, {this.mask = maskAll, this.glyphClass = 0});

  /// Glyph id.
  int gid;

  /// Index of the first source character this glyph comes from.
  int cluster;

  /// Feature mask: bit `1 << form` for Arabic positional forms.
  int mask;

  /// Ligature id set by a GSUB ligature substitution, 0 otherwise.
  int ligId = 0;

  /// Ligature component this mark attaches to (1-based), 0 otherwise.
  int ligComp = 0;

  /// GDEF glyph class (0 unknown, 1 base, 2 ligature, 3 mark, 4 component).
  int glyphClass;

  /// Horizontal advance in font units.
  int xAdvance = 0;

  /// Vertical advance in font units.
  int yAdvance = 0;

  /// Horizontal placement offset in font units.
  int xOffset = 0;

  /// Vertical placement offset in font units.
  int yOffset = 0;

  /// Relative index of the glyph this one is attached to (0 = none).
  int attachChain = 0;

  /// 0 none, 1 mark attachment, 2 cursive attachment.
  int attachType = 0;

  /// Whether this is an unsubstituted default-ignorable character (ZWJ,
  /// ZWNJ, ...): hidden after shaping, skipped by GPOS.
  bool ignorable = false;
}

/// The glyph sequence a lookup operates on.
class GlyphBuffer {
  /// Wraps [glyphs] for [font], filling glyph classes from GDEF.
  GlyphBuffer(this.font, this.glyphs) {
    for (final g in glyphs) {
      g.glyphClass = _classOf(g.gid);
    }
  }

  /// The font whose tables apply.
  final OpenTypeFont font;

  /// The glyphs, in processing order.
  final List<GlyphInfo> glyphs;

  /// Whether lookups skip default-ignorable glyphs (true while GPOS runs).
  bool skipIgnorables = false;

  /// Lookups stop applying once the buffer grows past this many glyphs.
  int maxLen = 1 << 20;

  int _classOf(int gid) => font.gdef?.glyphClass(gid) ?? 0;

  /// Whether [lookup] skips [g] because of its flag.
  bool skips(GlyphInfo g, LookupTable lookup) {
    if (skipIgnorables && g.ignorable) return true;
    switch (g.glyphClass) {
      case 1:
        return lookup.ignoreBaseGlyphs;
      case 2:
        return lookup.ignoreLigatures;
      case 3:
        if (lookup.ignoreMarks) return true;
        final set = lookup.markFilteringSet;
        if (set != null) return !(font.gdef?.inMarkSet(set, g.gid) ?? false);
        final type = lookup.markAttachmentType;
        if (type != 0) return (font.gdef?.markAttachClass(g.gid) ?? 0) != type;
        return false;
      default:
        return false;
    }
  }

  /// Index of the next glyph after [i] not skipped by [lookup], or -1.
  int next(int i, LookupTable lookup) {
    for (var j = i + 1; j < glyphs.length; j++) {
      if (!skips(glyphs[j], lookup)) return j;
    }
    return -1;
  }

  /// Index of the previous glyph before [i] not skipped by [lookup], or -1.
  int prev(int i, LookupTable lookup) {
    for (var j = i - 1; j >= 0; j--) {
      if (!skips(glyphs[j], lookup)) return j;
    }
    return -1;
  }

  /// Replaces the glyph at [i] with [gid], keeping its cluster and mask.
  void replace(int i, int gid) {
    glyphs[i]
      ..gid = gid
      ..glyphClass = _classOf(gid)
      ..ignorable = false;
  }

  /// Replaces [count] glyphs from [start] with [gids], all taking the cluster
  /// and mask of the glyph at [start].
  void replaceRange(int start, int count, List<int> gids) {
    final first = glyphs[start];
    glyphs.replaceRange(start, start + count, [
      for (final gid in gids)
        GlyphInfo(gid, first.cluster,
            mask: first.mask, glyphClass: _classOf(gid)),
    ]);
  }

  /// Sets every cluster in `[start, end)` to the smallest cluster in the range.
  void merge(int start, int end) {
    var min = glyphs[start].cluster;
    for (var i = start + 1; i < end; i++) {
      if (glyphs[i].cluster < min) min = glyphs[i].cluster;
    }
    for (var i = start; i < end; i++) {
      glyphs[i].cluster = min;
    }
  }
}
