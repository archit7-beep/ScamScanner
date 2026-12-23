import 'package:flutter_test/flutter_test.dart';
import 'package:scam_scanner/core/parsers/receipt_ocr_parser.dart';

class _FakeOcrTextRecognizer implements OcrTextRecognizer {
  _FakeOcrTextRecognizer(this._text);

  final String _text;
  bool closed = false;

  @override
  Future<String> recognizeTextFromPath(String imagePath) async => _text;

  @override
  Future<void> close() async {
    closed = true;
  }
}

void main() {
  group('ReceiptOcrParser', () {
    test('extracts GPay-style screenshot fields and suggests Fake Bill / KYC', () {
      const gpayText = '''
      Completed
      To BESCOM Electric
      ₹4,850.00
      UPI transaction ID
      435698765432
      To: besc0m@okaxis
      21 Dec 2026, 8:15 pm
      ''';

      final result = ReceiptOcrParser.parseText(gpayText);

      expect(result.payeeName, 'BESCOM Electric');
      expect(result.amount, 4850.0);
      expect(result.utr12, '435698765432');
      expect(result.vpa, 'besc0m@okaxis');
      expect(result.suggestedCategory, 'Fake Bill / KYC');
    });

    test('handles PhonePe-style spaced @ OCR quirk and Digital Arrest category', () {
      const phonePeText = '''
      Transaction Successful
      Paid to Cyber Verification Desk
      cyber.verify99 @ axl
      INR 15,000
      UTR: 535599887766
      CBI Arrest Escrow Fee
      ''';

      final result = ReceiptOcrParser.parseText(phonePeText);

      expect(result.payeeName, 'Cyber Verification Desk');
      expect(result.vpa, 'cyber.verify99@axl');
      expect(result.amount, 15000.0);
      expect(result.utr12, '535599887766');
      expect(result.suggestedCategory, 'Digital Arrest');
    });

    test('handles AutoPay mandate receipt with missing VPA gracefully', () {
      const autopayText = '''
      Payment Successful
      Bank KYC Refund
      Rs. 1999.50
      Recurring AutoPay Mandate
      Ref No. 835400112233
      ''';

      final result = ReceiptOcrParser.parseText(autopayText);

      expect(result.vpa, isNull);
      expect(result.amount, 1999.50);
      expect(result.utr12, '835400112233');
      expect(result.suggestedCategory, 'AutoPay Trap');
    });

    test('parseImageFile delegates through OcrTextRecognizer abstraction', () async {
      final fakeRecognizer = _FakeOcrTextRecognizer(
        'Paid to Global Review Tasks\ntask.bonus88@ibl\n₹7,500\nUTR 435311223344',
      );
      final parser = ReceiptOcrParser(recognizer: fakeRecognizer);

      final result = await parser.parseImageFile('/tmp/fake_receipt.png');

      expect(result.vpa, 'task.bonus88@ibl');
      expect(result.amount, 7500.0);
      expect(result.utr12, '435311223344');
      expect(result.suggestedCategory, 'Task Scam');
    });
  });
}
