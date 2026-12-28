import 'unicode_data.dart';

/// Unicode Arabic joining types.
enum JoiningType {
  /// Non-joining.
  U,

  /// Join-causing (tatweel, ZWJ).
  C,

  /// Dual-joining.
  D,

  /// Right-joining.
  R,

  /// Left-joining.
  L,

  /// Transparent (marks).
  T,
}

/// Positional form of a letter; indices match HarfBuzz's shaping actions
/// shifted by one so that `none` is 0.
enum ArabicForm {
  /// Not a shaped letter (marks, controls, non-Arabic).
  none,

  /// Isolated.
  isol,

  /// Final.
  fina,

  /// Second final form (Syriac alaph).
  fin2,

  /// Third final form (Syriac alaph).
  fin3,

  /// Medial.
  medi,

  /// Second medial form (Syriac).
  med2,

  /// Initial.
  init,
}

/// Joining type of [cp]; unknown characters are non-joining.
JoiningType joiningTypeOf(int cp) {
  final t = joiningTypeTable[cp];
  return t == null ? JoiningType.U : JoiningType.values[t];
}

// HarfBuzz hb-ot-shaper-arabic.cc arabic_state_table, Arabic columns only:
// per state, per column (U, L, R, D): (previous action, current action, next state).
const _none = ArabicForm.none,
    _isol = ArabicForm.isol,
    _fina = ArabicForm.fina,
    _medi = ArabicForm.medi,
    _init = ArabicForm.init;
const _stateTable = <List<(ArabicForm, ArabicForm, int)>>[
  // 0: previous was U, not willing to join.
  [(_none, _none, 0), (_none, _isol, 2), (_none, _isol, 1), (_none, _isol, 2)],
  // 1: previous was R or isolated, not willing to join.
  [(_none, _none, 0), (_none, _isol, 2), (_none, _isol, 1), (_none, _isol, 2)],
  // 2: previous was D or L in isolated form, willing to join.
  [(_none, _none, 0), (_none, _isol, 2), (_init, _fina, 1), (_init, _fina, 3)],
  // 3: previous was D in final form, willing to join.
  [(_none, _none, 0), (_none, _isol, 2), (_medi, _fina, 1), (_medi, _fina, 3)],
];

int _column(JoiningType t) => switch (t) {
      JoiningType.U => 0,
      JoiningType.L => 1,
      JoiningType.R => 2,
      JoiningType.D || JoiningType.C => 3,
      JoiningType.T => throw StateError('transparent'),
    };

/// Positional form of every code point, by HarfBuzz's Arabic joining state
/// machine. Transparent characters get `none` and do not change state;
/// ZWJ joins both neighbours, ZWNJ breaks, and both report `none`.
List<ArabicForm> arabicForms(List<int> codePoints) {
  final forms = List<ArabicForm>.filled(codePoints.length, ArabicForm.none);
  var state = 0;
  var prev = -1;
  for (var i = 0; i < codePoints.length; i++) {
    final type = joiningTypeOf(codePoints[i]);
    if (type == JoiningType.T) continue;
    final (prevAction, currAction, next) = _stateTable[state][_column(type)];
    if (prevAction != ArabicForm.none && prev >= 0) forms[prev] = prevAction;
    forms[i] = currAction;
    prev = i;
    state = next;
  }
  for (var i = 0; i < codePoints.length; i++) {
    if (codePoints[i] == 0x200C || codePoints[i] == 0x200D) {
      forms[i] = ArabicForm.none;
    }
  }
  return forms;
}
