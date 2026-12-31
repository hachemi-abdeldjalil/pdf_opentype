# Release checklist

1. When HarfBuzz is upgraded on the dev machine, regenerate the fixtures
   (`dart run tool/gen_fixtures.dart`) and review the parity diff before
   accepting it; update the version in `test/fixtures/README.md`.
2. When a new `pdf` release is out, re-check in its source:
   - `drawString` still frames text as `[`, `font.putText(...)`, `]TJ `;
   - `setFont` still writes `Tf`, then `Tc`, `Tw`, `Tz`, `Ts`, `Tr` in that
     order (`readTextState` reads them back from the stream tail);
   - `PdfTtfFont.prepare` still builds the Type0 font from
     `charToGlyphIndexMap` and `unicodeCMap.cmap`, and still runs before the
     character map is written (`ShapedTtfFont.prepare` swaps its values);
   - `TtfWriter.withChars` still reads glyphs through `readGlyph` and metrics
     from the `hmtx` and `hhea` tables (`ComposedTtf` extends both);
   - `RichText` still splits text on `\s`, places left-to-right words in order
     and adds twice the letter spacing after each span, and `MultiPage` still
     saves or restores a widget's context before each layout, except the first
     one of a `StatelessWidget`, which follows a layout without a height
     (`ArabicText`).
   Then widen the `pdf` constraint in `pubspec.yaml`.
3. Open `example/invoice.pdf` in Chrome, select all, copy, and check that the
   words read correctly. Tests cannot see how readers reorder text.
4. `dart pub downgrade pdf && dart test && dart pub upgrade && dart test`.
5. `dart analyze --fatal-infos && dart format --set-exit-if-changed .`
6. `dart compile wasm tool/wasm_check.dart -o /tmp/wasm_check.wasm`.
7. `dart pub publish --dry-run` and
   `dart pub global run pana --no-warning --exit-code-threshold 0 .`
8. Bump `version:` in `pubspec.yaml` and `packageVersion` in
   `lib/pdf_opentype.dart`, add the `CHANGELOG.md` entry, commit, tag
   `vX.Y.Z`, then `dart pub publish`.
