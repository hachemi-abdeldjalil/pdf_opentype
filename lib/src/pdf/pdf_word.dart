import '../shaper/script.dart';
import '../shaper/unicode_data.dart';

/// A word as `pdf` passes it to a font, restored to logical order.
class PdfWord {
  /// Creates a word.
  const PdfWord(this.logical, {required this.fromVisual});

  /// Code points in reading order.
  final List<int> logical;

  /// Whether the input carried bidi presentation forms and was reversed.
  final bool fromVisual;
}

bool _ltr(int cp) =>
    (cp >= 0x30 && cp <= 0x39) ||
    (cp >= 0x0660 && cp <= 0x0669) ||
    (cp >= 0x06F0 && cp <= 0x06F9) ||
    scriptOf(cp) == Script.other;

bool _numberPunct(int cp) =>
    cp == 0x2E ||
    cp == 0x2C ||
    cp == 0x3A ||
    cp == 0x2F ||
    cp == 0x2D ||
    cp == 0x25;

/// Splits a logical Arabic word into runs: `ltr` runs are numbers and
/// Latin (with number punctuation between them), laid out left to right
/// inside the right-to-left word; everything else is an `rtl` run.
List<({List<int> chars, bool ltr})> splitRuns(List<int> logical) {
  final ltr = [for (final cp in logical) _ltr(cp)];
  for (var i = 1; i + 1 < logical.length; i++) {
    if (!ltr[i] && _numberPunct(logical[i]) && ltr[i - 1] && ltr[i + 1]) {
      ltr[i] = true;
    }
  }
  final runs = <({List<int> chars, bool ltr})>[];
  var i = 0;
  while (i < logical.length) {
    var j = i;
    while (j < logical.length && ltr[j] == ltr[i]) {
      j++;
    }
    runs.add((chars: logical.sublist(i, j), ltr: ltr[i]));
    i = j;
  }
  return runs;
}

/// Undoes what `pdf`'s bidi step did to an Arabic word: presentation forms
/// become their letters (dropping the U+0020 of the FE70-series mark forms)
/// and the character-by-character reversal is reversed again, keeping digit
/// and Latin runs inside the word in their reading order.
PdfWord normalizePdfWord(String word) {
  final runes = word.runes.toList();
  if (!runes.any(presentationFormTable.containsKey)) {
    return PdfWord(runes, fromVisual: false);
  }
  final reversed = <int>[
    for (final r in runes.reversed)
      if (presentationFormTable[r] case final f?)
        ...f.chars.where((c) => c != 0x20)
      else
        r,
  ];
  // Runs that bidi laid out left to right are back to front after the
  // whole-word reversal: flip each of them again.
  final logical = <int>[
    for (final run in splitRuns(reversed))
      ...(run.ltr ? run.chars.reversed : run.chars),
  ];
  return PdfWord(logical, fromVisual: true);
}
