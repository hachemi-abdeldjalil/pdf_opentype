import 'dart:io';
import 'dart:typed_data';

/// Every font in `test/fonts/`, by file name.
const fontFiles = [
  'NotoNaskhArabic-VF.ttf',
  'NotoSansArabic-VF.ttf',
  'NotoKufiArabic-VF.ttf',
  'Amiri-Regular.ttf',
  'Cairo-VF.ttf',
  'Tajawal-Regular.ttf',
  'IBMPlexSansArabic-Regular.ttf',
];

/// Reads `test/fonts/[fileName]`.
ByteData loadFont(String fileName) =>
    File('test/fonts/$fileName').readAsBytesSync().buffer.asByteData();
