import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';
import 'package:scam_scanner/core/parsers/receipt_ocr_parser.dart';
import 'package:scam_scanner/data/repositories/repository_providers.dart';
import 'package:scam_scanner/features/dossier_1930/dossier_screen.dart';
import 'package:scam_scanner/features/forum/forum_screen.dart';
import 'package:scam_scanner/features/scan_check/scan_check_screen.dart';
import 'package:scam_scanner/main.dart';

import 'helpers/fake_fraud_repository.dart';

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

class _FakeDossierShareGateway implements DossierShareGateway {
  @override
  Future<ShareResult> sharePdf({
    required Uint8List bytes,
    required String fileName,
    required String subject,
    required String text,
  }) async {
    return const ShareResult('dossier.pdf', ShareResultStatus.success);
  }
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

  group('PostDebitScreen widget tests', () {
    testWidgets(
      'ignores pre-debit/credit/OTP SMS, parses valid debit, tags occupation, and opens pre-filled 1930 dossier',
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
              dossierShareGatewayProvider.overrideWithValue(
                _FakeDossierShareGateway(),
              ),
            ],
            child: const UpiShieldApp(),
          ),
        );
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('home_tile_check_sms')));
        await tester.pumpAndSettle();

        expect(find.text('Recovery & 1930'), findsOneWidget);

        final smsInput = find.byKey(const Key('post_debit_sms_input'));
        final parseBtn = find.byKey(const Key('post_debit_parse_button'));

        // 1. Pre-debit AutoPay reminder must be ignored.
        await tester.enterText(
          smsInput,
          'Rs.1999 will be debited from A/c XX4321 on 23-Dec for UPI Mandate.',
        );
        await tester.tap(parseBtn);
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('post_debit_ignored_banner')), findsOneWidget);
        expect(find.text('SMS Ignored (Not a Confirmed Debit)'), findsOneWidget);

        // 2. Credit message must be ignored.
        await tester.enterText(
          smsInput,
          'Rs.500.00 credited to A/c XX4321 via UPI.',
        );
        await tester.tap(parseBtn);
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('post_debit_ignored_banner')), findsOneWidget);

        // 3. OTP message must be ignored.
        await tester.enterText(
          smsInput,
          'Your OTP for UPI transaction is 482910. Do not share.',
        );
        await tester.tap(parseBtn);
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('post_debit_ignored_banner')), findsOneWidget);

        // 4. Valid debit SMS populates editable review fields.
        await tester.enterText(
          smsInput,
          'Rs.4850.00 debited from HDFC A/c XX4321 on 21-12-26 to VPA besc0m@okaxis. UPI Ref No: 435698765432.',
        );
        await tester.tap(parseBtn);
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('post_debit_ignored_banner')), findsNothing);
        expect(find.text('4850'), findsWidgets);
        expect(find.text('435698765432'), findsWidgets);
        expect(find.text('besc0m@okaxis'), findsWidgets);

        // 5. Add note and submit 1-tap Suspicious occupation tag.
        final noteField = find.byKey(const Key('post_debit_note_field'));
        await tester.scrollUntilVisible(
          noteField,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.enterText(noteField, 'Caller threatened power cut');

        final suspiciousChip = find.byKey(
          const Key('occupation_chip_SUSPICIOUS'),
        );
        await tester.ensureVisible(suspiciousChip);
        await tester.tap(suspiciousChip);
        await tester.pumpAndSettle();

        expect(find.text('Tagged as Suspicious.'), findsOneWidget);

        // 6. Generate 1930 Dossier opens pre-filled Dossier1930Screen.
        final dossierBtn = find.byKey(
          const Key('post_debit_generate_dossier_button'),
        );
        await tester.scrollUntilVisible(
          dossierBtn,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.ensureVisible(dossierBtn);
        await tester.tap(dossierBtn);
        await tester.pumpAndSettle();

        expect(find.text('1930 Incident Dossier'), findsOneWidget);
        expect(find.text('besc0m@okaxis'), findsOneWidget);
        expect(find.text('4850'), findsOneWidget);
        expect(find.text('435698765432'), findsOneWidget);
      },
    );
  });

  group('ForumScreen widget tests', () {
    testWidgets(
      'displays masked status badges, supports search/category filters, 1-vote toggle, and receipt OCR composer',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(1080, 2400);
        tester.view.devicePixelRatio = 2.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await _prewarmAssets(tester);

        final fakeOcr = _FakeReceiptOcrGateway(
          const ReceiptOcrResult(
            rawText: 'Paid INR 3250 to trap.shop@ybl UPI Ref 439988776655',
            vpa: 'trap.shop@ybl',
            amount: 3250,
            utr12: '439988776655',
            payeeName: 'Trap Shop',
            suggestedCategory: 'QR Phish',
          ),
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              qrScanGatewayProvider.overrideWithValue(_StubQrScanGateway()),
              fraudRepositoryProvider.overrideWithValue(FakeFraudRepository()),
              receiptOcrGatewayProvider.overrideWithValue(fakeOcr),
            ],
            child: const UpiShieldApp(),
          ),
        );
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('dock_tab_forum')));
        await tester.pump();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)),
        );
        await tester.pumpAndSettle();

        expect(find.text('Forum'), findsOneWidget);
        expect(find.text('Evidence Backed'), findsWidgets);
        expect(find.text('Caution'), findsWidgets);
        expect(find.textContaining('besc0m@okaxis'), findsWidgets);

        // Strictly 3 footer controls only on feed post (Upvote, Comments, Share; NO Dispute/Check Risk).
        final upvoteBtn = find.byKey(const Key('forum_upvote_rep_001'));
        expect(upvoteBtn, findsOneWidget);
        expect(find.byKey(const Key('forum_comments_rep_001')), findsOneWidget);
        expect(find.byKey(const Key('forum_share_rep_001')), findsOneWidget);
        expect(
          find.descendant(of: upvoteBtn, matching: find.text('14')),
          findsOneWidget,
        );

        await tester.tap(upvoteBtn);
        await tester.pumpAndSettle();
        expect(
          find.descendant(of: upvoteBtn, matching: find.text('15')),
          findsOneWidget,
        );

        // Re-tapping toggles Upvote back to 14.
        await tester.tap(upvoteBtn);
        await tester.pumpAndSettle();
        expect(
          find.descendant(of: upvoteBtn, matching: find.text('14')),
          findsOneWidget,
        );

        // Search filter narrows feed to matching report.
        await tester.enterText(
          find.byKey(const Key('forum_search_input')),
          'cyber.verify99',
        );
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pumpAndSettle();
        expect(find.textContaining('cyber.verify99@axl'), findsWidgets);
        expect(find.textContaining('besc0m@okaxis'), findsNothing);

        // Reset search and filter by category chip.
        await tester.enterText(find.byKey(const Key('forum_search_input')), '');
        final attemptedChip = find.byKey(const Key('forum_category_ATTEMPTED'));
        final chipStrip = find.descendant(
          of: find.byWidgetPredicate((w) => w is SizedBox && w.height == 34),
          matching: find.byType(Scrollable),
        );
        await tester.scrollUntilVisible(
          attemptedChip,
          120,
          scrollable: chipStrip,
        );
        await tester.ensureVisible(attemptedChip);
        await tester.pumpAndSettle();
        await tester.tap(attemptedChip);
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pumpAndSettle();
        expect(find.textContaining('besc0m@okaxis'), findsWidgets);
        expect(find.textContaining('cyber.verify99@axl'), findsNothing);

        final allChip = find.byKey(const Key('forum_category_ALL'));
        await tester.scrollUntilVisible(
          allChip,
          -120,
          scrollable: chipStrip,
        );
        await tester.ensureVisible(allChip);
        await tester.pumpAndSettle();
        await tester.tap(allChip);
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pumpAndSettle();

        // Open composer via floating dock compose action, run mocked receipt OCR, submit.
        await tester.tap(find.byKey(const Key('dock_action_button')));
        await tester.pumpAndSettle();

        await tester.tap(
          find.byKey(const Key('forum_pick_receipt_ocr_button')),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('forum_ocr_confirmation_chips')),
          findsOneWidget,
        );
        expect(find.text('VPA: trap.shop@ybl'), findsOneWidget);
        expect(find.text('INR 3250'), findsOneWidget);
        expect(find.text('UTR: 4399****6655'), findsOneWidget);

        final descField = find.byKey(
          const Key('forum_composer_description_field'),
        );
        await tester.ensureVisible(descField);
        await tester.enterText(
          descField,
          'Fake merchant discount QR collected INR 3250',
        );

        final submitBtn = find.byKey(const Key('forum_composer_submit_button'));
        await tester.ensureVisible(submitBtn);
        await tester.tap(submitBtn);
        await tester.pumpAndSettle();

        expect(find.textContaining('trap.shop@ybl'), findsOneWidget);
        expect(
          find.textContaining('Fake merchant discount QR collected INR 3250'),
          findsOneWidget,
        );
        await tester.tap(find.textContaining('trap.shop@ybl'));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)),
        );
        await tester.pumpAndSettle();
        expect(find.textContaining('4399****6655'), findsOneWidget);
      },
    );
  });
}
