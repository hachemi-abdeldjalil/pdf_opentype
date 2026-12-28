import 'package:pdf_opentype/src/shaper/unicode_data.dart';
import 'package:test/test.dart';

void main() {
  group('joiningTypeTable', () {
    test('beh is dual joining', () => expect(joiningTypeTable[0x0628], 2));
    test('alef is right joining', () => expect(joiningTypeTable[0x0627], 3));
    test('tatweel is join causing', () => expect(joiningTypeTable[0x0640], 1));
    test('fatha is transparent', () => expect(joiningTypeTable[0x064E], 5));
    test('ZWJ is join causing', () => expect(joiningTypeTable[0x200D], 1));
    test('ZWNJ is non joining', () => expect(joiningTypeTable[0x200C], 0));
    test('Latin A is absent', () => expect(joiningTypeTable[0x0041], isNull));
  });

  group('combiningClassTable', () {
    test('fatha', () => expect(combiningClassTable[0x064E], 30));
    test('kasra', () => expect(combiningClassTable[0x0650], 32));
    test('shadda', () => expect(combiningClassTable[0x0651], 33));
  });

  group('presentationFormTable', () {
    void check(int cp, int form, List<int> chars) {
      final f = presentationFormTable[cp]!;
      expect(f.form, form);
      expect(f.chars, chars);
    }

    test('beh initial', () => check(0xFE91, 7, [0x0628]));
    test(
        'lam alef isolated ligature', () => check(0xFEFB, 1, [0x0644, 0x0627]));
    test('fathatan isolated keeps its leading space',
        () => check(0xFE70, 1, [0x0020, 0x064B]));
    test('jeh final (Persian)', () => check(0xFB8B, 2, [0x0698]));
  });

  group('arabicCompositionTable', () {
    test('alef + madda above', () {
      expect(arabicCompositionTable[(0x0627 << 21) | 0x0653], 0x0622);
    });
    test('waw + hamza above', () {
      expect(arabicCompositionTable[(0x0648 << 21) | 0x0654], 0x0624);
    });
  });

  test('records the Unicode version', () {
    expect(unicodeDataVersion, isNotEmpty);
  });
}
