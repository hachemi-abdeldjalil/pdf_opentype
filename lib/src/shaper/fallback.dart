import '../opentype/buffer.dart';
import '../opentype/font.dart';
import 'joining.dart';
import 'unicode_data.dart';

Map<int, int>? _inverse;

/// `(codePoint << 3 | form)` → presentation form, and for lam-alef pairs
/// `(alef << 3 | form)` under the lam-alef key space.
Map<int, int> get _presentationForms {
  if (_inverse != null) return _inverse!;
  final m = <int, int>{};
  presentationFormTable.forEach((pf, entry) {
    final chars = entry.chars;
    if (chars.length == 1) {
      m[(chars[0] << 3) | entry.form] = pf;
    } else if (chars.length == 2 && chars[0] == 0x0644) {
      m[_lamAlefKey(chars[1], entry.form)] = pf;
    }
  });
  return _inverse = m;
}

int _lamAlefKey(int alef, int form) => (1 << 24) | (alef << 3) | form;

/// Shapes with Unicode presentation forms for fonts that have no Arabic
/// GSUB: substitutes each letter's positional form when the cmap has it,
/// then joins adjacent lam + alef into their FEF5–FEFC ligature.
void applyArabicFallback(OpenTypeFont font, GlyphBuffer buf,
    List<ArabicForm> forms, List<int> codePoints) {
  final table = _presentationForms;
  for (var i = 0; i < buf.glyphs.length; i++) {
    final g = buf.glyphs[i];
    final form = forms[g.cluster];
    if (form == ArabicForm.none) continue;
    final pf = table[(codePoints[g.cluster] << 3) | form.index];
    if (pf != null && font.cmap.has(pf)) buf.replace(i, font.cmap.glyphFor(pf));
  }
  var i = 0;
  while (i + 1 < buf.glyphs.length) {
    final lam = buf.glyphs[i], alef = buf.glyphs[i + 1];
    final lamForm = forms[lam.cluster];
    if (codePoints[lam.cluster] == 0x0644 && lamForm != ArabicForm.none) {
      final ligForm = lamForm == ArabicForm.medi || lamForm == ArabicForm.fina
          ? ArabicForm.fina
          : ArabicForm.isol;
      final pf = table[_lamAlefKey(codePoints[alef.cluster], ligForm.index)];
      if (pf != null && font.cmap.has(pf)) {
        buf.replaceRange(i, 2, [font.cmap.glyphFor(pf)]);
      }
    }
    i++;
  }
}
