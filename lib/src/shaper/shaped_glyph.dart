import 'joining.dart';

/// One positioned glyph of a shaping result, in font units.
class ShapedGlyph {
  /// Creates a glyph.
  const ShapedGlyph({
    required this.gid,
    required this.cluster,
    required this.xAdvance,
    required this.yAdvance,
    required this.xOffset,
    required this.yOffset,
    required this.sourceChars,
    required this.form,
  });

  /// Glyph id in the font.
  final int gid;

  /// Index of the first source character of this glyph's cluster.
  final int cluster;

  /// Horizontal advance.
  final int xAdvance;

  /// Vertical advance.
  final int yAdvance;

  /// Horizontal placement offset.
  final int xOffset;

  /// Vertical placement offset.
  final int yOffset;

  /// Code points this glyph stands for, empty when another glyph of the
  /// same cluster already carries them.
  final List<int> sourceChars;

  /// Positional form the glyph was shaped with; `none` outside Arabic.
  final ArabicForm form;
}

/// Glyphs in visual order with the direction they were shaped in.
class ShapeResult {
  /// Creates a result.
  const ShapeResult(this.glyphs, this.rtl);

  /// Glyphs in visual (left-to-right drawing) order.
  final List<ShapedGlyph> glyphs;

  /// Whether the text was shaped right to left.
  final bool rtl;

  /// Sum of horizontal advances.
  int get totalAdvance => glyphs.fold(0, (sum, g) => sum + g.xAdvance);
}
