import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scam_scanner/core/notifications/alert_service.dart';
import 'package:scam_scanner/core/notifications/alert_service_provider.dart';
import 'package:scam_scanner/data/models/risk_verdict.dart';
import 'helpers/fake_fraud_repository.dart';
import 'package:scam_scanner/data/repositories/repository_providers.dart';
import 'package:scam_scanner/features/scan_check/scan_check_controller.dart';
import 'package:scam_scanner/features/scan_check/scan_check_screen.dart';
import 'package:scam_scanner/main.dart';

class _FakeQrScanGateway implements QrScanGateway {
  _FakeQrScanGateway({this.galleryResult});

  String? galleryResult;
  final List<bool> activeStates = [];

  @override
  Widget buildCameraPreview({
    required void Function(String rawValue) onQrDetected,
    required bool isActive,
  }) {
    activeStates.add(isActive);
    return Container(
      key: const Key('fake_camera_preview'),
      alignment: Alignment.center,
      child: Text(isActive ? 'Scanner Active' : 'Scanner Paused'),
    );
  }

  @override
  Future<void> setCameraActive(bool active) async {
    activeStates.add(active);
  }

  @override
  Future<String?> pickAndDecodeGalleryQr() async => galleryResult;

  @override
  Future<String?> decodeImageFile(String path) async => galleryResult;

  @override
  Future<String?> retrieveLostGalleryQr() async => null;

  @override
  void dispose() {}
}

class _FakeNotificationGateway implements NotificationGateway {
  final List<String> shownTitles = [];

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
  }) async {
    if (title != null) {
      shownTitles.add(title);
    }
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
  });

  Future<void> pumpApp(
    WidgetTester tester, {
    required _FakeQrScanGateway scanGateway,
    required _FakeNotificationGateway notificationGateway,
    FakeFraudRepository? mockRepo,
  }) async {
    await tester.runAsync(() async {
      await rootBundle.loadString('assets/mock/scenarios.json');
      await rootBundle.loadString('assets/mock/mule_graph_seed.json');
      await rootBundle.loadString('assets/mock/forum_seed.json');
    });

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          qrScanGatewayProvider.overrideWithValue(scanGateway),
          alertServiceProvider.overrideWithValue(
            AlertService(
              gateway: notificationGateway,
              onTriggerHaptics: (_) async {},
            ),
          ),
          fraudRepositoryProvider.overrideWithValue(
            mockRepo ?? FakeFraudRepository(),
          ),
          appClockProvider.overrideWithValue(
            () => DateTime(2026, 12, 22, 14, 0),
          ),
        ],
        child: const UpiShieldApp(),
      ),
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pumpAndSettle();
  }

  Future<void> scrollIntoViewAndTap(
    WidgetTester tester,
    Finder finder, {
    bool settleAfterTap = true,
    double delta = 200,
  }) async {
    await tester.scrollUntilVisible(
      finder,
      delta,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    if (settleAfterTap) {
      await tester.pumpAndSettle();
    } else {
      await tester.pump();
    }
  }

  testWidgets('MEDIUM risk opens 30s forced countdown modal disabled until 0s', (
    WidgetTester tester,
  ) async {
    final scanGateway = _FakeQrScanGateway();
    final notificationGateway = _FakeNotificationGateway();

    await pumpApp(
      tester,
      scanGateway: scanGateway,
      notificationGateway: notificationGateway,
    );

    await tester.tap(find.byKey(const Key('home_help_button')));
    await tester.pumpAndSettle();
    final chip = find.byKey(const Key('scenario_chip_velocity_spike'));
    await tester.ensureVisible(chip);
    await tester.tap(chip);
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 25)),
    );
    await tester.pumpAndSettle();

    expect(find.text('Verdict'), findsOneWidget);
    expect(find.byKey(const Key('verdict_risk_score')), findsOneWidget);
    expect(find.text('56'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const Key('verdict_tier_badge')),
        matching: find.text('Caution'),
      ),
      findsOneWidget,
    );
    expect(notificationGateway.shownTitles, hasLength(1));

    // Camera hardware stays dormant when running a check from Home.
    expect(scanGateway.activeStates, isNot(contains(true)));

    await scrollIntoViewAndTap(
      tester,
      find.byKey(const Key('verdict_medium_pause_button')),
      settleAfterTap: false,
    );

    expect(
      find.textContaining('Hang up if anyone is instructing you on a phone call'),
      findsOneWidget,
    );
    expect(find.text('00:30'), findsOneWidget);

    ElevatedButton proceedButton() => tester.widget<ElevatedButton>(
          find.byKey(const Key('countdown_proceed_button')),
        );
    expect(proceedButton().onPressed, isNull);

    await tester.pump(const Duration(seconds: 15));
    expect(find.text('00:15'), findsOneWidget);
    expect(proceedButton().onPressed, isNull);

    await tester.pump(const Duration(seconds: 14));
    expect(find.text('00:01'), findsOneWidget);
    expect(proceedButton().onPressed, isNull);

    await tester.pump(const Duration(seconds: 1));
    expect(find.text('00:00'), findsOneWidget);
    expect(proceedButton().onPressed, isNotNull);

    await tester.tap(find.byKey(const Key('countdown_proceed_button')));
    await tester.pumpAndSettle();
    expect(find.text('Wait before sending'), findsNothing);
  });

  testWidgets('HIGH risk renders mule graph, cooling hold, and submits feedback', (
    WidgetTester tester,
  ) async {
    final scanGateway = _FakeQrScanGateway();
    final notificationGateway = _FakeNotificationGateway();
    final mockRepo = FakeFraudRepository();

    await pumpApp(
      tester,
      scanGateway: scanGateway,
      notificationGateway: notificationGateway,
      mockRepo: mockRepo,
    );

    await tester.tap(find.byKey(const Key('home_help_button')));
    await tester.pumpAndSettle();
    final chip = find.byKey(const Key('scenario_chip_lookalike_bescom'));
    await tester.ensureVisible(chip);
    await tester.tap(chip);
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 25)),
    );
    await tester.pumpAndSettle();

    expect(find.text('88'), findsOneWidget);
    expect(find.text('High Scam Risk'), findsOneWidget);
    expect(find.text('BESCOM Electric'), findsOneWidget);
    expect(
      tester
          .widget<Text>(find.byKey(const Key('verdict_verified_legal_name')))
          .data,
      'Unregistered Personal Account',
    );

    await tester.scrollUntilVisible(
      find.text('Mule Hop Trail'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Mule Hop Trail'), findsOneWidget);
    expect(notificationGateway.shownTitles, hasLength(1));

    // Sticky 2-button footer holds Mark Safe + Confirm Fraud (Proceed anyway is inside `...` menu)
    expect(find.byKey(const Key('verdict_mark_safe_button')), findsOneWidget);
    expect(
      find.byKey(const Key('verdict_confirm_fraud_button')),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('verdict_report_forum_button')),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('verdict_generate_dossier_button')),
      findsOneWidget,
    );

    await scrollIntoViewAndTap(
      tester,
      find.byKey(const Key('verdict_confirm_fraud_button')),
      settleAfterTap: false,
    );
    await tester.pump(const Duration(milliseconds: 20));
    expect(find.text('Confirmed fraud.'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 1900));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 150)),
    );
    await tester.pumpAndSettle();

    expect(mockRepo.feedbackHistory, hasLength(1));
    expect(
      mockRepo.feedbackHistory.single['decision'],
      FeedbackDecision.confirmFraud.wireValue,
    );
    // Confirm Fraud redirects directly to Forum Report Composer pre-filled for review.
    expect(find.text('New Scam Report (PII-Masked)'), findsOneWidget);
    expect(find.text('besc0m@okaxis'), findsWidgets);
  });

  testWidgets('Stop Switch ON triggers immediate local block notice without network', (
    WidgetTester tester,
  ) async {
    final scanGateway = _FakeQrScanGateway();
    final notificationGateway = _FakeNotificationGateway();

    await pumpApp(
      tester,
      scanGateway: scanGateway,
      notificationGateway: notificationGateway,
    );

    // Open Help & Demo sheet and turn ON UPI Stop Switch.
    await tester.tap(find.byKey(const Key('home_help_button')));
    await tester.pumpAndSettle();
    final stopChip = find.byKey(const Key('toggle_stop_switch'));
    await tester.ensureVisible(stopChip);
    await tester.tap(stopChip);
    await tester.pumpAndSettle();

    // Even Normal ₹40 Chai must immediately block locally when Stop Switch is ON.
    final chaiChip = find.byKey(const Key('scenario_chip_normal_chai'));
    await tester.ensureVisible(chaiChip);
    await tester.tap(chaiChip);
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 25)),
    );
    await tester.pumpAndSettle();

    expect(
      find.byKey(const Key('verdict_stop_switch_banner')),
      findsOneWidget,
    );
    expect(
      find.text('UPI Stop Switch Active — Local Channel Disabled'),
      findsOneWidget,
    );
    expect(find.text('100'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.textContaining('Disable the Stop Switch in Demo Context'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(
      find.textContaining('Disable the Stop Switch in Demo Context'),
      findsOneWidget,
    );
  });

  testWidgets('Paste validation and Gallery QR decode flow cleanly to Verdict', (
    WidgetTester tester,
  ) async {
    final scanGateway = _FakeQrScanGateway(
      galleryResult:
          'upi://pay?pa=dmart.retail@icici&pn=DMart&am=650&mc=5411&sign=OK',
    );
    final notificationGateway = _FakeNotificationGateway();

    await pumpApp(
      tester,
      scanGateway: scanGateway,
      notificationGateway: notificationGateway,
    );

    // Invalid pasted link shows inline error and stays on Scan tab.
    await tester.enterText(
      find.byKey(const Key('scan_paste_input')),
      'garbage-text',
    );
    await scrollIntoViewAndTap(
      tester,
      find.byKey(const Key('scan_check_link_button')),
    );
    expect(
      find.text('Unrecognized UPI link, VPA, or 10-digit mobile number.'),
      findsOneWidget,
    );

    // Pick QR from Gallery routes to Verified Merchant LOW verdict (no noisy alert).
    await scrollIntoViewAndTap(
      tester,
      find.byKey(const Key('home_tile_check_image')),
      settleAfterTap: false,
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 25)),
    );
    await tester.pumpAndSettle();
    expect(find.text('Verdict'), findsOneWidget);
    expect(find.text('Low Risk'), findsOneWidget);
    expect(notificationGateway.shownTitles, isEmpty);
  });
}
