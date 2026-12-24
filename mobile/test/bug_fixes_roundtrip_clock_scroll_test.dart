import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scam_scanner/core/notifications/alert_service.dart';
import 'package:scam_scanner/core/notifications/alert_service_provider.dart';
import 'package:scam_scanner/core/theme/daylight_stone_theme.dart';
import 'package:scam_scanner/data/mappers/api_mapper.dart';
import 'package:scam_scanner/data/models/models.dart';
import 'package:scam_scanner/data/repositories/repository_providers.dart';
import 'package:scam_scanner/features/scan_check/scan_check_controller.dart';
import 'package:scam_scanner/features/scan_check/scan_check_screen.dart';
import 'package:scam_scanner/features/verdict/verdict_screen.dart';
import 'package:scam_scanner/main.dart';

import 'helpers/fake_fraud_repository.dart';

class _CountingFakeFraudRepository extends FakeFraudRepository {
  int analyzeCalls = 0;

  @override
  Future<RiskVerdict> analyzeTransaction(AnalyzeRequest request) {
    analyzeCalls += 1;
    return super.analyzeTransaction(request);
  }
}

class _ConfigurableGalleryGateway implements QrScanGateway {
  _ConfigurableGalleryGateway({this.nextResult});

  String? nextResult;
  int pickCalls = 0;

  @override
  Widget buildCameraPreview({
    required void Function(String rawValue) onQrDetected,
    required bool isActive,
  }) =>
      const SizedBox.shrink();

  @override
  Future<void> setCameraActive(bool active) async {}

  @override
  Future<String?> pickAndDecodeGalleryQr() async {
    pickCalls += 1;
    return nextResult;
  }

  @override
  Future<String?> decodeImageFile(String path) async => nextResult;

  @override
  Future<String?> retrieveLostGalleryQr() async => null;

  @override
  void dispose() {}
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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
  });

  group('Bug 1: Real local clock vs hardcoded 3 AM', () {
    test('effectiveTimestamp uses real local clock when 3 AM toggle is OFF', () {
      const toggles = DemoContextToggles();
      final afternoon = toggles.effectiveTimestamp(
        clock: () => DateTime(2026, 12, 25, 14, 30),
      );
      expect(afternoon.hour, 14);
      expect(afternoon.minute, 30);
      expect(ApiMapper.isLateNightWindow(afternoon), isFalse);
      expect(ApiMapper.formatLocal12HourTime(afternoon), '2:30 PM');

      final realNight = toggles.effectiveTimestamp(
        clock: () => DateTime(2026, 12, 25, 2, 15),
      );
      expect(realNight.hour, 2);
      expect(realNight.minute, 15);
      expect(ApiMapper.isLateNightWindow(realNight), isTrue);
      expect(ApiMapper.formatLocal12HourTime(realNight), '2:15 AM');
    });

    testWidgets(
      'Verdict shows 0 late-night points at 14:30 and real formatted time at 02:15 (never hardcoded 3:00 AM)',
      (WidgetTester tester) async {
        final fakeRepo = FakeFraudRepository();

        // 1. Daytime 14:30 check
        final dayReq = AnalyzeRequest(
          txId: 'TXN_DAY_1430',
          rawUri: 'upi://pay?pa=chaispot.upi@okicici&pn=Chai&am=40',
          payeeVpa: 'chaispot.upi@okicici',
          untrustedPn: 'Chai',
          amountInr: 40,
          txnType: 'PAY',
          timestamp: DateTime(2026, 12, 25, 14, 30),
        );
        final dayVerdict =
            (await tester.runAsync(() => fakeRepo.analyzeTransaction(dayReq)))!;
        expect(
          dayVerdict.reasonCodes.any((r) => r.code.contains('3AM')),
          isFalse,
        );
        expect(
          ApiMapper.extractLocalPreCheckSignals(dayReq)
              .any((s) => s.id == 'LOCAL_PRECHECK_LATE_NIGHT'),
          isFalse,
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              fraudRepositoryProvider.overrideWithValue(fakeRepo),
              alertServiceProvider.overrideWithValue(
                AlertService(gateway: _SilentNotifGateway()),
              ),
            ],
            child: MaterialApp(
              theme: AppTheme.light(),
              home: VerdictScreen(
                args: VerdictRouteArgs(request: dayReq, verdict: dayVerdict),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('2:30 PM (Normal hours)'), findsOneWidget);
        expect(find.text('3:00 AM'), findsNothing);

        // 2. Real 02:15 AM check
        final nightReq = dayReq.copyWith(
          txId: 'TXN_NIGHT_0215',
          timestamp: DateTime(2026, 12, 25, 2, 15),
        );
        final nightVerdict = (await tester
            .runAsync(() => fakeRepo.analyzeTransaction(nightReq)))!;
        expect(
          nightVerdict.reasonCodes.any((r) => r.code.contains('3AM')),
          isTrue,
        );

        await tester.pumpWidget(
          ProviderScope(
            key: UniqueKey(),
            overrides: [
              fraudRepositoryProvider.overrideWithValue(fakeRepo),
              alertServiceProvider.overrideWithValue(
                AlertService(gateway: _SilentNotifGateway()),
              ),
            ],
            child: MaterialApp(
              theme: AppTheme.light(),
              home: VerdictScreen(
                args: VerdictRouteArgs(
                  request: nightReq,
                  verdict: nightVerdict,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('2:15 AM (Late-night window)'), findsOneWidget);
        expect(find.text('Late Night (2:15 AM)'), findsOneWidget);
        expect(find.text('3:00 AM'), findsNothing);
      },
    );
  });

  group('Bug 2 & 3: Unified Home scroll + repeated round-trip responsiveness', () {
    testWidgets(
      'Home scrolls greeting and paste box together in one SingleChildScrollView without overflow at 360x720 + keyboard',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(360, 720);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
          tester.view.resetViewInsets();
        });

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              qrScanGatewayProvider.overrideWithValue(
                _ConfigurableGalleryGateway(),
              ),
              fraudRepositoryProvider.overrideWithValue(FakeFraudRepository()),
              alertServiceProvider.overrideWithValue(
                AlertService(gateway: _SilentNotifGateway()),
              ),
            ],
            child: const UpiShieldApp(),
          ),
        );
        await tester.pumpAndSettle();

        final scrollFinder = find.byKey(const Key('home_scroll_view'));
        expect(scrollFinder, findsOneWidget);

        final initialGreetingTop =
            tester.getTopLeft(find.byKey(const Key('home_greeting_title'))).dy;
        final initialUpiTop =
            tester.getTopLeft(find.byKey(const Key('scan_paste_input'))).dy;

        // Scroll upward -> BOTH greeting and UPI paste pill move upward together!
        await tester.drag(scrollFinder, const Offset(0, -250));
        await tester.pumpAndSettle();
        final scrolledGreetingTop =
            tester.getTopLeft(find.byKey(const Key('home_greeting_title'))).dy;
        final scrolledUpiTop =
            tester.getTopLeft(find.byKey(const Key('scan_paste_input'))).dy;
        expect(scrolledGreetingTop, lessThan(initialGreetingTop));
        expect(scrolledUpiTop, lessThan(initialUpiTop));
        expect(tester.takeException(), isNull);

        // Simulate soft keyboard opening -> zero overflow.
        tester.view.viewInsets = const FakeViewPadding(bottom: 300);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Check Image and UPI paste remain responsive after cancelled pick and repeated Home -> Verdict -> Back round-trips',
      (WidgetTester tester) async {
        final gateway = _ConfigurableGalleryGateway(nextResult: null);
        final fakeRepo = _CountingFakeFraudRepository();

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              qrScanGatewayProvider.overrideWithValue(gateway),
              fraudRepositoryProvider.overrideWithValue(fakeRepo),
              appClockProvider.overrideWithValue(
                () => DateTime(2026, 12, 25, 14, 30),
              ),
              alertServiceProvider.overrideWithValue(
                AlertService(gateway: _SilentNotifGateway()),
              ),
            ],
            child: const UpiShieldApp(),
          ),
        );
        await tester.pumpAndSettle();

        // 1. Cancelled image pick -> Check Image still works immediately.
        await tester.ensureVisible(find.byKey(const Key('home_tile_check_image')));
        await tester.tap(find.byKey(const Key('home_tile_check_image')));
        await tester.pumpAndSettle();
        expect(gateway.pickCalls, 1);

        // 2. Valid image pick -> Verdict -> Back -> 2nd Check Image tap still triggers!
        gateway.nextResult =
            'upi://pay?pa=chaispot.upi@okicici&pn=Chai&am=40&sign=OK';
        await tester.ensureVisible(find.byKey(const Key('home_tile_check_image')));
        await tester.tap(find.byKey(const Key('home_tile_check_image')));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)),
        );
        await tester.pumpAndSettle();
        expect(find.text('Verdict'), findsOneWidget);
        expect(gateway.pickCalls, 2);

        await tester.pageBack();
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('live_checklist_sheet')), findsNothing);

        await tester.ensureVisible(find.byKey(const Key('home_tile_check_image')));
        await tester.tap(find.byKey(const Key('home_tile_check_image')));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)),
        );
        await tester.pumpAndSettle();
        expect(find.text('Verdict'), findsOneWidget);
        expect(gateway.pickCalls, 3);

        // Return via system Back (maybePop) as well.
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('live_checklist_sheet')), findsNothing);

        // 3. UPI paste submit -> Verdict -> Back -> 2nd UPI paste submit still triggers!
        final analyzeBeforeUpi = fakeRepo.analyzeCalls;
        await tester.ensureVisible(find.byKey(const Key('scan_paste_input')));
        expect(
          tester
              .widget<TextField>(find.byKey(const Key('scan_paste_input')))
              .enabled,
          isNot(isFalse),
        );
        await tester.enterText(
          find.byKey(const Key('scan_paste_input')),
          'besc0m@okaxis',
        );
        await tester.ensureVisible(
          find.byKey(const Key('scan_check_link_button')),
        );
        await tester.tap(find.byKey(const Key('scan_check_link_button')));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)),
        );
        await tester.pumpAndSettle();
        expect(find.text('Verdict'), findsOneWidget);
        expect(fakeRepo.analyzeCalls, analyzeBeforeUpi + 1);

        await tester.pageBack();
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('live_checklist_sheet')), findsNothing);

        await tester.ensureVisible(find.byKey(const Key('scan_paste_input')));
        expect(
          tester
              .widget<TextField>(find.byKey(const Key('scan_paste_input')))
              .enabled,
          isNot(isFalse),
        );
        await tester.enterText(
          find.byKey(const Key('scan_paste_input')),
          'chaispot.upi@okicici',
        );
        await tester.ensureVisible(
          find.byKey(const Key('scan_check_link_button')),
        );
        await tester.tap(find.byKey(const Key('scan_check_link_button')));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)),
        );
        await tester.pumpAndSettle();
        expect(find.text('Verdict'), findsOneWidget);
        expect(fakeRepo.analyzeCalls, analyzeBeforeUpi + 2);
      },
    );
  });
}
