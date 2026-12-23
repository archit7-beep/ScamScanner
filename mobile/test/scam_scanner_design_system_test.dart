import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scam_scanner/core/theme/carbon_folio_theme.dart';
import 'package:scam_scanner/core/widgets/action_confirmation_overlay.dart';
import 'package:scam_scanner/core/widgets/floating_pill_dock.dart';
import 'package:scam_scanner/data/models/models.dart';
import 'helpers/fake_fraud_repository.dart';
import 'package:scam_scanner/data/repositories/repository_providers.dart';
import 'package:scam_scanner/features/forum/forum_screen.dart';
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

class _HighCountMockRepo extends FakeFraudRepository {
  @override
  Future<List<ForumReport>> fetchForumReports({
    String? query,
    String? category,
  }) async {
    return [
      ForumReport(
        id: 'rep_big',
        maskedReporter: 'a***b@okaxis',
        payeeVpa: 'kiosk.scam@ybl',
        payeeName: 'Fake Helpline',
        amountInr: 2500,
        category: 'QR Phish',
        description: 'Sent QR disguised as refund',
        utrMasked: '1234****5678',
        communityStatus: CommunityStatus.evidenceWeightedBlock,
        reportCount: 9,
        upvotes: 1200,
        corroborations: 6,
        disputes: 0,
        commentCount: 4,
        createdAt: DateTime(2026, 12, 23, 12, 0),
        attachments: [
          ForumAttachment.fromPathOrUrl(
            id: 'att_big_1',
            pathOrUrl: 'assets/mock/evidence_bescom_sms.png',
            caption: 'Screen 1',
          ),
          ForumAttachment.fromPathOrUrl(
            id: 'att_big_2',
            pathOrUrl: 'assets/mock/evidence_kyc_receipt.png',
            caption: 'Screen 2',
          ),
        ],
      ),
    ];
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
  });

  group('Carbon Folio design system & components', () {
    test('formatCompactCount formats social counts accurately', () {
      expect(formatCompactCount(12), '12');
      expect(formatCompactCount(999), '999');
      expect(formatCompactCount(1200), '1.2K');
      expect(formatCompactCount(758900), '758.9K');
      expect(formatCompactCount(1000000), '1M');
    });

    testWidgets(
      'App shell uses CarbonBottomRail across CHECK, FORUM, SETTINGS and Settings has zero Google/doodle UI',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(1080, 2400);
        tester.view.devicePixelRatio = 2.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.runAsync(() async {
          await rootBundle.loadString('assets/mock/scenarios.json');
          await rootBundle.loadString('assets/mock/forum_seed.json');
        });

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              qrScanGatewayProvider.overrideWithValue(_StubQrScanGateway()),
            ],
            child: const UpiShieldApp(),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byType(FloatingPillDock), findsOneWidget);
        expect(find.byKey(const Key('floating_pill_dock')), findsOneWidget);
        expect(find.byKey(const Key('dock_indicator_home')), findsOneWidget);

        await tester.tap(find.byKey(const Key('dock_tab_forum')));
        await tester.pump();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 40)),
        );
        await tester.pumpAndSettle();
        expect(find.text('Forum'), findsOneWidget);
        expect(find.byKey(const Key('dock_indicator_forum')), findsOneWidget);

        await tester.tap(find.byKey(const Key('dock_tab_settings')));
        await tester.pumpAndSettle();
        expect(find.text('Continue with Google'), findsNothing);
        expect(find.text('Settings'), findsOneWidget);
        expect(find.text('Data & Protection'), findsOneWidget);
        expect(find.text('Preferences'), findsOneWidget);
        expect(find.text('Safety Disclosures'), findsOneWidget);
        expect(find.text('Create Profile'), findsOneWidget);
        expect(
          find.byKey(const Key('dock_indicator_settings')),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'Forum post shows strictly 3 footer controls, 1.2K compact upvote formatting, and 1/N badge opening lightbox',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(1080, 2400);
        tester.view.devicePixelRatio = 2.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              fraudRepositoryProvider.overrideWithValue(_HighCountMockRepo()),
            ],
            child: MaterialApp(
              theme: AppTheme.carbon(),
              home: const ForumScreen(),
            ),
          ),
        );
        await tester.pump();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)),
        );
        await tester.pumpAndSettle();

        expect(find.text('1.2K'), findsOneWidget);
        expect(find.text('4 comments'), findsOneWidget);
        expect(find.text('Share'), findsOneWidget);
        expect(find.text('1/2'), findsOneWidget);
        expect(
          find.descendant(
            of: find.byKey(const Key('forum_footer_rep_big')),
            matching: find.textContaining('Dispute'),
          ),
          findsNothing,
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('forum_footer_rep_big')),
            matching: find.textContaining('Check Risk'),
          ),
          findsNothing,
        );

        await tester.tap(find.byKey(const Key('forum_attachment_thumb_att_big_1')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('evidence_lightbox_screen')), findsOneWidget);
        expect(find.byType(InteractiveViewer), findsWidgets);
      },
    );

    testWidgets(
      'Single-stroke confirmation veil renders Proceeding., Marked safe., Confirmed fraud. and completes cleanly',
      (WidgetTester tester) async {
        for (final entry in [
          (
            variant: ConfirmationOverlayVariant.proceedSafe,
            headline: 'Proceeding.',
            title: 'Safe to Proceed',
          ),
          (
            variant: ConfirmationOverlayVariant.markSafe,
            headline: 'Marked safe.',
            title: 'Marked as Safe',
          ),
          (
            variant: ConfirmationOverlayVariant.confirmFraud,
            headline: 'Confirmed fraud.',
            title: 'Fraud Confirmed',
          ),
        ]) {
          var completed = false;
          await tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.carbon(),
              home: Scaffold(
                body: ActionConfirmationOverlay(
                  key: ValueKey(entry.variant),
                  variant: entry.variant,
                  title: entry.title,
                  subtitle: 'Single-stroke forensic veil verification',
                  footerText: 'Done',
                  hapticsEnabled: false,
                  duration: const Duration(milliseconds: 120),
                  onComplete: () => completed = true,
                ),
              ),
            ),
          );

          await tester.pump(const Duration(milliseconds: 40));
          expect(find.text(entry.headline), findsOneWidget);
          expect(
            find.byKey(Key('rubber_stamp_label_${entry.variant.name}')),
            findsOneWidget,
          );

          await tester.pump(const Duration(milliseconds: 140));
          expect(completed, isTrue);
        }
      },
    );
  });
}
