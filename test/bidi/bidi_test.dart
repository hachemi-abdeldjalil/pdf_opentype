import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:pdf_opentype/src/bidi/bidi.dart';
import 'package:pdf_opentype/src/bidi/bidi_data.dart';
import 'package:pdf_opentype/src/shaper/unicode_data.dart';
import 'package:test/test.dart';

List<int> _cps(String s) => s.runes.toList();

void main() {
  test('Unicode BidiCharacterTest', () {
    final lines = const LineSplitter().convert(utf8.decode(gzip
        .decode(File('test/bidi/BidiCharacterTest.txt.gz').readAsBytesSync())));
    expect(lines.first, '# BidiCharacterTest-$bidiDataVersion.txt');
    expect(bidiDataVersion, unicodeDataVersion);
    List<int> nums(String s, int radix) => [
          for (final x in s.split(' '))
            if (x.isNotEmpty) x == 'x' ? -1 : int.parse(x, radix: radix),
        ];
    var count = 0;
    final failures = <String>[];
    for (final line in lines) {
      if (line.isEmpty || line.startsWith('#')) continue;
      count++;
      final f = line.split(';');
      final cps = nums(f[0], 16);
      final p =
          resolveLevels(cps, rtl: const [false, true, null][int.parse(f[1])]);
      final levels = lineLevels(cps, p, 0, cps.length);
      if (p.paragraph != int.parse(f[2]) ||
          '$levels' != '${nums(f[3], 10)}' ||
          '${visualOrder(levels)}' != '${nums(f[4], 10)}') {
        failures.add(line);
      }
    }
    expect(count, 91707);
    expect(failures.length, 0, reason: failures.take(5).join('\n'));
  });

  test('phone number: reversed groups unless isolated', () {
    String drawn(String s) {
      final c = _cps(s);
      final p = resolveLevels(c);
      return String.fromCharCodes(
          [for (final i in visualOrder(lineLevels(c, p, 0, c.length))) c[i]]);
    }

    expect(drawn('ا 12 34'), '34 12 ا');
    expect(drawn('ا \u206612 34\u2069'), '\u206912 34\u2066 ا');
  });

  test('L1 applies to the line, not the paragraph', () {
    final c = _cps('ab cd');
    final p = resolveLevels(c, rtl: true);
    expect(p.levels, [2, 2, 2, 2, 2]);
    expect(lineLevels(c, p, 0, 3), [2, 2, 1]);
  });

  test('a separator inside the paragraph is white space', () {
    // Legacy line ends (\r, U+2029) can reach us inside an isolate.
    for (final separator in ['\r', '\u2029']) {
      final c = _cps('\u2067a$separator\u2069');
      expect(resolveLevels(c).levels, [0, 2, 1, 0]);
    }
  });

  test('random input never throws and keeps every character', () {
    const alphabet = [
      0x61, 0x627, 0x31, 0x661, 0x28, 0x29, 0x20, 0x09, 0x0D, 0x2C, 0x25, //
      0x200D, 0x64E, 0x2066, 0x2067, 0x2068, 0x2069, 0x202A, 0x202B, 0x202C,
      0x202D, 0x202E, 0x2029, 0x2329, 0x3009,
    ];
    final random = Random(1);
    for (var k = 0; k < 20000; k++) {
      final c = [
        for (var i = random.nextInt(k % 50 == 0 ? 300 : 20); i > 0; i--)
          alphabet[random.nextInt(alphabet.length)],
      ];
      final p = resolveLevels(c);
      final order = visualOrder(lineLevels(c, p, 0, c.length));
      expect(order.toSet().length, p.levels.where((l) => l >= 0).length);
    }
  });

  test('empty paragraph', () {
    expect(resolveLevels([]).paragraph, 0);
    expect(resolveLevels([], rtl: true).paragraph, 1);
    expect(visualOrder([]), isEmpty);
  });
}
