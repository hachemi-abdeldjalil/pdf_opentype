import 'package:pdf/pdf.dart';

import '../shaper/joining.dart';
import '../shaper/unicode_data.dart';

Map<String, int>? _inverse;

/// `"<chars joined by ,>/<form>"` → presentation form code point.
Map<String, int> get _presentationForms {
  if (_inverse != null) return _inverse!;
  final m = <String, int>{};
  presentationFormTable.forEach((pf, entry) {
    m['${entry.chars.where((c) => c != 0x20).join(',')}/${entry.form}'] = pf;
  });
  return _inverse = m;
}

/// Gives every shaped glyph a code point in the `pdf` font's cmap so the
/// package's own embedding, subsetting, widths and ToUnicode cover it.
class SyntheticCmap {
  /// Registers into [parser]'s character map.
  SyntheticCmap(this.parser);

  /// The `pdf` font parser whose `charToGlyphIndexMap` is extended.
  final TtfParser parser;

  final _byGid = <int, int>{};
  final _taken = <int, int>{};
  var _nextPua = 0xE000;

  /// The code point registered for [gid]: the Unicode presentation form of
  /// [sourceChars] in [form] when one exists and is free, else the single
  /// source character when the cmap already maps it to [gid], else a
  /// private-use code point. Stable per [gid].
  int codePointFor(int gid, List<int> sourceChars, ArabicForm form) {
    final cached = _byGid[gid];
    if (cached != null) return cached;
    int? cp;
    if (sourceChars.isNotEmpty) {
      final key = sourceChars.join(',');
      var pf = _presentationForms['$key/${form.index}'];
      if (pf == null && sourceChars.length > 1) {
        // Ligatures only have isolated and final forms; a ligature that
        // kept its first letter's init/medi mask is one of those.
        final ligForm = switch (form) {
          ArabicForm.init => ArabicForm.isol,
          ArabicForm.medi => ArabicForm.fina,
          _ => form,
        };
        pf = _presentationForms['$key/${ligForm.index}'];
      }
      if (pf != null && _free(pf, gid)) cp = pf;
      if (cp == null &&
          sourceChars.length == 1 &&
          parser.charToGlyphIndexMap[sourceChars[0]] == gid &&
          _free(sourceChars[0], gid)) {
        cp = sourceChars[0];
      }
    }
    cp ??= _allocatePua();
    _byGid[gid] = cp;
    _taken[cp] = gid;
    parser.charToGlyphIndexMap[cp] = gid;
    return cp;
  }

  bool _free(int cp, int gid) => _taken[cp] == null || _taken[cp] == gid;

  int _allocatePua() {
    while (_taken.containsKey(_nextPua)) {
      _nextPua++;
    }
    final cp = _nextPua++;
    if (_nextPua == 0xF900) _nextPua = 0xF0000;
    return cp;
  }
}
