# Example

`main.dart` renders one A4 page with the same Arabic invoice twice: the
right column uses `ShapedFont.ttf` from this package, the left column the
plain `pw.Font.ttf` of the `pdf` package. Run it from the repository root
(it reads the fonts from `test/fonts/`):

```
dart run example/main.dart
```

It writes `example/invoice.pdf`. The image in `doc/before_after.png` is
page 1 of that file.
