# `ArabicText`: a paragraph widget for pdf_opentype 0.2.0

Date: 2026-12-30. Status: approved 2026-12-31. Built 2026-12-31.

## Intent

`ShapedFont` fixes the letters. `pdf` still decides word order, line breaks and
fallback fonts, and it gets them wrong for Arabic mixed with anything else.
`ArabicText` takes over those three decisions for a paragraph, so invoices with
prices, phone numbers and product names come out right.

Why: these are the bugs people still hit after switching fonts, all reported on
DavBfr/dart_pdf. The widget is also the base for the paid Arabic/French/English
invoice kit.

```dart
ArabicText('اشتريت هاتف Samsung Galaxy Ultra جديد', style: style)
ArabicText('اتصل على ${ArabicText.ltr('+213 555 12 34 56')}')
ArabicText.rich(pw.TextSpan(children: [...]), textAlign: pw.TextAlign.justify)
```

## What happens today (measured on pdf 3.12.0 with pdf_opentype 0.1.1)

| Problem | Result with `pw.Text` | Cause |
|---|---|---|
| Latin phrase wraps (#1476) | line 1 "Galaxy Ultra", line 2 "Samsung" | the text is put in drawing order first, then cut into lines |
| Arabic in a fallback font (#1743) | letters not joined | fallback is applied one character at a time |
| `أُغلق في` (#1920) | `RangeError`, no PDF | `pdf`'s bidi step |
| Phone number (#2001) | groups in reverse order | the Unicode rules ask for this; the text must be isolated |
| Isolating it with U+2066/U+2069 | right order, but two boxes are drawn | the control characters reach the font |
| `ګډ` on its own | reversed | the word reaches the font with no sign of its direction |

`pdf`'s layout classes (`_Line`, `_Word`) are private, so they cannot be fixed by
subclassing `RichText`.

## Goals

1. Right word order in every line for text mixing Arabic with Latin, numbers,
   brackets and punctuation, following the Unicode Bidirectional Algorithm
   (UAX #9), isolates included.
2. Line breaks chosen in reading order, before reordering.
3. Fallback fonts applied to whole words, so Arabic joins in a fallback font.
4. Alignment: start, end, left, right, center and justify (wider word gaps).
5. A simple way to keep a phone number, IBAN or formula left to right.
6. Works in `Table`, `TableHelper` (as a cell widget), `Container` and `Column`.
   Splits between lines across pages when it is a direct child of `MultiPage`,
   or inside a `Container` or `Padding` that is.
7. Copied text is as good as with `ShapedFont` today.
8. All six rows of the table above come out right.

## Non-goals for 0.2.0

- Stretched-letter (kashida) justification: planned for 0.3.0.
- `WidgetSpan`, hyphenation, ellipsis, `tightBounds`, `TextOverflow.clip`.
  A `WidgetSpan` throws `UnsupportedError` with a message naming `pw.RichText`.
- Guessing which numbers are phone numbers. `10 20 30` may be a list, so a wrong
  guess would silently corrupt data. The caller says so with `ltr()`.
- Line breaking inside unspaced text (Chinese, Thai).
- Splitting a paragraph across pages inside a `Column` or a table row. `pdf`
  moves those children whole, for `pw.Text` too.
- An underline, background or link area that covers the space between two fonts.
  `pdf` joins them only within one style, so underlined text that switches from
  a Latin font to an Arabic one has a small break there, as in `pw.RichText`.
- Hebrew. It may work, but it is not tested or claimed.

## Anti-goals

- Changing `ShapedFont`. Existing users keep the one-line switch and get the same
  output, byte for byte.
- Our own text painting. `pdf` keeps drawing the text, underlines, backgrounds
  and links.

The 0.1 design listed "replacing `pw.Text` with a custom widget" as an anti-goal,
to keep migration free. `ShapedFont` still offers that. The widget is an opt-in
for text the font alone cannot fix, because `pdf` damages it first.

## Constraints

- Pure Dart, no new runtime dependency, `pdf: ">=3.11.0 <4.0.0"`, SDK `^3.5.0`,
  web and Wasm.
- Additive release: 0.2.0, one new public class.

## Approaches considered

| | Approach | Trade-off |
|---|---|---|
| **A (chosen)** | Work out order and line breaks ourselves, then give `pdf` one left-to-right `pw.RichText` per line, words already in drawing order, stacked in a `pw.Column` | Least code. `pdf` still draws, decorates and splits pages. Depends on how `RichText` places left-to-right words, which is plain behaviour covered by tests |
| B | Our own layout and painting through `PdfGraphics` | Full control, but we would rewrite underlines, backgrounds, links and page splitting, and maintain them |
| C | Send the fix to `pdf` | Best for everyone, but it changes the core of its layout and we do not control when it is merged. Worth proposing after 0.2.0 proves the behaviour |

A was picked because every risky part was tried by hand first (see Evidence).

For the order itself: the `bidi` package that `pdf` uses converts letters to
presentation forms, has the #1920 crash and does not expose levels publicly. We
write our own UAX #9 step and check it with Unicode's official test file.

## Public API

```dart
class ArabicText extends pw.Widget with pw.SpanningWidget {
  ArabicText(String text, {pw.TextStyle? style, pw.TextAlign? textAlign,
      pw.TextDirection? textDirection, int? maxLines,
      double textScaleFactor = 1.0});

  ArabicText.rich(pw.InlineSpan text, {/* same, without style */});

  /// [text] wrapped in U+2066 ... U+2069, so it keeps its left-to-right order.
  static String ltr(String text);
}
```

- **`textDirection`**: the given value; else rtl if the ambient `Directionality`
  is rtl; else taken from each paragraph's first strong letter, and ltr if it has
  none. `pdf`'s ambient default is ltr whether or not anyone set it, so an ltr
  ambient value counts as "not set".
- **`textAlign`**: the given value, else the theme's, else start. `start` and
  `end` follow the paragraph's direction.
- **`maxLines`**: the given value, else the theme's. Later lines are dropped.
- Styles merge with the theme and parent spans as in `pw.RichText`. Span
  annotations (links) are kept.

## Layout steps

1. **Collect.** Walk the span tree with `visitChildren`, giving one string plus
   the style and annotation of each part. Characters that are already
   presentation forms become their letters (`presentationFormTable`), except word
   ligatures such as U+FDFA. Split into paragraphs at `\n`.
2. **Levels.** Run UAX #9 over the paragraph and get one level per character.
   Style changes do not affect it. **Exception, added while planning:** a
   paragraph with no right-to-left letter is ordered left to right, whatever its
   direction; the direction then only sets the alignment. `pw.Text` does this
   today, and without it a cell holding only `1 250,50 DA` in a right-to-left
   document would become `DA 250,50 1`. This holds for Arabic-Indic digits too,
   whose groups the Unicode rules would reverse even in left-to-right text, and
   `ltr()` adds an override for them (both added after the review).
3. **Runs.** Cut the text where the level, style or font changes. Also cut:
   - at every whitespace character, no-break spaces included, because `pdf`
     splits there itself and places the pieces left to right;
   - around a word ligature such as `ﷺ` (U+FDFA), because any presentation form
     makes `ShapedFont` read the whole word as reversed;
   - around a character that no font supports, or that only a bitmap emoji font
     does, because `pdf` cuts there too.

   Drop direction controls (marks, embeddings, isolates), and keep ZWNJ and ZWJ.
   Where a cut falls between two joined letters, add U+200D (ZWJ) on both sides so
   they keep their joined shapes. Widths are measured with it. Copied text then
   contains an invisible joiner at that point, so searching for that word may
   miss it. This only affects words with two styles, or too long for a line.
4. **Font per run.** The first font in this list that supports every character
   of the run and, if the run has Arabic letters, is a `ShapedFont`:
   1. the style's `font`, then its `fontFallback`;
   2. the style's `fontNormal`. With `ThemeData.withFont(base: ...)` alone, bold
      is still Helvetica-Bold, so bold Arabic is drawn in the regular weight;
   3. the first `ShapedFont` in any other style of the widget.

   Those last characters stay in the style's own font, and `pdf` draws the emoji
   or the missing-glyph box, as it does today. A word ligature counts as
   supported only if the font has that very glyph: Cairo does not have `ﷺ`, but
   `isRuneSupported` says yes and an empty box is drawn.

   If the widget has no `ShapedFont` at all, throw `ArgumentError` saying to add
   one, **whatever the text is**. A missing font then shows up on the first run,
   not the first time a customer has an Arabic name. Nothing else about the text
   can make the widget throw.
5. **Lines.** Fill lines word by word in reading order. Break at whitespace,
   never at a no-break space (U+00A0, U+202F, U+2007). A word wider than the line
   is split between letters, never between a letter and its marks. An empty
   paragraph keeps its height.
6. **Order.** For each line, reset trailing spaces to the paragraph level
   (rule L1) and reorder the runs (rule L2).
7. **Build.** One `pw.RichText(textDirection: ltr, softWrap: false)` per line:
   - left-to-right run: its text as it is;
   - right-to-left run with Arabic letters: its text in reading order, which
     `ShapedFont` shapes and mirrors itself;
   - right-to-left run without Arabic letters (a lone bracket, for example):
     reversed, with brackets mirrored by `mirrorOf`.

   Neighbouring runs with the same style and font share a `TextSpan` where a
   space separates them. They must share the same `TextStyle` object,
   since `pdf` compares styles by identity. Gaps are real space characters, not spacer widgets, which break
   underlines.
8. **Stack.** The widget places the lines itself, with `lineSpacing` between them.
   (Planned as a `Column`; changed while building, because a `Column` drops all
   its lines in a box shorter than one line, and keeps its page position when the
   same object is used again.) The widget
   is as wide as the space given if any line wrapped, otherwise as wide as its
   longest line, and never narrower than the minimum width it is given. Table cells
   set that minimum, and short right-aligned cells depend on it. This matches
   `pw.Text`. Each line is laid out with no width limit, so `RichText` cannot wrap
   it a second time.

**Justify** raises `wordSpacing` on each wrapped line until it fills the width.
The last line of a paragraph is not stretched.

**Rebuilding.** `Table` first lays out a cell with no width limit, then with the
real width, and `StatelessWidget` and `LayoutBuilder` keep their first build. So
`ArabicText` extends `Widget` directly, rebuilds its `Column` when the minimum
or maximum width changes, and otherwise keeps it, since the `Column` holds the page-split
position. The `SpanningWidget` methods pass through to it.

**Page splits.** Where `pdf` allows it (goal 6), `ArabicText` splits between
lines without being asked. `pw.Text` needs `TextOverflow.span` for that, and throws if it is too tall.

**Letter spacing.** `pdf` adds twice the letter spacing after every `TextSpan`
(measured: 6 pt extra for a spacing of 3). Line widths must count it. It shows as
a slightly wide joint where direction changes inside a word such as `سعر:100`.
This is documented, not fixed.

## Files

| File | Holds |
|---|---|
| `lib/src/bidi/bidi.dart` | UAX #9: levels for a paragraph, line reordering. No `pdf` import |
| `lib/src/bidi/bidi_data.dart` | generated: bidi classes, bracket pairs |
| `lib/src/pdf/paragraph.dart` | steps 1 and 3 to 6: runs, fonts, lines |
| `lib/src/pdf/arabic_text.dart` | the widget: steps 7 and 8, page splitting |
| `tool/gen_unicode_data.dart` | extended with `DerivedBidiClass.txt` and `BidiBrackets.txt` |

## Testing

- **Bidi:** every case in Unicode's `BidiCharacterTest.txt` (91,707 in version
  18.0), comparing levels and order. No allowlist. The file is committed gzipped
  under `test/`, which is not published. Its Unicode version must match the
  generated tables.
- **The six problems above:** one regression test each, checking the drawn order
  and, for #1476, which words are on each line.
- **Layout:** each alignment in both directions, justify, `maxLines`, no-break
  spaces, a word wider than the line, empty paragraphs, a table cell, 40 lines
  across `MultiPage` with none lost or repeated, also inside a `Container`, an underline across a gap, a
  link, and letter spacing.
- **Fonts:** Latin base with Arabic fallback, Arabic base with Latin fallback,
  bold with only a regular `ShapedFont`, and no `ShapedFont` at all (throws even
  for English text).
- **Cuts, each checked for order and joining:** `كتاب` + no-break space +
  `جديد`, an emoji between two Arabic words with no spaces, `النبيﷺ` with and
  without the glyph in the font, two colours inside `محمد`, and an Arabic word
  wider than the line.
- **Table cell:** a short right-to-left cell sits at the right edge.
- **No change to `ShapedFont`:** existing tests pass unedited.
- **By eye and by copy:** the example invoice rendered, then copied in real
  Chrome (release checklist).
- CI runs on the lowest and latest `pdf`, plus the Wasm compile check.

## Documentation and release

README: a short "Mixed text and paragraphs" section with a before/after image,
when to use `ShapedFont` alone and when `ArabicText`, and `ltr()` for phone
numbers. Limits that the widget lifts are marked "with `pw.Text`". The example
invoice uses it. CHANGELOG 0.2.0. Publishing needs the owner's separate approval.

## Done when

All tests above pass, the six problems are fixed in a rendered PDF, copied text
in Chrome is no worse than 0.1.1 on the same strings, and pana stays at 160.

## Evidence (scratch probes, not in the repo)

Hand-ordered lines were drawn with the published 0.1.1:
- mixed Arabic/Latin, the isolated phone number, `أُغلق في`, `ګډ` (Amiri) and
  brackets all draw correctly;
- Arabic joins when its run is given the shaped font directly;
- a 40-line `Column` splits across four pages with every line present once;
- an underline is continuous when gaps are spaces and broken when they are
  `SizedBox` widgets;
- adjacent spans leave no gap when letter spacing is 0;
- `محمد` in two colours stays joined with U+200D at the cut, in Amiri and Cairo,
  and comes apart without it;
- Chrome copies the isolated phone line with its number groups reversed, although
  the page shows them correctly: it works out the order again without knowing
  about the isolate. Poppler copies it correctly. (An earlier version of this
  line said the opposite; corrected while building.) Lines that start or end with
  Latin can still be copied with the words in another order, a reader limit
  already in the README.

## Left to the builder

- Data layout of the bidi tables and how levels are stored.
- How a line is given the full width for alignment.
- How the width of a character no font supports is measured (laying it out with
  `pdf` is the obvious way).
- Tabs and `\r` (treat as whitespace) and `TextSpan.baseline` (pass through).
- Whether word widths are cached beyond `ShapedTtfFont`'s own cache.

## Risks

- **`pdf` changes how `RichText` places words.** The CI run on the latest version
  catches it. The placement loop in 3.14.0 differs only in a fast path for
  plain ASCII words and an optional line splitter.
- **UAX #9 is easy to get subtly wrong.** The official test file covers it.
- **The cut rules mirror how `pdf` splits text.** They were checked against its
  source by a separate reader, and each has a test.
- **Users expect phone numbers to work without `ltr()`.** The README shows it in
  the first example. Prices next to Arabic words have the same trap: by the Unicode
  rules `سعر 1 250,50` shows the number as `250,50 1` when the thousands separator
  is a plain space. A no-break space (U+00A0 or U+202F) keeps it whole, and the README says
  so. (Found while planning; checked with `fribidi`.)
