import 'package:flutter_test/flutter_test.dart';
import 'package:scam_scanner/core/parsers/upi_uri_parser.dart';

void main() {
  group('UpiUriParser', () {
    test('parses standard upi://pay URI with all parameters', () {
      final parsed = UpiUriParser.parse(
        'upi://pay?pa=besc0m@okaxis&pn=BESCOM%20Electric&am=4850&mc=4900&sign=SIG123',
      );

      expect(parsed.isValid, isTrue);
      expect(parsed.inputKind, UpiInputKind.upiPay);
      expect(parsed.payeeVpa, 'besc0m@okaxis');
      expect(parsed.untrustedPn, 'BESCOM Electric');
      expect(parsed.amountInr, 4850.0);
      expect(parsed.mcc, '4900');
      expect(parsed.signaturePresent, isTrue);
      expect(parsed.txnType, 'PAY');
    });

    test('parses upi://mandate and flags txnType as MANDATE', () {
      final parsed = UpiUriParser.parse(
        'upi://mandate?pa=kyc.refunddesk@ybl&pn=Bank+KYC+Refund&am=1,999.50',
      );

      expect(parsed.isValid, isTrue);
      expect(parsed.inputKind, UpiInputKind.upiMandate);
      expect(parsed.payeeVpa, 'kyc.refunddesk@ybl');
      expect(parsed.untrustedPn, 'Bank KYC Refund');
      expect(parsed.amountInr, 1999.50);
      expect(parsed.signaturePresent, isFalse);
      expect(parsed.txnType, 'MANDATE');
    });

    test('parses upi://collect URI cleanly', () {
      final parsed = UpiUriParser.parse(
        'UPI://COLLECT?PA=Collector.Desk@YBL&PN=Courier%20Fee&am=350',
      );

      expect(parsed.isValid, isTrue);
      expect(parsed.inputKind, UpiInputKind.upiCollect);
      expect(parsed.payeeVpa, 'collector.desk@ybl');
      expect(parsed.untrustedPn, 'Courier Fee');
      expect(parsed.amountInr, 350.0);
      expect(parsed.txnType, 'COLLECT');
    });

    test('parses embedded upi:// link inside WhatsApp message text', () {
      final parsed = UpiUriParser.parse(
        'Pay electricity bill urgently: upi://pay?pa=besc0m@okaxis&pn=BESCOM%20Electric&am=4850',
      );

      expect(parsed.isValid, isTrue);
      expect(parsed.payeeVpa, 'besc0m@okaxis');
      expect(parsed.amountInr, 4850.0);
    });

    test('parses raw VPA and Indian phone numbers safely', () {
      final rawVpa = UpiUriParser.parse('  Chai.Spot@OkIcici  ');
      expect(rawVpa.isValid, isTrue);
      expect(rawVpa.inputKind, UpiInputKind.rawVpa);
      expect(rawVpa.payeeVpa, 'chai.spot@okicici');
      expect(rawVpa.txnType, 'PAY');

      final phone = UpiUriParser.parse('+91 98765-43210');
      expect(phone.isValid, isTrue);
      expect(phone.inputKind, UpiInputKind.phoneNumber);
      expect(phone.phoneNumber, '9876543210');
      expect(phone.payeeVpa, '9876543210@upi');
    });

    test('handles malformed percent encoding without throwing', () {
      final parsed = UpiUriParser.parse(
        'upi://pay?pa=chai@okaxis&pn=100%ZZ_Tea&am=40',
      );

      expect(parsed.isValid, isTrue);
      expect(parsed.payeeVpa, 'chai@okaxis');
      expect(parsed.untrustedPn, '100%ZZ_Tea');
      expect(parsed.amountInr, 40.0);
    });

    test('never throws on garbage, empty, or missing-pa inputs', () {
      const badInputs = [
        '',
        '   ',
        'not a upi link at all',
        'https://example.com/pay?pa=fake@ybl',
        'upi://pay?pn=NoPayee&am=100',
        'upi://pay?pa=invalid_vpa_without_at',
        'upi://unknown?pa=foo@ybl',
        ':::%%%///',
      ];

      for (final raw in badInputs) {
        final parsed = UpiUriParser.parse(raw);
        expect(parsed.isValid, isFalse, reason: 'Should reject: $raw');
        expect(parsed.inputKind, UpiInputKind.invalid);
      }
    });
  });
}
