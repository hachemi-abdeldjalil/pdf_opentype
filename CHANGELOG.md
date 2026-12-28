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
