import 'package:flutter_test/flutter_test.dart';
import '../../../lib/features/transfer/domain/service/transfer_amount_preview.dart';

void main() {
  test('XAF to EUR rounds to target precision', () {
    expect(TransferAmountPreview.convert(amount: 100000, rate: '0.00152449',
      reverse: false, precision: 2), 152.45);
  });
  test('EUR to XAF rounds up to sufficient whole CFA', () {
    expect(TransferAmountPreview.convert(amount: 152.45, rate: '0.00152449',
      reverse: true, precision: 0), 100001);
  });
  test('zero and invalid rate cannot produce an estimate', () {
    expect(TransferAmountPreview.convert(amount: 0, rate: '0.00152449',
      reverse: false, precision: 2), 0);
    expect(TransferAmountPreview.convert(amount: 1, rate: '0',
      reverse: true, precision: 0), 0);
  });
}
