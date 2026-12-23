import 'dart:convert';

import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scam_scanner/core/notifications/alert_service.dart';
import 'package:scam_scanner/core/notifications/alert_service_provider.dart';
import 'package:scam_scanner/core/recovery/recovery_models.dart';
import 'package:scam_scanner/core/theme/daylight_stone_theme.dart';
import 'package:scam_scanner/data/models/models.dart';
import 'package:scam_scanner/data/repositories/repository_providers.dart';
import 'package:scam_scanner/features/forum/forum_screen.dart';
import 'package:scam_scanner/features/forum/thread_detail_screen.dart';
import 'package:scam_scanner/features/scan_check/scan_check_screen.dart';
import 'package:scam_scanner/features/verdict/score_breakdown_card.dart';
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

class _FakeForumMediaGateway implements ForumMediaGateway {
  _FakeForumMediaGateway(this.path);

  final String path;

  @override
  Future<String?> pickImagePath() async => path;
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

  group('Prompt 2 UI Polish Verification', () {
    testWidgets(
      'Report Thread handles simulated 320px keyboard + quick-reply chips + attached thumbnail without RenderFlex overflow',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(360, 720);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
          tester.view.resetViewInsets();
        });

        final fakeRepo = FakeFraudRepository();
        final reports = await tester.runAsync(() => fakeRepo.fetchForumReports());
        final report = reports!.first;

        await tester.pumpWidget(
          ProviderScope(
            key: UniqueKey(),
            overrides: [
              fraudRepositoryProvider.overrideWithValue(fakeRepo),
              forumMediaGatewayProvider.overrideWithValue(
                _FakeForumMediaGateway('assets/mock/evidence_bescom_sms.png'),
              ),
            ],
            child: MaterialApp(
              theme: AppTheme.light(),
              home: ThreadDetailScreen(
                reportId: report.id,
                initialReport: report,
              ),
            ),
          ),
        );
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)),
        );
        await tester.pumpAndSettle();

        // Attach a thumbnail so composer has attachment strip too.
        await tester.tap(find.byKey(const Key('thread_attach_photo_button')));
        await tester.pumpAndSettle();

        // Simulate Android soft keyboard opening (viewInsets.bottom = 320).
        tester.view.viewInsets = const FakeViewPadding(bottom: 320);
        await tester.pumpAndSettle();

        // Tap text field and enter a comment with keyboard open.
        await tester.tap(find.byKey(const Key('thread_comment_input')));
        await tester.enterText(
          find.byKey(const Key('thread_comment_input')),
          'Verified same scam call today',
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.byKey(const Key('thread_comment_input')), findsOneWidget);
      },
    );

    testWidgets(
      'Home renders Recent checks (empty and populated) cleanly without overflow on 360x720',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(360, 720);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        // 1. Empty state
        await tester.pumpWidget(
          ProviderScope(
            key: UniqueKey(),
            overrides: [
              qrScanGatewayProvider.overrideWithValue(_QuietQrGateway()),
              fraudRepositoryProvider.overrideWithValue(FakeFraudRepository()),
              alertServiceProvider.overrideWithValue(
                AlertService(gateway: _SilentNotifGateway()),
              ),
            ],
            child: const UpiShieldApp(),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('home_recent_checks_section')), findsOneWidget);
        expect(find.byKey(const Key('home_recent_empty_card')), findsOneWidget);
        expect(
          find.text('No checks yet — scan a QR or paste a link'),
          findsOneWidget,
        );
        expect(find.byKey(const Key('home_emergency_1930_strip')), findsOneWidget);
        expect(tester.takeException(), isNull);

        // 2. Populated state
        final seeded = [
          ScanHistoryEntry(
            id: 'h1',
            kind: 'QR',
            title: 'besc0m@okaxis',
            subtitle: '₹4850',
            riskScore: 88,
            createdAt: DateTime.now().subtract(const Duration(minutes: 4)),
          ),
          ScanHistoryEntry(
            id: 'h2',
            kind: 'QR',
            title: 'chaispot.upi@okicici',
            subtitle: '₹40',
            riskScore: 12,
            createdAt: DateTime.now().subtract(const Duration(hours: 2)),
          ),
        ];
        FlutterSecureStorage.setMockInitialValues({
          'upi_shield_scan_history_json': jsonEncode(
            seeded.map((e) => e.toJson()).toList(),
          ),
        });

        await tester.pumpWidget(
          ProviderScope(
            key: UniqueKey(),
            overrides: [
              qrScanGatewayProvider.overrideWithValue(_QuietQrGateway()),
              fraudRepositoryProvider.overrideWithValue(FakeFraudRepository()),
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

        expect(find.byKey(const Key('home_recent_list_card')), findsOneWidget);
        expect(find.text('besc0m@okaxis'), findsOneWidget);
        expect(find.text('High'), findsOneWidget);
        expect(find.text('Low'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Forum feed uses Daylight Stone canvas/white rows with strictly 3 footer controls',
      (WidgetTester tester) async {
        final fakeRepo = FakeFraudRepository();
        await tester.pumpWidget(
          ProviderScope(
            key: UniqueKey(),
            overrides: [
              fraudRepositoryProvider.overrideWithValue(fakeRepo),
            ],
            child: MaterialApp(
              theme: AppTheme.light(),
              home: const ForumScreen(),
            ),
          ),
        );
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)),
        );
        await tester.pumpAndSettle();

        final scaffold = tester.widget<Scaffold>(find.byType(Scaffold));
        expect(scaffold.backgroundColor, AppColors.canvas);

        final footerFinder = find.byKey(const Key('forum_footer_rep_001'));
        expect(footerFinder, findsOneWidget);
        final inkWellsInFooter = find.descendant(
          of: footerFinder,
          matching: find.byType(InkWell),
        );
        expect(inkWellsInFooter, findsNWidgets(3));
      },
    );

    testWidgets(
      'Score math uses high-risk tint for 100/100, hides raw IDs until Technical signals expands, and shows unified threshold marker',
      (WidgetTester tester) async {
        const breakdown = ScoreBreakdown(
          baseScore: 0,
          factors: [
            ScoreFactor(
              id: 'BRAND_HOMOGLYPH',
              category: ScoreFactorCategory.rule,
              label: "Lookalike VPA ('besc0m' vs 'bescom')",
              rawSignal: 'besc0m vs bescom',
              weightOrPoints: 50,
              direction: ScoreFactorDirection.increase,
              source: ScoreFactorSource.apiVerified,
            ),
            ScoreFactor(
              id: 'WHATSAPP_ACTIVE_CALL',
              category: ScoreFactorCategory.context,
              label: 'Active call while opening link',
              rawSignal: 'is_active_call = true',
              weightOrPoints: 54,
              direction: ScoreFactorDirection.increase,
              source: ScoreFactorSource.localHeuristic,
            ),
          ],
          clampedTotal: 100,
          riskTier: RiskTier.high,
          actionReason: 'High scam risk detected.',
          scoringSourceLabel: 'Live API Breakdown',
          isExactApiBreakdown: true,
          rawSignals: {'vpa': 'besc0m@okaxis'},
        );

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: Scaffold(
              body: SingleChildScrollView(
                child: ScoreBreakdownCard(
                  breakdown: breakdown,
                  initiallyExpanded: true,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // High-risk 100/100 pill uses dangerText (#C0342B), never green.
        final scoreText = tester.widget<Text>(
          find.descendant(
            of: find.byKey(const Key('verdict_score_math_pill')),
            matching: find.text('100 / 100'),
          ),
        );
        expect(scoreText.style?.color, AppColors.dangerText);

        // Concise equation + unified threshold marker visible; raw IDs hidden.
        expect(
          find.text('Base 0 + Rules +50 + Context +54 = 104 (capped at 100)'),
          findsOneWidget,
        );
        expect(find.byKey(const Key('verdict_threshold_marker')), findsOneWidget);
        expect(find.textContaining('BRAND_HOMOGLYPH'), findsNothing);
        expect(find.textContaining('MOCK_SCENARIO'), findsNothing);

        // Expanding "Technical signals" reveals raw IDs and JSON.
        await tester.tap(find.byKey(const Key('verdict_raw_signals_toggle')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('verdict_raw_signals_inspector')), findsOneWidget);
        expect(find.textContaining('BRAND_HOMOGLYPH'), findsOneWidget);
      },
    );
  });
}
