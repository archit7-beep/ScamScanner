import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scam_scanner/core/network/dio_client.dart';
import 'package:scam_scanner/core/notifications/alert_service.dart';
import 'package:scam_scanner/core/notifications/alert_service_provider.dart';
import 'package:scam_scanner/core/parsers/image_intelligence_pipeline.dart';
import 'package:scam_scanner/core/parsers/receipt_ocr_parser.dart';
import 'package:scam_scanner/core/parsers/text_intelligence_extractor.dart';
import 'package:scam_scanner/core/share/shared_intake_coordinator.dart';
import 'package:scam_scanner/data/models/models.dart';
import 'package:scam_scanner/data/repositories/fraud_repository.dart';
import 'helpers/fake_fraud_repository.dart';
import 'package:scam_scanner/data/repositories/repository_providers.dart';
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

class _FakeShareGateway implements ShareIntentGateway {
  _FakeShareGateway({this.initialPayload});

  final IncomingIntentPayload? initialPayload;
  int consumeCalls = 0;
  final List<String> clearedPaths = [];
  Future<void> Function(IncomingIntentPayload payload)? handler;

  @override
  Future<IncomingIntentPayload?> consumeInitialShare() async {
    consumeCalls++;
    return initialPayload;
  }

  @override
  void setNewIntentHandler(
    Future<void> Function(IncomingIntentPayload payload) h,
  ) {
    handler = h;
  }

  Future<void> emitWarmIntent(IncomingIntentPayload payload) async {
    final h = handler;
    if (h != null) await h(payload);
  }

  @override
  Future<void> clearSharedFile(String path) async {
    clearedPaths.add(path);
  }

  @override
  void dispose() {}
}

class _StubImagePipeline extends ImageIntelligencePipeline {
  _StubImagePipeline(this.onExtract);

  final Future<ImageExtractionResult> Function(String path) onExtract;

  @override
  Future<ImageExtractionResult> extractFromFile(
    String imagePath, {
    bool preferOcr = false,
  }) =>
      onExtract(imagePath);
}

class _FailingLiveThenMockRepo implements FraudRepository {
  _FailingLiveThenMockRepo(this._fallback, {required this.shouldFailRemote});

  final FakeFraudRepository _fallback;
  bool shouldFailRemote;

  @override
  Future<RiskVerdict> analyzeTransaction(AnalyzeRequest request) async {
    if (shouldFailRemote) {
      throw const ApiException(
        type: ApiErrorType.unauthorized,
        statusCode: 401,
        message: 'Live API key rejected (HTTP 401).',
      );
    }
    return _fallback.analyzeTransaction(request);
  }

  @override
  Future<HealthCheckResult> checkHealth() => _fallback.checkHealth();

  @override
  Future<List<ForumComment>> fetchForumComments(String reportId) =>
      _fallback.fetchForumComments(reportId);

  @override
  Future<ForumReport?> fetchForumReportById(String reportId) =>
      _fallback.fetchForumReportById(reportId);

  @override
  Future<List<ForumReport>> fetchForumReports({String? query, String? category}) =>
      _fallback.fetchForumReports(query: query, category: category);

  @override
  Future<void> submitFeedback({
    required String txId,
    required FeedbackDecision decision,
    String? payeeVpa,
    String? note,
  }) =>
      _fallback.submitFeedback(
        txId: txId,
        decision: decision,
        payeeVpa: payeeVpa,
        note: note,
      );

  @override
  Future<ForumComment> submitForumComment(ForumCommentDraft draft) =>
      _fallback.submitForumComment(draft);

  @override
  Future<ForumReport> submitForumReport(ForumReportDraft draft) =>
      _fallback.submitForumReport(draft);

  @override
  Future<void> submitOccupationTag(OccupationTag tag) =>
      _fallback.submitOccupationTag(tag);

  @override
  Future<ForumReport> voteForumReport({
    required String reportId,
    required VoteType vote,
    String accountId = UserAccount.guestVoterId,
  }) =>
      _fallback.voteForumReport(
        reportId: reportId,
        vote: vote,
        accountId: accountId,
      );
}

Future<void> _prewarmAssets(WidgetTester tester) async {
  await tester.runAsync(() async {
    await rootBundle.loadString('assets/mock/scenarios.json');
    await rootBundle.loadString('assets/mock/mule_graph_seed.json');
    await rootBundle.loadString('assets/mock/forum_seed.json');
  });
}

Future<ProviderContainer> _pumpShareApp(
  WidgetTester tester, {
  required _FakeShareGateway shareGateway,
  ImageIntelligencePipeline? imagePipeline,
  FraudRepository? repoOverride,
}) async {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 2.0;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });

  await _prewarmAssets(tester);

  late ProviderContainer container;
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        qrScanGatewayProvider.overrideWithValue(_StubQrScanGateway()),
        shareIntentGatewayProvider.overrideWithValue(shareGateway),
        if (imagePipeline != null)
          sharedImagePipelineProvider.overrideWithValue(imagePipeline),
        fraudRepositoryProvider.overrideWithValue(
          repoOverride ?? FakeFraudRepository(),
        ),
        alertServiceProvider.overrideWithValue(
          AlertService(
            gateway: _StubNotificationGateway(),
            onTriggerHaptics: (_) async {},
          ),
        ),
      ],
      child: Consumer(
        builder: (context, ref, _) {
          container = ProviderScope.containerOf(context);
          return const UpiShieldApp();
        },
      ),
    ),
  );
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 50)),
  );
  await tester.pumpAndSettle();
  return container;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
  });

  group('SharedIntakeCoordinator routing & dedup', () {
    testWidgets(
      'prioritizes decoded QR over caption in combo image+caption and opens Verdict',
      (WidgetTester tester) async {
        final fakeGateway = _FakeShareGateway(
          initialPayload: const IncomingIntentPayload(
            kind: IncomingIntentKind.sendImage,
            imagePath: '/cache/shared_intake/qr_combo.png',
            rawText: 'Screenshot caption mentions backup@okicici',
            referrer: 'com.whatsapp',
            callerSource: 'WHATSAPP_SHARE',
            extraImagesSkipped: 2,
          ),
        );
        final pipeline = _StubImagePipeline(
          (_) async => const ImageExtractionResult(
            kind: ImageExtractionKind.qrFound,
            qrRaw: 'upi://pay?pa=besc0m@okaxis&pn=BESCOM&am=4850',
            decodeMethodUsed: 'PASS_A_RAW',
            confidence: 1.0,
          ),
        );

        await _pumpShareApp(
          tester,
          shareGateway: fakeGateway,
          imagePipeline: pipeline,
        );

        expect(fakeGateway.consumeCalls, 1);
        expect(fakeGateway.clearedPaths, ['/cache/shared_intake/qr_combo.png']);
        expect(find.text('Verdict'), findsOneWidget);
        expect(find.textContaining('besc0m@okaxis'), findsWidgets);
        expect(find.text('High Scam Risk'), findsOneWidget);

        // Pressing Back lands cleanly on Home (never loops /incoming-check).
        await tester.pageBack();
        await tester.pumpAndSettle();
        expect(find.text('What are we checking?'), findsOneWidget);
      },
    );

    testWidgets(
      'image OCR receipt opens Verdict with Extracted via OCR chip and quick Forum/1930 buttons',
      (WidgetTester tester) async {
        final fakeGateway = _FakeShareGateway();
        const ocrText =
            'UPI Invoice Amount INR 2400 VPA chai.shop@oksbi Ref 435611223344';
        final textIntel = TextIntelligenceExtractor.extract(ocrText);
        final pipeline = _StubImagePipeline(
          (_) async => ImageExtractionResult(
            kind: ImageExtractionKind.ocrTextFound,
            decodeMethodUsed: 'MLKIT_OCR',
            ocrLines: const [ocrText],
            extractedTextResult: textIntel,
            receiptFields: ReceiptOcrResult(
              rawText: ocrText,
              vpa: 'chai.shop@oksbi',
              amount: 2400,
              utr12: '435611223344',
              payeeName: 'Chai Shop',
              suggestedCategory: 'QR Phish',
            ),
            confidence: 0.9,
          ),
        );

        await _pumpShareApp(
          tester,
          shareGateway: fakeGateway,
          imagePipeline: pipeline,
        );

        await tester.runAsync(
          () => fakeGateway.emitWarmIntent(
            const IncomingIntentPayload(
              kind: IncomingIntentKind.sendImage,
              imagePath: '/cache/shared_intake/receipt.jpg',
              referrer: 'com.google.android.apps.photos',
              callerSource: 'GALLERY_SHARE',
            ),
          ),
        );
        await tester.pump();
        await tester.pumpAndSettle();

        expect(find.text('Verdict'), findsOneWidget);
        expect(
          find.byKey(const Key('verdict_extracted_ocr_chip')),
          findsOneWidget,
        );
        expect(find.text('OCR Extracted'), findsOneWidget);
        await tester.scrollUntilVisible(
          find.byKey(const Key('verdict_ocr_dossier_button')),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        expect(
          find.byKey(const Key('verdict_ocr_forum_button')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('verdict_ocr_dossier_button')),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'unreadable image shows recovery card with Retry/Crop, Pick Another, Paste Text, Home',
      (WidgetTester tester) async {
        final fakeGateway = _FakeShareGateway();
        final pipeline = _StubImagePipeline(
          (_) async => const ImageExtractionResult(
            kind: ImageExtractionKind.emptyOrUnreadable,
            failureReason: 'Blurry screenshot: no QR or text found.',
          ),
        );

        await _pumpShareApp(
          tester,
          shareGateway: fakeGateway,
          imagePipeline: pipeline,
        );

        await fakeGateway.emitWarmIntent(
          const IncomingIntentPayload(
            kind: IncomingIntentKind.sendImage,
            imagePath: '/cache/shared_intake/blurry.png',
            extraImagesSkipped: 1,
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('incoming_unreadable_card')),
          findsOneWidget,
        );
        expect(
          find.textContaining('checked first image (1 additional skipped)'),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('incoming_retry_crop_button')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('incoming_pick_another_button')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('incoming_paste_text_button')),
          findsOneWidget,
        );
        expect(find.byKey(const Key('incoming_home_button')), findsOneWidget);

        await tester.tap(find.byKey(const Key('incoming_home_button')));
        await tester.pumpAndSettle();
        expect(find.text('What are we checking?'), findsOneWidget);
      },
    );

    testWidgets(
      'debit SMS opens /recovery directly with occupation chips and Back to Scan; credit SMS shows ignored card',
      (WidgetTester tester) async {
        final fakeGateway = _FakeShareGateway();
        final container = await _pumpShareApp(
          tester,
          shareGateway: fakeGateway,
        );

        // 1. Confirmed Debit SMS routes directly to /recovery (fromShare: true)
        await fakeGateway.emitWarmIntent(
          const IncomingIntentPayload(
            kind: IncomingIntentKind.sendText,
            rawText:
                'INR 4,850.00 debited from HDFC A/c XX4321 to VPA besc0m@okaxis UPI Ref No 435698765432',
            callerSource: 'SMS_SHARE',
          ),
        );
        await tester.pump();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pumpAndSettle();

        expect(find.text('Recovery & 1930'), findsOneWidget);
        expect(find.text('4850'), findsOneWidget);
        expect(find.text('435698765432'), findsWidgets);
        expect(find.text('besc0m@okaxis'), findsWidgets);

        final suspiciousChip =
            find.byKey(const Key('occupation_chip_SUSPICIOUS'));
        await tester.scrollUntilVisible(
          suspiciousChip,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.ensureVisible(suspiciousChip);
        await tester.pumpAndSettle();
        await tester.tap(suspiciousChip);
        await tester.pumpAndSettle();
        expect(find.text('Tagged as Suspicious.'), findsOneWidget);

        // Pressing Back from shared /recovery returns cleanly to Home.
        await tester.pageBack();
        await tester.pumpAndSettle();
        expect(find.text('What are we checking?'), findsOneWidget);

        // 2. Credit / Pre-debit reminder -> ignored card + Check ID anyway
        var now = DateTime(2026, 12, 22, 16, 0);
        container
            .read(sharedIntakeCoordinatorProvider.notifier)
            .setTestClock(() => now);

        await fakeGateway.emitWarmIntent(
          const IncomingIntentPayload(
            kind: IncomingIntentKind.sendText,
            rawText:
                'Pre-debit reminder: Rs.1999 will be debited via AutoPay mandate to kyc.refunddesk@ybl on 25-12.',
            callerSource: 'SMS_SHARE',
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('incoming_ignored_card')), findsOneWidget);
        expect(
          find.byKey(const Key('incoming_check_ignored_id_button')),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'multi-VPA scam chat AND combo OCR+caption open candidate selector; 1 tap opens Verdict',
      (WidgetTester tester) async {
        final fakeGateway = _FakeShareGateway();
        final pipeline = _StubImagePipeline(
          (_) async => ImageExtractionResult(
            kind: ImageExtractionKind.ocrTextFound,
            extractedTextResult: TextIntelligenceExtractor.extract(
              'Scan ID chai.one@oksbi',
            ),
          ),
        );
        final container = await _pumpShareApp(
          tester,
          shareGateway: fakeGateway,
          imagePipeline: pipeline,
        );

        var fakeNow = DateTime(2026, 12, 22, 16, 5);
        container
            .read(sharedIntakeCoordinatorProvider.notifier)
            .setTestClock(() => fakeNow);

        // 1. Multi-VPA shared chat
        await fakeGateway.emitWarmIntent(
          const IncomingIntentPayload(
            kind: IncomingIntentKind.sendText,
            rawText:
                'Pay first besc0m@okaxis or backup scam.two@ybl immediately',
            callerSource: 'WHATSAPP_SHARE',
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('incoming_candidate_picker_card')),
          findsOneWidget,
        );
        expect(find.byKey(const Key('incoming_candidate_0')), findsOneWidget);
        expect(find.byKey(const Key('incoming_candidate_1')), findsOneWidget);

        // 2. Combo image OCR + caption merges distinct candidates into selector
        fakeNow = fakeNow.add(const Duration(seconds: 5));
        await fakeGateway.emitWarmIntent(
          const IncomingIntentPayload(
            kind: IncomingIntentKind.sendImage,
            imagePath: '/cache/shared_intake/combo_ocr.png',
            rawText: 'Also try besc0m@okaxis',
            callerSource: 'WHATSAPP_SHARE',
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('incoming_candidate_picker_card')),
          findsOneWidget,
        );
        await tester.tap(find.byKey(const Key('incoming_candidate_1')));
        await tester.pump();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pumpAndSettle();

        expect(find.text('Verdict'), findsOneWidget);
        expect(find.textContaining('besc0m@okaxis'), findsWidgets);
      },
    );

    testWidgets(
      'dedup guard suppresses rapid duplicate share and Live API 401 allows Retry recovery',
      (WidgetTester tester) async {
        final fakeGateway = _FakeShareGateway();
        final mockFallback = FakeFraudRepository();
        final toggleRepo =
            _FailingLiveThenMockRepo(mockFallback, shouldFailRemote: true);

        final container = ProviderContainer(
          overrides: [
            qrScanGatewayProvider.overrideWithValue(_StubQrScanGateway()),
            shareIntentGatewayProvider.overrideWithValue(fakeGateway),
            fraudRepositoryProvider.overrideWithValue(toggleRepo),
            alertServiceProvider.overrideWithValue(
              AlertService(
                gateway: _StubNotificationGateway(),
                onTriggerHaptics: (_) async {},
              ),
            ),
          ],
        );
        addTearDown(container.dispose);

        tester.view.physicalSize = const Size(1080, 2400);
        tester.view.devicePixelRatio = 2.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });
        await _prewarmAssets(tester);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const UpiShieldApp(),
          ),
        );
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pumpAndSettle();

        var clockTime = DateTime(2026, 12, 22, 16, 10, 0);
        final coordinator =
            container.read(sharedIntakeCoordinatorProvider.notifier);
        coordinator.setTestClock(() => clockTime);

        const payload = IncomingIntentPayload(
          kind: IncomingIntentKind.viewUri,
          rawText: 'upi://pay?pa=besc0m@okaxis&pn=BESCOM&am=4850',
          callerSource: 'EXTERNAL_VIEW',
        );

        // First trigger hits 401 -> renders error card
        await coordinator.handleIncomingIntent(payload);
        await tester.pumpAndSettle();
        final v1 = container.read(sharedIntakeCoordinatorProvider).eventVersion;
        expect(find.byKey(const Key('incoming_error_card')), findsOneWidget);

        // Duplicate replay within 1 second is dropped cleanly by dedup guard
        clockTime = clockTime.add(const Duration(milliseconds: 800));
        await coordinator.handleIncomingIntent(payload);
        await tester.pumpAndSettle();
        expect(
          container.read(sharedIntakeCoordinatorProvider).eventVersion,
          v1,
        );

        // Tap "Retry" -> flips off remote fail and lands on Verdict
        toggleRepo.shouldFailRemote = false;
        await tester.tap(find.byKey(const Key('incoming_retry_api_button')));
        await tester.pump();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pumpAndSettle();

        expect(find.text('Verdict'), findsOneWidget);
        expect(find.textContaining('besc0m@okaxis'), findsWidgets);
        expect(find.text('High Scam Risk'), findsOneWidget);
      },
    );
  });
}
