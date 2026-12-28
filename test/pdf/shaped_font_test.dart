import 'dart:convert';
import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:pdf_opentype/pdf_opentype.dart';
import 'package:test/test.dart';

import '../helpers.dart';

/// Renders [child] on one page without compression and returns the PDF as
/// Latin-1 text so content streams and font objects can be searched.
Future<String> render(pw.Widget child) async {
  final doc = pw.Document(compress: false);
  doc.addPage(pw.Page(build: (_) => child));
  return latin1.decode(await doc.save());
}

/// Every `[...]TJ` array of the first content stream, as raw text.
List<String> tjArrays(String pdf) =>
    RegExp(r'\[([^\]]*)\]TJ').allMatches(pdf).map((m) => m.group(1)!).toList();

/// The 4-hex CIDs of a TJ array, in order.
List<String> cids(String tj) => RegExp(r'[0-9a-f]{4}')
    .allMatches(tj.replaceAll(RegExp(r'[^<>0-9a-f]'), ' '))
    .map((m) => m.group(0)!)
    .toList();

/// `cid -> unicode hex` from the ToUnicode bfchar block.
Map<String, String> bfchar(String pdf) => {
      for (final m
          in RegExp(r'<([0-9A-F]{4})> <([0-9A-F]{4})>').allMatches(pdf))
        m.group(1)!.toLowerCase(): m.group(2)!,
    };

class _FakeStream {
  final bytes = <int>[];
  void putByte(int b) => bytes.add(b);
  void putBytes(List<int> b) => bytes.addAll(b);
  void putString(String s) => bytes.addAll(latin1.encode(s));
  int get offset => bytes.length;
  Uint8List output() => Uint8List.fromList(bytes);
  @override
  String toString() => latin1.decode(bytes);
}

void main() {
  late ByteData naskh, tajawal;
  setUpAll(() {
    naskh = loadFont('NotoNaskhArabic-VF.ttf');
    tajawal = loadFont('Tajawal-Regular.ttf');
  });

  pw.TextStyle style(ByteData font,
          {double size = 20, double? letterSpacing}) =>
      pw.TextStyle(
          font: ShapedFont.ttf(font),
          fontSize: size,
          letterSpacing: letterSpacing);

  test('rtl paragraph shapes and embeds a subset CID font', () async {
    final pdf = await render(pw.Text('بسم',
        textDirection: pw.TextDirection.rtl, style: style(tajawal)));
    final tj = tjArrays(pdf);
    expect(tj, hasLength(1));
    final c = cids(tj.single);
    expect(c, hasLength(3));
    expect(pdf, contains('/Identity-H'));
    expect(pdf, contains(RegExp(r'/CIDToGIDMap\s*/Identity')));
    final map = bfchar(pdf);
    // Visual order: final meem, medial seen, initial beh.
    expect(c.map((x) => map[x]), ['FEE2', 'FEB4', 'FE91']);
    final length1 =
        int.parse(RegExp(r'/Length1 (\d+)').firstMatch(pdf)!.group(1)!);
    expect(length1, lessThan(tajawal.lengthInBytes));
  });

  test('ltr paragraph gets the same glyphs in the same order', () async {
    final rtl = await render(pw.Text('بسم',
        textDirection: pw.TextDirection.rtl, style: style(tajawal)));
    final ltr = await render(pw.Text('بسم',
        textDirection: pw.TextDirection.ltr, style: style(tajawal)));
    expect(cids(tjArrays(ltr).single), cids(tjArrays(rtl).single));
  });

  test('digits in rtl text keep their reading order', () async {
    final pdf = await render(pw.Text('عام 2026',
        textDirection: pw.TextDirection.rtl, style: style(tajawal)));
    final map = bfchar(pdf);
    final digits = tjArrays(pdf)
        .map((tj) => cids(tj).map((c) => map[c]).join(' '))
        .where((s) => s.contains('0032'));
    expect(digits.single, '0032 0030 0032 0036');
    final joined = await render(pw.Text('عام2026',
        textDirection: pw.TextDirection.rtl, style: style(tajawal)));
    final m2 = bfchar(joined);
    final all = cids(tjArrays(joined).single).map((c) => m2[c]).join(' ');
    expect(all, startsWith('0032 0030 0032 0036'),
        reason: 'digits sit visually left, in reading order');
  });

  test('a diacritic is raised with Ts and the rise is restored', () async {
    final pdf = await render(pw.Text('بَّ',
        textDirection: pw.TextDirection.rtl, style: style(naskh)));
    final stream = pdf.substring(pdf.indexOf('BT'), pdf.indexOf('ET'));
    final rises = RegExp(r'(-?[\d.]+) Ts')
        .allMatches(stream)
        .map((m) => double.parse(m.group(1)!))
        .toList();
    expect(rises.where((r) => r != 0), isNotEmpty);
    expect(rises.last, 0);
  });

  test('letter spacing is cancelled after zero-width marks', () async {
    final pdf = await render(pw.Text('بَا',
        textDirection: pw.TextDirection.rtl,
        style: style(tajawal, letterSpacing: 2)));
    final map = bfchar(pdf);
    final fathaCid = map.entries.firstWhere((e) => e.value == '064E').key;
    final tj = tjArrays(pdf).join(' ');
    // The fatha may carry its own x offset restore before the cancellation.
    expect(tj, contains(RegExp('<$fathaCid>' r'(\s*-?[\d.]+)*\s+100(\s|$)')),
        reason: '2 * 1000 / 20 after the fatha');
  });

  test('Tajawal final yeh is present (dart_pdf issue 2000)', () async {
    final pdf = await render(pw.Text('علي',
        textDirection: pw.TextDirection.rtl, style: style(tajawal)));
    final c = cids(tjArrays(pdf).single);
    expect(c, hasLength(3));
    expect(c, isNot(contains('0000')));
    expect(bfchar(pdf).values, contains('FEF2'));
  });

  test('diacritics render (dart_pdf issue 1920)', () async {
    // With textDirection.rtl this text crashes inside package:bidi before
    // any font is consulted; ShapedFont shapes Arabic under ltr too, which
    // is the documented workaround.
    final pdf = await render(pw.Text('أُغلق في',
        textDirection: pw.TextDirection.ltr, style: style(naskh)));
    expect(bfchar(pdf).values, containsAll(['064F', 'FE83']));
    expect(pdf, contains('TJ'));
  });

  group('ShapedTtfFont', () {
    late PdfDocument doc;
    late ShapedTtfFont font;
    setUp(() {
      doc = PdfDocument(compress: false);
      font = ShapedTtfFont(doc, tajawal);
    });

    test('stringMetrics edge cases', () {
      expect(font.stringMetrics(''), PdfFontMetrics.zero);
      expect(font.stringMetrics(' ').advanceWidth, greaterThan(0));
      expect(font.stringMetrics('\u064E').advanceWidth, 0);
      final two = font.stringMetrics('بب');
      expect(two.advanceWidth, closeTo((894 + 292) / 1000, 1e-6));
      expect(two.ascent, font.ascent);
      expect(font.stringMetrics('بب', letterSpacing: 1).advanceWidth,
          closeTo(two.advanceWidth + 2, 1e-6));
    });

    test('isRuneSupported', () {
      final n = ShapedTtfFont(doc, naskh);
      expect(n.isRuneSupported(0x0628), isTrue);
      expect(n.isRuneSupported(0xFE91), isTrue);
      expect(n.isRuneSupported(0xFC60), isTrue);
      expect(n.isRuneSupported(0x200D), isTrue);
      expect(n.isRuneSupported(0x1F600), isFalse);
      expect(n.isRuneSupported(0x1AB0), isFalse);
    });

    test('putText writes CIDs and x adjustments into the open TJ array', () {
      final s = _FakeStream()..putString('BT /F1 20 Tf 0 0 Td [');
      font.putText(s, 'لا');
      final out = s.toString().substring('BT /F1 20 Tf 0 0 Td ['.length);
      expect(out, matches(RegExp(r'^(-?[\d.]+ )?<[0-9a-f]{4}>( -?[\d.]+)?$')));
      expect(font.unicodeCMap.cmap, contains(0xFEFB));
    });

    test('two documents do not share registrations', () {
      final other = ShapedTtfFont(PdfDocument(), tajawal);
      final s1 = _FakeStream()..putString('BT /F1 20 Tf [');
      final s2 = _FakeStream()..putString('BT /F1 20 Tf [');
      font.putText(s1, 'بَّ');
      other.putText(s2, 'سس');
      bool hasPua(ShapedTtfFont f) => f.font.charToGlyphIndexMap.keys
          .any((k) => k >= 0xE000 && k <= 0xF8FF);
      expect(hasPua(font) || font.unicodeCMap.cmap.contains(0x0651), isTrue);
      expect(other.unicodeCMap.cmap, isNot(contains(0x0651)));
    });

    test('CFF fonts are refused', () {
      final otto = Uint8List(64)..setAll(0, 'OTTO'.codeUnits);
      expect(() => ShapedTtfFont(doc, otto.buffer.asByteData()),
          throwsA(isA<UnsupportedFontError>()));
    });
  });

  test('a fallback font receives one letter at a time (documented limit)',
      () async {
    final pdf = await render(pw.Text('بسم',
        textDirection: pw.TextDirection.rtl,
        style: pw.TextStyle(
            font: pw.Font.helvetica(),
            fontFallback: [ShapedFont.ttf(tajawal)],
            fontSize: 20)));
    expect(tjArrays(pdf).length, 3);
  });

  test('ShapedFont reports the font name', () {
    expect(ShapedFont.ttf(tajawal).fontName, contains('Tajawal'));
  });
}
