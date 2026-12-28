import 'dart:typed_data';

/// Big-endian reads over a font file.
class FontReader {
  /// Wraps [data]; offsets are absolute into the file.
  FontReader(this.data);

  /// The font bytes.
  final ByteData data;

  /// Number of bytes in the file.
  int get length => data.lengthInBytes;

  /// Unsigned byte at [o].
  int u8(int o) => data.getUint8(o);

  /// Unsigned 16-bit at [o].
  int u16(int o) => data.getUint16(o);

  /// Signed 16-bit at [o].
  int i16(int o) => data.getInt16(o);

  /// Unsigned 32-bit at [o].
  int u32(int o) => data.getUint32(o);

  /// Four-character tag at [o].
  String tag(int o) => String.fromCharCodes([
        data.getUint8(o),
        data.getUint8(o + 1),
        data.getUint8(o + 2),
        data.getUint8(o + 3)
      ]);
}
