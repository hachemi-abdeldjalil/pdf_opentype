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

/// Undoes what `pdf`'s bidi step did to an Arabic word: presentation forms
/// become their letters (dropping the U+0020 of the FE70-series mark forms)
/// and the character-by-character reversal is reversed again, keeping digit
/// and Latin runs inside the word in their reading order.
PdfWord normalizePdfWord(String word) {
  final runes = word.runes.toList();
  if (!runes.any(presentationFormTable.containsKey)) {
    return PdfWord(runes, fromVisual: false);
  }
  final logical = <int>[
    for (final r in runes.reversed)
      if (presentationFormTable[r] case final f?)
        ...f.chars.where((c) => c != 0x20)
      else
        r,
  ];
  // Runs that bidi laid out left to right (numbers, Latin) are back to front
  // after the whole-word reversal: flip each run again.
  final ltr = [for (final cp in logical) _ltr(cp)];
  for (var i = 1; i + 1 < logical.length; i++) {
    if (!ltr[i] && _numberPunct(logical[i]) && ltr[i - 1] && ltr[i + 1]) {
      ltr[i] = true;
    }
  }
  var i = 0;
  while (i < logical.length) {
    if (!ltr[i]) {
      i++;
      continue;
    }
    var j = i;
    while (j < logical.length && ltr[j]) {
      j++;
    }
    logical.setRange(i, j, logical.sublist(i, j).reversed.toList());
    i = j;
  }
  return PdfWord(logical, fromVisual: true);
}
