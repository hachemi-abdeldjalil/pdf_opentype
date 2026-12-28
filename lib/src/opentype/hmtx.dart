import 'reader.dart';

/// Horizontal advances from `hmtx`, sized by `hhea.numberOfHMetrics`.
class Hmtx {
  /// Reads advances from the `hmtx` table at [offset].
  Hmtx(FontReader r, int offset, this._numberOfHMetrics)
      : _r = r,
        _offset = offset;

  final FontReader _r;
  final int _offset;
  final int _numberOfHMetrics;

  /// Advance width of [gid] in font units.
  int advance(int gid) {
    final i = gid < _numberOfHMetrics ? gid : _numberOfHMetrics - 1;
    return _r.u16(_offset + i * 4);
  }
}
