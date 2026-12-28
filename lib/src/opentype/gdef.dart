import 'layout_common.dart';
import 'reader.dart';

/// Glyph definitions: glyph classes, mark attachment classes and mark sets.
class Gdef {
  /// Parses the `GDEF` table at [offset].
  Gdef(FontReader r, int offset) {
    final glyphClassDef = r.u16(offset + 4);
    final markAttach = r.u16(offset + 10);
    _glyphClasses = glyphClassDef == 0
        ? ClassDef.empty
        : ClassDef.parse(r, offset + glyphClassDef);
    _markAttach = markAttach == 0
        ? ClassDef.empty
        : ClassDef.parse(r, offset + markAttach);
    final minor = r.u16(offset + 2);
    if (minor >= 2) {
      final sets = r.u16(offset + 12);
      if (sets != 0) {
        final base = offset + sets;
        final n = r.u16(base + 2);
        _markSets = [
          for (var i = 0; i < n; i++)
            Coverage.parse(r, base + r.u32(base + 4 + i * 4))
        ];
      }
    }
  }

  late final ClassDef _glyphClasses;
  late final ClassDef _markAttach;
  List<Coverage> _markSets = const [];

  /// 0 unknown, 1 base, 2 ligature, 3 mark, 4 component.
  int glyphClass(int gid) => _glyphClasses.classOf(gid);

  /// Mark attachment class of [gid] (0 when unclassified).
  int markAttachClass(int gid) => _markAttach.classOf(gid);

  /// Whether [gid] belongs to mark glyph set [setIndex].
  bool inMarkSet(int setIndex, int gid) =>
      setIndex < _markSets.length && _markSets[setIndex].indexOf(gid) >= 0;
}
