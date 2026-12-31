import '../shaper/joining.dart';
import '../shaper/mirror.dart';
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
    cp == 0x25 ||
    cp == 0x066B ||
    cp == 0x066C;

bool _arabicPunct(int cp) =>
    (cp >= 0x0600 && cp <= 0x061F) ||
    (cp >= 0x066A && cp <= 0x066D) ||
    cp == 0x06D4 ||
    cp == 0x06DD ||
    cp == 0xFD3E ||
    cp == 0xFD3F;

/// Whether [cp] is an Arabic-script letter or mark (not a digit or sign).
bool isArabicLetter(int cp) =>
    scriptOf(cp) == Script.arabic && !_arabicPunct(cp);

bool _tanween(int cp) => cp >= 0x064B && cp <= 0x064D;

bool _isMark(int cp) => joiningTypeOf(cp) == JoiningType.T;

/// Whether [cp] is one character for several words, such as U+FDFA. Its
/// letters contain real spaces, so it has to stay whole.
bool isWordLigature(int cp) {
  final chars = presentationFormTable[cp]?.chars;
  return chars != null &&
      chars.contains(0x20) &&
      chars.any((c) => c != 0x20 && !_isMark(c));
}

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
/// become their letters (dropping the U+0020 of the mark-only forms), the
/// character-by-character reversal is reversed again (keeping digit and
/// Latin runs inside the word in their reading order), mirrored brackets
/// are mirrored back and a vowel bidi left after a lam-alef ligature goes
/// back onto the lam. A word with no presentation form is taken as logical.
// shortcut: a word made only of letters that have no presentation form
// (Pashto ګ ډ ...) comes from pdf's rtl step reversed and is drawn that
// way, since reversing every such word would break text given in logical
// order (textDirection ltr); revisit if pdf ever passes the direction.
PdfWord normalizePdfWord(String word) {
  final runes = word.runes.toList();
  if (!runes.any(presentationFormTable.containsKey)) {
    return PdfWord(runes, fromVisual: false);
  }
  final reversed = <int>[];
  final lamAlefAt = <int>[];
  for (final r in runes.reversed) {
    final f = presentationFormTable[r];
    if (f == null || isWordLigature(r)) {
      reversed.add(mirrorOf(r));
      continue;
    }
    if (f.chars.length == 2 && f.chars[0] == 0x0644) {
      lamAlefAt.add(reversed.length);
    }
    reversed.addAll(f.chars.where((c) => c != 0x20));
  }
  // bidi merges `lam + vowel + alef` into the ligature followed by the vowel;
  // a non-tanween vowel right after the alef belongs to the lam.
  for (final at in lamAlefAt.reversed) {
    final m = at + 2;
    if (m < reversed.length && _isMark(reversed[m]) && !_tanween(reversed[m])) {
      reversed.insert(at + 1, reversed.removeAt(m));
    }
  }
  // Runs that bidi laid out left to right are back to front after the
  // whole-word reversal: flip each of them again.
  final logical = <int>[
    for (final run in splitRuns(reversed))
      ...(run.ltr ? run.chars.reversed : run.chars),
  ];
  return PdfWord(logical, fromVisual: true);
}
