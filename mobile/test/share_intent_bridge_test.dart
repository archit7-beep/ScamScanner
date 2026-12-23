import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scam_scanner/core/intents/share_intent_bridge.dart';
import 'package:scam_scanner/core/notifications/alert_service.dart';
import 'package:scam_scanner/core/notifications/alert_service_provider.dart';
import 'package:scam_scanner/core/parsers/upi_uri_parser.dart';
import 'package:scam_scanner/data/repositories/repository_providers.dart';
import 'package:scam_scanner/features/scan_check/scan_check_screen.dart';
import 'package:scam_scanner/main.dart';

import 'helpers/fake_fraud_repository.dart';

class _FakeQrScanGateway implements QrScanGateway {
  _FakeQrScanGateway({this.decodedImageQr});

  String? decodedImageQr;
  final List<String> decodedPaths = [];

  @override
  Widget buildCameraPreview({
    required void Function(String rawValue) onQrDetected,
    required bool isActive,
  }) {
    return const Center(child: Text('Stub Camera Preview'));
  }

  @override
  Future<void> setCameraActive(bool active) async {}

  @override
  Future<String?> pickAndDecodeGalleryQr() async => null;

  @override
  Future<String?> decodeImageFile(String path) async {
    decodedPaths.add(path);
    return decodedImageQr;
  }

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

Future<void> _prewarmAssets(WidgetTester tester) async {
  await tester.runAsync(() async {
    await rootBundle.loadString('assets/mock/scenarios.json');
    await rootBundle.loadString('assets/mock/mule_graph_seed.json');
    await rootBundle.loadString('assets/mock/forum_seed.json');
  });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel(kShareIntentChannelName);

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  group('UpiUriParser.parseSharedText', () {
    test('extracts embedded VPA and amount from scam WhatsApp prose', () {
      final parsed = UpiUriParser.parseSharedText(
        'BESCOM Disconnection Warning: Pay Rs. 4,850 immediately to besc0m@okaxis or line disconnects.',
      );

      expect(parsed.isValid, isTrue);
      expect(parsed.payeeVpa, 'besc0m@okaxis');
      expect(parsed.amountInr, 4850.0);
      expect(parsed.txnType, 'PAY');
    });

    test('skips standard email addresses and rejects non-UPI prose', () {
      final parsed = UpiUriParser.parseSharedText(
        'Contact customer.care@example.com for invoice inquiries.',
      );

      expect(parsed.isValid, isFalse);
    });
  });

  group('Native ShareIntent MethodChannel bridge', () {
    testWidgets(
      'handles cold-start ACTION_VIEW upi:// with null referrer and navigates straight to Verdict',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(1080, 2400);
        tester.view.devicePixelRatio = 2.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await _prewarmAssets(tester);

        var initialRequested = 0;
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, (call) async {
          if (call.method == 'consumeInitialShare' ||
              call.method == 'getInitialIntent') {
            initialRequested++;
            return <String, Object?>{
              'action': 'VIEW_URI',
              'rawText':
                  'upi://pay?pa=besc0m@okaxis&pn=BESCOM&am=4850&mc=4900',
              'imagePath': null,
              'referrer': null,
              'callerSource': 'EXTERNAL_VIEW',
            };
          }
          return null;
        });

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              qrScanGatewayProvider.overrideWithValue(_FakeQrScanGateway()),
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
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pumpAndSettle();

        expect(initialRequested, 1);
        expect(find.text('Verdict'), findsOneWidget);
        expect(find.textContaining('besc0m@okaxis'), findsWidgets);
        expect(find.text('High Scam Risk'), findsOneWidget);

        // Pressing Back from share-launched Verdict returns cleanly to Home (no loop).
        await tester.pageBack();
        await tester.pumpAndSettle();
        expect(find.text('What are we checking?'), findsOneWidget);
        expect(find.text('Incoming Share'), findsNothing);
      },
    );

    testWidgets(
      'handles warm-start onNewIntent SEND_TEXT and SEND_IMAGE from another tab and cleans temp file',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(1080, 2400);
        tester.view.devicePixelRatio = 2.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await _prewarmAssets(tester);

        final fakeQrGateway = _FakeQrScanGateway(
          decodedImageQr: 'upi://pay?pa=chai.corner@oksbi&pn=Chai&am=40',
        );
        final clearedPaths = <String>[];

        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, (call) async {
          if (call.method == 'consumeInitialShare' ||
              call.method == 'getInitialIntent') {
            return null;
          }
          if (call.method == 'clearSharedFile') {
            final args = call.arguments as Map<Object?, Object?>;
            clearedPaths.add(args['path']?.toString() ?? '');
            return true;
          }
          return null;
        });

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              qrScanGatewayProvider.overrideWithValue(fakeQrGateway),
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

        // Switch away to Settings tab before triggering warm onNewIntent.
        await tester.tap(find.byKey(const Key('dock_tab_settings')));
        await tester.pumpAndSettle();
        expect(find.text('Data & Protection'), findsOneWidget);

        // 1. Warm start SEND_IMAGE via MethodChannel.
        const codec = StandardMethodCodec();
        await tester.runAsync(() async {
          await TestDefaultBinaryMessengerBinding
              .instance.defaultBinaryMessenger
              .handlePlatformMessage(
            kShareIntentChannelName,
            codec.encodeMethodCall(
              const MethodCall('onNewIntent', <String, Object?>{
                'action': 'SEND_IMAGE',
                'rawText': null,
                'imagePath':
                    '/data/user/0/com.upishield.upi_shield_app/cache/shared_qr_inbox/uuid-1.jpg',
                'referrer': 'com.whatsapp',
                'callerSource': 'WHATSAPP_SHARE',
              }),
            ),
            (_) {},
          );
          await Future<void>.delayed(const Duration(milliseconds: 50));
        });
        await tester.pumpAndSettle();

        expect(
          fakeQrGateway.decodedPaths,
          ['/data/user/0/com.upishield.upi_shield_app/cache/shared_qr_inbox/uuid-1.jpg'],
        );
        expect(
          clearedPaths,
          ['/data/user/0/com.upishield.upi_shield_app/cache/shared_qr_inbox/uuid-1.jpg'],
        );
        expect(find.text('Verdict'), findsOneWidget);
        expect(find.textContaining('chai.corner@oksbi'), findsWidgets);
        expect(find.text('Low Risk'), findsOneWidget);

        // 2. Warm start SEND_TEXT replaces prior verdict cleanly.
        await tester.runAsync(() async {
          await TestDefaultBinaryMessengerBinding
              .instance.defaultBinaryMessenger
              .handlePlatformMessage(
            kShareIntentChannelName,
            codec.encodeMethodCall(
              const MethodCall('onNewIntent', <String, Object?>{
                'action': 'SEND_TEXT',
                'rawText':
                    'Urgent BESCOM disconnection alert! Pay Rs.4850 to besc0m@okaxis',
                'imagePath': null,
                'referrer': 'com.whatsapp',
                'callerSource': 'WHATSAPP_SHARE',
              }),
            ),
            (_) {},
          );
          await Future<void>.delayed(const Duration(milliseconds: 50));
        });
        await tester.pumpAndSettle();

        expect(find.text('Verdict'), findsOneWidget);
        expect(find.textContaining('besc0m@okaxis'), findsWidgets);
        expect(find.text('High Scam Risk'), findsOneWidget);
      },
    );
  });
}
