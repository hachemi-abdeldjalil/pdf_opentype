# pdf_opentype

Correct Arabic in PDFs made with the [`pdf`](https://pub.dev/packages/pdf)
package, in pure Dart. `pdf` picks letter forms from the Unicode
presentation forms and ignores the font's layout tables, so ligatures,
diacritic placement and kerning are lost and some fonts drop letters
outright. `pdf_opentype` runs the font's own GSUB and GPOS tables, the way
HarfBuzz does, and hands `pdf` the shaped, positioned glyphs. No native
code, so it works on the VM, in Flutter, on the web and under Wasm.

![The same invoice with pw.Font.ttf on the left and ShapedFont.ttf on the right](doc/before_after.png)

Left: `pw.Font.ttf` (`pdf` alone). Right: `ShapedFont.ttf`. Same font
(Cairo), same text. Source: [example/main.dart](example/main.dart).

## Install

```yaml
dependencies:
  pdf: ^3.11.0
  pdf_opentype: ^0.1.1
```

If the build then fails in `package:image` with "The method 'decodeLazy'
isn't defined", which happens with `pdf` alone on Dart 3.5, add this to your
app's `pubspec.yaml`:

```yaml
dependency_overrides:
  image: ">=4.0.17 <4.8.0"
```

## Migrate

One line:

```dart
// before
final font = pw.Font.ttf(bytes);
// after
final font = ShapedFont.ttf(bytes);
```

Use the result anywhere a `pw.Font` goes: `TextStyle(font: ...)`,
`ThemeData.withFont(base: ...)`, and so on.

## What you get

- Letter forms from the font's GSUB table, including contextual forms and
  stylistic ligatures, not only the four Unicode presentation forms.
- Ligatures such as lam-alef and the Allah ligature where the font has them.
- Diacritics placed by the font's anchors (GPOS mark positioning), so
  fatha, kasra, shadda and friends sit where the designer put them.
- Kerning and cursive attachment.
- Persian, Urdu, Kurdish, Pashto and the other languages of the Arabic
  script, including letters that have no presentation forms at all.
- Real text: each drawn letter maps back to its own Unicode character,
  whatever glyphs the font chose for it. Checked by copying or extracting
  Arabic, vowelled and mixed text in Chrome, Poppler and MuPDF, where words
  come out at least as well as with `pw.Font.ttf`, and by searching in macOS
  PDFKit. Not checked in Adobe Acrobat.
- Web and Wasm: the shaper is plain Dart over `ByteData`.

## Limits

- PDF stores text in drawing order and each reader rebuilds the reading
  order. Some get a line mixing Arabic with numbers or brackets wrong, with
  this font as with any other.
- `ShapedFont` must be the base font of a style. `pdf` hands fallback fonts
  one letter at a time (dart_pdf issue 1743), so a shaped font listed in
  `fontFallback` cannot join anything. Pair it with a font that also covers
  Latin, or put Latin text in its own `TextSpan` with its own font.
- TrueType outlines only. `.otf` fonts with CFF outlines are refused with
  `UnsupportedFontError`, as `pdf` cannot embed them either.
- Arabic script family only in 0.1. Indic and other complex scripts are
  planned; Latin and other simple scripts pass through with their own
  OpenType features applied.
- Letter spacing: `pdf` adds the spacing after every glyph, so
  `ShapedFont` cancels it after zero-width diacritics to keep them on their
  base. Spacing between letters still applies.
- A few words crash inside `pdf`'s own bidi step before any font is
  consulted (dart_pdf issue 1920, for example `أُغلق` with
  `textDirection: rtl`). `ShapedFont` shapes a word given in logical order
  correctly too, so `textDirection: ltr` avoids the crash for a single
  word; for a sentence `pdf` would then lay the words out left to right.
- A word made only of letters that have no Unicode presentation form (for
  example Pashto `ګډ`) reaches the font from `pdf`'s rtl step reversed and
  with nothing to tell it so; it is drawn reversed. Words that mix such
  letters with ordinary Arabic letters are fine.
- Brackets and quotes are mirrored for right-to-left runs from a short
  built-in table (`() [] {} <> «» ‹›` and a few more), not the full Unicode
  mirroring list.

## How it compares with pdf_text_shaper

|                     | pdf_opentype                  | pdf_text_shaper             |
|---------------------|-------------------------------|-----------------------------|
| Shaping engine      | Pure Dart                     | HarfBuzz through FFI        |
| Web and Wasm        | Yes                           | No                          |
| Output              | Real text, selectable         | Glyph outlines drawn as paths |
| Integration         | A `pw.Font`, nothing else     | A separate drawing widget   |

## Standalone shaping

The shaper works without `pdf`:

```dart
final font = OpenTypeFont.parse(bytes);
final result = font.shape('السلام عليكم');
for (final g in result.glyphs) {
  print('${g.gid} ${g.xAdvance} ${g.xOffset},${g.yOffset}');
}
```

`ShapeResult.glyphs` is in visual order (left to right on the page) with
advances and offsets in font units.

## Verified against HarfBuzz

The parity suite compares every glyph, advance and offset with
`hb-shape` 15.2.0 on seven fonts (Noto Naskh Arabic, Noto Sans Arabic,
Noto Kufi Arabic, Amiri, Cairo, Tajawal, IBM Plex Sans Arabic) over 1239
fixtures of running text. On that corpus all seven fonts match exactly and
the Amiri allowlist for tolerated differences is empty. Outside it, known
differences are the order of hamza marks (U+0654/U+0655) relative to vowels
and decomposed Latin accents, which are not composed.

## Contributing

- `tool/fetch_fonts.sh` downloads the test fonts.
- `dart run tool/gen_fixtures.dart` regenerates the HarfBuzz fixtures
  (needs `hb-shape` on the PATH).
- `dart run tool/gen_unicode_data.dart` regenerates the Unicode tables
  from the UCD files in `tool/ucd/`.
- `tool/release_checklist.md` is the release procedure.
