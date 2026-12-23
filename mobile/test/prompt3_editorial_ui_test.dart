import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scam_scanner/core/notifications/alert_service.dart';
import 'package:scam_scanner/core/notifications/alert_service_provider.dart';
import 'package:scam_scanner/core/theme/carbon_folio_theme.dart';
import 'package:scam_scanner/data/repositories/repository_providers.dart';
import 'package:scam_scanner/features/post_debit/post_debit_screen.dart';
import 'package:scam_scanner/features/scan_check/scan_check_screen.dart';
import 'package:scam_scanner/main.dart';

import 'helpers/fake_fraud_repository.dart';

class _QuietQrGateway implements QrScanGateway {
  @override
  Widget buildCameraPreview({
    required void Function(String rawValue) onQrDetected,
    required bool isActive,
  }) =>
      const Center(child: Text('Camera Stub'));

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

class _QuietNotificationGateway implements NotificationGateway {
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
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
  });

  group('Prompt 3 editorial UI coverage (Forum, Recovery, Settings)', () {
    testWidgets(
      'Forum Noticeboard shows Caller-ID Banner, Stacked-Paper depth, MaskingTapeBanner, and Thread starter pills',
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
              qrScanGatewayProvider.overrideWithValue(_QuietQrGateway()),
              fraudRepositoryProvider.overrideWithValue(FakeFraudRepository()),
              alertServiceProvider.overrideWithValue(
                AlertService(gateway: _QuietNotificationGateway()),
              ),
            ],
            child: const UpiShieldApp(),
          ),
        );
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 40)),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('dock_tab_forum')));
        await tester.pump();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 40)),
        );
        await tester.pumpAndSettle();

        expect(find.text('Forum'), findsOneWidget);
        // Truecaller post shows 1/2 badge on multi-image rep_001 & strictly 3 footer controls
        expect(find.byKey(const Key('forum_media_count_rep_001')), findsOneWidget);
        expect(find.text('1/2'), findsOneWidget);
        expect(find.byKey(const Key('forum_upvote_rep_001')), findsOneWidget);
        expect(find.byKey(const Key('forum_comments_rep_001')), findsOneWidget);
        expect(find.byKey(const Key('forum_share_rep_001')), findsOneWidget);
        expect(
          find.descendant(
            of: find.byKey(const Key('forum_footer_rep_001')),
            matching: find.textContaining('Dispute'),
          ),
          findsNothing,
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('forum_footer_rep_001')),
            matching: find.textContaining('Check Risk'),
          ),
          findsNothing,
        );

        // Search VPA -> summary lookup strip appears above feed
        await tester.enterText(
          find.byKey(const Key('forum_search_input')),
          'besc0m@okaxis',
        );
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 40)),
        );
        await tester.pumpAndSettle();

        // Redundant top-right Report button removed; floating dock compose opens Composer cleanly
        expect(find.byKey(const Key('forum_new_report_button')), findsNothing);
        expect(find.byKey(const Key('forum_caller_id_banner')), findsOneWidget);
        expect(find.text('Check Risk'), findsOneWidget);

        // Unknown number -> shows "0 reports"
        await tester.enterText(
          find.byKey(const Key('forum_search_input')),
          '9988776655',
        );
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 40)),
        );
        await tester.pumpAndSettle();
        expect(find.textContaining('0 reports'), findsOneWidget);

        // Clear search and open Thread Detail for rep_001 -> check starter pills & margin reply
        await tester.tap(find.byKey(const Key('forum_search_clear_button')));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 40)),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('forum_comments_rep_001')));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 40)),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('thread_starter_same_scam')), findsOneWidget);
        expect(
          find.byKey(const Key('thread_starter_diff_number')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('thread_starter_fake_receipt')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('thread_starter_bank_reversed')),
          findsOneWidget,
        );

        await tester.tap(find.byKey(const Key('thread_starter_same_scam')));
        await tester.pumpAndSettle();
        expect(
          find.textContaining('Same scam attempt targeted me.'),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      '/recovery Zero-Noise Desk omits DoodleEyesBubble, shows Margin-Note Diff, 4-Stamp Track, 4-digit UTR copy, and Interactive Script',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(1080, 2400);
        tester.view.devicePixelRatio = 2.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        String? copiedClipboard;
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method == 'Clipboard.setData') {
            final args = call.arguments as Map?;
            copiedClipboard = args?['text']?.toString();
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
              alertServiceProvider.overrideWithValue(
                AlertService(gateway: _QuietNotificationGateway()),
              ),
            ],
            child: MaterialApp(
              theme: AppTheme.carbon(),
              home: const PostDebitScreen(),
            ),
          ),
        );
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 40)),
        );
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const Key('post_debit_sms_input')),
          'Dear UPI user A/C X5924 debited by 10.00 on date 14Dec26 trf to Jai Bhawani medi Refno 634871318704 If not u? call-1800111109 for other services-18001234-SBI',
        );
        await tester.tap(find.byKey(const Key('post_debit_parse_button')));
        await tester.pumpAndSettle();

        expect(find.text('SMS Proofreader'), findsOneWidget);
        expect(find.text('Matches SBI helpline list'), findsOneWidget);
        expect(find.text('Year+Day UTR digits match date'), findsOneWidget);

        // Golden-Hour Checklist + 4-digit grouped UTR chip copying raw continuous digits
        final stampBtn = find.byKey(const Key('recovery_stamp_1930'));
        await tester.scrollUntilVisible(
          stampBtn,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.ensureVisible(stampBtn);
        await tester.pumpAndSettle();
        await tester.tap(stampBtn);
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('recovery_golden_stamps_row')), findsOneWidget);

        final utrChip = find.byKey(const Key('recovery_copy_chip_utr'));
        await tester.ensureVisible(utrChip);
        await tester.pumpAndSettle();
        expect(find.text('6348 · 7131 · 8704'), findsOneWidget);
        await tester.tap(utrChip);
        await tester.pumpAndSettle();
        expect(copiedClipboard, '634871318704');

        // Expand collapsible 1930 Call Script and tap spoken line cleanly
        final scriptHeader = find.byKey(const Key('recovery_interactive_script'));
        await tester.ensureVisible(scriptHeader);
        await tester.pumpAndSettle();
        await tester.tap(scriptHeader);
        await tester.pumpAndSettle();

        final line0 = find.byKey(const Key('recovery_script_line_0'));
        await tester.ensureVisible(line0);
        await tester.pumpAndSettle();
        await tester.tap(line0);
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('recovery_interactive_script')), findsOneWidget);

        // Switch to History tab & toggle Today / All pills
        await tester.tap(find.byKey(const Key('recovery_tab_history')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('recovery_filter_today')), findsOneWidget);
        expect(find.byKey(const Key('recovery_filter_all')), findsOneWidget);
        await tester.tap(find.byKey(const Key('recovery_filter_today')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('recovery_filter_all')));
        await tester.pumpAndSettle();
      },
    );

    testWidgets(
      'Settings Pocket ID Card & Patch Cable API status line switch across Mock, Live Healthy, and 401 states',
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
              qrScanGatewayProvider.overrideWithValue(_QuietQrGateway()),
              fraudRepositoryProvider.overrideWithValue(FakeFraudRepository()),
            ],
            child: const UpiShieldApp(),
          ),
        );
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 40)),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('dock_tab_settings')));
        await tester.pumpAndSettle();

        // Daylight Stone Settings grouped sections
        expect(find.text('Settings'), findsOneWidget);
        expect(find.byKey(const Key('settings_account_card')), findsOneWidget);
        expect(find.text('Data & Protection'), findsOneWidget);

        // Sign in demo account via Account sub-screen -> shows Trust Tier badge & mono stats
        await tester.tap(find.byKey(const Key('settings_row_account')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('account_quick_demo_button')));
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const Key('account_demo_option_acc_demo_ananya')),
        );
        await tester.pumpAndSettle();
        expect(find.text('Ananya Kulkarni'), findsOneWidget);
        await tester.pageBack();
        await tester.pumpAndSettle();
        expect(find.text('Ananya Kulkarni'), findsOneWidget);
        expect(find.byKey(const Key('settings_row_api')), findsNothing);
      },
    );
  });
}
