import 'dart:convert';
import 'dart:io';

import 'package:pdf_opentype/pdf_opentype.dart';
import 'package:test/test.dart';

import '../helpers.dart';

/// Fixture directories that must match hb-shape on every case.
const exactFonts = [
  'NotoNaskhArabic-VF',
  'NotoSansArabic-VF',
  'NotoKufiArabic-VF',
  'Cairo-VF',
  'Tajawal-Regular',
  'IBMPlexSansArabic-Regular',
];

String _fmt(Iterable<List<int>> glyphs) =>
    glyphs.map((g) => '${g[0]}@${g[3]},${g[4]}+${g[1]},${g[2]}').join(' | ');

/// Returns the fixture file names whose shaping differs from hb-shape.
Map<String, String> mismatches(String stem) {
  final font = OpenTypeFont.parse(loadFont('$stem.ttf'));
  final dir = Directory('test/fixtures/$stem');
  final out = <String, String>{};
  final files = dir
      .listSync()
      .whereType<File>()
      .where((f) => f.path.endsWith('.json'))
      .toList()
    ..sort((a, b) => int.parse(a.uri.pathSegments.last.split('.').first)
        .compareTo(int.parse(b.uri.pathSegments.last.split('.').first)));
  for (final file in files) {
    final fx = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
    final text = fx['text'] as String;
    final rtl = fx['direction'] == 'rtl';
    final expected = [
      for (final g in fx['glyphs'] as List)
        [
          g['g'] as int,
          g['ax'] as int,
          g['ay'] as int,
          g['dx'] as int,
          g['dy'] as int
        ],
    ];
    final result = font.shape(text,
        script: rtl ? Script.arabic : Script.other, language: 'ar');
    final actual = [
      for (final g in result.glyphs)
        [g.gid, g.xAdvance, g.yAdvance, g.xOffset, g.yOffset],
    ];
    if (_fmt(actual) != _fmt(expected)) {
      out[file.uri.pathSegments.last] =
          '"$text"\n    hb : ${_fmt(expected)}\n    us : ${_fmt(actual)}';
    }
  }
  return out;
}

void main() {
  for (final stem in exactFonts) {
    test('$stem matches hb-shape on every fixture', () {
      final m = mismatches(stem);
      expect(m, isEmpty,
          reason:
              '${m.length} mismatches:\n${m.entries.take(8).map((e) => '  ${e.key}: ${e.value}').join('\n')}');
    });
  }

  test('Amiri-Regular matches hb-shape except allowlisted cases', () {
    final allowFile = File('test/fixtures/Amiri-Regular/ALLOWLIST.txt');
    final allowed = <String>{
      if (allowFile.existsSync())
        for (final line in allowFile.readAsLinesSync())
          if (line.trim().isNotEmpty && !line.startsWith('#'))
            line.split(RegExp(r'\s')).first,
    };
    final total = Directory('test/fixtures/Amiri-Regular')
        .listSync()
        .where((f) => f.path.endsWith('.json'))
        .length;
    expect(allowed.length, lessThanOrEqualTo(total * 0.02),
        reason: 'allowlist above 2% of $total cases');
    final m = mismatches('Amiri-Regular')
      ..removeWhere((k, _) => allowed.contains(k));
    expect(m, isEmpty,
        reason:
            '${m.length} mismatches:\n${m.entries.take(8).map((e) => '  ${e.key}: ${e.value}').join('\n')}');
  });
}
