import 'dart:convert';

/// The text state operators in force where a word is about to be shown.
class TextState {
  /// Creates a state.
  const TextState(
      {required this.fontSize, required this.charSpacing, required this.rise});

  /// Operand of the last `Tf`; 0 when none was found.
  final double fontSize;

  /// Operand of the last `Tc` after that `Tf`, else 0.
  final double charSpacing;

  /// Operand of the last `Ts` after that `Tf`, else 0.
  final double rise;
}

final _tf = RegExp(r'(-?[\d.]+)\s+Tf\b');

double? _lastOperand(String s, String op) {
  final m = RegExp('(-?[\\d.]+)\\s+$op\\b').allMatches(s).lastOrNull;
  return m == null ? null : double.tryParse(m.group(1)!);
}

/// Reads font size, character spacing and rise back from the end of a
/// content stream.
// shortcut: operands read back from the stream tail, replace with an
// explicit size when pdf exposes one.
TextState readTextState(List<int> tail) {
  final s = latin1.decode(tail, allowInvalid: true);
  final tf = _tf.allMatches(s).lastOrNull;
  if (tf == null) return const TextState(fontSize: 0, charSpacing: 0, rise: 0);
  final after = s.substring(tf.end);
  return TextState(
    fontSize: double.tryParse(tf.group(1)!) ?? 0,
    charSpacing: _lastOperand(after, 'Tc') ?? 0,
    rise: _lastOperand(after, 'Ts') ?? 0,
  );
}
