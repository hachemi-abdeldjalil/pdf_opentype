import 'package:pdf_opentype/src/shaper/joining.dart';
import 'package:pdf_opentype/src/shaper/script.dart';
import 'package:test/test.dart';

void main() {
  group('arabicForms', () {
    const cases = <String, List<ArabicForm>>{
      'بسم': [ArabicForm.init, ArabicForm.medi, ArabicForm.fina],
      'ا': [ArabicForm.isol],
      'با': [ArabicForm.init, ArabicForm.fina],
      'اب': [ArabicForm.isol, ArabicForm.isol],
      'بَا': [ArabicForm.init, ArabicForm.none, ArabicForm.fina],
      'ب\u200Cا': [ArabicForm.isol, ArabicForm.none, ArabicForm.isol],
      'ب\u200D': [ArabicForm.init, ArabicForm.none],
      'ـب': [ArabicForm.init, ArabicForm.fina],
      'a': [ArabicForm.none],
    };
    cases.forEach((text, forms) {
      test(text.runes.map((r) => r.toRadixString(16)).join(' '), () {
        expect(arabicForms(text.runes.toList()), forms);
      });
    });
  });

  test('joiningTypeOf', () {
    expect(joiningTypeOf(0x0628), JoiningType.D);
    expect(joiningTypeOf(0x0627), JoiningType.R);
    expect(joiningTypeOf(0x0640), JoiningType.C);
    expect(joiningTypeOf(0x064E), JoiningType.T);
    expect(joiningTypeOf(0x0041), JoiningType.U);
  });

  test('scriptOf', () {
    expect(scriptOf(0x0628), Script.arabic);
    expect(scriptOf(0xFE91), Script.arabic);
    expect(scriptOf(0x31), Script.common);
    expect(scriptOf(0x0661), Script.common);
    expect(scriptOf(0x20), Script.common);
    expect(scriptOf(0x064E), Script.common);
    expect(scriptOf(0x200D), Script.common);
    expect(scriptOf(0x41), Script.other);
  });
}
