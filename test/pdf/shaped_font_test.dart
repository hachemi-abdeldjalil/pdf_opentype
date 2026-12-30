import 'dart:convert';
import 'dart:typed_data';

import 'package:bidi/bidi.dart' as bidi;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:pdf_opentype/pdf_opentype.dart';
import 'package:pdf_opentype/src/pdf/pdf_word.dart';
import 'package:pdf_opentype/src/shaper/unicode_data.dart';
import 'package:test/test.dart';

import '../helpers.dart';

/// Renders [child] on one page without compression and returns the PDF as
/// Latin-1 text so content streams and font objects can be searched.
Future<String> render(pw.Widget child) async {
  final doc = pw.Document(compress: false);
  doc.addPage(pw.Page(build: (_) => child));
  return latin1.decode(await doc.save());
}

/// What `pdf` hands a font for [text]: the bidi visual form, split on spaces.
List<String> pdfWords(String text) =>
    String.fromCharCodes(bidi.logicalToVisual(text)).split(' ');

/// Every `[...]TJ` array of the first content stream, as raw text.
List<String> tjArrays(String pdf) => RegExp(r'\[([^\]]*)\]TJ')
    .allMatches(pdf)
    .map((m) => m.group(1)!)
    .where((a) => a.trim().isNotEmpty)
    .toList();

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
    expect(c.map((x) => map[x]), ['0645', '0633', '0628']);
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

  test('placed diacritics stay in one run of text', () async {
    final pdf = await render(pw.Text('بَّ',
        textDirection: pw.TextDirection.rtl, style: style(naskh)));
    final map = bfchar(pdf);
    expect(cids(tjArrays(pdf).single).map((c) => map[c]),
        ['064E', '0651', '0628']);
    expect(pdf.substring(pdf.indexOf('BT'), pdf.indexOf('ET')),
        isNot(contains(' Ts')));
  });

  test('letter spacing is cancelled after zero-width marks', () async {
    final pdf = await render(pw.Text('بَا',
        textDirection: pw.TextDirection.rtl,
        style: style(tajawal, letterSpacing: 2)));
    final map = bfchar(pdf);
    final fathaCid = map.entries.firstWhere((e) => e.value == '064E').key;
    final tj = tjArrays(pdf).join(' ');
    expect(tj, contains('$fathaCid> 100 '),
        reason: '2 * 1000 / 20 after the fatha');
  });

  test('Tajawal final yeh is present (dart_pdf issue 2000)', () async {
    final pdf = await render(pw.Text('علي',
        textDirection: pw.TextDirection.rtl, style: style(tajawal)));
    final c = cids(tjArrays(pdf).single);
    expect(c, hasLength(3));
    expect(c, isNot(contains('0000')));
    expect(bfchar(pdf).values, contains('064A'));
  });

  test('diacritics render (dart_pdf issue 1920)', () async {
    // With textDirection.rtl this text crashes inside package:bidi before
    // any font is consulted; ShapedFont shapes Arabic under ltr too, which
    // is the documented workaround.
    final pdf = await render(pw.Text('أُغلق في',
        textDirection: pw.TextDirection.ltr, style: style(naskh)));
    expect(bfchar(pdf).values, containsAll(['064F', '0623']));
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

    test('a ligature gives each letter a share of its width', () {
      final s = _FakeStream()..putString('BT /F1 20 Tf 0 0 Td [');
      font.putText(s, 'لا');
      expect(s.toString(), endsWith('[<00010002>'));
      double width(int cid) =>
          font.glyphMetrics(font.unicodeCMap.cmap[cid]).advanceWidth;
      expect(width(1), greaterThan(0));
      expect(width(1) + width(2),
          closeTo(font.stringMetrics('لا').advanceWidth, 1e-9));
    });

    test('numbers with Arabic separators keep their digit order', () {
      final a = ShapedTtfFont(doc, loadFont('Amiri-Regular.ttf'));
      int g(int cp) => a.openType.cmap.glyphFor(cp);
      expect(a.shaped('١٢٫٥').map((x) => x.gid),
          [g(0x661), g(0x662), g(0x66B), g(0x665)]);
      expect(a.shaped('،2026').map((x) => x.gid),
          [g(0x60C), g(0x32), g(0x30), g(0x32), g(0x36)]);
    });

    List<String> keys(Iterable<ShapedGlyph> gs) =>
        [for (final x in gs) '${x.gid}@${x.xOffset},${x.yOffset}'];

    test('lam-alef vowels shape as in logical text', () {
      final a = ShapedTtfFont(doc, loadFont('Amiri-Regular.ttf'));
      for (final text in ['لَا', 'السَّلَام', 'لِأَنَّ', 'لاً']) {
        final logical = shapeCodePoints(a.openType, text.runes.toList(),
                script: Script.arabic)
            .glyphs;
        expect(keys(a.shaped(pdfWords(text).single)), keys(logical),
            reason: text);
      }
    });

    test('brackets around an rtl word get the mirrored glyphs', () {
      final a = ShapedTtfFont(doc, loadFont('Amiri-Regular.ttf'));
      final gs = a.shaped(pdfWords('(سلام)').single);
      expect(gs.first.gid, a.openType.cmap.glyphFor(0x28));
      expect(gs.last.gid, a.openType.cmap.glyphFor(0x29));
    });

    test('quotes around an rtl word stay where pdf puts them', () {
      final a = ShapedTtfFont(doc, loadFont('Amiri-Regular.ttf'));
      for (final w in ['«عام»', '«عام2026»', '“عام”', '‹عام›', '2026…عام']) {
        final visual = pdfWords(w).single;
        final gs = a.shaped(visual);
        for (final (cp, g) in [
          (visual.runes.first, gs.first),
          (visual.runes.last, gs.last)
        ]) {
          if (isArabicLetter(presentationFormTable[cp]?.chars.first ?? cp)) {
            continue;
          }
          expect(g.gid, a.openType.cmap.glyphFor(cp), reason: w);
        }
      }
    });

    test('the word ligature U+FDFA shapes to its own glyph', () {
      final a = ShapedTtfFont(doc, loadFont('Amiri-Regular.ttf'));
      final gs = a.shaped('ﷺ');
      expect(gs.map((x) => x.gid), [a.openType.cmap.glyphFor(0xFDFA)]);
    });

    test('two documents do not share registrations', () {
      final other = ShapedTtfFont(PdfDocument(), tajawal);
      font.putText(_FakeStream(), 'بَّ');
      expect(font.unicodeCMap.cmap, hasLength(4));
      expect(other.unicodeCMap.cmap, hasLength(1));
      expect(other.font.glyphOffsets, hasLength(other.font.numGlyphs));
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
