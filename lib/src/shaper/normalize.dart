import '../opentype/cmap.dart';
import 'unicode_data.dart';

// HarfBuzz's modified combining classes for the Arabic fixed-position
// marks: shadda (33) sorts before the vowels, which shift up by one.
const _modified = {27: 28, 28: 29, 29: 30, 30: 31, 31: 32, 32: 33, 33: 27};

int _ccc(int cp) {
  final c = combiningClassTable[cp] ?? 0;
  return _modified[c] ?? c;
}

/// Reorders marks the way HarfBuzz does and composes Arabic base + mark
/// pairs that the font has a precomposed glyph for.
List<int> normalizeArabic(List<int> codePoints, Cmap cmap) {
  final out = List<int>.of(codePoints);
  // Stable sort each run of marks by combining class.
  var i = 0;
  while (i < out.length) {
    if (_ccc(out[i]) == 0) {
      i++;
      continue;
    }
    var j = i;
    while (j < out.length && _ccc(out[j]) != 0) {
      j++;
    }
    if (j - i > 1) {
      final run = out.sublist(i, j);
      final indexed = [for (var k = 0; k < run.length; k++) (run[k], k)];
      indexed.sort((a, b) {
        final d = _ccc(a.$1) - _ccc(b.$1);
        return d != 0 ? d : a.$2 - b.$2;
      });
      out.setRange(i, j, indexed.map((e) => e.$1));
    }
    i = j;
  }
  // Compose a starter with following marks that are not blocked.
  final result = <int>[];
  var starter = -1;
  var lastCcc = 0;
  for (final cp in out) {
    final ccc = _ccc(cp);
    if (starter >= 0 && (lastCcc == 0 || lastCcc < ccc)) {
      final composed = arabicCompositionTable[(result[starter] << 21) | cp];
      if (composed != null && cmap.has(composed)) {
        result[starter] = composed;
        continue;
      }
    }
    if (ccc == 0) {
      starter = result.length;
      lastCcc = 0;
    } else {
      lastCcc = ccc;
    }
    result.add(cp);
  }
  return result;
}
