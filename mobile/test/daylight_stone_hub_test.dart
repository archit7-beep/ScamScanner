import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scam_scanner/core/auth/account_provider.dart';
import 'package:scam_scanner/core/notifications/alert_service.dart';
import 'package:scam_scanner/core/notifications/alert_service_provider.dart';
import 'package:scam_scanner/core/recovery/recovery_models.dart';
import 'package:scam_scanner/core/recovery/recovery_providers.dart';
import 'package:scam_scanner/core/widgets/floating_pill_dock.dart';
import 'package:scam_scanner/core/widgets/live_checklist_sheet.dart';
import 'package:scam_scanner/data/repositories/repository_providers.dart';
import 'package:scam_scanner/features/scan_check/scan_check_screen.dart';
import 'package:scam_scanner/main.dart';

import 'helpers/fake_fraud_repository.dart';

class _QuietHubQrGateway implements QrScanGateway, QrScannerLifecycleAdapter {
  _QuietHubQrGateway()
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
  }) =>
      const Center(key: Key('daylight_stub_camera'), child: Text('Live'));

  @override
  Future<void> setCameraActive(bool active) async {
    if (!active) {
      await stopCamera();
      return;
    }
    if (_snapshot.value.status == QrCameraStatus.running) return;
    startCount += 1;
    _snapshot.value = const QrCameraSnapshot(
      status: QrCameraStatus.running,
      torchAvailable: true,
    );
  }

  @override
  Future<void> stopCamera() async {
    if (_snapshot.value.status == QrCameraStatus.stopped) return;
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
  void dispose() => _snapshot.dispose();
}

class _SilentNotifGateway implements NotificationGateway {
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

Future<void> _prewarmAssets(WidgetTester tester) async {
  await tester.runAsync(() async {
    await rootBundle.loadString('assets/mock/scenarios.json');
    await rootBundle.loadString('assets/mock/forum_seed.json');
    await rootBundle.loadString('assets/mock/mule_graph_seed.json');
    await rootBundle.loadString('assets/data/bank_helplines.json');
  });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
  });

  group('Daylight Stone Home Hub, FloatingPillDock, /scanner & LiveChecklistSheet', () {
    testWidgets(
      'Home renders 2x2 tiles, two-tone greeting, bottom paste pill (clipboard tap-only), ? sheet, and bell badge only when > 0',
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
        final gateway = _QuietHubQrGateway();
        final container = ProviderContainer(
          overrides: [
            qrScanGatewayProvider.overrideWithValue(gateway),
            fraudRepositoryProvider.overrideWithValue(FakeFraudRepository()),
            alertServiceProvider.overrideWithValue(
              AlertService(gateway: _SilentNotifGateway()),
            ),
          ],
        );
        addTearDown(container.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const UpiShieldApp(),
          ),
        );
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 40)),
        );
        await tester.pumpAndSettle();

        // Live camera does NOT start on Home
        expect(gateway.startCount, 0);

        // Two-tone greeting + 2x2 tiles
        expect(find.text('ScamScanner,'), findsOneWidget);
        expect(find.text('What are we checking?'), findsOneWidget);
        expect(find.byKey(const Key('home_tile_scan_qr')), findsOneWidget);
        expect(find.byKey(const Key('home_tile_check_image')), findsOneWidget);
        expect(find.byKey(const Key('home_tile_check_sms')), findsOneWidget);
        expect(find.byKey(const Key('home_tile_cases')), findsOneWidget);
        expect(find.text('Scan QR'), findsOneWidget);
        expect(find.text('Check Image'), findsOneWidget);
        expect(find.text('Check SMS'), findsOneWidget);
        expect(find.text('Cases & History'), findsOneWidget);

        // Bell button removed from top bar; Cases & History tile badge hidden at 0 saved cases
        expect(find.byKey(const Key('home_bell_button')), findsNothing);
        expect(find.byKey(const Key('home_cases_badge')), findsNothing);

        // Save 1 recovery case & sign in a user -> bell badge shows "1" and greeting updates
        await tester.runAsync(() async {
          await container
              .read(accountControllerProvider.notifier)
              .createOrSignInLocalProfile(
                displayName: 'Rohan Mehta',
                contactInput: '9876543210',
              );
          await container.read(recoveryCasesProvider.notifier).saveOrUpdateCase(
                RecoveryCase(
                  id: 'case_bell_1',
                  createdAt: DateTime(2026, 12, 23, 14, 0),
                  updatedAt: DateTime(2026, 12, 23, 14, 0),
                  rawSmsText: 'debited by 10.00',
                  amountInr: 10,
                  utr12: '634871318704',
                ),
              );
        });
        await tester.pumpAndSettle();
        expect(find.text('Hi Rohan,'), findsOneWidget);
        expect(find.byKey(const Key('home_cases_badge')), findsOneWidget);
        expect(
          find.descendant(
            of: find.byKey(const Key('home_cases_badge')),
            matching: find.text('1'),
          ),
          findsOneWidget,
        );

        // `?` sheet exposes demo toggles and 6 scenarios
        await tester.tap(find.byKey(const Key('home_help_button')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('home_help_sheet')), findsOneWidget);
        expect(find.byKey(const Key('toggle_active_call')), findsOneWidget);
        expect(
          find.byKey(const Key('scenario_chip_lookalike_bescom')),
          findsOneWidget,
        );
        await tester.tap(find.byKey(const Key('context_sheet_done_button')));
        await tester.pumpAndSettle();

        // Bottom paste pill never reads clipboard silently on launch; only on tap
        expect(clipboardReads, 0);
        await tester.tap(find.byKey(const Key('scan_check_copied_button')));
        await tester.pump();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)),
        );
        await tester.pumpAndSettle();
        expect(clipboardReads, 1);
        expect(find.text('Verdict'), findsOneWidget);
      },
    );

    testWidgets(
      'FloatingPillDock switches cleanly across Home/Forum/Settings and context + triggers Quick Check & Forum Composer',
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
              qrScanGatewayProvider.overrideWithValue(_QuietHubQrGateway()),
              fraudRepositoryProvider.overrideWithValue(FakeFraudRepository()),
              alertServiceProvider.overrideWithValue(
                AlertService(gateway: _SilentNotifGateway()),
              ),
            ],
            child: const UpiShieldApp(),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byType(FloatingPillDock), findsOneWidget);
        expect(find.byKey(const Key('dock_action_button')), findsOneWidget);

        // + on Home -> Quick Check sheet
        await tester.tap(find.byKey(const Key('dock_action_button')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('home_quick_check_sheet')), findsOneWidget);
        await tester.tap(find.byKey(const Key('quick_check_paste')));
        await tester.pumpAndSettle();

        // Switch to Forum -> + triggers Report a Scam composer
        await tester.tap(find.byKey(const Key('dock_tab_forum')));
        await tester.pump();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)),
        );
        await tester.pumpAndSettle();
        expect(find.text('Forum'), findsOneWidget);

        await tester.tap(find.byKey(const Key('dock_action_button')));
        await tester.pumpAndSettle();
        expect(find.text('New Scam Report (PII-Masked)'), findsOneWidget);
        Navigator.of(
          tester.element(find.text('New Scam Report (PII-Masked)')),
        ).pop();
        await tester.pumpAndSettle();

        // Switch to Settings -> action circle hides cleanly
        await tester.tap(find.byKey(const Key('dock_tab_settings')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('dock_action_button')), findsNothing);
      },
    );

    testWidgets(
      '/scanner stops camera after 10s into Tap to resume and LiveChecklistSheet settles without hanging',
      (WidgetTester tester) async {
        final gateway = _QuietHubQrGateway();
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              qrScanGatewayProvider.overrideWithValue(gateway),
              fraudRepositoryProvider.overrideWithValue(FakeFraudRepository()),
              alertServiceProvider.overrideWithValue(
                AlertService(gateway: _SilentNotifGateway()),
              ),
            ],
            child: const UpiShieldApp(),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('home_tile_scan_qr')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('scanner_screen')), findsOneWidget);
        expect(find.byKey(const Key('scanner_bottom_dock')), findsOneWidget);
        expect(find.text('Scanning…'), findsOneWidget);

        await tester.pump(const Duration(seconds: 6));
        expect(find.text('Auto-sleep in 4s'), findsOneWidget);

        await tester.pump(const Duration(seconds: 4));
        expect(find.text('Camera paused after 10s'), findsOneWidget);
        expect(find.text('Tap to resume'), findsOneWidget);
        expect(gateway.stopCount, 1);

        await tester.tap(find.byKey(const Key('scanner_resume_button')));
        await tester.pump();
        expect(gateway.startCount, 2);

        // Standalone LiveChecklistSheet settles cleanly with animate: false
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Align(
                alignment: Alignment.bottomCenter,
                child: LiveChecklistSheet(
                  title: 'Inspecting…',
                  animate: false,
                  steps: LiveChecklistSheet.buildAnalysisSteps(
                    activeStageIndex: 3,
                    isImage: true,
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('live_checklist_sheet')), findsOneWidget);
        expect(find.text('Reading item'), findsOneWidget);
        expect(find.text('Scanning QR'), findsOneWidget);
        expect(find.text('Extracting text / OCR'), findsOneWidget);
        expect(
          find.text('Checking lookalikes & helplines'),
          findsOneWidget,
        );
        expect(find.text('Scoring risk'), findsOneWidget);
      },
    );
  });
}
