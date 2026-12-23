import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart' show MobileScannerErrorCode;
import 'package:scam_scanner/core/notifications/alert_service.dart';
import 'package:scam_scanner/core/notifications/alert_service_provider.dart';
import 'package:scam_scanner/core/theme/app_theme.dart';
import 'package:scam_scanner/data/repositories/repository_providers.dart';
import 'package:scam_scanner/features/scan_check/scan_check_screen.dart';
import 'package:scam_scanner/main.dart';

import 'helpers/fake_fraud_repository.dart';

class _FakeLifecycleQrScanGateway
    implements QrScanGateway, QrScannerLifecycleAdapter {
  _FakeLifecycleQrScanGateway({
    this.initialStatus = QrCameraStatus.running,
    this.torchAvailable = true,
  }) : _snapshot = ValueNotifier<QrCameraSnapshot>(
          QrCameraSnapshot(
            status: QrCameraStatus.stopped,
            torchAvailable: torchAvailable,
          ),
        );

  final QrCameraStatus initialStatus;
  final bool torchAvailable;
  final ValueNotifier<QrCameraSnapshot> _snapshot;

  int startCount = 0;
  int stopCount = 0;
  int toggleTorchCount = 0;
  bool disposed = false;

  Completer<String?>? galleryCompleter;
  void Function(String rawValue)? latestOnQrDetected;

  @override
  ValueListenable<QrCameraSnapshot> get cameraSnapshot => _snapshot;

  @override
  Widget buildCameraPreview({
    required void Function(String rawValue) onQrDetected,
    required bool isActive,
  }) {
    latestOnQrDetected = onQrDetected;
    final state = _snapshot.value;
    if (state.status == QrCameraStatus.permissionDenied) {
      return const Center(
        key: Key('fake_permission_denied_view'),
        child: Text('Permission Denied Placeholder'),
      );
    }
    return Container(
      key: const Key('fake_live_camera_widget'),
      alignment: Alignment.center,
      child: Text('Live Camera (${state.status.name})'),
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
    startCount++;
    _snapshot.value = QrCameraSnapshot(
      status: initialStatus,
      torchAvailable: torchAvailable,
      torchEnabled: _snapshot.value.torchEnabled,
      errorCode: initialStatus == QrCameraStatus.permissionDenied
          ? MobileScannerErrorCode.permissionDenied
          : null,
    );
  }

  @override
  Future<void> stopCamera() async {
    if (_snapshot.value.status == QrCameraStatus.stopped) {
      return;
    }
    stopCount++;
    _snapshot.value = QrCameraSnapshot(
      status: QrCameraStatus.stopped,
      torchAvailable: torchAvailable,
      torchEnabled: false,
    );
  }

  @override
  Future<void> toggleTorch() async {
    toggleTorchCount++;
    if (_snapshot.value.status != QrCameraStatus.running) return;
    _snapshot.value = QrCameraSnapshot(
      status: _snapshot.value.status,
      torchAvailable: _snapshot.value.torchAvailable,
      torchEnabled: !_snapshot.value.torchEnabled,
    );
  }

  @override
  Future<String?> pickAndDecodeGalleryQr() async {
    final completer = galleryCompleter;
    if (completer != null) {
      return completer.future;
    }
    return null;
  }

  @override
  Future<String?> decodeImageFile(String path) async => null;

  @override
  Future<String?> retrieveLostGalleryQr() async => null;

  @override
  void dispose() {
    disposed = true;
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

Future<void> _prewarmAssets(WidgetTester tester) async {
  await tester.runAsync(() async {
    await rootBundle.loadString('assets/mock/scenarios.json');
    await rootBundle.loadString('assets/mock/mule_graph_seed.json');
    await rootBundle.loadString('assets/mock/forum_seed.json');
  });
}

Future<void> _pumpApp(
  WidgetTester tester,
  _FakeLifecycleQrScanGateway gateway,
) async {
  await _prewarmAssets(tester);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        qrScanGatewayProvider.overrideWithValue(gateway),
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
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
  });

  group('QR scanner 10s idle auto-shutoff & lifecycle', () {
    testWidgets(
      '(a) idle timer transitions from live camera to "Camera paused after 10s of inactivity" after 10s and unmounts preview',
      (WidgetTester tester) async {
        final gateway = _FakeLifecycleQrScanGateway();
        final pasteFocus = FocusNode();
        addTearDown(pasteFocus.dispose);

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: Scaffold(
              body: QrScannerPanel(
                gateway: gateway,
                isRouteVisible: true,
                isBusyAnalyzing: false,
                isGalleryPicking: false,
                pasteFocusNode: pasteFocus,
                onQrDetected: (_) {},
              ),
            ),
          ),
        );
        await tester.pump();

        expect(gateway.startCount, 1);
        expect(gateway.stopCount, 0);
        expect(find.byKey(const Key('fake_live_camera_widget')), findsOneWidget);
        expect(find.byKey(const Key('scanner_autosleep_pill')), findsNothing);

        // After 6s elapsed (4s left), auto-sleep pill appears cleanly.
        for (var i = 0; i < 6; i++) {
          await tester.pump(const Duration(seconds: 1));
        }
        expect(find.text('Auto-sleep in 4s'), findsOneWidget);
        expect(gateway.stopCount, 0);

        // Remaining 4s triggers 10s shutoff and swaps live preview for paused card.
        for (var i = 0; i < 4; i++) {
          await tester.pump(const Duration(seconds: 1));
        }
        expect(gateway.stopCount, 1);
        expect(find.byKey(const Key('fake_live_camera_widget')), findsNothing);
        expect(find.text('Camera paused after 10s'), findsOneWidget);
        expect(find.text('Tap to resume'), findsOneWidget);
      },
    );

    testWidgets(
      '(b) & (c) user interaction resets 10s countdown and "Tap to Resume" restarts scanner with fresh timer',
      (WidgetTester tester) async {
        final gateway = _FakeLifecycleQrScanGateway();
        final pasteFocus = FocusNode();
        addTearDown(pasteFocus.dispose);

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: Scaffold(
              body: QrScannerPanel(
                gateway: gateway,
                isRouteVisible: true,
                isBusyAnalyzing: false,
                isGalleryPicking: false,
                pasteFocusNode: pasteFocus,
                onQrDetected: (_) {},
              ),
            ),
          ),
        );
        await tester.pump();

        // Advance 7s -> pill shows 3s left.
        for (var i = 0; i < 7; i++) {
          await tester.pump(const Duration(seconds: 1));
        }
        expect(find.text('Auto-sleep in 3s'), findsOneWidget);

        // Interact via torch button -> resets timer back to 10s.
        await tester.tap(find.byKey(const Key('scanner_torch_button')));
        await tester.pump();
        expect(gateway.toggleTorchCount, 1);
        expect(find.byKey(const Key('scanner_autosleep_pill')), findsNothing);

        // Advance 6 more seconds (13s total since initial start) -> still running!
        for (var i = 0; i < 6; i++) {
          await tester.pump(const Duration(seconds: 1));
        }
        expect(gateway.stopCount, 0);
        expect(find.text('Auto-sleep in 4s'), findsOneWidget);

        // Remaining 4s completes timeout -> camera stops.
        for (var i = 0; i < 4; i++) {
          await tester.pump(const Duration(seconds: 1));
        }
        expect(gateway.stopCount, 1);
        expect(find.text('Camera paused after 10s'), findsOneWidget);

        // Tap "Tap to resume" restarts scanner with fresh 10s countdown.
        await tester.tap(find.byKey(const Key('scanner_resume_button')));
        await tester.pump();
        expect(gateway.startCount, 2);
        expect(find.byKey(const Key('fake_live_camera_widget')), findsOneWidget);

        for (var i = 0; i < 9; i++) {
          await tester.pump(const Duration(seconds: 1));
        }
        expect(gateway.stopCount, 1);
        expect(find.text('Auto-sleep in 1s'), findsOneWidget);

        await tester.pump(const Duration(seconds: 1));
        expect(gateway.stopCount, 2);
        expect(find.text('Camera paused after 10s'), findsOneWidget);
      },
    );

    testWidgets(
      '(d1) leaving /scanner, pushing Verdict & timeout memory, and app backgrounding stop scanner cleanly',
      (WidgetTester tester) async {
        final gateway = _FakeLifecycleQrScanGateway();
        await _pumpApp(tester, gateway);

        // Home stays calm without booting camera sensor.
        expect(gateway.startCount, 0);

        // Launch dedicated full-screen /scanner route.
        await tester.tap(find.byKey(const Key('home_tile_scan_qr')));
        await tester.pumpAndSettle();
        expect(gateway.startCount, 1);
        expect(gateway.stopCount, 0);

        // 1. Closing /scanner back to Home stops camera cleanly.
        await tester.tap(find.byKey(const Key('scanner_close_button')));
        await tester.pumpAndSettle();
        expect(gateway.stopCount, 1);

        // Re-opening /scanner resumes cleanly.
        await tester.tap(find.byKey(const Key('home_tile_scan_qr')));
        await tester.pumpAndSettle();
        expect(gateway.startCount, 2);

        // 2. App lifecycle inactive/hidden/paused stops camera and stays paused on return.
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.inactive,
        );
        await tester.pump();
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.hidden,
        );
        await tester.pump();
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.paused,
        );
        await tester.pump();
        expect(gateway.stopCount, 2);

        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.hidden,
        );
        await tester.pump();
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.inactive,
        );
        await tester.pump();
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await tester.pump();
        expect(gateway.startCount, 2);
        expect(find.text('Tap to resume'), findsOneWidget);

        // Resume explicitly -> runs again, then trigger idle timeout.
        await tester.tap(find.byKey(const Key('scanner_resume_button')));
        await tester.pump();
        expect(gateway.startCount, 3);

        for (var i = 0; i < 10; i++) {
          await tester.pump(const Duration(seconds: 1));
        }
        expect(gateway.stopCount, 3);
        expect(find.text('Camera paused after 10s'), findsOneWidget);

        // Pushing Verdict via paste sheet while timed out & coming back preserves paused state.
        await tester.tap(find.byKey(const Key('scanner_dock_paste_button')));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('scanner_paste_sheet_input')),
          'upi://pay?pa=chai@okaxis&pn=Chai&am=40',
        );
        await tester.tap(find.byKey(const Key('scanner_paste_sheet_submit')));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 25)),
        );
        await tester.pumpAndSettle();
        expect(find.text('Verdict'), findsOneWidget);

        await tester.pageBack();
        await tester.pumpAndSettle();
        expect(gateway.startCount, 3);
        expect(find.byKey(const Key('scanner_paused_card')), findsOneWidget);
        expect(find.text('Tap to resume'), findsOneWidget);
      },
    );

    testWidgets(
      '(d2) opening paste sheet & gallery from /scanner stops camera cleanly while tools stay usable',
      (WidgetTester tester) async {
        final gateway = _FakeLifecycleQrScanGateway();
        final galleryCompleter = Completer<String?>();
        gateway.galleryCompleter = galleryCompleter;

        await _pumpApp(tester, gateway);
        await tester.tap(find.byKey(const Key('home_tile_scan_qr')));
        await tester.pumpAndSettle();
        expect(gateway.startCount, 1);

        // Tapping Paste icon on /scanner dock stops camera immediately.
        await tester.tap(find.byKey(const Key('scanner_dock_paste_button')));
        await tester.pump();
        expect(gateway.stopCount, 1);
        expect(find.text('Tap to resume'), findsOneWidget);

        // Dismiss sheet via Navigator pop -> resume explicitly.
        Navigator.of(
          tester.element(find.byKey(const Key('scanner_paste_sheet_input'))),
        ).pop();
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('scanner_resume_button')));
        await tester.pump();
        expect(gateway.startCount, 2);

        // Opening gallery picker stops camera immediately.
        await tester.tap(find.byKey(const Key('scanner_dock_gallery_button')));
        await tester.pump();
        expect(gateway.stopCount, 2);

        galleryCompleter.complete(null);
        await tester.pumpAndSettle();
        expect(find.text('Tap to resume'), findsOneWidget);
      },
    );

    testWidgets(
      '(d3) denied camera permission on /scanner does not trigger idle loop and keeps paste usable',
      (WidgetTester tester) async {
        final deniedGateway = _FakeLifecycleQrScanGateway(
          initialStatus: QrCameraStatus.permissionDenied,
        );
        await _pumpApp(tester, deniedGateway);
        await tester.tap(find.byKey(const Key('home_tile_scan_qr')));
        await tester.pumpAndSettle();

        for (var i = 0; i < 12; i++) {
          await tester.pump(const Duration(seconds: 1));
        }
        expect(
          find.byKey(const Key('fake_permission_denied_view')),
          findsOneWidget,
        );
        expect(find.text('Camera paused after 10s'), findsNothing);
        expect(
          find.byKey(const Key('scanner_dock_paste_button')),
          findsOneWidget,
        );
      },
    );
  });
}
