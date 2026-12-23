import 'package:flutter_test/flutter_test.dart';
import 'package:scam_scanner/core/parsers/sms_parser.dart';

void main() {
  group('SmsParser - 15 diverse Indian bank-style SMS samples', () {
    test('1. SBI UPI/DR/ slash format extracts INR, UTR, and payee name (vpaMissing)', () {
      final res = SmsParser.parse(
        'Dear SBI User, your A/c X1234-debited by Rs 4850.00 on 21Dec26 '
        'transfer to BESCOM ELECTRIC via UPI/DR/435698765432/BESCOM/SBIN.',
      );
      expect(res.isValidDebit, isTrue);
      expect(res.amountInr, 4850.0);
      expect(res.utr12, '435698765432');
      expect(res.vpaMissing, isTrue);
      expect(res.payeeName, 'BESCOM');
    });

    test('2. HDFC Bank debited SMS with UPI Ref No and explicit VPA', () {
      final res = SmsParser.parse(
        'Amt Sent Rs.2400.00 from HDFC Bank A/C *9012 to flash.deals24@oksbi '
        'on 21-12-26. UPI Ref No: 635611223344.',
      );
      expect(res.isValidDebit, isTrue);
      expect(res.amountInr, 2400.0);
      expect(res.utr12, '635611223344');
      expect(res.payeeVpa, 'flash.deals24@oksbi');
      expect(res.vpaMissing, isFalse);
    });

    test('3. ICICI SMS with ₹ symbol, UTR label, and trailing Avl Bal skipped', () {
      final res = SmsParser.parse(
        'ICICI Bank Acct XX441 debited for ₹15,000.00 on 21-Dec-26; '
        'cyber.verify99@axl. UTR 535599887766. Avl Bal: INR 42,100.50.',
      );
      expect(res.isValidDebit, isTrue);
      expect(res.amountInr, 15000.0);
      expect(res.utr12, '535599887766');
      expect(res.payeeVpa, 'cyber.verify99@axl');
      expect(res.vpaMissing, isFalse);
    });

    test('4. Axis Bank SMS with INR amount and RRN label', () {
      final res = SmsParser.parse(
        'INR 650.50 debited from Axis Bank A/c no. XX8899 on 21-12-2026 '
        'towards dmart.retail@icici. RRN: 735412349876.',
      );
      expect(res.isValidDebit, isTrue);
      expect(res.amountInr, 650.50);
      expect(res.utr12, '735412349876');
      expect(res.payeeVpa, 'dmart.retail@icici');
      expect(res.vpaMissing, isFalse);
    });

    test('5. Kotak Bank SMS with Ref No. and masked VPA marks vpaMissing=true', () {
      final res = SmsParser.parse(
        'Sent Rs.1999 from Kotak Bank AC X5678 to kyc****@ybl on 21-12-26. '
        'Ref No. 835400112233. Avl Bal Rs.10200.00.',
      );
      expect(res.isValidDebit, isTrue);
      expect(res.amountInr, 1999.0);
      expect(res.utr12, '835400112233');
      expect(res.payeeVpa, isNull);
      expect(res.vpaMissing, isTrue);
    });

    test('6. Bank of Baroda SMS with Refno and missing VPA', () {
      final res = SmsParser.parse(
        'Rs 40.00 debited from A/c ...3321 on 21/12/26 trf to CHAI CORNER '
        'Refno 935611112222 -BOB',
      );
      expect(res.isValidDebit, isTrue);
      expect(res.amountInr, 40.0);
      expect(res.utr12, '935611112222');
      expect(res.vpaMissing, isTrue);
    });

    test('7. Canara Bank SMS with UPI Ref without colon and Indian comma format', () {
      final res = SmsParser.parse(
        'An amount of INR 1,25,000.00 has been DEBITED to your account XXX774 '
        'on 21/12/2026. UPI Ref 112233445566.',
      );
      expect(res.isValidDebit, isTrue);
      expect(res.amountInr, 125000.0);
      expect(res.utr12, '112233445566');
      expect(res.vpaMissing, isTrue);
    });

    test('8. Rejects random unanchored 12-digit account/card numbers as UTR', () {
      final res = SmsParser.parse(
        'Rs. 850.00 debited from A/c 123456789012 on 21-12-26 paid to '
        'shop@okicici. Customer care 180012345678.',
      );
      expect(res.isValidDebit, isTrue);
      expect(res.amountInr, 850.0);
      expect(res.utr12, isNull);
      expect(res.payeeVpa, 'shop@okicici');
    });

    test('9. Rejects "will be debited" pre-debit notice', () {
      final res = SmsParser.parse(
        'Reminder: Rs. 1999.00 will be debited from your HDFC A/c XX4321 '
        'on 23-12-26 for AutoPay UTR 435612345678.',
      );
      expect(res.isValidDebit, isFalse);
      expect(res.rejectionReason, contains('will be debited'));
    });

    test('10. Rejects "scheduled" debit reminder', () {
      final res = SmsParser.parse(
        'Your UPI payment of INR 4850 to besc0m@okaxis is scheduled for '
        '22-12-26. Ref No. 435699887766.',
      );
      expect(res.isValidDebit, isFalse);
      expect(res.rejectionReason, contains('Scheduled'));
    });

    test('11. Rejects "pre-debit" notification', () {
      final res = SmsParser.parse(
        'Pre-debit alert: INR 999.00 from A/c XX1122 towards OTT Mandate '
        'Ref No 435600001111.',
      );
      expect(res.isValidDebit, isFalse);
      expect(res.rejectionReason, contains('Pre-debit'));
    });

    test('12. Rejects "mandate created" alert', () {
      final res = SmsParser.parse(
        'UPI AutoPay mandate created for Rs. 1999.00 towards kyc.refunddesk@ybl. '
        'UPI Ref 435655556666.',
      );
      expect(res.isValidDebit, isFalse);
      expect(res.rejectionReason, contains('Mandate creation'));
    });

    test('13. Rejects "credited" incoming transfer SMS', () {
      final res = SmsParser.parse(
        'Your A/c XX9901 is credited with INR 5000.00 on 21-12-26 from '
        'friend@okicici. UTR 435677778888.',
      );
      expect(res.isValidDebit, isFalse);
      expect(res.rejectionReason, contains('Credit alert'));
    });

    test('14. Rejects OTP message even if INR amount is mentioned', () {
      final res = SmsParser.parse(
        '849201 is your OTP for UPI debit of Rs. 4850.00 at BESCOM. '
        'Do not share with anyone. Ref No 435611229988.',
      );
      expect(res.isValidDebit, isFalse);
      expect(res.rejectionReason, contains('OTP'));
    });

    test('15. Rejects non-debit text and masked xxxx VPA handles cleanly', () {
      final nonDebit = SmsParser.parse('Thank you for banking with us.');
      expect(nonDebit.isValidDebit, isFalse);

      final maskedPrefixVpa = SmsParser.parse(
        'Rs. 320.00 paid from A/c X4321 to xxxx12@upi. UTR: 435644332211.',
      );
      expect(maskedPrefixVpa.isValidDebit, isTrue);
      expect(maskedPrefixVpa.vpaMissing, isTrue);
      expect(maskedPrefixVpa.utr12, '435644332211');
    });
  });
}
