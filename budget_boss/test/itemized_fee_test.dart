import 'package:budget_boss/services/sms_parser_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final parser = SmsParserService.instance;

  test('an explicit fee is separate from principal and balance', () {
    final receipt = parser.parseSms(
      'You paid GHS100.00 to Fictional Shop. Fee: GHS1.50. New balance: GHS200.00.',
      'MoMo',
    )!;
    expect(receipt.amount, 100);
    expect(receipt.feeAmount, 1.5);
    expect(receipt.balance, 200);
  });

  test('Telecel itemised charge is accepted without guessing a tax', () {
    final receipt = parser.parseSms(
      'Confirmed. GHS12.50 paid to D00000. Your new Telecel Cash balance is GHS100.00. You were charged GHS0.50. Your E-levy charge is GHS0.00.',
      'T-CASH',
    )!;
    expect(receipt.amount, 12.5);
    expect(receipt.feeAmount, .5);
  });

  test('no automatic fee on ambiguous, contradictory, or incoming receipts', () {
    for (final receipt in [
      'You paid GHS100 to Example. Fee: GHS1. Charge: GHS2.',
      'You paid GHS100 to Example. Fee: GHS150.',
      'You paid GHS100 to Example. Fee: GHS1. Fee included.',
      'You received GHS100 from Example. Fee: GHS1.',
      'You paid GHS100 to Example. New balance: GHS50.',
    ]) {
      expect(parser.parseSms(receipt, 'MoMo')!.feeAmount, 0, reason: receipt);
    }
    expect(parser.parseSms('Pending payment of GHS100. Fee: GHS2.', 'MoMo'), isNull);
  });
}
