import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pay_flow_ui/features/beneficiaries/presentation/widget/iban_input_formatter.dart';

void main() {
  const formatter = IbanInputFormatter();
  TextEditingValue value(String text, [int? offset]) => TextEditingValue(
    text: text,
    selection: TextSelection.collapsed(offset: offset ?? text.length),
  );

  test('inserts a space as the next group begins', () {
    final result = formatter.formatEditUpdate(value('FR14'), value('FR142'));
    expect(result.text, 'FR14 2');
    expect(result.selection.extentOffset, 6);
  });
  test('formats pasted IBAN and uppercases letters', () {
    final result = formatter.formatEditUpdate(value(''), value('fr1420041010050500013m02606'));
    expect(result.text, 'FR14 2004 1010 0505 0001 3M02 606');
    expect(result.selection.extentOffset, result.text.length);
  });
  test('backspace over separator removes preceding character', () {
    final result = formatter.formatEditUpdate(value('FR14 2004', 5), value('FR142004', 4));
    expect(result.text, 'FR12 004');
    expect(result.selection.extentOffset, 3);
  });
  test('rejects invalid characters and more than 34 characters', () {
    final old = value('FR14');
    expect(formatter.formatEditUpdate(old, value('FR14!')), old);
    expect(formatter.formatEditUpdate(old, value(List.filled(35, 'A').join())), old);
  });
  test('formats existing value without a trailing space', () {
    expect(IbanInputFormatter.format('FR14 2004'), 'FR14 2004');
  });
}
