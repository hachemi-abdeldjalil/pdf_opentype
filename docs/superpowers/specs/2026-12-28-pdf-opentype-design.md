# pdf_opentype — pure Dart OpenType shaping for the `pdf` package

Date: 2026-12-28. Status: draft for approval.

## Intent

A pub.dev package that makes Arabic-script text come out right in PDFs built
with the `pdf` package (3,059 likes, 2.83M downloads/30 days): correct letter
forms with any font, ligatures, diacritics placed where the font says, Persian
and Urdu letters, mixed Arabic/Latin lines. It is a drop-in `pw.Font`, so every
existing `pw.Text`, `pw.Table`, `pw.MultiPage` keeps working; the user changes
one line (`Font.ttf(bytes)` → `ShapedFont.ttf(bytes)`).

Why: the owner ships Arabic and French client apps (shop-pos receipts already
use `pdf` with Noto Naskh Arabic), wants an internationally used package as a
credential, and plans a MENA e-invoicing core for which a correctly shaped
Arabic invoice is the natural demo. The research report
(`reports/Pub dev ecosystem gaps 2026.md`) ranked this first.

## What exists today (verified in pdf 3.11.3 cache and 3.14.0 source)

- `pdf` has no OpenType layout: no GSUB, no GPOS, no GDEF. `TtfParser` reads
  `cmap`, `hmtx`, `glyf`/`loca`, `head`, `hhea`, bitmap tables only.
- Arabic is handled by (a) the `bidi` package: `logicalToVisual` runs the UBA
  and **also converts letters to Unicode presentation forms** (U+FB50–FDFF,
  U+FE70–FEFF) in `paragraph.dart` `_performShaping`; (b) a fallback table in
  `arabic.dart` (`use_arabic` dart-define). Consequences, all open issues on
  DavBfr/dart_pdf: fonts without presentation-form glyphs lose letters (#2000,
  Tajawal), diacritics crash (#1920), fallback fonts break (#1743), wrong forms
  (#1629), no Indic at all (#1907, #1852, #1817).
- Pipeline in `widgets/text.dart` (same in 3.14): for `TextDirection.rtl` the
  span text is passed through `bidi.logicalToVisual` **before** anything else,
  then split on whitespace into words; each word is measured with
  `font.stringMetrics(word, letterSpacing:)` and drawn with
  `canvas.drawString(font, size, word, x, y)`. For `TextDirection.ltr` the text
  reaches the font in logical order, untouched.
- `graphics.drawString` writes `BT … Td [` then `font.putText(buf, s)` then
  `]TJ ET`. Same framing in the 3.14 multi-span path. So a `PdfFont` subclass's
  `putText` controls everything between `[` and `]TJ`.
- `PdfTtfFont` writes a Type0 / Identity-H / CIDFontType2 font where CID i is
  the i-th rune first seen (`unicodeCMap.cmap`), subsets with `TtfWriter`
  (not exported) and emits `/ToUnicode` via `PdfUnicodeCmap` (not exported).
  Exported and reusable: `PdfFont`, `PdfTtfFont` (public fields
  `font`, `unicodeCMap`, `descriptor`, `file`, `widthsObject`), `TtfParser`
  (public mutable `charToGlyphIndexMap`, plus `glyphInfoMap`, `tableOffsets`,
  `bytes`, `readGlyph`), `PdfFontMetrics`. **Not** exported: `PdfStream`
  (so overrides leave the parameter untyped), the object model (`PdfDict`,
  `PdfNum`, `PdfArray`, `PdfObjectStream`), `TtfWriter`, `PdfUnicodeCmap`'s
  type. So a subclass cannot build its own font
  dictionary; it must drive the inherited `prepare()`. 3.14 added
  `PdfSettings.simpleTrueTypeFonts` and `PdfTtfFont.isCidFont`.
- Font fallback: `_preProcessSpans` calls `font.isRuneSupported(rune)` on the
  **original** runes and splits a span per font.
- Competition: `pdf_text_shaper` 1.1.1 (Nov 2026, 3 likes) wraps HarfBuzz by
  FFI, no web, paints glyphs as vector paths; `arabic_pdf_fixer` and the other
  `*_pdf_fixer` packages are its facades. `opentype_shaper` 0.3.4 is HarfRust
  native over FFI, no web, no pdf integration. No pure Dart OpenType shaper
  exists on pub.dev.

## Goals (v1)

1. Arabic script family shaped correctly for any TrueType-outline font with
   OpenType tables: Arabic, Persian, Urdu (naskh style), Kurdish, Pashto,
   Sindhi, Uyghur. Letter forms from GSUB (`isol fina medi init`), required and
   optional ligatures (`rlig liga calt`), `ccmp` and `locl`, mark positioning
   from GPOS (`mark mkmk`), kerning (`kern`) and cursive attachment (`curs`).
2. Drop-in: `ShapedFont.ttf(ByteData)` is a `pw.Font`; works inside `pw.Text`,
   `RichText`, `Table`, `MultiPage`, with both `TextDirection.rtl` and `.ltr`,
   and with letter spacing. It must be the **base** font of the style:
   `pdf`'s `_preProcessSpans` splits text at every rune the base font rejects
   and emits one span per rune, so Arabic reaching a fallback font arrives one
   letter at a time with no joining context (that is dart_pdf #1743, and no
   font subclass can fix it). Latin inside an Arabic base font is fine when the
   font covers Latin (Amiri, Cairo, Tajawal, IBM Plex Sans Arabic do; Noto
   Naskh Arabic does not); otherwise users put Latin in its own `TextSpan`.
   README states this plainly; the upstream follow-up (approach 3) is the fix.
3. Real text in the PDF: embedded, subsetted TrueType, Identity-H, with a
   `/ToUnicode` map so copy and search work. Positional forms map to their
   Unicode presentation-form code points (what `pdf` emits today, and what
   NFKC folds back to plain letters); glyphs with no code point (contextual
   alternates, cursive pieces) map to Private Use Area points. `shortcut:
   ToUnicode is per glyph not per cluster, revisit if pdf ever exports its
   object model or accepts an upstream hook`.
4. Pure Dart: no `dart:io`, no `dart:html`, no FFI, no Flutter dependency.
   Runs on all Flutter platforms including web and Wasm, and in Dart servers.
5. Correctness measured against HarfBuzz: for a fixture corpus of words and
   sentences across at least six open fonts (Noto Naskh Arabic, Noto Sans
   Arabic, Noto Kufi Arabic, Amiri, Cairo, Tajawal, IBM Plex Sans Arabic), the
   glyph IDs, advances and offsets equal `hb-shape` output exactly.
6. Standalone shaping API (`OpenTypeFont.parse(bytes)`,
   `font.shape(text, {script, language, features})` → glyph run) exposed
   publicly, so Flutter canvas or other PDF libraries can use it too.
7. pub.dev score 160/160, Wasm-ready, verified publisher, CI running tests and
   `pana` on every push.

## Non-goals (v1, deferred)

- Indic scripts (Devanagari, Bengali, Tamil…): need per-script reordering
  engines; the GSUB/GPOS core is designed so they can be added later.
- Syriac, N'Ko, Mongolian, Thaana: joining data is generic so they may work,
  but are not tested or claimed.
- CFF outlines (`.otf` with `CFF ` table): `pdf`'s own parser targets `glyf`;
  v1 refuses CFF fonts with a clear error.
- Kashida justification, vertical text, color and bitmap fonts, variable font
  instancing (default instance only), AAT/Graphite tables.
- Replacing `pdf`'s bidi: paragraph-level direction stays `pdf`'s job.

## Anti-goals

- Anything that needs a native build step or platform-specific code: that is
  the competitor's weakness and our whole reason to exist.
- Replacing `pw.Text` with a custom widget: the value is zero migration.
- Drawing glyphs as paths: files bloat and text stops being text.

## Constraints

- Depend on `pdf: ">=3.11.0 <4.0.0"`: everything used is public from 3.11,
  and shop-pos (first consumer) is on 3.11.3. CI runs the suite against the
  lowest and the latest 3.x, and the release checklist re-checks `drawString`
  framing on every `pdf` release, because `putText` relies on it.
- Unicode data (joining types from ArabicShaping.txt, canonical combining
  classes for Arabic marks, presentation-form → base letter table) is
  generated into Dart constants by a script in `tool/`, with the Unicode
  version recorded.
- Fonts used in tests are OFL-licensed and vendored under `test/fonts` with
  their licence files. `hb-shape` (HarfBuzz CLI, present on the dev Mac at
  `/opt/homebrew/opt/harfbuzz`) is a **dev-time** tool used by `tool/` to
  regenerate fixtures; CI only reads committed fixtures.
- Package name: `pdf_opentype` (free on pub.dev; `pdf_shaper`, `arabic_shaper`,
  `pdf_arabic`, `naskh` also free). Owner's call to rename before first publish.
- Location: `synapexa/pdf-opentype/` as its own git repository (the owner's
  Flutter apps keep using pub.dev or a path dependency).
- The owner's shop-pos receipt PDF is the first real consumer and smoke test.

## Approaches considered

1. **Pure Dart OpenType shaper behind a `PdfFont` subclass** (chosen). Reads
   GSUB/GPOS/GDEF itself, shapes per word, emits glyph IDs and positions into
   the TJ array. Pros: web and Wasm, no native toolchain, real text, small
   dependency surface, the one thing the competitors cannot do. Cons: the
   largest amount of code (estimate 3–4k lines plus generated tables); Arabic
   only at first.
2. HarfBuzz through FFI (like `pdf_text_shaper`) plus HarfBuzz compiled to Wasm
   for the web. Every script on day one. Rejected: a better copy of an existing
   package, five native build pipelines to maintain, and a Wasm bridge that is
   its own project.
3. Upstream a shaping hook into `pdf` itself. Rejected as the primary path: it
   depends on the maintainer's schedule (issue #1907 has been open since 2025)
   and ties releases to `pdf`'s. Kept as a follow-up: once v1 is stable, propose
   a `TextShaper` interface upstream and offer this package as the first
   implementation.
4. A separate `ShapedText` widget with its own layout. Rejected: forces users to
   migrate every text widget and reimplements line breaking that `pdf` already
   does.

## Design

### Package layout

```
pdf_opentype/
  lib/pdf_opentype.dart          exports ShapedFont, OpenTypeFont, shape API
  lib/src/opentype/              font file reading (pure data, no pdf import)
    tables.dart                  table directory, cmap (formats 4, 12), hmtx/hhea, head, maxp
    gdef.dart                    glyph classes, mark attachment classes, mark glyph sets
    layout.dart                  shared GSUB/GPOS: ScriptList, FeatureList, LookupList,
                                 Coverage (1,2), ClassDef (1,2), extension (GSUB 7 / GPOS 9)
    gsub.dart                    lookup types 1 single, 2 multiple, 3 alternate, 4 ligature,
                                 5 context, 6 chaining context (all three formats)
    gpos.dart                    lookup types 1 single, 2 pair (kern), 3 cursive, 4 mark-to-base,
                                 5 mark-to-ligature, 6 mark-to-mark, 7 context, 8 chaining
  lib/src/shaper/
    unicode_data.dart            GENERATED: joining types, combining classes, presentation forms
    joining.dart                 Arabic joining algorithm (UAX #9 §9 / ArabicShaping rules,
                                 ZWJ/ZWNJ, transparent marks)
    plan.dart                    feature plan per script, mirroring hb-ot-shaper-arabic: Arabic =
                                 stch ccmp locl isol fina fin2 fin3 medi med2 init rlig rclt calt liga clig mset
                                 | curs kern mark mkmk, with HarfBuzz's stage ordering;
                                 default (Latin etc.) = ccmp locl liga calt | kern mark mkmk
    shaper.dart                  text → clusters → glyph infos (gid, cluster, xAdvance, xOffset, yOffset);
                                 mark reordering by combining class inside a cluster
  lib/src/pdf/
    shaped_font.dart             ShapedFont extends pw.Font; buildFont → ShapedTtfFont
    shaped_ttf_font.dart         ShapedTtfFont extends PdfTtfFont (see below)
    synthetic_cmap.dart          glyph → synthetic code point (presentation form or PUA) registry
  test/                          hb-shape fixtures, unit tests per table type, end-to-end PDF test
  tool/                          gen_unicode_data.dart, gen_fixtures.dart (runs hb-shape)
  example/                       one-page Arabic/French invoice
```

### Shaping flow for one call from `pdf`

`pdf` calls the font word by word (split on whitespace), so joining context
never crosses a space, which matches Arabic. Steps inside `ShapedTtfFont`:

1. **Normalize the input.** If the word contains any presentation-form code
   point, `pdf` has already run `bidi.logicalToVisual` on it (RTL mode). bidi
   keeps words in logical order and reverses letters inside each word, with
   marks placed before their base, and `_Line.realign` later mirrors word
   positions, so the font only ever sees one reversed word: map presentation
   forms back to base letters with the generated table (the FE70–FE7E series
   decompose to space + mark; the space is dropped), reverse the run to logical
   order and move marks back after their base. If it contains none, the word is
   in logical order (LTR mode or no Arabic). `shortcut: presentation forms are
   the only signal that pdf already reordered the text; a word made solely of
   digits or marks is treated as logical, revisit if pdf exposes direction`.
2. **Segment into script runs** (Arabic, Common/inherited attached to the
   previous run, other). Pick the plan per run.
3. **Shape** each run: Unicode normalization of marks (reorder by combining
   class), joining types → `isol/fina/medi/init` feature masks per glyph,
   cmap lookup, GSUB lookups in feature order then lookup index order, GPOS
   lookups with cursive and mark attachment resolved to absolute offsets
   (HarfBuzz semantics, including `rtl` cursive attachment direction).
4. **Order for display.** RTL runs are reversed so glyph order is visual; mark
   offsets flip sign appropriately. Result: `List<ShapedGlyph>` with gid,
   advance, xOffset, yOffset (font units) and the source cluster.
5. **Cache** per (word, letterSpacing) in a small LRU, because `pdf` measures
   the same word two or three times before drawing it.

### `ShapedTtfFont extends PdfTtfFont`

The key trick: `PdfTtfFont.prepare()` embeds, subsets (`TtfWriter.withChars`),
writes `/W` and `/ToUnicode` entirely from two public structures,
`unicodeCMap.cmap` (CID → code point) and `font.charToGlyphIndexMap`
(code point → glyph). We never touch the dictionary. Instead, every shaped
glyph is registered under a **synthetic code point**: its Unicode
presentation form when one exists (U+FB50–FDFF, FE70–FEFF, which also covers
Persian/Urdu forms), else a Private Use Area point allocated from U+E000 (and
plane 15 if ever exhausted). `font.charToGlyphIndexMap[synthetic] = gid`, then
`putText` uses the CID index of that synthetic point in `unicodeCMap.cmap`
exactly as the parent does. Widths, subsetting, compound glyphs and ToUnicode
all follow for free. Marks keep their real code points.

- `isRuneSupported(rune)`: true if cmap has it, or if it is a presentation form
  whose base letter is in cmap, or a mark/ZWJ/ZWNJ.
- `stringMetrics(s, {letterSpacing})`: shape, sum advances (+ letterSpacing
  per glyph, like `pdf`), ink bounds from `glyphInfoMap` of the output glyphs
  with offsets applied; returns `PdfFontMetrics` in the same units as
  `PdfTtfFont`.
- `glyphMetrics(charCode)`: unchanged (single-character path still used by
  `pdf` for spaces).
- `putText(stream, s)`: shape, register each glyph's synthetic code point,
  then write TJ content: CIDs as 4-hex-digit values inside `<…>`; x offsets and
  advance corrections as TJ numbers in thousandths (negative moves right);
  y offsets via the text-rise operator: `…>] TJ 1.5 Ts [<…` and back to
  the previous rise after the mark. Every byte stays inside the `[` … `]TJ`
  that `drawString` writes. `Ts` takes unscaled text-space units and TJ
  numbers are in thousandths of the font size, and `putText` is not told the
  size: it reads the operands of the last `Tf` (and `Tc`, `Ts` if present) from
  the tail of the stream it is writing into, which `setFont` wrote a few bytes
  earlier. If no `Tf` is found, vertical offsets are skipped (marks stay at
  their designed height) and the text is still correct. The parameter is left
  untyped because `PdfStream` is not exported. `shortcut: operands read back
  from the stream tail, replace with an explicit size when pdf exposes one`.
- Letter spacing: `pdf` emits `Tc`, which the viewer applies after every glyph
  including zero-advance marks, while `PdfFontMetrics.append` skips spacing for
  zero-advance glyphs. Having read `Tc` back, `putText` cancels it after each
  mark with a TJ adjustment, so drawn width equals measured width and marks do
  not push the next letter. `stringMetrics` keeps `pdf`'s rule.
- `prepare()`: inherited, untouched.
- Diacritic advances: the parent zeroes the advance of Arabic mark code points
  in `glyphMetrics`; our `stringMetrics` does not call it per rune, so GPOS
  decides mark advances (normally zero), matching HarfBuzz.
- CFF fonts throw `UnsupportedError` at construction with the message
  "CFF outlines are not supported yet; use a TrueType (.ttf) font".

### Fonts without an Arabic GSUB

Legacy fonts that only carry presentation-form glyphs in `cmap` (pdf's own
test font hacen-tunisia, many older Arabic fonts) render today through those
forms. To keep the one-line swap safe, the shaper does what HarfBuzz calls
Arabic fallback shaping when the font has no `arab` script in GSUB: joining
types are computed as usual, each letter is mapped to its FBxx/FExx form via
the generated table and looked up in `cmap`, and lam-alef pairs become their
ligature forms. GPOS still applies if present. Fixtures cover one such font.

Note `TtfParser._parseCMapFormat4` already injects base-letter → isolated-form
aliases into `charToGlyphIndexMap` when `useBidi` is on, so on every font the
synthetic registry must overwrite entries on this instance's parser rather
than assume they are free; `PdfTtfFont` owns one parser per instance, so this
is safe. If `PdfSettings.simpleTrueTypeFonts` (3.14) is true the parent would
build a Latin-1 font; `ShapedTtfFont` throws `UnsupportedError` then.

### Public shaping API

```dart
final font = OpenTypeFont.parse(bytes);               // ByteData or Uint8List
final run = font.shape('السَّلامُ عليكم', script: Script.arabic);  // logical input
run.glyphs // [ShapedGlyph(gid, cluster, xAdvance, xOffset, yOffset)], visual order for RTL
```

### Testing

- Table readers: unit tests on hand-built byte arrays for each coverage/class/
  lookup format.
- Shaper: fixtures `test/fixtures/<font>/<case>.json` produced by
  `tool/gen_fixtures.dart` calling
  `hb-shape --output-format=json --no-glyph-names --no-clusters? ` (clusters
  kept) on a corpus (`test/corpus.txt`: isolated letters, all joining pairs,
  lam-alef variants, shadda+vowel stacks, Persian/Urdu letters, ZWNJ cases,
  digits inside Arabic, Latin inside Arabic, tatweel, hamza carriers). The
  test asserts equality of gid sequence, advances and offsets per glyph.
- End to end: build a PDF with `pw.Text` in rtl and ltr, with fallback in both
  directions, save, and assert the content stream contains the expected CID
  sequence, that the embedded font subset holds the shaped glyphs, and that
  the ToUnicode entry for the lam-alef glyph is U+FEFB. Plus a
  regression test for each dart_pdf issue listed above (Tajawal missing yeh,
  diacritics crash, fallback break).
- Smoke: shop-pos receipt rendered with `ShapedFont` and compared by eye once.

### Documentation and release

README: one before/after image, the one-line migration, supported scripts,
limits, how it differs from `pdf_text_shaper`. CHANGELOG, `example/`, topics
`pdf arabic opentype shaping rtl`. GitHub Actions: `dart analyze`, `dart test`,
`pana --exit-code-threshold 0`, `dart compile wasm` of a tiny harness to prove
Wasm compatibility. Release gate for 0.1.0: bit-exact `hb-shape` parity on
Noto Naskh Arabic, Noto Sans Arabic, Noto Kufi Arabic, Cairo, Tajawal and
IBM Plex Sans Arabic; Amiri (very large contextual GSUB/GPOS) may ship with a
committed allowlist of known deviations at ≥ 98% of cases, each listed in
the README, and must be exact before 1.0.

## What is left to the builder

- Exact binary layouts of the OpenType tables (follow the Microsoft OpenType
  spec; ensure `Extension` lookups and `ChainContext` format 3 are handled
  since Arabic fonts rely on them).
- HarfBuzz-compatible semantics for mark attachment on ligature components
  (GPOS type 5 uses the ligature component index recorded during GSUB type 4).
- Cursive attachment in RTL (HarfBuzz attaches the exit of the following glyph
  to the entry of the previous one and propagates y offsets along the chain).
- How much of UAX #9 to apply for digit runs inside a logical-order Arabic
  word in LTR mode (minimum: keep digit runs LTR).
- LRU size and whether to cache per document or per font object.
- Whether `ShapedFont` should also accept a pre-parsed `OpenTypeFont` to share
  parsing between multiple documents.
- Exact byte pattern for reading `Tf`/`Tc`/`Ts` operands from the stream tail
  (3.11 and 3.14 `setFont` both write them immediately before `Td`).

## Risks

- The synthetic-code-point trick mutates the `TtfParser` instance owned by the
  font object; each `ShapedTtfFont` must own its parser (it does: `PdfTtfFont`
  constructs one per instance), never a shared one.

- `pdf` changes `drawString` framing or starts shaping itself: pinned range
  and CI against latest; the upstream-hook follow-up reduces this risk.
- Presentation-form detection heuristic misfires on exotic input.
- Reading operands back from the content stream is a second dependency on
  `drawString`'s framing; both are covered by the same CI check.
- Font bugs: some free fonts have broken GPOS; HarfBuzz tolerates them, we must
  too (skip malformed lookups rather than throw).
- Performance on web for long documents: pure Dart table walking per word;
  the word cache and lazy table parsing should keep it acceptable; measure on
  a 50-page sample before 1.0.
