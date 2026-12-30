import 'mirror.dart';
import 'unicode_data.dart';

/// Coarse script class used to pick the shaping plan.
enum Script {
  /// Arabic-family letters, including presentation forms.
  arabic,

  /// Characters that take the script of their neighbours: marks, joiners,
  /// digits, space, ASCII and general punctuation, brackets and quotes.
  common,

  /// Anything else (Latin and other scripts).
  other,
}

/// Script class of [cp].
Script scriptOf(int cp) {
  if (combiningClassTable.containsKey(cp) ||
      cp == 0x200C ||
      cp == 0x200D ||
      (cp >= 0x30 && cp <= 0x39) ||
      (cp >= 0x0660 && cp <= 0x0669) ||
      (cp >= 0x06F0 && cp <= 0x06F9) ||
      (cp >= 0x20 && cp <= 0x2F) ||
      (cp >= 0x3A && cp <= 0x40) ||
      (cp >= 0x5B && cp <= 0x60) ||
      (cp >= 0x7B && cp <= 0x7E) ||
      (cp >= 0x2010 && cp <= 0x205E) ||
      mirrorOf(cp) != cp) {
    return Script.common;
  }
  if ((cp >= 0x0600 && cp <= 0x06FF) ||
      (cp >= 0x0750 && cp <= 0x077F) ||
      (cp >= 0x08A0 && cp <= 0x08FF) ||
      (cp >= 0xFB50 && cp <= 0xFDFF) ||
      (cp >= 0xFE70 && cp <= 0xFEFF)) {
    return Script.arabic;
  }
  return Script.other;
}
