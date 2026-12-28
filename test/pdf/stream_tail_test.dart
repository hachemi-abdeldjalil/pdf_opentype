import 'dart:convert';

import 'package:pdf_opentype/src/pdf/stream_tail.dart';
import 'package:test/test.dart';

TextState _read(String s) => readTextState(latin1.encode(s));

void main() {
  test('reads font size and char spacing from the last Tf and Tc', () {
    final s = _read('BT /F1 12 Tf 0.5 Tc 100 700 Td [');
    expect(s.fontSize, 12);
    expect(s.charSpacing, 0.5);
    expect(s.rise, 0);
  });

  test('reads a fractional size and a rise', () {
    final s = _read('q 1 0 0 1 0 0 cm BT /F2 9.5 Tf 2 Ts 0 0 Td [');
    expect(s.fontSize, 9.5);
    expect(s.rise, 2);
    expect(s.charSpacing, 0);
  });

  test('uses the last Tf, ignoring an earlier text object', () {
    final s = _read('BT /F1 12 Tf 1 Tc [<0001>]TJ ET BT /F3 20 Tf 1 2 Td [');
    expect(s.fontSize, 20);
    expect(s.charSpacing, 0, reason: 'Tc belongs to the earlier Tf');
  });

  test('reports font size 0 when there is no Tf', () {
    expect(_read('q 0 0 m 10 10 l S Q ').fontSize, 0);
    expect(_read('').fontSize, 0);
  });
}
