// The names are those of the Unicode standard.
// ignore_for_file: constant_identifier_names

/// The Unicode Bidirectional Algorithm (UAX #9). Rule names in the comments
/// are those of the standard: https://www.unicode.org/reports/tr9/
library;

import 'bidi_data.dart';

/// Bidirectional character types, in the order used by [bidiRangeClasses].
enum BidiClass {
  /// Left-to-right letter.
  L,

  /// Right-to-left letter (Hebrew and others).
  R,

  /// Arabic letter.
  AL,

  /// European number.
  EN,

  /// European separator (plus, minus).
  ES,

  /// European terminator (percent, currency).
  ET,

  /// Arabic number.
  AN,

  /// Common separator (comma, colon, no-break space).
  CS,

  /// Non-spacing mark.
  NSM,

  /// Boundary neutral (ZWJ, ZWNJ, control characters).
  BN,

  /// Paragraph separator.
  B,

  /// Segment separator (tab).
  S,

  /// White space.
  WS,

  /// Other neutral.
  ON,

  /// Left-to-right embedding.
  LRE,

  /// Left-to-right override.
  LRO,

  /// Right-to-left embedding.
  RLE,

  /// Right-to-left override.
  RLO,

  /// Pop directional format.
  PDF,

  /// Left-to-right isolate.
  LRI,

  /// Right-to-left isolate.
  RLI,

  /// First strong isolate.
  FSI,

  /// Pop directional isolate.
  PDI;

  bool get _startsIsolate => this == LRI || this == RLI || this == FSI;

  /// NI in the rules: neutrals and isolate controls.
  bool get _isNeutral =>
      this == S || this == WS || this == ON || _isIsolateControl;

  bool get _isIsolateControl => _startsIsolate || this == PDI;
}

/// The bidirectional type of [cp].
BidiClass bidiClassOf(int cp) {
  var low = 0, high = bidiRangeStarts.length - 1;
  while (low < high) {
    final mid = (low + high + 1) >> 1;
    if (bidiRangeStarts[mid] <= cp) {
      low = mid;
    } else {
      high = mid - 1;
    }
  }
  return BidiClass.values[bidiRangeClasses[low]];
}

/// Level of a paragraph and of each of its characters. Odd levels run right to
/// left; -1 marks the characters that rule X9 removes.
typedef BidiLevels = ({int paragraph, List<int> levels});

const _maxDepth = 125;

/// Rules P2 to I2 for one paragraph. When [rtl] is null, the first strong
/// character decides, and left-to-right is the default.
BidiLevels resolveLevels(List<int> codePoints, {bool? rtl}) {
  final n = codePoints.length;
  // The input is one paragraph, so a paragraph separator (\r, U+2029) in it is
  // white space. At the end, rule L1 gives both the same level.
  final original = [
    for (final cp in codePoints)
      switch (bidiClassOf(cp)) {
        BidiClass.B => BidiClass.WS,
        final c => c,
      },
  ];

  // BD9: matching isolate initiators and PDIs; n means no match.
  final matchingPdi = List<int>.filled(n, n);
  final matchingInitiator = List<int>.filled(n, -1);
  final open = <int>[];
  for (var i = 0; i < n; i++) {
    if (original[i]._startsIsolate) {
      open.add(i);
    } else if (original[i] == BidiClass.PDI && open.isNotEmpty) {
      final o = open.removeLast();
      matchingPdi[o] = i;
      matchingInitiator[i] = o;
    }
  }

  // P2, P3
  int levelFromText(int start, int end) {
    for (var i = start; i < end; i++) {
      final c = original[i];
      if (c == BidiClass.L) return 0;
      if (c == BidiClass.R || c == BidiClass.AL) return 1;
      if (c._startsIsolate) i = matchingPdi[i];
    }
    return 0;
  }

  final paragraph = rtl == null ? levelFromText(0, n) : (rtl ? 1 : 0);
  final levels = List<int>.filled(n, paragraph);
  final types = [...original];

  // X1 to X8
  final stack = <({int level, BidiClass? override, bool isolate})>[
    (level: paragraph, override: null, isolate: false),
  ];
  var overflowIsolates = 0, overflowEmbeddings = 0, validIsolates = 0;
  int nextLevel(bool rtl) =>
      rtl ? (stack.last.level + 1) | 1 : (stack.last.level + 2) & ~1;
  void assign(int i) {
    levels[i] = stack.last.level;
    types[i] = stack.last.override ?? types[i];
  }

  for (var i = 0; i < n; i++) {
    final c = original[i];
    switch (c) {
      case BidiClass.RLE || BidiClass.LRE || BidiClass.RLO || BidiClass.LRO:
        levels[i] = -1;
        final level = nextLevel(c == BidiClass.RLE || c == BidiClass.RLO);
        if (level <= _maxDepth &&
            overflowIsolates == 0 &&
            overflowEmbeddings == 0) {
          final override = switch (c) {
            BidiClass.RLO => BidiClass.R,
            BidiClass.LRO => BidiClass.L,
            _ => null,
          };
          stack.add((level: level, override: override, isolate: false));
        } else if (overflowIsolates == 0) {
          overflowEmbeddings++;
        }
      case BidiClass.RLI || BidiClass.LRI || BidiClass.FSI:
        assign(i);
        final level = nextLevel(c == BidiClass.RLI ||
            c == BidiClass.FSI && levelFromText(i + 1, matchingPdi[i]) == 1);
        if (level <= _maxDepth &&
            overflowIsolates == 0 &&
            overflowEmbeddings == 0) {
          validIsolates++;
          stack.add((level: level, override: null, isolate: true));
        } else {
          overflowIsolates++;
        }
      case BidiClass.PDI:
        if (overflowIsolates > 0) {
          overflowIsolates--;
        } else if (validIsolates > 0) {
          overflowEmbeddings = 0;
          while (!stack.last.isolate) {
            stack.removeLast();
          }
          stack.removeLast();
          validIsolates--;
        }
        assign(i);
      case BidiClass.PDF:
        levels[i] = -1;
        if (overflowIsolates > 0) break;
        if (overflowEmbeddings > 0) {
          overflowEmbeddings--;
        } else if (!stack.last.isolate && stack.length > 1) {
          stack.removeLast();
        }
      case BidiClass.BN:
        levels[i] = -1; // X9
      default:
        assign(i);
    }
  }

  // BD7: level runs, over the characters X9 keeps.
  final kept = [
    for (var i = 0; i < n; i++)
      if (levels[i] >= 0) i,
  ];
  final runs = <List<int>>[];
  final runOf = <int, List<int>>{}; // by first character
  for (final i in kept) {
    if (runs.isEmpty || levels[runs.last.last] != levels[i]) {
      runs.add(runOf[i] = []);
    }
    runs.last.add(i);
  }

  // X10: isolating run sequences.
  final before = <int, int>{}, after = <int, int>{}; // levels around a run
  for (var r = 0; r < runs.length; r++) {
    before[runs[r].first] = r == 0 ? paragraph : levels[runs[r - 1].last];
    after[runs[r].last] =
        r + 1 == runs.length ? paragraph : levels[runs[r + 1].first];
  }
  for (final run in runs) {
    if (matchingInitiator[run.first] >= 0) continue; // part of an earlier one
    final sequence = [...run];
    while (matchingPdi[sequence.last] < n) {
      sequence.addAll(runOf[matchingPdi[sequence.last]]!);
    }
    final last = sequence.last;
    final level = levels[run.first];
    final following = original[last]._startsIsolate ? paragraph : after[last]!;
    BidiClass edge(int other) =>
        (other > level ? other : level).isOdd ? BidiClass.R : BidiClass.L;
    _resolveSequence(codePoints, original, types, levels, sequence,
        sos: edge(before[run.first]!), eos: edge(following));
  }
  return (paragraph: paragraph, levels: levels);
}

/// Rules W1 to I2 for the characters at [sequence].
void _resolveSequence(List<int> codePoints, List<BidiClass> original,
    List<BidiClass> types, List<int> levels, List<int> sequence,
    {required BidiClass sos, required BidiClass eos}) {
  final n = sequence.length;
  final t = [for (final i in sequence) types[i]];

  // W1
  for (var i = 0; i < n; i++) {
    if (t[i] != BidiClass.NSM) continue;
    final previous = i == 0 ? sos : t[i - 1];
    t[i] = previous._isIsolateControl ? BidiClass.ON : previous;
  }
  // W2, W3
  var strong = sos;
  for (var i = 0; i < n; i++) {
    switch (t[i]) {
      case BidiClass.L || BidiClass.R:
        strong = t[i];
      case BidiClass.AL:
        strong = BidiClass.AL;
        t[i] = BidiClass.R;
      case BidiClass.EN when strong == BidiClass.AL:
        t[i] = BidiClass.AN;
      default:
    }
  }
  // W4
  for (var i = 1; i + 1 < n; i++) {
    final number = t[i - 1];
    if (t[i + 1] != number) continue;
    if (number == BidiClass.EN &&
            (t[i] == BidiClass.ES || t[i] == BidiClass.CS) ||
        number == BidiClass.AN && t[i] == BidiClass.CS) {
      t[i] = number;
    }
  }
  // W5, W6
  for (var i = 0; i < n; i++) {
    if (t[i] == BidiClass.ET) {
      final start = i;
      while (i < n && t[i] == BidiClass.ET) {
        i++;
      }
      final number = start > 0 && t[start - 1] == BidiClass.EN ||
          i < n && t[i] == BidiClass.EN;
      t.fillRange(start, i, number ? BidiClass.EN : BidiClass.ON);
      i--;
    } else if (t[i] == BidiClass.ES || t[i] == BidiClass.CS) {
      t[i] = BidiClass.ON;
    }
  }
  // W7
  strong = sos;
  for (var i = 0; i < n; i++) {
    if (t[i] == BidiClass.L || t[i] == BidiClass.R) strong = t[i];
    if (t[i] == BidiClass.EN && strong == BidiClass.L) t[i] = BidiClass.L;
  }

  // In N0 to N2 numbers count as R.
  BidiClass? strongType(int i) => switch (t[i]) {
        BidiClass.L => BidiClass.L,
        BidiClass.R || BidiClass.EN || BidiClass.AN => BidiClass.R,
        _ => null,
      };
  final embedding = levels[sequence.first].isOdd ? BidiClass.R : BidiClass.L;

  // N0
  for (final (open, close) in _brackets(codePoints, t, sequence)) {
    BidiClass? found;
    for (var i = open + 1; i < close && found != embedding; i++) {
      found = strongType(i) ?? found;
    }
    if (found == null) continue;
    if (found != embedding) {
      var context = sos;
      for (var i = open - 1; i >= 0; i--) {
        if (strongType(i) case final type?) {
          context = type;
          break;
        }
      }
      if (context == embedding) found = embedding;
    }
    for (final bracket in [open, close]) {
      t[bracket] = found;
      for (var i = bracket + 1;
          i < n && original[sequence[i]] == BidiClass.NSM;
          i++) {
        t[i] = found;
      }
    }
  }
  // N1, N2
  for (var i = 0; i < n; i++) {
    if (!t[i]._isNeutral) continue;
    final start = i;
    while (i < n && t[i]._isNeutral) {
      i++;
    }
    final left = start == 0 ? sos : strongType(start - 1);
    final right = i == n ? eos : strongType(i);
    t.fillRange(start, i, left == right ? left : embedding);
  }
  // I1, I2
  for (var i = 0; i < n; i++) {
    final level = levels[sequence[i]];
    levels[sequence[i]] = level +
        switch (t[i]) {
          BidiClass.L => level.isOdd ? 1 : 0,
          BidiClass.R => level.isOdd ? 0 : 1,
          _ => level.isOdd ? 1 : 2,
        };
  }
}

/// BD16: positions in [sequence] of the bracket pairs, by opening bracket.
List<(int, int)> _brackets(
    List<int> codePoints, List<BidiClass> t, List<int> sequence) {
  // U+2329 and U+232A are canonically equal to U+3008 and U+3009.
  int canonical(int cp) => switch (cp) {
        0x2329 => 0x3008,
        0x232A => 0x3009,
        _ => cp,
      };
  final pairs = <(int, int)>[];
  final open = <({int position, int closing})>[];
  for (var i = 0; i < sequence.length; i++) {
    if (t[i] != BidiClass.ON) continue;
    final cp = canonical(codePoints[sequence[i]]);
    if (bracketPairs[cp] case final closing?) {
      if (open.length == 63) return const [];
      open.add((position: i, closing: closing));
      continue;
    }
    final match = open.lastIndexWhere((o) => o.closing == cp);
    if (match < 0) continue;
    pairs.add((open[match].position, i));
    open.length = match;
  }
  return pairs..sort((a, b) => a.$1.compareTo(b.$1));
}

/// Levels of the characters from [start] to [end] of [codePoints] drawn as one
/// line: rule L1 puts trailing white space at the paragraph's level.
List<int> lineLevels(List<int> codePoints, BidiLevels p, int start, int end) {
  final levels = p.levels.sublist(start, end);
  var trailing = true;
  for (var i = levels.length - 1; i >= 0; i--) {
    if (levels[i] < 0) continue;
    final c = bidiClassOf(codePoints[start + i]);
    if (c == BidiClass.S) {
      trailing = true;
    } else if (c != BidiClass.WS && c != BidiClass.B && !c._isIsolateControl) {
      trailing = false;
    }
    if (trailing) levels[i] = p.paragraph;
  }
  return levels;
}

/// Indexes into [levels] in drawing order, left to right (rule L2). Entries
/// of -1 are left out.
List<int> visualOrder(List<int> levels) {
  final order = [
    for (var i = 0; i < levels.length; i++)
      if (levels[i] >= 0) i,
  ];
  var highest = 0;
  for (final level in levels) {
    if (level > highest) highest = level;
  }
  for (var level = highest; level > 0; level--) {
    for (var i = 0; i < order.length; i++) {
      final start = i;
      while (i < order.length && levels[order[i]] >= level) {
        i++;
      }
      order.setRange(start, i, order.sublist(start, i).reversed.toList());
    }
  }
  return order;
}
