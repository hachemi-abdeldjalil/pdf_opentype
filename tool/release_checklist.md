# Release checklist

1. When HarfBuzz is upgraded on the dev machine, regenerate the fixtures
   (`dart run tool/gen_fixtures.dart`) and review the parity diff before
   accepting it; update the version in `test/fixtures/README.md`.
2. When a new `pdf` release is out, re-check in its source:
   - `drawString` still frames text as `[`, `font.putText(...)`, `]TJ `;
   - `setFont` still writes `Tf`, then `Tc`, `Tw`, `Tz`, `Ts`, `Tr` in that
     order (`readTextState` reads them back from the stream tail);
   - `PdfTtfFont.prepare` still builds the Type0 font from
     `charToGlyphIndexMap` and `unicodeCMap.cmap`.
   Then widen the `pdf` constraint in `pubspec.yaml`.
3. `dart pub downgrade pdf && dart test && dart pub upgrade && dart test`.
4. `dart analyze --fatal-infos && dart format --set-exit-if-changed .`
5. `dart compile wasm tool/wasm_check.dart -o /tmp/wasm_check.wasm`.
6. `dart pub publish --dry-run` and
   `dart pub global run pana --no-warning --exit-code-threshold 0 .`
7. Bump `version:` in `pubspec.yaml` and `packageVersion` in
   `lib/pdf_opentype.dart`, add the `CHANGELOG.md` entry, commit, tag
   `vX.Y.Z`, then `dart pub publish`.
