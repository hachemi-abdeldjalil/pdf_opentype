# Shaping fixtures

One JSON file per (font, corpus line), generated from HarfBuzz with

```
hb-shape --font-file=<font> --output-format=json --no-glyph-names \
  --direction=<rtl|ltr> --script=<arab|latn> [--language=ar] --cluster-level=0 <text>
```

`--language=ar` is passed for `test/corpus/arabic.txt` cases only. The glyph
list is hb-shape's output order (visual order for rtl) with its field names:
`g` glyph id, `cl` cluster, `ax`/`ay` advance, `dx`/`dy` offset, in font units.

Regenerate with `dart run tool/gen_fixtures.dart` (needs `hb-shape` on the
path or at `/opt/homebrew/opt/harfbuzz/bin/hb-shape`).
