# Example

`main.dart` renders one A4 page with the same Arabic invoice twice: the
right column uses `ShapedFont.ttf` from this package, the left column the
plain `pw.Font.ttf` of the `pdf` package. Run it from the repository root
(it reads the fonts from `test/fonts/`):

```
dart run example/main.dart
```

The second page shows three mixed texts with `pw.Text` and with `ArabicText`.

It writes `example/invoice.pdf`. The images `doc/before_after.png` and
`doc/mixed_text.png` are pages 1 and 2 of that file.
