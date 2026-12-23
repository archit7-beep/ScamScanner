import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scam_scanner/core/network/dio_client.dart';
import 'package:scam_scanner/core/notifications/alert_service.dart';
import 'package:scam_scanner/core/notifications/alert_service_provider.dart';
import 'package:scam_scanner/core/theme/daylight_stone_theme.dart';
import 'package:scam_scanner/data/models/models.dart';
import 'package:scam_scanner/data/repositories/repository_providers.dart';
import 'package:scam_scanner/features/forum/forum_preview_fixtures.dart';
import 'package:scam_scanner/features/forum/forum_screen.dart';
import 'package:scam_scanner/features/forum/thread_detail_screen.dart';
import 'package:scam_scanner/features/scan_check/scan_check_screen.dart';
import 'package:scam_scanner/main.dart';

import 'helpers/fake_fraud_repository.dart';

class _QuietQrGateway implements QrScanGateway {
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

class _SwitchingForumRepo extends FakeFraudRepository {
  _SwitchingForumRepo({
    this.throwOnFetch = false,
  });

  bool throwOnFetch;
  bool returnEmptyList = false;
  bool throwOnHealth = false;

  @override
  Future<HealthCheckResult> checkHealth() async {
    if (throwOnHealth) {
      throw const ApiException(
        type: ApiErrorType.timeout,
        statusCode: 504,
        message: 'Backend timed out.',
        isRetryable: true,
      );
    }
    return const HealthCheckResult(
      isHealthy: true,
      latencyMs: 42,
      message: 'Connected',
    );
  }

  @override
  Future<List<ForumReport>> fetchForumReports({
    String? query,
    String? category,
  }) async {
    if (throwOnFetch) {
      throw const ApiException(
        type: ApiErrorType.serverError,
        statusCode: 500,
        message: 'DB unavailable',
        isRetryable: true,
      );
    }
    if (returnEmptyList) {
      return const [];
    }
    return super.fetchForumReports(query: query, category: category);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
  });

  group('ScamScanner Branding, Home Status Pill, and Forum Preview Mode', () {
    testWidgets(
      'App title and Home greeting read ScamScanner, status pill shows Live/Offline and opens diagnostic sheet',
      (WidgetTester tester) async {
        final repo = _SwitchingForumRepo();

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              qrScanGatewayProvider.overrideWithValue(_QuietQrGateway()),
              fraudRepositoryProvider.overrideWithValue(repo),
              alertServiceProvider.overrideWithValue(
                AlertService(gateway: _SilentNotifGateway()),
              ),
            ],
            child: const UpiShieldApp(),
          ),
        );
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)),
        );
        await tester.pumpAndSettle();

        final appWidget = tester.widget<MaterialApp>(find.byType(MaterialApp));
        expect(appWidget.title, 'ScamScanner');
        expect(find.text('ScamScanner,'), findsOneWidget);

        // Compact backend status pill shows Live and opens diagnostic sheet on tap.
        expect(find.byKey(const Key('home_backend_status_pill')), findsOneWidget);
        expect(find.text('Live'), findsOneWidget);

        await tester.tap(find.byKey(const Key('home_backend_status_pill')));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('home_backend_diagnostic_sheet')),
          findsOneWidget,
        );
        expect(find.text('Connected'), findsOneWidget);
        expect(find.text('200'), findsOneWidget);
        expect(find.textContaining('/health'), findsOneWidget);

        // Offline state check
        await tester.tapAt(const Offset(10, 10));
        await tester.pumpAndSettle();
        repo.throwOnHealth = true;
        await tester.tap(find.byKey(const Key('home_backend_status_pill')));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pumpAndSettle();
        expect(find.text('Offline'), findsOneWidget);
      },
    );

    testWidgets(
      'Forum activates 5 preview posts + strip on DB error/empty, hides strip when live data returns, and supports in-memory interactions',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
          tester.view.resetViewInsets();
        });

        final repo = _SwitchingForumRepo(throwOnFetch: true);
        final router = GoRouter(
          initialLocation: '/forum',
          routes: [
            GoRoute(
              path: '/forum',
              builder: (_, _) => const ForumScreen(),
            ),
            GoRoute(
              path: '/forum/:id',
              builder: (_, state) => ThreadDetailScreen(
                reportId: state.pathParameters['id'] ?? '',
                initialReport: state.extra as ForumReport?,
              ),
            ),
          ],
        );
        addTearDown(router.dispose);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              fraudRepositoryProvider.overrideWithValue(repo),
            ],
            child: MaterialApp.router(
              theme: AppTheme.light(),
              routerConfig: router,
            ),
          ),
        );
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)),
        );
        await tester.pumpAndSettle();

        // Preview strip & Retry visible on DB failure
        expect(find.byKey(const Key('forum_preview_strip')), findsOneWidget);
        expect(find.text('Sample preview · DB unavailable'), findsOneWidget);
        expect(
          find.byKey(const Key('forum_preview_retry_button')),
          findsOneWidget,
        );

        // seed-001 (1/2) & strictly 3 footer controls
        expect(find.byKey(const Key('forum_report_card_seed-001')), findsOneWidget);
        expect(find.byKey(const Key('forum_media_count_seed-001')), findsOneWidget);
        expect(find.text('1/2'), findsOneWidget);
        final footer = find.byKey(const Key('forum_footer_seed-001'));
        expect(
          find.descendant(of: footer, matching: find.byType(InkWell)),
          findsNWidgets(3),
        );

        // In-memory upvote works
        await tester.tap(find.byKey(const Key('forum_upvote_seed-001')));
        await tester.pumpAndSettle();
        expect(find.text('143'), findsOneWidget);

        // seed-002 has 1/3 + frosted sensitive blur -> tap reveals, tap again opens InteractiveViewer lightbox
        await tester.scrollUntilVisible(
          find.byKey(const Key('forum_report_card_seed-002')),
          250,
          scrollable: find.byType(Scrollable).last,
        );
        await tester.pumpAndSettle();
        expect(find.text('1/3'), findsOneWidget);
        expect(find.text('Sensitive · Tap to view'), findsOneWidget);

        await tester.tap(find.byKey(const Key('forum_attachment_thumb_att_seed_002_1')));
        await tester.pumpAndSettle();
        expect(find.text('Sensitive · Tap to view'), findsNothing);

        await tester.tap(find.byKey(const Key('forum_attachment_thumb_att_seed_002_1')));
        await tester.pumpAndSettle();
        expect(find.byType(InteractiveViewer), findsOneWidget);
        await tester.tap(find.byKey(const Key('evidence_lightbox_close_button')));
        await tester.pumpAndSettle();

        // Scroll to seed-005 (text-only post)
        await tester.scrollUntilVisible(
          find.byKey(const Key('forum_report_card_seed-005')),
          300,
          scrollable: find.byType(Scrollable).last,
        );
        await tester.pumpAndSettle();
        expect(
          find.textContaining('Telegram part-time rating task'),
          findsOneWidget,
        );

        // Scroll back up to seed-001 and open Thread Detail -> keyboard overflow check + comment submit
        await tester.scrollUntilVisible(
          find.byKey(const Key('forum_report_card_seed-001')),
          -300,
          scrollable: find.byType(Scrollable).last,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('forum_comments_seed-001')));
        await tester.pumpAndSettle();

        tester.view.viewInsets = const FakeViewPadding(bottom: 320);
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('thread_comment_input')),
          'Preview thread comment check',
        );
        await tester.tap(find.byKey(const Key('thread_send_comment_button')));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.text('Preview thread comment check'), findsOneWidget);

        tester.view.resetViewInsets();
        await tester.pageBack();
        await tester.pumpAndSettle();

        // Switch backend to returning live records -> Retry hides preview strip completely
        repo.throwOnFetch = false;
        repo.returnEmptyList = false;
        await tester.tap(find.byKey(const Key('forum_preview_retry_button')));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('forum_preview_strip')), findsNothing);
        expect(find.byKey(const Key('forum_report_card_seed-001')), findsNothing);
        expect(find.byKey(const Key('forum_report_card_rep_001')), findsOneWidget);
      },
    );

    testWidgets(
      'Report Thread renders seed-001..seed-004 with PreviewEvidenceFrame on 360x780 and 1.3x text scale without overflow',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(360, 780);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final fakeRepo = FakeFraudRepository();
        for (final seedId in ['seed-001', 'seed-002', 'seed-003', 'seed-004']) {
          final report = ForumPreviewStore.instance.getById(seedId)!;
          await tester.pumpWidget(
            ProviderScope(
              key: UniqueKey(),
              overrides: [
                fraudRepositoryProvider.overrideWithValue(fakeRepo),
              ],
              child: MaterialApp(
                theme: AppTheme.light(),
                builder: (context, child) {
                  return MediaQuery(
                    data: MediaQuery.of(context).copyWith(
                      textScaler: const TextScaler.linear(1.3),
                    ),
                    child: child!,
                  );
                },
                home: ThreadDetailScreen(
                  reportId: report.id,
                  initialReport: report,
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull, reason: 'Overflow on $seedId');
        }
      },
    );
  });
}
