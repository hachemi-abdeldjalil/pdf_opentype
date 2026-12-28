// Generates test/fixtures/<font-stem>/<n>.json from hb-shape.
// Run: dart run tool/gen_fixtures.dart
import 'dart:convert';
import 'dart:io';

String _hbShape() {
  // Prefer Homebrew's build (15.2.0): other hb-shape binaries on the path
  // (anaconda ships 12.3.0) would produce fixtures from a different version.
  const brew = '/opt/homebrew/opt/harfbuzz/bin/hb-shape';
  if (File(brew).existsSync()) return brew;
  final which = Process.runSync('which', ['hb-shape']);
  if (which.exitCode == 0) return (which.stdout as String).trim();
  throw StateError('hb-shape not found');
}

void main() {
  final hb = _hbShape();
  final version = (Process.runSync(hb, ['--version']).stdout as String)
      .trim()
      .split(' ')
      .last;
  final fonts = Directory('test/fonts')
      .listSync()
      .whereType<File>()
      .where((f) => f.path.endsWith('.ttf'))
      .toList()
    ..sort((a, b) => a.path.compareTo(b.path));
  final cases =
      <(String text, String direction, String script, String? language)>[
    for (final line in File('test/corpus/arabic.txt').readAsLinesSync())
      if (line.isNotEmpty) (line, 'rtl', 'arab', 'ar'),
    for (final line in File('test/corpus/latin.txt').readAsLinesSync())
      if (line.isNotEmpty) (line, 'ltr', 'latn', null),
  ];
  var written = 0, skipped = 0;
  for (final font in fonts) {
    final stem = font.uri.pathSegments.last.replaceAll('.ttf', '');
    final dir = Directory('test/fixtures/$stem')..createSync(recursive: true);
    for (var i = 0; i < cases.length; i++) {
      final (text, direction, script, language) = cases[i];
      final result = Process.runSync(
          hb,
          [
            '--font-file=${font.path}',
            '--output-format=json',
            '--no-glyph-names',
            '--direction=$direction',
            '--script=$script',
            if (language != null) '--language=$language',
            '--cluster-level=0',
            // Code points, not text: hb-shape converts argv from the locale
            // charset, which is not UTF-8 under a bare Process.run.
            '--unicodes=${text.runes.map((r) => 'U+${r.toRadixString(16).toUpperCase().padLeft(4, '0')}').join(',')}',
          ],
          stdoutEncoding: utf8);
      if (result.exitCode != 0) {
        stderr.writeln(
            'skip $stem #$i: ${(result.stderr as String).split('\n').first}');
        skipped++;
        continue;
      }
      final glyphs = jsonDecode((result.stdout as String).trim()) as List;
      File('${dir.path}/$i.json')
          .writeAsStringSync(const JsonEncoder.withIndent(' ').convert({
        'font': font.uri.pathSegments.last,
        'text': text,
        'direction': direction,
        'hb': version,
        'glyphs': glyphs,
      }));
      written++;
    }
  }
  stdout.writeln(
      'hb-shape $version: $written fixtures written, $skipped skipped, ${cases.length} cases');
}
