import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scam_scanner/core/notifications/alert_service.dart';
import 'package:scam_scanner/core/notifications/alert_service_provider.dart';
import 'package:scam_scanner/core/parsers/text_intelligence_extractor.dart';
import 'package:scam_scanner/data/repositories/repository_providers.dart';
import 'package:scam_scanner/features/scan_check/scan_check_screen.dart';
import 'package:scam_scanner/main.dart';

import 'helpers/fake_fraud_repository.dart';

class _StubQrScanGateway implements QrScanGateway {
  @override
  Widget buildCameraPreview({
    required void Function(String rawValue) onQrDetected,
    required bool isActive,
  }) =>
      const SizedBox.shrink();

  @override
  Future<void> setCameraActive(bool active) async {}

  @override
  Future<String?> pickAndDecodeGalleryQr() async => null;

  @override
  Future<String?> decodeImageFile(String path) async => null;

  @override
  Future<String?> retrieveLostGalleryQr() async => null;

  @override
  void dispose() {}
}

class _StubNotificationGateway implements NotificationGateway {
  @override
  Future<bool?> areAndroidNotificationsEnabled() async => true;

  @override
  Future<void> createAndroidChannel(AndroidNotificationChannel channel) async {}

  @override
  Future<bool?> initialize({
    required InitializationSettings settings,
    DidReceiveNotificationResponseCallback? onDidReceiveNotificationResponse,
  }) async =>
      true;

  @override
  Future<bool?> requestAndroidNotificationsPermission() async => true;

  @override
  Future<void> show({
    required int id,
    String? title,
    String? body,
    NotificationDetails? notificationDetails,
    String? payload,
  }) async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
  });

  group('TextIntelligenceExtractor — 28 messy SMS/WhatsApp edge cases', () {
    test('1. Strips zero-width chars, BOM, NBSP, smart quotes, and collapses wrapped upi:// link', () {
      const messy =
          '\uFEFF\u200BPay\u00A0urgently:\u200C ‘upi://pay?pa=besc0m\n@okaxis&pn=BESCOM%20Electric\n&am=4850’';
      final res = TextIntelligenceExtractor.extract(messy);

      expect(res.classification, ExtractedMessageType.scamChatWithIdOrLink);
      expect(res.primaryCandidate?.kind, ExtractedCandidateKind.upiUri);
      expect(res.primaryCandidate?.payeeVpa, 'besc0m@okaxis');
      expect(res.primaryCandidate?.amountInr, 4850.0);
    });

    test('2. Applies compatibility NFKC folding for fullwidth ASCII and math-bold spoof characters', () {
      const fullwidth = 'ｕｐｉ：／／ｐａｙ？ｐａ＝ｃｈａｉ＠ｏｋａｘｉｓ＆ａｍ＝４０';
      final fwRes = TextIntelligenceExtractor.extract(fullwidth);
      expect(fwRes.classification, ExtractedMessageType.upiUri);
      expect(fwRes.primaryCandidate?.payeeVpa, 'chai@okaxis');
      expect(fwRes.primaryCandidate?.amountInr, 40.0);

      const mathBold = 'Pay 𝐛𝐞𝐬𝐜0𝐦@okaxis Rs.1500';
      final mbRes = TextIntelligenceExtractor.extract(mathBold);
      expect(mbRes.primaryCandidate?.payeeVpa, 'besc0m@okaxis');
      expect(mbRes.primaryCandidate?.amountInr, 1500.0);
    });

    test('3. Excludes standard email addresses while keeping embedded UPI VPAs', () {
      const msg =
          'Email help@gmail.com, alerts@yahoo.com, care@outlook.com, team@hotmail.com, '
          'billing@company.com, support@bescom.in, admin@ngo.org, web@isp.net. '
          'Pay to refund.desk@okaxis INR 999.';
      final res = TextIntelligenceExtractor.extract(msg);

      expect(res.allCandidates, hasLength(1));
      expect(res.primaryCandidate?.payeeVpa, 'refund.desk@okaxis');
      expect(res.primaryCandidate?.amountInr, 999.0);
    });

    test('4. Extracts ALL candidates: upi://pay + upi://mandate + VPA + shortener URL + phone cleanly', () {
      const multi =
          'Urgent KYC Alert! Pay upi://pay?pa=desk1@okaxis&am=500 or mandate '
          'upi://mandate?pa=trap2@ybl&am=1999, or send to collector@ibl, '
          'call +91 98765-43210 or click https://bit.ly/3FakeKyc!';
      final res = TextIntelligenceExtractor.extract(multi);

      expect(res.hasMultipleCandidates, isTrue);
      expect(res.allCandidates.length, 5);
      expect(
        res.allCandidates.map((c) => c.kind).toSet(),
        containsAll([
          ExtractedCandidateKind.upiUri,
          ExtractedCandidateKind.vpa,
          ExtractedCandidateKind.phone,
          ExtractedCandidateKind.url,
        ]),
      );
      final urlCand = res.allCandidates.firstWhere(
        (c) => c.kind == ExtractedCandidateKind.url,
      );
      expect(urlCand.normalizedUri, 'https://bit.ly/3FakeKyc');
      expect(urlCand.isShortenerUrl, isTrue);
      expect(res.extractionNotes.join(' '), contains('bit.ly'));
    });

    test('5. Collapses wrapped HTTP/HTTPS shortener URLs and strips trailing punctuation', () {
      const wrapped =
          'Verify FASTag at https://tinyurl.com/\n4fakeFastag?id=99), immediately.';
      final res = TextIntelligenceExtractor.extract(wrapped);

      expect(res.primaryCandidate?.kind, ExtractedCandidateKind.url);
      expect(
        res.primaryCandidate?.normalizedUri,
        'https://tinyurl.com/4fakeFastag?id=99',
      );
      expect(res.primaryCandidate?.isShortenerUrl, isTrue);
    });

    test('6. Parses missing-space bank SMS (Rs.4500debited) cleanly', () {
      const noSpace =
          'HDFC:Rs.4500debited from A/c XX9988 paid to fraud@ybl Ref No 435611223344.';
      final res = TextIntelligenceExtractor.extract(noSpace);

      expect(res.classification, ExtractedMessageType.debitSms);
      expect(res.primaryAmountInr, 4500.0);
      expect(res.utr12, '435611223344');
      expect(res.primaryCandidate?.payeeVpa, 'fraud@ybl');
    });

    test('7. Parses Indian comma amounts and "/-" suffix while skipping Avl Bal', () {
      const sms =
          'Your A/c XX123 debited by 1,25,000.50/- on 22Dec26 transferred to '
          'escrow99@axl. Txn ID: 556677889900. Avl Bal: INR 8,40,000.00.';
      final res = TextIntelligenceExtractor.extract(sms);

      expect(res.classification, ExtractedMessageType.debitSms);
      expect(res.amountsInr, [125000.50]);
      expect(res.primaryAmountInr, 125000.50);
      expect(res.utr12, '556677889900');
      expect(res.primaryCandidate?.payeeVpa, 'escrow99@axl');
    });

    test('8. Handles IMPS/P2A/ anchored 12-digit reference & payee name fallback when VPA masked', () {
      const sms =
          'A/c XX3210 debited for Rs 2,500 towards x***12@okaxis via '
          'IMPS/P2A/665544332211/GLOBAL TRADERS on 22-12-26.';
      final res = TextIntelligenceExtractor.extract(sms);

      expect(res.classification, ExtractedMessageType.debitSms);
      expect(res.utr12, '665544332211');
      expect(res.primaryAmountInr, 2500.0);
      expect(res.vpaMaskedOrMissing, isTrue);
      expect(res.payeeName, 'GLOBAL TRADERS');
      expect(res.allCandidates, isEmpty);
    });

    test('9. Recognizes "sent to", "paid to", "transferred to", and "towards" debit variants', () {
      final samples = [
        'INR 750 sent to chai@oksbi Ref#445566778899.',
        'Rs.1200 paid to RAVI KUMARAN on 22Dec UTR 998877665544.',
        'Rs 3,400.00 transferred to ACME MART on 22-12-26 UPI Ref 112233445566.',
        'Debited INR 999 towards scammer@paytm Ref No 223344556677.',
      ];

      for (final s in samples) {
        final res = TextIntelligenceExtractor.extract(s);
        expect(res.classification, ExtractedMessageType.debitSms, reason: s);
        expect(res.utr12, isNotNull, reason: s);
        expect(res.primaryAmountInr, isNotNull, reason: s);
      }
    });

    test('10. Never extracts 10 digits of a 12-digit UTR or helpline as an Indian phone number', () {
      const sms =
          'Rs.900 debited from A/c XX0011 to shop@okicici. UTR 987654321099. Helpline 180098765432.';
      final res = TextIntelligenceExtractor.extract(sms);

      expect(res.utr12, '987654321099');
      expect(
        res.allCandidates.where((c) => c.kind == ExtractedCandidateKind.phone),
        isEmpty,
      );
    });

    test('11. Extracts valid spaced/hyphenated Indian phone numbers in scam chats', () {
      const chat =
          'Call officer immediately on 098765-43210 or +91 81234 56789 to avoid arrest.';
      final res = TextIntelligenceExtractor.extract(chat);

      final phones = res.allCandidates
          .where((c) => c.kind == ExtractedCandidateKind.phone)
          .toList();
      expect(phones, hasLength(2));
      expect(phones[0].phoneNumber, '9876543210');
      expect(phones[1].phoneNumber, '8123456789');
    });

    test('12. Rejects pre-debit, scheduled, mandate created, credited, received, OTP, verification code', () {
      const negatives = [
        'INR 1,999 will be debited from A/c XX4321 on 24-Dec for AutoPay.',
        'Your scheduled payment of Rs.500 to Netflix@ybl is queued.',
        'Pre-debit notice: Rs 2499 mandate Ref 445566778899 due tomorrow.',
        'UPI Mandate Created for Rs.4,850 towards cyber@axl.',
        'Rs. 5,000.00 credited to your A/c XX1234 via UPI/CR/123456789012.',
        'You have received Rs.250 from friend@oksbi in your account.',
        'Use OTP 489210 to authorize UPI payment.',
        'Your verification code is 771234. Never share with anyone.',
      ];

      for (final msg in negatives) {
        final res = TextIntelligenceExtractor.extract(msg);
        expect(
          res.classification,
          ExtractedMessageType.creditOrReminderIgnored,
          reason: msg,
        );
        expect(res.ignoredReason, isNotNull, reason: msg);
        expect(res.ignoredReason, isNotEmpty, reason: msg);
      }
    });

    test('13. Handles shortener domains (is.gd, rb.gy, t.co, cutt.ly) and plain VPA classification', () {
      expect(
        TextIntelligenceExtractor.extract('chai@okaxis').classification,
        ExtractedMessageType.plainVpaOrPhone,
      );
      expect(
        TextIntelligenceExtractor.extract('Pay via https://rb.gy/scam1 and https://is.gd/tr4p. https://t.co/xyz https://cutt.ly/abc')
            .allCandidates
            .where((c) => c.isShortenerUrl)
            .length,
        4,
      );
      expect(
        TextIntelligenceExtractor.extract('Hello how are you today').classification,
        ExtractedMessageType.noSignalFound,
      );
    });
  });

  group('ScanCheckScreen multi-candidate chips & ignored SMS feedback', () {
    testWidgets('shows tappable chips for 2+ candidates and explicit reason for ignored SMS', (
      WidgetTester tester,
    ) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.runAsync(() async {
        await rootBundle.loadString('assets/mock/scenarios.json');
        await rootBundle.loadString('assets/mock/mule_graph_seed.json');
      });

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            qrScanGatewayProvider.overrideWithValue(_StubQrScanGateway()),
            fraudRepositoryProvider.overrideWithValue(FakeFraudRepository()),
            alertServiceProvider.overrideWithValue(
              AlertService(
                gateway: _StubNotificationGateway(),
                onTriggerHaptics: (_) async {},
              ),
            ),
          ],
          child: const UpiShieldApp(),
        ),
      );
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 30)),
      );
      await tester.pumpAndSettle();

      // 1. Pasting a pre-debit alert opens explicit ignored reason sheet.
      final pasteField = find.byKey(const Key('scan_paste_input'));
      await tester.enterText(
        pasteField,
        'Rs.1999 will be debited tomorrow for mandate.',
      );
      final checkBtn = find.byKey(const Key('scan_check_link_button'));
      await tester.ensureVisible(checkBtn);
      await tester.pumpAndSettle();
      await tester.tap(checkBtn);
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('home_ignored_sheet')), findsOneWidget);
      expect(
        find.textContaining('Pre-debit / upcoming debit reminder'),
        findsWidgets,
      );
      await tester.tap(find.text('Dismiss'));
      await tester.pumpAndSettle();

      // 2. Pasting a message with 2+ candidates opens picker sheet and navigates on tap.
      await tester.enterText(
        pasteField,
        'Pay besc0m@okaxis or backup scam2@ybl or call 9876543210',
      );
      await tester.ensureVisible(checkBtn);
      await tester.pumpAndSettle();
      await tester.tap(checkBtn);
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('home_candidate_picker_sheet')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('scan_multi_candidate_chips')),
        findsOneWidget,
      );
      final firstChip = find.byKey(const Key('scan_candidate_chip_cand_1'));
      await tester.ensureVisible(firstChip);
      await tester.tap(firstChip);
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pumpAndSettle();

      expect(find.text('Verdict'), findsOneWidget);
      expect(find.textContaining('besc0m@okaxis'), findsWidgets);
    });
  });
}
