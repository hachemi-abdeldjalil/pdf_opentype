/// OpenType shaping for the `pdf` package in pure Dart.
///
/// Gives correct Arabic, Persian and Urdu letter forms, ligatures and
/// diacritic placement with any TrueType font, on every platform the `pdf`
/// package runs on, including web and Wasm.
library;

export 'src/opentype/font.dart' show OpenTypeFont, UnsupportedFontError;
export 'src/pdf/arabic_text.dart' show ArabicText;
export 'src/pdf/shaped_font.dart' show ShapedFont;
export 'src/pdf/shaped_ttf_font.dart' show ShapedTtfFont;
export 'src/shaper/joining.dart' show ArabicForm;
export 'src/shaper/script.dart' show Script;
export 'src/shaper/shaped_glyph.dart' show ShapedGlyph, ShapeResult;
export 'src/shaper/shaper.dart' show shapeCodePoints;

/// The version of this package, as published.
const String packageVersion = '0.2.0';
