import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scam_scanner/core/notifications/alert_service.dart';
import 'package:scam_scanner/core/notifications/alert_service_provider.dart';
import 'package:scam_scanner/core/share/shared_intake_coordinator.dart';
import 'package:scam_scanner/core/theme/app_theme.dart';
import 'package:scam_scanner/core/widgets/action_confirmation_overlay.dart';
import 'package:scam_scanner/data/models/models.dart';
import 'helpers/fake_fraud_repository.dart';
import 'package:scam_scanner/data/repositories/repository_providers.dart';
import 'package:scam_scanner/features/scan_check/scan_check_screen.dart';
import 'package:scam_scanner/features/verdict/verdict_screen.dart';
import 'package:scam_scanner/main.dart';

class _EditorialFakeQrGateway
    implements QrScanGateway, QrScannerLifecycleAdapter {
  _EditorialFakeQrGateway()
      : _snapshot = ValueNotifier<QrCameraSnapshot>(
          const QrCameraSnapshot(
            status: QrCameraStatus.stopped,
            torchAvailable: true,
          ),
        );

  final ValueNotifier<QrCameraSnapshot> _snapshot;
  int startCount = 0;
  int stopCount = 0;

  @override
  ValueListenable<QrCameraSnapshot> get cameraSnapshot => _snapshot;

  @override
  Widget buildCameraPreview({
    required void Function(String rawValue) onQrDetected,
    required bool isActive,
  }) {
    return Container(
      key: const Key('fake_editorial_camera'),
      alignment: Alignment.center,
      child: Text(isActive ? 'Live Sensor' : 'Sensor Off'),
    );
  }

  @override
  Future<void> setCameraActive(bool active) async {
    if (!active) {
      await stopCamera();
      return;
    }
    if (_snapshot.value.status == QrCameraStatus.running) {
      return;
    }
    startCount += 1;
    _snapshot.value = const QrCameraSnapshot(
      status: QrCameraStatus.running,
      torchAvailable: true,
    );
  }

  @override
  Future<void> stopCamera() async {
    if (_snapshot.value.status == QrCameraStatus.stopped) {
      return;
    }
    stopCount += 1;
    _snapshot.value = const QrCameraSnapshot(
      status: QrCameraStatus.stopped,
      torchAvailable: true,
    );
  }

  @override
  Future<void> toggleTorch() async {}

  @override
  Future<String?> pickAndDecodeGalleryQr() async => null;

  @override
  Future<String?> decodeImageFile(String path) async => null;

  @override
  Future<String?> retrieveLostGalleryQr() async => null;

  @override
  void dispose() {
    _snapshot.dispose();
  }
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

class _DelayedAnalyzeRepository extends FakeFraudRepository {
  _DelayedAnalyzeRepository(this.pendingVerdict);

  final Completer<RiskVerdict> pendingVerdict;

  @override
  Future<RiskVerdict> analyzeTransaction(AnalyzeRequest request) {
    return pendingVerdict.future;
  }
}

class _SingleShareGateway implements ShareIntentGateway {
  _SingleShareGateway(this.initialPayload);

  final IncomingIntentPayload? initialPayload;

  @override
  Future<void> clearSharedFile(String path) async {}

  @override
  Future<IncomingIntentPayload?> consumeInitialShare() async => initialPayload;

  @override
  void dispose() {}

  @override
  void setNewIntentHandler(
    Future<void> Function(IncomingIntentPayload payload) handler,
  ) {}
}

Future<void> _prewarmAssets(WidgetTester tester) async {
  await tester.runAsync(() async {
    await rootBundle.loadString('assets/mock/scenarios.json');
    await rootBundle.loadString('assets/mock/forum_seed.json');
    await rootBundle.loadString('assets/mock/mule_graph_seed.json');
  });
}

void main() {
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
  });

  group('Prompt 2 Scam Scanner editorial UI tests', () {
    testWidgets(
      '/scanner camera closes to Tap to resume after 10s idle timer and wakes cleanly',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(1080, 2400);
        tester.view.devicePixelRatio = 2.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await _prewarmAssets(tester);
        final fakeGateway = _EditorialFakeQrGateway();

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              qrScanGatewayProvider.overrideWithValue(fakeGateway),
              fraudRepositoryProvider.overrideWithValue(FakeFraudRepository()),
              alertServiceProvider.overrideWithValue(
                AlertService(gateway: _StubNotificationGateway()),
              ),
            ],
            child: const UpiShieldApp(),
          ),
        );
        await tester.pumpAndSettle();

        // Home opens serene without activating camera hardware
        expect(fakeGateway.startCount, 0);
        await tester.tap(find.byKey(const Key('home_tile_scan_qr')));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('scanner_live_surface')), findsOneWidget);
        expect(fakeGateway.startCount, greaterThanOrEqualTo(1));

        // 5+ seconds elapsed -> quiet countdown pill appears
        await tester.pump(const Duration(seconds: 6));
        expect(find.byKey(const Key('scanner_autosleep_pill')), findsOneWidget);
        expect(find.textContaining('Auto-sleep in'), findsOneWidget);

        // Remaining idle seconds elapsed -> frosted paused state & sensor stops
        await tester.pump(const Duration(seconds: 5));
        await tester.pump(const Duration(milliseconds: 220));

        expect(fakeGateway.stopCount, greaterThanOrEqualTo(1));
        expect(find.byKey(const Key('scanner_paused_card')), findsOneWidget);
        expect(find.byKey(const Key('scanner_asleep_pill')), findsOneWidget);
        expect(find.text('Camera paused after 10s'), findsOneWidget);
        expect(find.text('Tap to resume'), findsOneWidget);

        // Tap to wake camera cleanly
        final previousStarts = fakeGateway.startCount;
        await tester.tap(find.byKey(const Key('scanner_resume_button')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        expect(fakeGateway.startCount, greaterThan(previousStarts));
        expect(find.byKey(const Key('scanner_live_surface')), findsOneWidget);
      },
    );

    testWidgets(
      'Check copied text reads Clipboard ONLY on explicit tap (never silently on launch)',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(1080, 2400);
        tester.view.devicePixelRatio = 2.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        int clipboardReads = 0;
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method == 'Clipboard.getData') {
            clipboardReads += 1;
            return <String, dynamic>{
              'text': 'upi://pay?pa=besc0m@okaxis&pn=BESCOM&am=4850',
            };
          }
          return null;
        });
        addTearDown(() {
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
              .setMockMethodCallHandler(SystemChannels.platform, null);
        });

        await _prewarmAssets(tester);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              qrScanGatewayProvider.overrideWithValue(_EditorialFakeQrGateway()),
              fraudRepositoryProvider.overrideWithValue(FakeFraudRepository()),
              alertServiceProvider.overrideWithValue(
                AlertService(gateway: _StubNotificationGateway()),
              ),
            ],
            child: const UpiShieldApp(),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 60));

        // Zero clipboard accesses occurred on mount
        expect(clipboardReads, 0);
        expect(find.byKey(const Key('scan_check_copied_button')), findsOneWidget);

        await tester.ensureVisible(
          find.byKey(const Key('scan_check_copied_button')),
        );
        await tester.pump(const Duration(milliseconds: 50));
        await tester.tap(find.byKey(const Key('scan_check_copied_button')));
        await tester.pump();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pumpAndSettle();

        expect(clipboardReads, 1);
        // Auto-analyzed pasted lookalike link into Verdict
        expect(find.text('Verdict'), findsOneWidget);
        expect(find.byKey(const Key('verdict_risk_score')), findsOneWidget);
      },
    );

    testWidgets(
      'Verdict Peeking Stack (Slip/Math/Raw), Proofreader X-Ray, Fake vs Real hold, Bank-Note Tape, and Vernacular Poster',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(1080, 2400);
        tester.view.devicePixelRatio = 2.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final request = AnalyzeRequest(
          txId: 'TXN_BESCOM_01',
          rawUri:
              'upi://pay?pa=besc0m@okaxis&pn=BESCOM%20Electricity&am=4850&mc=4900',
          payeeVpa: 'besc0m@okaxis',
          untrustedPn: 'BESCOM Electricity',
          amountInr: 4850,
          mcc: '4900',
          txnType: 'PAY',
          callerSource: 'QR_CAMERA',
          timestamp: DateTime(2026, 12, 23, 14, 0),
        );
        final repo = FakeFraudRepository();
        final verdict =
            (await tester.runAsync(() => repo.analyzeTransaction(request)))!;

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              fraudRepositoryProvider.overrideWithValue(repo),
              alertServiceProvider.overrideWithValue(
                AlertService(gateway: _StubNotificationGateway()),
              ),
            ],
            child: MaterialApp(
              theme: AppTheme.light(),
              home: VerdictScreen(
                args: VerdictRouteArgs(request: request, verdict: verdict),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Overlapping Result Sheet Verdict + Fake vs Real hold flip + 2x2 grid
        expect(find.byKey(const Key('verdict_risk_score')), findsOneWidget);
        expect(find.byKey(const Key('verdict_tier_badge')), findsOneWidget);
        expect(find.text('Payee Match'), findsOneWidget);
        expect(find.text('Payment Type'), findsOneWidget);
        expect(find.text('Caller Context'), findsOneWidget);
        expect(find.text('Community'), findsOneWidget);
        expect(find.text('BESCOM Electricity'), findsOneWidget);

        final holdBtn = find.byKey(const Key('verdict_fake_vs_real_hold'));
        await tester.ensureVisible(holdBtn);
        await tester.pumpAndSettle();
        final gesture = await tester.startGesture(tester.getCenter(holdBtn));
        await tester.pump(const Duration(milliseconds: 120));
        expect(find.text('Showing QR claim'), findsOneWidget);
        await gesture.up();
        await tester.pumpAndSettle();
        expect(find.text('QR claimed'), findsOneWidget);

        // Expand "Score math" ledger & open "Raw JSON" via `...` menu
        final mathCard = find.byKey(const Key('verdict_score_breakdown_card'));
        await tester.scrollUntilVisible(
          mathCard,
          150,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(mathCard);
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('verdict_equation_strip')), findsOneWidget);

        await tester.tap(find.byKey(const Key('verdict_more_menu_button')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Raw JSON'));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('verdict_raw_panel')), findsOneWidget);
        await tester.tap(find.text('Close'));
        await tester.pumpAndSettle();

        // Inline Lookalike Diff + Mule Hop Trail
        expect(find.byKey(const Key('verdict_proofreader_xray')), findsOneWidget);
        expect(
          find.text('Closest real brand spelling: bescom'),
          findsOneWidget,
        );
        expect(find.byKey(const Key('verdict_mule_tape_card')), findsOneWidget);
        expect(find.byKey(const Key('verdict_mule_tape_scroll')), findsOneWidget);

        // High-Risk Hold Callout
        expect(find.byKey(const Key('verdict_vault_envelope')), findsOneWidget);
        expect(find.text('1930 Kit'), findsOneWidget);

        // Pocket Vernacular Poster (अA button) switches across Indian languages & closes cleanly
        await tester.tap(find.byKey(const Key('verdict_vernacular_button')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('vernacular_poster_overlay')), findsOneWidget);
        expect(find.text('सतर्क रहें'), findsOneWidget);

        await tester.tap(find.byKey(const Key('lang_chip_mr')));
        await tester.pumpAndSettle();
        expect(find.text('सावधान राहा'), findsOneWidget);

        await tester.tap(find.byKey(const Key('lang_chip_ta')));
        await tester.pumpAndSettle();
        expect(find.text('எச்சரிக்கை'), findsOneWidget);

        await tester.tap(find.byKey(const Key('lang_chip_te')));
        await tester.pumpAndSettle();
        expect(find.text('జాగ్రత్త'), findsOneWidget);

        await tester.tap(find.byKey(const Key('lang_chip_bn')));
        await tester.pumpAndSettle();
        expect(find.text('সতর্ক থাকুন'), findsOneWidget);

        await tester.tap(find.byKey(const Key('vernacular_poster_close')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('vernacular_poster_overlay')), findsNothing);
      },
    );

    testWidgets(
      'Perforated Yellow 30s Tear Ticket locks Proceed until 0s, toggles checklist, and opens CLEAR stamp at 0s',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(1080, 2400);
        tester.view.devicePixelRatio = 2.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final request = AnalyzeRequest(
          txId: 'TXN_MED_TICKET',
          rawUri: 'upi://pay?pa=newmerchant@ybl&pn=Quick%20Deals&am=1200',
          payeeVpa: 'newmerchant@ybl',
          untrustedPn: 'Quick Deals',
          amountInr: 1200,
          txnType: 'PAY',
          callerSource: 'PASTE_LINK',
          context: const AnalyzeContext(
            isActiveCall: true,
            isNewDevice: true,
          ),
          timestamp: DateTime(2026, 12, 23, 14, 0),
        );
        final repo = FakeFraudRepository();
        final verdict =
            (await tester.runAsync(() => repo.analyzeTransaction(request)))!;
        expect(verdict.riskTier, RiskTier.medium);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              fraudRepositoryProvider.overrideWithValue(repo),
              confirmationOverlayDurationProvider.overrideWithValue(
                const Duration(milliseconds: 120),
              ),
              alertServiceProvider.overrideWithValue(
                AlertService(gateway: _StubNotificationGateway()),
              ),
            ],
            child: MaterialApp(
              theme: AppTheme.light(),
              home: VerdictScreen(
                args: VerdictRouteArgs(request: request, verdict: verdict),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Open Medium risk Tear Ticket modal
        final openBtn = find.byKey(const Key('verdict_medium_pause_button'));
        await tester.ensureVisible(openBtn);
        await tester.tap(openBtn);
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('verdict_tear_ticket_modal')), findsOneWidget);
        expect(find.byKey(const Key('countdown_timer_label')), findsOneWidget);
        expect(find.text('00:30'), findsOneWidget);

        // Toggle all 3 safety checklist checkboxes
        await tester.tap(find.byKey(const Key('tear_ticket_check_0')));
        await tester.tap(find.byKey(const Key('tear_ticket_check_1')));
        await tester.tap(find.byKey(const Key('tear_ticket_check_2')));
        await tester.pump();

        // Proceed button stays disabled before 30s finish
        final proceedFinder = find.byKey(const Key('countdown_proceed_button'));
        final ElevatedButton lockedBtn = tester.widget(proceedFinder);
        expect(lockedBtn.onPressed, isNull);

        // Advance 30s -> unlocks cleanly -> tap triggers CLEAR veil
        await tester.pump(const Duration(seconds: 30));
        await tester.pump();

        expect(find.text('00:00'), findsOneWidget);
        final ElevatedButton unlockedBtn = tester.widget(proceedFinder);
        expect(unlockedBtn.onPressed, isNotNull);

        await tester.tap(proceedFinder);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 20));
        expect(
          find.byKey(const Key('confirmation_overlay_proceedSafe')),
          findsOneWidget,
        );
        expect(find.text('CLEAR'), findsOneWidget);
        await tester.pumpAndSettle();
      },
    );

    testWidgets(
      '/incoming-check half-height Scanner Tray renders checklist cleanly without pumpAndSettle hang',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(1080, 2400);
        tester.view.devicePixelRatio = 2.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final verdictCompleter = Completer<RiskVerdict>();
        final delayedRepo = _DelayedAnalyzeRepository(verdictCompleter);
        final shareGateway = _SingleShareGateway(
          const IncomingIntentPayload(
            kind: IncomingIntentKind.sendText,
            rawText: 'upi://pay?pa=chai@okaxis&pn=Chai&am=40',
          ),
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              qrScanGatewayProvider.overrideWithValue(_EditorialFakeQrGateway()),
              fraudRepositoryProvider.overrideWithValue(delayedRepo),
              shareIntentGatewayProvider.overrideWithValue(shareGateway),
              alertServiceProvider.overrideWithValue(
                AlertService(gateway: _StubNotificationGateway()),
              ),
            ],
            child: const UpiShieldApp(),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        expect(find.byKey(const Key('incoming_scanner_tray')), findsOneWidget);
        expect(find.byKey(const Key('live_checklist_sheet')), findsOneWidget);
        expect(find.text('Inspecting shared item…'), findsOneWidget);
        expect(find.byKey(const Key('incoming_analyzing_card')), findsOneWidget);
        expect(find.text('Reading item'), findsOneWidget);
        expect(find.text('Extracting IDs & links'), findsOneWidget);
        expect(
          find.text('Checking lookalikes & helplines'),
          findsOneWidget,
        );
        expect(find.text('Scoring risk'), findsOneWidget);

        // Complete pending analyze cleanly -> settles onto Verdict
        final resolved = await tester.runAsync(
          () => FakeFraudRepository().analyzeTransaction(
            AnalyzeRequest(
              txId: 'TXN_INCOMING_CHAI',
              rawUri: 'upi://pay?pa=chai@okaxis&pn=Chai&am=40',
              payeeVpa: 'chai@okaxis',
              untrustedPn: 'Chai',
              amountInr: 40,
              txnType: 'PAY',
              timestamp: DateTime(2026, 12, 23, 14, 0),
            ),
          ),
        );
        verdictCompleter.complete(resolved);
        await tester.pumpAndSettle();

        expect(find.text('Verdict'), findsOneWidget);
        expect(find.byKey(const Key('verdict_risk_score')), findsOneWidget);
      },
    );
  });
}
