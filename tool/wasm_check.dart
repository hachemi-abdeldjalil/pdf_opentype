// Compiled to Wasm by CI to prove the library has no dart:io dependency.
import 'dart:typed_data';

import 'package:pdf_opentype/pdf_opentype.dart';

void main() {
  print('$packageVersion ${ArabicText.ltr('1 2')}');
  try {
    OpenTypeFont.parse(ByteData(12));
  } on UnsupportedFontError catch (e) {
    print('${Script.arabic}: $e');
  }
}
