import 'package:flutter_test/flutter_test.dart';
import 'package:budget_boss/models/transaction.dart';
import 'package:budget_boss/models/budget.dart';
import 'package:budget_boss/services/sms_parser_service.dart';

void main() {
  final parser = SmsParserService.instance;
  test('recognises supported sender IDs', () {
    expect(parser.detectProvider('MTN MoMo'), MomoProvider.mtn);
    expect(parser.detectProvider('VodaCash'), MomoProvider.vodafone);
    expect(parser.detectProvider('AT Money'), MomoProvider.airtelTigo);
    expect(parser.isMomoSms('example sender'), isFalse);
  });
  test('parses a fictional outgoing message and balance', () {
    final result = parser.parseSms(
      'You have sent GHS50.00 to Example Shop. New balance: GHS450.00',
      'MoMo',
    );
    expect(result, isNotNull);
    expect(result!.amount, 50);
    expect(result.balance, 450);
    expect(result.type, TransactionType.debit);
  });
  test('parses a fictional incoming transaction', () {
    final result = parser.parseSms(
      'You have received GHS200.00 from Example Sender. New balance: GHS650.00',
      'AT Money',
    );
    expect(result, isNotNull);
    expect(result!.amount, 200);
    expect(result.balance, 650);
    expect(result.type, TransactionType.credit);
  });
  test('returns null when no amount is found', () {
    expect(parser.parseSms('Welcome to mobile money', 'MTN'), isNull);
  });
  test('budget warning and remaining values', () {
    final budget = Budget(id: 'test', categoryId: 'food', amount: 100,
      period: BudgetPeriod.monthly, startDate: DateTime(2025,1,1),
      endDate: DateTime(2025,1,31), spent: 85);
    expect(budget.remaining, 15);
    expect(budget.isWarning80, isTrue);
  });
}
