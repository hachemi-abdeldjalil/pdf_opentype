import 'dart:math';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:pdf_opentype/pdf_opentype.dart';
import 'package:pdf_opentype/src/pdf/paragraph.dart';
import 'package:pdf_opentype/src/shaper/joining.dart';
import 'package:pdf_opentype/src/shaper/mirror.dart';
import 'package:test/test.dart';

import '../helpers.dart';

String text(SourceText t) => String.fromCharCodes(t.chars);

void main() {
  final naskh = ShapedFont.ttf(loadFont('NotoNaskhArabic-VF.ttf'));
  final cairo = ShapedFont.ttf(loadFont('Cairo-VF.ttf'));
  final amiri = ShapedFont.ttf(loadFont('Amiri-Regular.ttf'));
  final helv = pw.Font.helvetica();

  group('collectText', () {
    test('splits paragraphs and keeps styles', () {
      final red = pw.TextStyle(color: PdfColors.red);
      final p = collectText(
          pw.TextSpan(
              text: 'a\n\nb', children: [pw.TextSpan(text: 'c', style: red)]),
          testStyle(naskh));
      expect(p.map(text), ['a', '', 'bc']);
      expect(p[2].spans[0].style.color, PdfColors.black);
      expect(p[2].spans[1].style.color, PdfColors.red);
    });
    test('a Windows line end split between two spans', () {
      final p = collectText(
          const pw.TextSpan(
              text: 'a\r', children: [pw.TextSpan(text: '\nb\rc')]),
          testStyle(naskh));
      expect(p.map(text), ['a', 'b\rc']);
    });
    test('presentation forms become letters, U+FDFA stays', () {
      // meem-initial, hah-medial, meem-medial, dal-final; then lam-alef
      final p = collectText(
          const pw.TextSpan(text: '\uFEE3\uFEA4\uFEE4\uFEAA \uFEFB \uFDFA'),
          testStyle(naskh));
      expect(text(p.single), 'محمد لا \uFDFA');
    });
    test('a vowel after a lam-alef form goes back onto the lam', () {
      String letters(String s) =>
          text(collectText(pw.TextSpan(text: s), testStyle(naskh)).single);
      expect(letters('\uFEFB\u064E'), 'ل\u064Eا');
      expect(letters('\uFEFB\u064B'), 'لا\u064B'); // tanween: on the alef
    });
    test('a mark takes the style of its letter', () {
      final p = collectText(
              pw.TextSpan(text: 'ب', children: [
                pw.TextSpan(
                    text: '\u064Eت', style: pw.TextStyle(color: PdfColors.red))
              ]),
              testStyle(naskh))
          .single;
      expect(identical(p.spans[1], p.spans[0]), isTrue);
      expect(p.spans[2].style.color, PdfColors.red);
    });
    test('WidgetSpan is refused', () {
      expect(
          () => collectText(
              pw.WidgetSpan(child: pw.SizedBox()), testStyle(naskh)),
          throwsA(isA<UnsupportedError>()
              .having((e) => e.message, 'message', contains('pw.RichText'))));
    });
  });

  group('FontPicker', () {
    FontPicker picker(pw.TextStyle s) => FontPicker(
        testContext(), collectText(const pw.TextSpan(text: 'x'), s), s);
    pw.Font pick(pw.TextStyle s, String run) =>
        picker(s).styleFor(run.runes.toList(), s).font!;

    test('Arabic goes to the shaped fallback, Latin to the base', () {
      final s =
          testStyle(helv).copyWith(fontFallback: [pw.Font.courier(), naskh]);
      expect(pick(s, 'محمد'), same(naskh));
      expect(pick(s, 'Order'), same(helv));
    });
    test('an ordinary font with Arabic letters is passed over', () {
      final plain = pw.Font.ttf(loadFont('NotoNaskhArabic-VF.ttf'));
      final s = testStyle(plain).copyWith(fontFallback: [amiri]);
      expect(pick(s, 'محمد'), same(amiri));
      expect(pick(s, 'Order'), same(plain));
    });
    test(
        'a run with a character missing from an Arabic base goes to the fallback',
        () {
      expect(pick(testStyle(naskh).copyWith(fontFallback: [helv]), 'x±y'),
          same(helv));
    });
    test('bold with only a regular ShapedFont uses it', () {
      final s = pw.TextStyle.defaultStyle().merge(
          pw.TextStyle(fontNormal: naskh, fontWeight: pw.FontWeight.bold));
      expect(pick(s, 'محمد'), same(naskh));
    });
    test('no ShapedFont throws, even for Latin text', () {
      expect(
          () => picker(testStyle(helv)),
          throwsA(isA<ArgumentError>()
              .having((e) => '$e', 'message', contains('ShapedFont'))));
    });
    test('word ligature needs the glyph itself', () {
      final s = testStyle(cairo).copyWith(fontFallback: [amiri]);
      expect(pick(s, '\uFDFA'), same(amiri));
      expect(picker(testStyle(cairo)).isSupported([0xFDFA], testStyle(cairo)),
          isFalse);
    });
    test('same style and font give the same object', () {
      final s = testStyle(helv).copyWith(fontFallback: [naskh]);
      final p = picker(s);
      expect(p.styleFor([0x628], s), same(p.styleFor([0x62A], s)));
    });
    test('unsupported text keeps its style', () {
      final s = testStyle(naskh);
      expect(picker(s).styleFor([0x1F600], s), same(s));
    });
  });

  final context = testContext().inheritFrom(pw.ThemeData.base());

  List<ParagraphLine> lay(String s,
      {double w = double.infinity,
      bool? rtl,
      int? maxLines,
      pw.TextStyle? style,
      pw.InlineSpan? span}) {
    final base = style ?? testStyle(amiri);
    final source = collectText(span ?? pw.TextSpan(text: s), base);
    return layoutParagraphs(source,
        context: context,
        fonts: FontPicker(context, source, base),
        maxWidth: w,
        rtl: rtl,
        maxLines: maxLines);
  }

  List<String> words(ParagraphLine l) => [
        for (final p in l.pieces)
          if (!p.isSpace) p.text,
      ];

  double widthOf(String s) => lay(s, rtl: true).single.width;

  group('order', () {
    final cases = <(String, List<String>)>[
      ('اشتريت هاتف Samsung Galaxy', ['Samsung', 'Galaxy', 'هاتف', 'اشتريت']),
      ('أُغلق في', ['في', 'أُغلق']),
      ('سعر:100 (نص)', ['(نص)', '100', 'سعر:']),
      ('Order محمد علي', ['Order', 'علي', 'محمد']),
      ('اتصل \u2066+213 555 12\u2069', ['+213', '555', '12', 'اتصل']),
      ('ګډ ګډ', ['ګډ', 'ګډ']),
      ('كتاب\u00A0جديد', ['جديد', 'كتاب']),
      ('كتاب\u{1F600}جديد', ['جديد', '\u{1F600}', 'كتاب']),
      ('النبي\uFDFA', ['\uFDFA', 'النبي']),
      ('ا (12)', ['(', '12', ')', 'ا']),
      // A plain space splits a price in right-to-left text; a no-break one does not.
      ('سعر 1 250,50', ['250,50', '1', 'سعر']),
      ('سعر 1\u00A0250,50', ['1', '250,50', 'سعر']),
      ('می\u200Cخواهم', ['می\u200Cخواهم']),
      ('\u200Fنص\u200E', ['نص']),
    ];
    for (final (input, expected) in cases) {
      test(input, () => expect(words(lay(input).single), expected));
    }
  });

  test('no right-to-left letter: own order, given alignment', () {
    for (final s in [
      '1 250,50 DA',
      '+213 555 12',
      '28/12/2026',
      '٠٥٥٥ ١٢ ٣٤',
      '١ ٢٥٠٫٥٠',
      '٢٠٢٦-١٢-٣١',
    ]) {
      final l = lay(s, rtl: true).single;
      expect(words(l), s.split(' '));
      expect(l.rtl, isTrue);
    }
  });

  group('breaking', () {
    test('a Latin phrase wraps in reading order (dart_pdf 1476)', () {
      final l = lay('اشتريت هاتف Samsung Galaxy Ultra جديد',
          w: widthOf('اشتريت هاتف Samsung') + 1);
      expect(l.map(words), [
        ['Samsung', 'هاتف', 'اشتريت'],
        ['جديد', 'Galaxy', 'Ultra'],
      ]);
      expect(l.map((x) => x.wrapped), [true, false]);
    });
    test('no break at a no-break space', () {
      final l = lay('سعر 100\u00A0DA', w: widthOf('سعر 100') + 1, rtl: true);
      expect(l.map(words), [
        ['سعر'],
        ['DA', '100']
      ]);
    });
    test('no break where only the style changes', () {
      final l = lay('',
          w: widthOf('سعر 100') + 1,
          span: pw.TextSpan(text: 'سعر 100', children: [
            pw.TextSpan(text: 'DA', style: pw.TextStyle(color: PdfColors.red))
          ]));
      expect(l.map(words), [
        ['سعر'],
        ['100', 'DA']
      ]);
    });
    test('a word wider than the line splits between joined letters', () {
      final l = lay('سسسسسس', w: widthOf('سسس'));
      expect(l.length, greaterThan(1));
      expect(l.first.pieces.single.text, endsWith('\u200D'));
      expect(l[1].pieces.single.text, startsWith('\u200D'));
      expect(l.map((x) => x.pieces.single.text).join().replaceAll('\u200D', ''),
          'سسسسسس');
    });
    test('marks stay with their letter at any width', () {
      for (final w in [0.0, 0.1, 1.0]) {
        expect(
            lay('بَتِ', w: w)
                .map((x) => x.pieces.single.text.replaceAll('\u200D', '')),
            ['بَ', 'تِ']);
      }
    });
    test('Windows line ends and tabs', () {
      expect(lay('سطر\r\nثان\tنص').map(words), [
        ['سطر'],
        ['نص', 'ثان']
      ]);
    });
    test('empty text and empty lines keep their height', () {
      expect(lay('').single.emptyHeight, greaterThan(0));
      expect(lay('ا\n\nب').map((x) => x.pieces.isEmpty), [false, true, false]);
    });
    test('maxLines', () => expect(lay('ا\nب\nت', maxLines: 2).length, 2));
  });

  test('ltr() keeps groups of any digits in order', () {
    expect(words(lay('هاتف ${ArabicText.ltr('٠٥٥٥ ١٢ ٣٤')} نص').single),
        ['نص', '٠٥٥٥', '١٢', '٣٤', 'هاتف']);
    // Arabic words inside it still read from right to left.
    expect(words(lay('رمز ${ArabicText.ltr('A5 قميص أزرق')}').single),
        ['A5', 'أزرق', 'قميص', 'رمز']);
  });

  test('two colours in one word stay joined', () {
    final l = lay('',
        span: pw.TextSpan(text: 'مح', children: [
          pw.TextSpan(text: 'مد', style: pw.TextStyle(color: PdfColors.red))
        ]));
    expect(words(l.single), ['\u200Dمد', 'مح\u200D']);
    final d = lay('',
        span: pw.TextSpan(text: 'د', children: [
          pw.TextSpan(text: 'ار', style: pw.TextStyle(color: PdfColors.red))
        ]));
    expect(words(d.single), ['ار', 'د']);
  });

  test('width is what pdf lays out, with and without letter spacing', () {
    for (final ls in [0.0, 3.0]) {
      final style = testStyle(amiri).copyWith(letterSpacing: ls);
      for (final s in [
        'محمد',
        'سعر:100 (نص) DA',
        'Order محمد علي 5\u{1F600}'
      ]) {
        final line = lay(s, style: style).single;
        final box = pw.RichText(
            text: line.toSpan(),
            softWrap: false,
            textDirection: pw.TextDirection.ltr)
          ..layout(context, const pw.BoxConstraints());
        expect(line.width, closeTo(box.box!.width, 0.01), reason: '$s $ls');
      }
    }
  });

  test('fill widens the spaces to the given width', () {
    final line = lay('Order محمد علي (5)').single;
    final box = pw.RichText(
        text: line.toSpan(fill: 400),
        softWrap: false,
        textDirection: pw.TextDirection.ltr)
      ..layout(context, const pw.BoxConstraints());
    expect(box.box!.width, closeTo(400, 0.01));
  });

  test('spaces at the end of a paragraph are kept, at a wrap dropped', () {
    expect(lay('نص ').single.pieces.map((p) => p.text), [' ', 'نص']);
    final l = lay('نص  نص  ', w: widthOf('نص') + 0.1);
    expect(l.map((x) => x.pieces.map((p) => p.text)), [
      ['نص'],
      ['نص']
    ]);
    expect(l.last.wrapped, isFalse);
    expect(lay('  ').single.pieces, isEmpty);
  });

  test('a run no font covers is cut where the font changes', () {
    // Only Helvetica has ±, and no font here has 中.
    final style = testStyle(naskh).copyWith(fontFallback: [helv]);
    final l = lay('x±中y', style: style).single;
    expect(words(l), ['x±', '中', 'y']);
    expect(l.pieces.map((p) => p.style.font), [helv, naskh, naskh]);
  });

  test('joiners are left out for a font without them', () {
    final style = testStyle(helv).copyWith(fontFallback: [naskh]);
    expect(words(lay('a\u200Db', style: style).single), ['ab']);
  });

  test('neighbours with one style share a span', () {
    final span = lay('اشتريت هاتف Galaxy').single.toSpan();
    expect((span.children!.single as pw.TextSpan).text, 'Galaxy هاتف اشتريت');
  });

  test('alignment', () {
    final r = lay('نص').single, l = lay('abc').single;
    const a = pw.TextAlign.values;
    final free = 300 - r.width;
    expect({
      for (final x in a) x.name: lineOffset(r, 300, x)
    }, {
      'left': 0,
      'right': free,
      'start': free,
      'end': 0,
      'center': free / 2,
      'justify': free
    });
    expect(lineOffset(l, 300, pw.TextAlign.start), 0);
    expect(lineOffset(l, 300, pw.TextAlign.end), 300 - l.width);
  });

  test('random text: every character once, no line too wide', () {
    const parts = [
      'سلام', 'بَتِ', 'لا', 'د', 'abc', '12', '1,5', '(', ')', ' ', ' ', //
      '\u00A0', '\t', '\r', '\n', '\u200D', '\u200C', '\u2066', '\u2067',
      '\u2069', '\u202E', '\u202C', '\u200F', '\uFDFA', '،', '%', '\u0301',
    ];
    final random = Random(7);
    // Drawn characters, without white space and invisible ones.
    List<int> visible(Iterable<String> s) =>
        [for (final cp in s.join().runes) mirrorOf(min(cp, mirrorOf(cp)))]
          ..removeWhere((cp) =>
              String.fromCharCode(cp).trim().isEmpty ||
              cp >= 0x200C && cp <= 0x2069)
          ..sort();
    for (var k = 0; k < 1500; k++) {
      final s = [
        for (var i = random.nextInt(25); i > 0; i--)
          parts[random.nextInt(parts.length)],
      ].join();
      final w = random.nextDouble() * 200;
      final lines = lay(s, w: w, rtl: const [true, false, null][k % 3]);
      final reason = '$k "$s" $w';
      expect(visible(lines.expand(words)), visible([s]), reason: reason);
      for (final line in lines.where((l) => l.width > w + 0.001)) {
        final letters = words(line).join().runes.where((cp) =>
            cp != 0x200D && cp != 0x200C && joiningTypeOf(cp) != JoiningType.T);
        expect(letters.length, lessThanOrEqualTo(1), reason: reason);
      }
    }
  });
}
