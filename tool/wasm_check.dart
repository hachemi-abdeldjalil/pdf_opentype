// Compiled with `dart compile wasm` in CI to prove the library has no
// platform-specific imports. Later tasks make it exercise the real parser.
import 'package:pdf_opentype/pdf_opentype.dart';

void main() {
  print(packageVersion);
}
