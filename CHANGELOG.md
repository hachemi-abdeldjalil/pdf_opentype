## 0.2.0

- New `ArabicText` widget, to use in place of `pw.Text` for paragraphs that mix
  Arabic with Latin text, numbers or brackets:
  - lines break in reading order, so a product name that wraps is no longer
    split backwards (dart_pdf issue 1476);
  - Arabic letters join in a fallback font too (issue 1743);
  - words that crash `pdf`'s own right-to-left step are drawn (issue 1920);
  - `ArabicText.ltr()` keeps phone numbers and formulas in order (issue 2001);
  - long paragraphs continue on the next page of a `pw.MultiPage`.
- `ShapedFont` is unchanged.

## 0.1.1

- Fixed copied and extracted Arabic coming out with the letters of each word
  reversed in Chrome, Poppler and MuPDF. PDFs made with 0.1.0 have to be
  generated again.
- Letters are now searchable in macOS PDFKit.
- `ShapedFont.ttf(protect: true)` no longer leaves the text readable in the
  file.
- Fixed quotation marks around Arabic (`«»`, `‹›`, curly quotes) pointing
  inward, and landing on the wrong side of a number.
- README: a workaround for `package:image` failing to compile on Dart 3.5.

## 0.1.0

- Arabic-script OpenType shaping in pure Dart: GSUB (letter forms, ligatures,
  contextual lookups) and GPOS (mark placement, cursive attachment, kerning),
  for Arabic, Persian, Urdu, Kurdish and the other languages of the script.
- `ShapedFont.ttf`, a drop-in replacement for `pw.Font.ttf` that gives the
  `pdf` package shaped, positioned glyphs with real selectable text.
- Fallback shaping for fonts without GSUB: letter forms from the Unicode
  presentation forms and lam-alef ligatures from the cmap.
- Parity suite against HarfBuzz 15.2.0: 1239 fixtures over seven fonts.
- No native code: runs on the VM, Flutter, web and Wasm.
