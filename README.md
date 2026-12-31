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
  pdf_opentype: ^0.2.0
```

On Dart versions before 3.12 (Flutter's included), the build can fail in
`package:image` with "The method 'decodeLazy' isn't defined". It happens with
`pdf` alone too. Add this to your app's `pubspec.yaml`, and remove it once you
are on Dart 3.12 or later, where it would hold `pdf` back:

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

## Mixed text and paragraphs

`ShapedFont` fixes the letters. The order of the words, the line breaks and the
fallback fonts are still `pdf`'s, and they go wrong when Arabic is mixed with
Latin text or numbers. For such text use `ArabicText` in place of `pw.Text`:

```dart
ArabicText('اشتريت هاتف Samsung Galaxy Ultra جديد', style: style)
ArabicText('اتصل على ${ArabicText.ltr('+213 555 12 34 56')}', style: style)
ArabicText.rich(pw.TextSpan(children: [...]), textAlign: pw.TextAlign.justify)
```

![The same three texts with pw.Text on the left and ArabicText on the right](doc/mixed_text.png)

Left: `pw.Text`. Right: `ArabicText`. Same font (Amiri, as a `ShapedFont`).

- Plain Arabic on one line: `pw.Text` with a `ShapedFont` is enough.
- Arabic with product names, prices or brackets, text that wraps, or an Arabic
  font given as a fallback: `ArabicText`.

It takes its direction from `textDirection`, else from a right-to-left page, else
from the first letter of each paragraph. At least one of its fonts has to be a
`ShapedFont`.

**Phone numbers, account numbers and formulas need `ArabicText.ltr()`.** In
right-to-left text the Unicode rules put number groups separated by spaces from
right to left, which is right for a list and wrong for a phone number. The same
happens to a price next to Arabic words: `سعر 1 250,50` shows `250,50 1`. Write
the thousands separator as a no-break space (U+00A0 or U+202F), or use `ltr()`.
A price or phone number alone in its table cell is fine as it is. This holds for
`123` and `١٢٣` alike.

Coming from `pw.Text`: there is no `softWrap`, `overflow` or `tightBounds`, and an
empty text or a last line break takes the height of a line.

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
  this font as with any other. For example, a phone number inside an Arabic
  line that is shown correctly with `ArabicText.ltr()` is copied from Chrome
  with its groups reversed; Poppler copies it correctly.
- With `pw.Text`, `ShapedFont` must be the base font of a style. `pdf` hands
  fallback fonts one letter at a time (dart_pdf issue 1743), so a shaped font
  listed in `fontFallback` cannot join anything. Use `ArabicText`, pair it
  with a font that also covers Latin, or put Latin text in its own `TextSpan`
  with its own font.
- TrueType outlines only. `.otf` fonts with CFF outlines are refused with
  `UnsupportedFontError`, as `pdf` cannot embed them either.
- Arabic script family only for now. Indic and other complex scripts are
  planned; Latin and other simple scripts pass through with their own
  OpenType features applied.
- Letter spacing: `pdf` adds the spacing after every glyph, so
  `ShapedFont` cancels it after zero-width diacritics to keep them on their
  base. Spacing between letters still applies.
- With `pw.Text`, a few words crash inside `pdf`'s own bidi step before any
  font is consulted (dart_pdf issue 1920, for example `أُغلق` with
  `textDirection: rtl`). `ArabicText` does not use that step.
- With `pw.Text`, a word made only of letters that have no Unicode
  presentation form (for example Pashto `ګډ`) reaches the font from `pdf`'s
  rtl step reversed and with nothing to tell it so; it is drawn reversed.
  Words that mix such letters with ordinary Arabic letters are fine, and so
  is `ArabicText`.
- `ArabicText` does not take a `pw.WidgetSpan`. It continues on the next page
  only as a child of `pw.MultiPage`, or in a `pw.Container` or `pw.Padding`
  that is one; inside a `pw.Column` or a table row it moves whole, like
  `pw.Text`. An underline has a small gap where the font changes, and letter
  spacing is a little wider where the direction changes inside a word. A word
  with two styles, or too long for its line, contains an invisible joiner
  (U+200D) that a search may not match.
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
