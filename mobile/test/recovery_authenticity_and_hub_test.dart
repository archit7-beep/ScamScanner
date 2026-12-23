import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scam_scanner/core/notifications/alert_service.dart';
import 'package:scam_scanner/core/notifications/alert_service_provider.dart';
import 'package:scam_scanner/core/parsers/image_intelligence_pipeline.dart';
import 'package:scam_scanner/core/parsers/receipt_ocr_parser.dart';
import 'package:scam_scanner/core/parsers/sms_parser.dart';
import 'package:scam_scanner/core/parsers/text_intelligence_extractor.dart';
import 'package:scam_scanner/core/recovery/bank_helpline_registry.dart';
import 'package:scam_scanner/core/recovery/recovery_models.dart';
import 'package:scam_scanner/core/recovery/sms_authenticity_checker.dart';
import 'package:scam_scanner/core/share/shared_intake_coordinator.dart';
import 'package:scam_scanner/data/models/models.dart';
import 'package:scam_scanner/features/post_debit/post_debit_screen.dart';
import 'package:scam_scanner/features/scan_check/scan_check_screen.dart';
import 'package:scam_scanner/main.dart';

class _StubQrScanGateway implements QrScanGateway {
  @override
  Widget buildCameraPreview({
    required void Function(String rawValue) onQrDetected,
    required bool isActive,
  }) =>
      const Center(child: Text('Stub Camera'));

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

class _RecordingDialer implements RecoveryDialerGateway {
  final List<String> dialedNumbers = [];

  @override
  Future<bool> dialNumber(String verifiedNumber) async {
    dialedNumbers.add(verifiedNumber);
    return true;
  }
}

class _FakeShareGateway implements ShareIntentGateway {
  Future<void> Function(IncomingIntentPayload payload)? handler;

  @override
  Future<IncomingIntentPayload?> consumeInitialShare() async => null;

  @override
  void setNewIntentHandler(
    Future<void> Function(IncomingIntentPayload payload) h,
  ) {
    handler = h;
  }

  Future<void> emitWarmIntent(IncomingIntentPayload payload) async {
    final h = handler;
    if (h != null) await h(payload);
  }

  @override
  Future<void> clearSharedFile(String path) async {}

  @override
  void dispose() {}
}

class _StubImagePipeline extends ImageIntelligencePipeline {
  _StubImagePipeline(this.onExtract);

  final Future<ImageExtractionResult> Function(String path) onExtract;

  @override
  Future<ImageExtractionResult> extractFromFile(
    String imagePath, {
    bool preferOcr = false,
  }) =>
      onExtract(imagePath);
}

Future<void> _prewarmAssets(WidgetTester tester) async {
  await tester.runAsync(() async {
    await rootBundle.loadString('assets/mock/scenarios.json');
    await rootBundle.loadString('assets/mock/mule_graph_seed.json');
    await rootBundle.loadString('assets/mock/forum_seed.json');
    await rootBundle.loadString('assets/data/bank_helplines.json');
  });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final registry = BankHelplineRegistry.defaultSeed();
  const sbiRealSms =
      'Dear UPI user A/C X5924 debited by 10.00 on date 14Dec26 trf to Jai Bhawani medi Refno 634871318704 If not u? call-1800111109 for other services-18001234-SBI';

  group('SmsAuthenticityChecker unit tests', () {
    test(
      'Real SBI sample with DLT_HEADER matches YDDD (6348) and verified helplines -> CONSISTENT_FORMAT',
      () {
        final parsed = SmsParser.parse(sbiRealSms);
        final res = SmsAuthenticityChecker.evaluate(
          rawSmsText: sbiRealSms,
          parsedDebit: parsed,
          registry: registry,
          senderSource: SmsSenderSource.dltHeader,
        );

        expect(res.expectedYddd, '6348');
        expect(res.ydddMatched, isTrue);
        expect(res.verifiedCallbacks, containsAll(['1800111109', '18001234']));
        expect(res.suspiciousCallbacks, isEmpty);
        expect(res.status, SmsAuthenticityStatus.consistentFormat);
        expect(
          res.headline,
          'Consistent Bank Format — Not Proof of Delivery',
        );
      },
    );

    test(
      'Swapped helpline (9876543210 or 1800999888) triggers SWAPPED_HELPLINE -> LIKELY_SPOOFED',
      () {
        for (final badNumber in const ['9876543210', '1800999888']) {
          final sms =
              'Dear UPI user A/C X5924 debited by 10.00 on date 14Dec26 trf to Jai Bhawani medi Refno 634871318704 If not u? call-$badNumber for other services-18001234-SBI';
          final parsed = SmsParser.parse(sms);
          final res = SmsAuthenticityChecker.evaluate(
            rawSmsText: sms,
            parsedDebit: parsed,
            registry: registry,
            senderSource: SmsSenderSource.dltHeader,
          );

          expect(res.suspiciousCallbacks, contains(badNumber));
          expect(
            res.scoreBreakdown.factors.any((f) => f.id == 'SWAPPED_HELPLINE'),
            isTrue,
          );
          expect(res.status, SmsAuthenticityStatus.likelySpoofed);
        }
      },
    );

    test(
      'WHATSAPP_EMAIL or TEN_DIGIT_NUMBER on valid SBI template triggers LIKELY_SPOOFED',
      () {
        final parsed = SmsParser.parse(sbiRealSms);
        for (final badSource in const [
          SmsSenderSource.whatsappEmail,
          SmsSenderSource.tenDigitNumber,
        ]) {
          final res = SmsAuthenticityChecker.evaluate(
            rawSmsText: sbiRealSms,
            parsedDebit: parsed,
            registry: registry,
            senderSource: badSource,
          );
          expect(res.status, SmsAuthenticityStatus.likelySpoofed);
          expect(res.scoreBreakdown.clampedTotal, greaterThanOrEqualTo(70));
        }
      },
    );

    test(
      'Saved SBI suffix 9999 vs SMS X5924 raises ACCOUNT_SUFFIX_MISMATCH',
      () {
        final parsed = SmsParser.parse(sbiRealSms);
        final res = SmsAuthenticityChecker.evaluate(
          rawSmsText: sbiRealSms,
          parsedDebit: parsed,
          registry: registry,
          senderSource: SmsSenderSource.dltHeader,
          savedSuffixes: [
            SavedAccountSuffix(
              id: 'suf_1',
              bankName: 'SBI',
              last4Digits: '9999',
              createdAt: DateTime(2026, 12, 1),
            ),
          ],
        );

        expect(res.accountMismatch, isTrue);
        expect(
          res.scoreBreakdown.factors
              .any((f) => f.id == 'ACCOUNT_SUFFIX_MISMATCH'),
          isTrue,
        );
      },
    );

    test(
      'Dummy UTRs flagged strongly while valid non-YDDD ref is soft warning only',
      () {
        for (final dummy in const ['123456789012', '000000000000', '699912345678']) {
          final sms =
              'Dear UPI user A/C X5924 debited by 10.00 on date 14Dec26 trf to Jai Bhawani medi Refno $dummy If not u? call-1800111109-SBI';
          final res = SmsAuthenticityChecker.evaluate(
            rawSmsText: sms,
            parsedDebit: SmsParser.parse(sms),
            registry: registry,
            senderSource: SmsSenderSource.dltHeader,
          );
          expect(
            res.scoreBreakdown.factors.any(
              (f) =>
                  f.id == 'FABRICATED_UTR_PATTERN' ||
                  f.id == 'INVALID_UTR_DAY_CODE',
            ),
            isTrue,
          );
        }

        // Valid day range (205 <= 366) that differs from YDDD (6348) stays soft only
        const validNonYdddSms =
            'Dear UPI user A/C X5924 debited by 10.00 on date 14Dec26 trf to Jai Bhawani medi Refno 220500624169 If not u? call-1800111109 for other services-18001234-SBI';
        final softRes = SmsAuthenticityChecker.evaluate(
          rawSmsText: validNonYdddSms,
          parsedDebit: SmsParser.parse(validNonYdddSms),
          registry: registry,
          senderSource: SmsSenderSource.dltHeader,
        );
        expect(
          softRes.scoreBreakdown.factors
              .any((f) => f.id == 'UTR_YDDD_SOFT_MISMATCH'),
          isTrue,
        );
        expect(softRes.status, isNot(SmsAuthenticityStatus.likelySpoofed));
      },
    );

    test(
      'Injected shortener link / .apk / OTP wording triggers LIKELY_SPOOFED',
      () {
        const spoofLinkSms =
            'Dear UPI user A/C X5924 debited by 5000.00 on date 14Dec26 trf to KYC DESK Refno 634871318704 Click bit.ly/cancel-upi or share OTP to stop debit -SBI';
        final res = SmsAuthenticityChecker.evaluate(
          rawSmsText: spoofLinkSms,
          parsedDebit: SmsParser.parse(spoofLinkSms),
          registry: registry,
          senderSource: SmsSenderSource.dltHeader,
        );
        expect(
          res.scoreBreakdown.factors.any((f) => f.id == 'INJECTED_LINK_OR_APK'),
          isTrue,
        );
        expect(res.status, SmsAuthenticityStatus.likelySpoofed);
      },
    );

    test(
      'Recycled UTR present in Forum reports triggers RECYCLED_UTR_REPORTED',
      () {
        const recycledSms =
            'Dear UPI user A/C X5924 debited by 4850.00 on date 21Dec26 trf to BESCOM Refno 435612349182 If not u? call-1800111109-SBI';
        final res = SmsAuthenticityChecker.evaluate(
          rawSmsText: recycledSms,
          parsedDebit: SmsParser.parse(recycledSms),
          registry: registry,
          senderSource: SmsSenderSource.dltHeader,
          forumReports: [
            ForumReport(
              id: 'rep_001',
              maskedReporter: 'r***k@okaxis',
              payeeVpa: 'besc0m@okaxis',
              payeeName: 'BESCOM',
              amountInr: 4850,
              category: 'Fake Bill / KYC',
              description: 'Scam',
              utrMasked: '4356****9182',
              utrVerified: true,
              communityStatus: CommunityStatus.evidenceWeightedBlock,
              reportCount: 3,
              upvotes: 14,
              corroborations: 3,
              disputes: 0,
              createdAt: DateTime(2026, 12, 21),
            ),
          ],
        );
        expect(
          res.scoreBreakdown.factors
              .any((f) => f.id == 'RECYCLED_UTR_REPORTED'),
          isTrue,
        );
      },
    );

    test(
      'Unlisted bank (XYZBank) returns BANK_NOT_IN_REGISTRY without guessing or marking fake on helpline alone',
      () {
        const xyzSms =
            'Dear Customer Acct XX1122 debited by INR 750.00 on 14Dec26 trf to TEA STALL Refno 634811223344 If not u? call-18004445555-XYZBank';
        final res = SmsAuthenticityChecker.evaluate(
          rawSmsText: xyzSms,
          parsedDebit: SmsParser.parse(xyzSms),
          registry: registry,
          senderSource: SmsSenderSource.dltHeader,
        );
        expect(res.registryStatus, BankHelplineRegistry.statusNotInRegistry);
        expect(res.matchedBankEntry, isNull);
        expect(res.status, isNot(SmsAuthenticityStatus.likelySpoofed));
        expect(res.disclaimer, contains('XYZBank'));
      },
    );
  });

  group('3-Tab Shell + /recovery Auto-Launch + Case Tracker widget tests', () {
    setUp(() {
      FlutterSecureStorage.setMockInitialValues({});
    });

    testWidgets(
      'Pasting SBI debit SMS into Scan auto-opens /recovery with Spoof Highlight, tap-to-copy chips, and safe Dial 1930',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(1080, 2400);
        tester.view.devicePixelRatio = 2.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await _prewarmAssets(tester);
        final dialer = _RecordingDialer();

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              qrScanGatewayProvider.overrideWithValue(_StubQrScanGateway()),
              recoveryDialerProvider.overrideWithValue(dialer),
              alertServiceProvider.overrideWithValue(
                AlertService(gateway: _StubNotificationGateway()),
              ),
            ],
            child: const UpiShieldApp(),
          ),
        );
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 40)),
        );
        await tester.pumpAndSettle();

        expect(find.text('Recover'), findsNothing);

        final pasteField = find.byKey(const Key('scan_paste_input'));
        await tester.scrollUntilVisible(
          pasteField,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.enterText(pasteField, sbiRealSms);

        final checkBtn = find.byKey(const Key('scan_check_link_button'));
        await tester.ensureVisible(checkBtn);
        await tester.pumpAndSettle();
        await tester.tap(checkBtn);
        await tester.pumpAndSettle();

        // Auto-launched directly onto /recovery
        expect(find.text('Recovery & 1930'), findsOneWidget);
        expect(
          find.byKey(const Key('recovery_authenticity_card')),
          findsOneWidget,
        );
        expect(find.byKey(const Key('recovery_highlight_box')), findsOneWidget);
        expect(find.text('10'), findsWidgets);
        expect(find.text('634871318704'), findsWidgets);
        expect(find.text('Jai Bhawani medi'), findsWidgets);

        final dial1930Btn = find.byKey(const Key('recovery_dial_1930_button'));
        await tester.scrollUntilVisible(
          dial1930Btn,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.ensureVisible(dial1930Btn);
        await tester.pumpAndSettle();
        await tester.tap(dial1930Btn);
        await tester.pumpAndSettle();
        expect(dialer.dialedNumbers, ['1930']);

        // Save to Case Tracker & verify persistence across checklist + Ack numbers
        final saveCaseBtn = find.byKey(const Key('recovery_save_case_button'));
        await tester.ensureVisible(saveCaseBtn);
        await tester.tap(saveCaseBtn);
        await tester.pumpAndSettle();

        expect(find.textContaining('Saved Cases (1)'), findsOneWidget);
        expect(find.byType(CheckboxListTile), findsNWidgets(4));

        await tester.tap(find.text('Dialed 1930 Cybercrime Helpline'));
        await tester.pumpAndSettle();
        expect(find.text('1/4'), findsOneWidget);

        final ackFields = find.widgetWithText(TextField, '1930 Ack No.');
        final srFields = find.widgetWithText(TextField, 'Bank SR No.');
        await tester.enterText(ackFields.first, 'ACK20261214001');
        await tester.enterText(srFields.first, 'SR998877');
        await tester.pumpAndSettle();

        final saveAckBtn = find.widgetWithText(OutlinedButton, 'Save Ref Numbers');
        await tester.ensureVisible(saveAckBtn.first);
        await tester.tap(saveAckBtn.first);
        await tester.pumpAndSettle();

        // Reload full app shell with a fresh ProviderScope to confirm SecureStore persistence.
        await tester.pumpWidget(
          ProviderScope(
            key: UniqueKey(),
            overrides: [
              qrScanGatewayProvider.overrideWithValue(_StubQrScanGateway()),
              recoveryDialerProvider.overrideWithValue(dialer),
              alertServiceProvider.overrideWithValue(
                AlertService(gateway: _StubNotificationGateway()),
              ),
            ],
            child: const UpiShieldApp(),
          ),
        );
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pumpAndSettle();

        final casesChip = find.byKey(const Key('home_tile_cases'));
        await tester.ensureVisible(casesChip);
        await tester.pumpAndSettle();
        await tester.tap(casesChip);
        await tester.pumpAndSettle();

        expect(find.text('1/4'), findsOneWidget);
        expect(find.text('ACK20261214001'), findsOneWidget);
        expect(find.text('SR998877'), findsOneWidget);
      },
    );

    testWidgets(
      'SharedIntakeCoordinator routes OCR debit SMS screenshot directly to /recovery with senderHeaderHint and Back returns to Scan',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(1080, 2400);
        tester.view.devicePixelRatio = 2.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await _prewarmAssets(tester);
        final fakeGateway = _FakeShareGateway();
        const rawOcr =
            'VM-SBIUPI\nDear UPI user A/C X5924 debited by 10.00 on date 14Dec26 trf to Jai Bhawani medi Refno 634871318704 If not u? call-1800111109-SBI';
        final textIntel = TextIntelligenceExtractor.extract(rawOcr);

        final pipeline = _StubImagePipeline(
          (_) async => ImageExtractionResult(
            kind: ImageExtractionKind.ocrTextFound,
            decodeMethodUsed: 'MLKIT_OCR',
            ocrLines: const [
              'VM-SBIUPI',
              'Dear UPI user A/C X5924 debited by 10.00 on date 14Dec26 trf to Jai Bhawani medi Refno 634871318704 If not u? call-1800111109-SBI',
            ],
            extractedTextResult: textIntel,
            receiptFields: ReceiptOcrResult(
              rawText: rawOcr,
              amount: 10,
              utr12: '634871318704',
            ),
            sourceImagePath: '/cache/shared_intake/sbi_shot.png',
            senderHeaderHint: 'VM-SBIUPI',
          ),
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              qrScanGatewayProvider.overrideWithValue(_StubQrScanGateway()),
              shareIntentGatewayProvider.overrideWithValue(fakeGateway),
              sharedImagePipelineProvider.overrideWithValue(pipeline),
              alertServiceProvider.overrideWithValue(
                AlertService(gateway: _StubNotificationGateway()),
              ),
            ],
            child: const UpiShieldApp(),
          ),
        );
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 40)),
        );
        await tester.pumpAndSettle();

        await fakeGateway.emitWarmIntent(
          const IncomingIntentPayload(
            kind: IncomingIntentKind.sendImage,
            imagePath: '/cache/shared_intake/sbi_shot.png',
            callerSource: 'MESSAGES_SHARE',
          ),
        );
        await tester.pump();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pumpAndSettle();

        expect(find.text('Recovery & 1930'), findsOneWidget);
        expect(find.text('OCR HEADER: VM-SBIUPI'), findsOneWidget);
        expect(find.text('634871318704'), findsWidgets);

        await tester.pageBack();
        await tester.pumpAndSettle();
        expect(find.text('What are we checking?'), findsOneWidget);
      },
    );
  });
}
