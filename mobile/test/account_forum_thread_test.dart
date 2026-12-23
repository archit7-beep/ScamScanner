import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scam_scanner/core/notifications/alert_service.dart';
import 'package:scam_scanner/core/notifications/alert_service_provider.dart';
import 'package:scam_scanner/core/parsers/receipt_ocr_parser.dart';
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
  }) {
    return const Center(child: Text('Stub Camera'));
  }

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

class _FakeReceiptOcrGateway implements ReceiptOcrGateway {
  _FakeReceiptOcrGateway(this.result);
  final ReceiptOcrResult? result;

  @override
  Future<ReceiptOcrResult?> pickAndRecognizeReceipt() async => result;
}

class _StubNotificationGateway implements NotificationGateway {
  @override
  Future<bool?> initialize({
    required InitializationSettings settings,
    DidReceiveNotificationResponseCallback? onDidReceiveNotificationResponse,
  }) async =>
      true;

  @override
  Future<void> createAndroidChannel(AndroidNotificationChannel channel) async {}

  @override
  Future<bool?> requestAndroidNotificationsPermission() async => true;

  @override
  Future<bool?> areAndroidNotificationsEnabled() async => false;

  @override
  Future<void> show({
    required int id,
    String? title,
    String? body,
    NotificationDetails? notificationDetails,
    String? payload,
  }) async {}
}

class _FakeForumMediaGateway implements ForumMediaGateway {
  _FakeForumMediaGateway(this.paths);

  final List<String> paths;
  int _idx = 0;

  @override
  Future<String?> pickImagePath() async {
    if (_idx >= paths.length) return null;
    return paths[_idx++];
  }
}

Future<void> _prewarmAssets(WidgetTester tester) async {
  await tester.runAsync(() async {
    await rootBundle.loadString('assets/mock/scenarios.json');
    await rootBundle.loadString('assets/mock/forum_seed.json');
    await rootBundle.loadString('assets/mock/mule_graph_seed.json');
    await rootBundle.load('assets/mock/evidence_bescom_sms.png');
    await rootBundle.load('assets/mock/evidence_digital_arrest.png');
    await rootBundle.load('assets/mock/evidence_kyc_receipt.png');
    await rootBundle.load('assets/mock/evidence_task_qr.png');
  });
}

void main() {
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
  });

  group('Account, 1-vote-per-account, and anti-brigading unit tests', () {
    test('maskContactInput masks phone and email without leaking raw PII', () {
      expect(maskContactInput('9876543210'), '98******10');
      expect(maskContactInput('+919876543210'), '98******10');
      expect(maskContactInput('kavya@example.in'), 'k***a@example.in');
      expect(maskContactInput('r***n@inbox.in'), 'r***n@inbox.in');
    });

    test('FakeFraudRepository enforces 1 vote per accountId independently', () async {
      final repo = FakeFraudRepository();
      final reports = await repo.fetchForumReports();
      final initial = reports.firstWhere((r) => r.id == 'rep_001');
      expect(initial.upvotes, 14);

      final afterAnanya = await repo.voteForumReport(
        reportId: 'rep_001',
        vote: VoteType.upvote,
        accountId: 'acc_demo_ananya',
      );
      expect(afterAnanya.upvotes, 15);
      expect(afterAnanya.voteForAccount('acc_demo_ananya'), VoteType.upvote);
      expect(afterAnanya.voteForAccount('acc_demo_rohan'), isNull);

      final afterRohan = await repo.voteForumReport(
        reportId: 'rep_001',
        vote: VoteType.upvote,
        accountId: 'acc_demo_rohan',
      );
      expect(afterRohan.upvotes, 16);
      expect(afterRohan.voteForAccount('acc_demo_ananya'), VoteType.upvote);
      expect(afterRohan.voteForAccount('acc_demo_rohan'), VoteType.upvote);

      final afterAnanyaSwitch = await repo.voteForumReport(
        reportId: 'rep_001',
        vote: VoteType.corroborate,
        accountId: 'acc_demo_ananya',
      );
      expect(afterAnanyaSwitch.upvotes, 15);
      expect(afterAnanyaSwitch.corroborations, initial.corroborations + 1);
      expect(afterAnanyaSwitch.voteForAccount('acc_demo_rohan'), VoteType.upvote);
    });

    test('FakeFraudRepository caps nested replies cleanly at 1 level', () async {
      final repo = FakeFraudRepository();
      await repo.fetchForumReports();

      final top = await repo.submitForumComment(
        const ForumCommentDraft(
          reportId: 'rep_004',
          accountId: 'acc_demo_ananya',
          authorDisplayName: 'Ananya Kulkarni',
          body: 'Top-level pattern note',
        ),
      );
      final reply1 = await repo.submitForumComment(
        ForumCommentDraft(
          reportId: 'rep_004',
          parentCommentId: top.id,
          accountId: 'acc_demo_rohan',
          authorDisplayName: 'Rohan Mehta',
          body: 'First-level reply',
        ),
      );
      final replyToReply = await repo.submitForumComment(
        ForumCommentDraft(
          reportId: 'rep_004',
          parentCommentId: reply1.id,
          accountId: 'acc_demo_ananya',
          authorDisplayName: 'Ananya Kulkarni',
          body: 'Replying to a reply collapses cleanly to top parent',
        ),
      );

      expect(reply1.parentCommentId, top.id);
      expect(replyToReply.parentCommentId, top.id);
    });
  });

  group('Settings Account + Truecaller Forum + Lightbox widget tests', () {
    testWidgets(
      'creates/edits/anonymizes profile and switching demo accounts enforces 1 vote per account',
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
              qrScanGatewayProvider.overrideWithValue(_StubQrScanGateway()),
              fraudRepositoryProvider.overrideWithValue(FakeFraudRepository()),
            ],
            child: const UpiShieldApp(),
          ),
        );
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)),
        );
        await tester.pumpAndSettle();

        // 1. Go to Settings -> Signed-Out hero state with Local Demo Profile
        await tester.tap(find.byKey(const Key('dock_tab_settings')));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('settings_account_card')),
          findsOneWidget,
        );
        expect(find.text('Continue with Google'), findsNothing);
        expect(find.text('Create Profile'), findsOneWidget);
        expect(find.text('Manage'), findsOneWidget);

        // 2. Create a local profile with raw phone (masked on save)
        await tester.tap(find.byKey(const Key('settings_create_profile_button')));
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const Key('account_form_name_field')),
          'Kavya Nair',
        );
        await tester.enterText(
          find.byKey(const Key('account_form_contact_field')),
          '9876543210',
        );
        await tester.ensureVisible(
          find.byKey(const Key('account_create_submit_button')),
        );
        await tester.tap(find.byKey(const Key('account_create_submit_button')));
        await tester.pumpAndSettle();

        expect(find.text('Kavya Nair'), findsOneWidget);

        // Open /settings/account sub-screen for full stats, edit, anonymity, and demo switching
        await tester.tap(find.byKey(const Key('settings_row_account')));
        await tester.pumpAndSettle();
        expect(find.textContaining('98******10'), findsOneWidget);
        expect(find.text('Helpful'), findsOneWidget);

        // 3. Edit Profile name
        await tester.tap(find.byKey(const Key('account_edit_button')));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('account_form_name_field')),
          'Kavya R.',
        );
        await tester.ensureVisible(
          find.byKey(const Key('account_create_submit_button')),
        );
        await tester.tap(find.byKey(const Key('account_create_submit_button')));
        await tester.pumpAndSettle();
        expect(find.text('Kavya R.'), findsOneWidget);

        // 4. Toggle anonymity masking
        await tester.tap(find.byKey(const Key('account_anonymity_switch')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('account_anonymous_preview_text')),
          findsOneWidget,
        );
        expect(
          find.textContaining('Posting publicly as Community Member #'),
          findsOneWidget,
        );

        // 5. Switch to Demo Account 1 (Ananya), return & vote on rep_001 in Forum
        await tester.tap(find.byKey(const Key('account_switch_demo_button')));
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const Key('account_demo_option_acc_demo_ananya')),
        );
        await tester.pumpAndSettle();
        expect(find.text('Ananya Kulkarni'), findsOneWidget);

        await tester.pageBack();
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('dock_tab_forum')));
        await tester.pump();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)),
        );
        await tester.pumpAndSettle();

        expect(
          find.descendant(
            of: find.byKey(const Key('forum_upvote_rep_001')),
            matching: find.text('14'),
          ),
          findsOneWidget,
        );
        await tester.tap(find.byKey(const Key('forum_upvote_rep_001')));
        await tester.pumpAndSettle();
        expect(
          find.descendant(
            of: find.byKey(const Key('forum_upvote_rep_001')),
            matching: find.text('15'),
          ),
          findsOneWidget,
        );

        // 6. Switch to Demo Account 2 (Rohan) -> gets his own independent vote (15 -> 16)
        await tester.tap(find.byKey(const Key('dock_tab_settings')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('settings_row_account')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('account_switch_demo_button')));
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const Key('account_demo_option_acc_demo_rohan')),
        );
        await tester.pumpAndSettle();
        expect(find.text('Rohan Mehta'), findsOneWidget);

        await tester.pageBack();
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('dock_tab_forum')));
        await tester.pump();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('forum_upvote_rep_001')));
        await tester.pumpAndSettle();
        expect(
          find.descendant(
            of: find.byKey(const Key('forum_upvote_rep_001')),
            matching: find.text('16'),
          ),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'opens attachment InteractiveViewer lightbox, submits comment + 1-level reply, and supports 1-3 composer attachments',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(1080, 2400);
        tester.view.devicePixelRatio = 2.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await _prewarmAssets(tester);

        final fakeMedia = _FakeForumMediaGateway(
          [
            'assets/mock/evidence_digital_arrest.png',
            'assets/mock/evidence_bescom_sms.png',
            'assets/mock/evidence_kyc_receipt.png',
          ],
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              qrScanGatewayProvider.overrideWithValue(_StubQrScanGateway()),
              fraudRepositoryProvider.overrideWithValue(FakeFraudRepository()),
              alertServiceProvider.overrideWithValue(
                AlertService(gateway: _StubNotificationGateway()),
              ),
              forumMediaGatewayProvider.overrideWithValue(fakeMedia),
              receiptOcrGatewayProvider.overrideWithValue(
                _FakeReceiptOcrGateway(null),
              ),
            ],
            child: const UpiShieldApp(),
          ),
        );
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)),
        );
        await tester.pumpAndSettle();

        // Go to Forum
        await tester.tap(find.byKey(const Key('dock_tab_forum')));
        await tester.pump();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)),
        );
        await tester.pumpAndSettle();

        // 1. Multi-image 1/2 badge + InteractiveViewer + PageView lightbox
        expect(find.byKey(const Key('forum_media_count_rep_001')), findsOneWidget);
        expect(find.text('1/2'), findsOneWidget);

        // Tapping att_001_a preview opens InteractiveViewer + PageView lightbox
        await tester.tap(find.byKey(const Key('forum_attachment_thumb_att_001_a')));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('evidence_lightbox_screen')), findsOneWidget);
        expect(find.byType(InteractiveViewer), findsWidgets);
        expect(find.byType(PageView), findsOneWidget);
        expect(
          find.text('Redacted SMS threatening power cut within 2 hours'),
          findsOneWidget,
        );

        // Swipe PageView horizontally to 2nd attachment
        await tester.drag(
          find.byKey(const Key('evidence_lightbox_pageview')),
          const Offset(-400, 0),
        );
        await tester.pumpAndSettle();
        expect(
          find.text('Masked mandate attempt screenshot'),
          findsOneWidget,
        );

        // Close lightbox
        await tester.tap(
          find.byKey(const Key('evidence_lightbox_close_button')),
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('evidence_lightbox_screen')), findsNothing);

        // 2. Open Thread Detail Screen for rep_001
        await tester.tap(find.byKey(const Key('forum_comments_rep_001')));
        await tester.pump();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)),
        );
        await tester.pumpAndSettle();

        expect(find.text('Report Thread'), findsOneWidget);
        expect(find.textContaining('Anti-Brigading Guard'), findsOneWidget);
        expect(
          find.textContaining('Lookalike character 0 instead of o'),
          findsOneWidget,
        );

        // Submit new top-level comment with attached photo + "Happened to me too" chip
        await tester.tap(
          find.byKey(const Key('thread_attach_photo_button')),
        );
        await tester.pumpAndSettle();

        await tester.ensureVisible(
          find.byKey(const Key('thread_happened_to_me_chip')),
        );
        await tester.tap(
          find.byKey(const Key('thread_happened_to_me_chip')),
        );
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const Key('thread_comment_input')),
          'Also got this same SMS today at noon.',
        );
        await tester.pump();
        await tester.tap(
          find.byKey(const Key('thread_send_comment_button')),
        );
        await tester.pump();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pumpAndSettle();

        final newCommentFinder = find.text(
          'Also got this same SMS today at noon.',
        );
        await tester.scrollUntilVisible(
          newCommentFinder,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        expect(newCommentFinder, findsOneWidget);
        expect(find.text('Same scam happened to me'), findsWidgets);

        // Submit 1-level Reply to seeded parent cmt_001_1
        final replyBtn = find.byKey(const Key('thread_reply_button_cmt_001_1'));
        await tester.scrollUntilVisible(
          replyBtn,
          -200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(replyBtn);
        await tester.pumpAndSettle();
        expect(find.text('Replying to Ananya Kulkarni'), findsOneWidget);

        await tester.enterText(
          find.byKey(const Key('thread_comment_input')),
          'Confirmed BBPS biller ID is missing on this handle.',
        );
        await tester.pump();
        await tester.tap(
          find.byKey(const Key('thread_send_comment_button')),
        );
        await tester.pump();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pumpAndSettle();

        final replyTextFinder = find.text(
          'Confirmed BBPS biller ID is missing on this handle.',
        );
        await tester.scrollUntilVisible(
          replyTextFinder,
          150,
          scrollable: find.byType(Scrollable).first,
        );
        expect(replyTextFinder, findsOneWidget);

        // Go back to Forum and verify 1-3 attachments inside Report Composer
        await tester.pageBack();
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('dock_action_button')));
        await tester.pumpAndSettle();

        expect(find.text('Add Photo (0/3)'), findsOneWidget);
        await tester.tap(
          find.byKey(const Key('forum_attach_screenshot_button')),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const Key('forum_attach_screenshot_button')),
        );
        await tester.pumpAndSettle();
        expect(find.text('Add Photo (2/3)'), findsOneWidget);

        // Remove first attached screenshot -> drops back to 1/3
        await tester.tap(find.byKey(const Key('forum_attachment_remove_0')));
        await tester.pumpAndSettle();
        expect(find.text('Add Photo (1/3)'), findsOneWidget);

        // Close composer and verify Check Risk inside Thread Detail navigates to Verdict
        await tester.tap(
          find.byKey(const Key('forum_composer_close_button')),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('forum_comments_rep_001')));
        await tester.pump();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)),
        );
        await tester.pumpAndSettle();

        // Tap sensitive thumbnail att_001_b to reveal blur, then open Check Risk
        await tester.tap(find.byKey(const Key('forum_attachment_thumb_att_001_b')));
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('thread_check_risk_button')));
        await tester.pump();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)),
        );
        await tester.pumpAndSettle();
        expect(find.text('Verdict'), findsOneWidget);
      },
    );
  });
}
