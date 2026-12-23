import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scam_scanner/core/notifications/alert_service.dart';
import 'package:scam_scanner/core/notifications/alert_service_provider.dart';
import 'package:scam_scanner/core/parsers/sms_parser.dart';
import 'package:scam_scanner/core/parsers/text_intelligence_extractor.dart';
import 'package:scam_scanner/core/widgets/action_confirmation_overlay.dart';
import 'package:scam_scanner/data/models/risk_verdict.dart';
import 'helpers/fake_fraud_repository.dart';
import 'package:scam_scanner/data/repositories/repository_providers.dart';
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
  Future<bool?> areAndroidNotificationsEnabled() async => false;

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

Future<void> _prewarmAssets(WidgetTester tester) async {
  await tester.runAsync(() async {
    await rootBundle.loadString('assets/mock/scenarios.json');
    await rootBundle.loadString('assets/mock/mule_graph_seed.json');
    await rootBundle.loadString('assets/mock/forum_seed.json');
  });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
  });

  group('Real SBI & Canara Bank SMS parser unit tests', () {
    test('parses exact SBI UPI debit SMS without mistaking helplines as phones or UTRs', () {
      const sbiSms =
          'Dear UPI user A/C X5924 debited by 10.00 on date 21Dec26 trf to Jai Bhawani medi Refno 220500624169 If not u? call-1800111109 for other services-18001234-SBI';

      final intel = TextIntelligenceExtractor.extract(sbiSms);
      final parsed = SmsParser.parse(sbiSms);

      expect(intel.classification, ExtractedMessageType.debitSms);
      expect(parsed.isValidDebit, isTrue);
      expect(parsed.amountInr, 10.00);
      expect(parsed.payeeName, 'Jai Bhawani medi');
      expect(parsed.utr12, '220500624169');
      expect(parsed.dateRaw, '21Dec26');
      expect(parsed.maskedAccount, 'X5924');
      expect(parsed.bankName, 'SBI');
      expect(parsed.payeeVpa, isNull);
      expect(parsed.vpaMissing, isTrue);
      expect(
        intel.allCandidates.any(
          (c) =>
              c.rawMatch.contains('1800111109') ||
              c.rawMatch.contains('18001234'),
        ),
        isFalse,
      );
    });

    test('parses exact Canara Bank Dr. INR SMS accurately and skips Bal & BLOCKUPI number', () {
      const canaraSms =
          'Dear Customer, Acct XXX785 Dr. INR 138.00 on 21/10/26 to KRISHNA QUAL; UPI: 629416017442; Bal INR 4.20.Not you?SMS BLOCKUPI to 9901771222-CanaraBank';

      final intel = TextIntelligenceExtractor.extract(canaraSms);
      final parsed = SmsParser.parse(canaraSms);

      expect(intel.classification, ExtractedMessageType.debitSms);
      expect(parsed.isValidDebit, isTrue);
      expect(parsed.amountInr, 138.00);
      expect(parsed.balanceInr, 4.20);
      expect(parsed.payeeName, 'KRISHNA QUAL');
      expect(parsed.utr12, '629416017442');
      expect(parsed.dateRaw, '21/10/26');
      expect(parsed.maskedAccount, 'XXX785');
      expect(parsed.bankName, 'CanaraBank');
      expect(parsed.payeeVpa, isNull);
      expect(parsed.vpaMissing, isTrue);
      expect(
        intel.allCandidates.any((c) => c.rawMatch.contains('9901771222')),
        isFalse,
      );
    });

    test('regression: still rejects pre-debit, credit, and OTP SMS messages', () {
      final preDebit = SmsParser.parse(
        'Rs. 1999 will be debited from A/c X5924 on 25-12-26 for scheduled AutoPay.',
      );
      final credit = SmsParser.parse(
        'Rs. 500.00 credited to A/c XXX785 via UPI ref 123456789012.',
      );
      final otp = SmsParser.parse(
        'Your verification code OTP is 448812. Never share with anyone.',
      );

      expect(preDebit.isValidDebit, isFalse);
      expect(credit.isValidDebit, isFalse);
      expect(otp.isValidDebit, isFalse);
    });
  });

  group('Post-Debit Editable Review + Overlays + Settings Redesign widget tests', () {
    testWidgets(
      'Post-Debit populates and updates controllers accurately between SBI and Canara SMS samples',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(1080, 2400);
        tester.view.devicePixelRatio = 2.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await _prewarmAssets(tester);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              qrScanGatewayProvider.overrideWithValue(_StubQrScanGateway()),
              alertServiceProvider.overrideWithValue(
                AlertService(gateway: _StubNotificationGateway()),
              ),
            ],
            child: const UpiShieldApp(),
          ),
        );
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('home_tile_check_sms')));
        await tester.pumpAndSettle();

        final smsInput = find.byKey(const Key('post_debit_sms_input'));
        final parseBtn = find.byKey(const Key('post_debit_parse_button'));

        // Sample A (SBI)
        await tester.enterText(
          smsInput,
          'Dear UPI user A/C X5924 debited by 10.00 on date 21Dec26 trf to Jai Bhawani medi Refno 220500624169 If not u? call-1800111109 for other services-18001234-SBI',
        );
        await tester.tap(parseBtn);
        await tester.pumpAndSettle();

        expect(find.text('10'), findsWidgets);
        expect(find.text('220500624169'), findsWidgets);
        expect(find.text('Jai Bhawani medi'), findsWidgets);
        expect(find.text('VPA not in SMS — name extracted'), findsOneWidget);
        expect(find.text('Bank: SBI'), findsOneWidget);
        expect(find.text('Acct: X5924'), findsOneWidget);
        expect(find.text('Date: 21Dec26'), findsOneWidget);

        // Switch immediately to Sample B (Canara Bank) -> must replace stale text cleanly
        await tester.enterText(
          smsInput,
          'Dear Customer, Acct XXX785 Dr. INR 138.00 on 21/10/26 to KRISHNA QUAL; UPI: 629416017442; Bal INR 4.20.Not you?SMS BLOCKUPI to 9901771222-CanaraBank',
        );
        await tester.tap(parseBtn);
        await tester.pumpAndSettle();

        expect(find.text('138'), findsWidgets);
        expect(find.text('629416017442'), findsWidgets);
        expect(find.text('KRISHNA QUAL'), findsWidgets);
        expect(find.text('Jai Bhawani medi'), findsNothing);
        expect(find.text('Bank: CanaraBank'), findsOneWidget);
        expect(find.text('Bal: INR 4.20'), findsOneWidget);
      },
    );

    testWidgets(
      'Verdict Proceed, Mark Safe, and Confirm Fraud render distinct confirmation overlays and route properly',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(1080, 2400);
        tester.view.devicePixelRatio = 2.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await _prewarmAssets(tester);
        final mockRepo = FakeFraudRepository();

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              qrScanGatewayProvider.overrideWithValue(_StubQrScanGateway()),
              fraudRepositoryProvider.overrideWithValue(mockRepo),
              confirmationOverlayDurationProvider.overrideWithValue(
                const Duration(milliseconds: 220),
              ),
              alertServiceProvider.overrideWithValue(
                AlertService(gateway: _StubNotificationGateway()),
              ),
            ],
            child: const UpiShieldApp(),
          ),
        );
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)),
        );
        await tester.pumpAndSettle();

        // 1. LOW risk Proceed -> Emerald tick overlay -> Home
        await tester.tap(find.byKey(const Key('home_help_button')));
        await tester.pumpAndSettle();
        final chaiChip1 = find.byKey(const Key('scenario_chip_normal_chai'));
        await tester.ensureVisible(chaiChip1);
        await tester.tap(chaiChip1);
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 25)),
        );
        await tester.pumpAndSettle();

        final lowProceed = find.byKey(const Key('verdict_low_proceed_button'));
        await tester.scrollUntilVisible(
          lowProceed,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(lowProceed);
        await tester.pump();
        expect(
          find.byKey(const Key('confirmation_overlay_proceedSafe')),
          findsOneWidget,
        );
        expect(find.text('CLEAR'), findsOneWidget);
        expect(find.text('Proceeding.'), findsOneWidget);
        await tester.pumpAndSettle();
        expect(find.text('What are we checking?'), findsOneWidget);

        // 2. Mark Safe -> VERIFIED SAFE overlay -> Home
        await tester.tap(find.byKey(const Key('home_help_button')));
        await tester.pumpAndSettle();
        final chaiChip2 = find.byKey(const Key('scenario_chip_normal_chai'));
        await tester.ensureVisible(chaiChip2);
        await tester.pumpAndSettle();
        await tester.tap(chaiChip2);
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 25)),
        );
        await tester.pumpAndSettle();

        final markSafeBtn = find.byKey(const Key('verdict_mark_safe_button'));
        await tester.ensureVisible(markSafeBtn);
        await tester.tap(markSafeBtn);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 20));
        expect(
          find.byKey(const Key('confirmation_overlay_markSafe')),
          findsOneWidget,
        );
        expect(find.text('VERIFIED SAFE'), findsOneWidget);
        expect(find.text('Marked safe.'), findsOneWidget);
        await tester.pumpAndSettle();
        expect(find.text('What are we checking?'), findsOneWidget);

        // 3. HIGH risk Confirm Fraud -> FLAGGED FRAUD overlay -> Forum Report Composer
        await tester.tap(find.byKey(const Key('home_help_button')));
        await tester.pumpAndSettle();
        final bescomChip = find.byKey(
          const Key('scenario_chip_lookalike_bescom'),
        );
        await tester.ensureVisible(bescomChip);
        await tester.tap(bescomChip);
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 25)),
        );
        await tester.pumpAndSettle();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 25)),
        );
        await tester.pumpAndSettle();

        final confirmFraudBtn = find.byKey(
          const Key('verdict_confirm_fraud_button'),
        );
        await tester.scrollUntilVisible(
          confirmFraudBtn,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.ensureVisible(confirmFraudBtn);
        await tester.pumpAndSettle();
        await tester.tap(confirmFraudBtn);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 20));
        expect(
          find.byKey(const Key('confirmation_overlay_confirmFraud')),
          findsOneWidget,
        );
        expect(find.text('FLAGGED FRAUD'), findsOneWidget);
        expect(find.text('Confirmed fraud.'), findsOneWidget);
        await tester.pump(const Duration(milliseconds: 1900));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pump();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 150)),
        );
        await tester.pumpAndSettle();

        // Composer auto-opens on Forum with extracted suspect VPA & summary
        expect(find.text('New Scam Report (PII-Masked)'), findsOneWidget);
        expect(find.text('besc0m@okaxis'), findsWidgets);
        expect(
          mockRepo.feedbackHistory.last['decision'],
          FeedbackDecision.confirmFraud.wireValue,
        );
      },
    );

    testWidgets(
      'Main Settings renders clean grouped sections, local demo profile sign-in, and sub-route navigation',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(1080, 2400);
        tester.view.devicePixelRatio = 2.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await _prewarmAssets(tester);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              qrScanGatewayProvider.overrideWithValue(_StubQrScanGateway()),
            ],
            child: const UpiShieldApp(),
          ),
        );
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('dock_tab_settings')));
        await tester.pumpAndSettle();

        expect(find.text('Data & Protection'), findsOneWidget);
        expect(find.text('Preferences'), findsOneWidget);
        expect(find.text('Safety Disclosures'), findsOneWidget);
        expect(find.text('Continue with Google'), findsNothing);

        // Quick demo sign-in binds profile cleanly without Google Sign-In.
        await tester.tap(find.byKey(const Key('settings_row_account')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('account_quick_demo_button')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Ananya Kulkarni'));
        await tester.pumpAndSettle();

        expect(find.text('Ananya Kulkarni'), findsOneWidget);
        expect(find.textContaining('98******20'), findsOneWidget);
        await tester.pageBack();
        await tester.pumpAndSettle();
        expect(find.text('Ananya Kulkarni'), findsOneWidget);
        expect(find.byKey(const Key('settings_row_api')), findsNothing);

        // Push /settings/limitations
        await tester.scrollUntilVisible(
          find.byKey(const Key('settings_row_limitations')),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(find.byKey(const Key('settings_row_limitations')));
        await tester.pumpAndSettle();
        expect(find.textContaining('NPCI/UPI/OC-234/2026-27'), findsOneWidget);
      },
    );
  });
}
