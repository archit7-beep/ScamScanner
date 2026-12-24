import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';
import 'package:scam_scanner/core/notifications/alert_service.dart';
import 'package:scam_scanner/core/notifications/alert_service_provider.dart';
import 'package:scam_scanner/core/parsers/image_intelligence_pipeline.dart';
import 'package:scam_scanner/core/parsers/text_intelligence_extractor.dart';
import 'package:scam_scanner/data/repositories/repository_providers.dart';
import 'package:scam_scanner/features/scan_check/scan_check_screen.dart';
import 'package:scam_scanner/main.dart';
import 'package:zxing2/qrcode.dart' as zqr;

import 'helpers/fake_fraud_repository.dart';

class _FakeNativeQrDecoder implements NativeQrFileDecoder {
  _FakeNativeQrDecoder(this.onDecode);

  final String? Function(String path) onDecode;
  int calls = 0;

  @override
  Future<String?> decodeImageFile(String imagePath) async {
    calls++;
    return onDecode(imagePath);
  }
}

class _FakeOcrRecognizer implements OcrLineRecognizer {
  _FakeOcrRecognizer(this._responses);

  final List<OcrRecognizedDocument> _responses;
  int calls = 0;
  bool closed = false;
  final List<String> seenPaths = [];

  @override
  Future<OcrRecognizedDocument> recognizeFromPath(String imagePath) async {
    seenPaths.add(imagePath);
    final idx = calls < _responses.length ? calls : _responses.length - 1;
    calls++;
    return _responses[idx];
  }

  @override
  Future<void> close() async {
    closed = true;
  }
}

class _FakeGalleryPipelineGateway
    implements QrScanGateway, QrImageIntelligenceGateway {
  _FakeGalleryPipelineGateway(this.galleryResult);

  final ImageExtractionResult? galleryResult;

  @override
  Widget buildCameraPreview({
    required void Function(String rawValue) onQrDetected,
    required bool isActive,
  }) =>
      const SizedBox.shrink();

  @override
  Future<void> setCameraActive(bool active) async {}

  @override
  Future<String?> pickAndDecodeGalleryQr() async => galleryResult?.qrRaw;

  @override
  Future<String?> decodeImageFile(String path) async => galleryResult?.qrRaw;

  @override
  Future<String?> retrieveLostGalleryQr() async => null;

  @override
  Future<ImageExtractionResult?> pickAndExtractGalleryImage() async =>
      galleryResult;

  @override
  Future<ImageExtractionResult> extractFromImageFile(String path) async =>
      galleryResult ??
      const ImageExtractionResult(kind: ImageExtractionKind.emptyOrUnreadable);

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

img.Image _renderQrBitmap(
  String payload, {
  int scale = 4,
  int quietZone = 16,
  bool darkModeInverted = false,
}) {
  final encoded = zqr.Encoder.encode(payload, zqr.ErrorCorrectionLevel.m);
  final matrix = encoded.matrix!;
  final qrWidth = matrix.width * scale;
  final totalSize = qrWidth + quietZone * 2;
  final bg = darkModeInverted
      ? img.ColorRgba8(18, 18, 18, 255)
      : img.ColorRgba8(255, 255, 255, 255);
  final fg = darkModeInverted
      ? img.ColorRgba8(255, 255, 255, 255)
      : img.ColorRgba8(0, 0, 0, 255);

  final canvas = img.Image(width: totalSize, height: totalSize, numChannels: 4);
  img.fill(canvas, color: bg);

  for (var y = 0; y < matrix.height; y++) {
    for (var x = 0; x < matrix.width; x++) {
      if (matrix.get(x, y) == 1) {
        img.fillRect(
          canvas,
          x1: quietZone + x * scale,
          y1: quietZone + y * scale,
          x2: quietZone + (x + 1) * scale - 1,
          y2: quietZone + (y + 1) * scale - 1,
          color: fg,
        );
      }
    }
  }
  return canvas;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
  });

  group('ImageIntelligencePipeline unit tests', () {
    late Directory sourceDir;
    late Directory workTempDir;

    setUp(() {
      sourceDir = Directory.systemTemp.createTempSync('upi_src_');
      workTempDir = Directory.systemTemp.createTempSync('upi_work_');
    });

    tearDown(() {
      if (sourceDir.existsSync()) sourceDir.deleteSync(recursive: true);
      if (workTempDir.existsSync()) workTempDir.deleteSync(recursive: true);
    });

    test('Stage 1 normalizes & downscales giant image > 1800px and cleans up temp PNG files', () async {
      final giant = img.Image(width: 2400, height: 1200, numChannels: 4);
      img.fill(giant, color: img.ColorRgba8(255, 255, 255, 255));
      final inputFile = File('${sourceDir.path}${Platform.pathSeparator}giant.png')
        ..writeAsBytesSync(img.encodePng(giant));

      int? decodedNormalizedWidth;
      final nativeDecoder = _FakeNativeQrDecoder((path) {
        decodedNormalizedWidth ??=
            img.decodePng(File(path).readAsBytesSync())?.width;
        return 'upi://pay?pa=chai@okaxis&am=40';
      });

      final pipeline = ImageIntelligencePipeline(
        nativeQrDecoder: nativeDecoder,
        tempDirProvider: () async => workTempDir,
      );

      final result = await pipeline.extractFromFile(inputFile.path);

      expect(result.kind, ImageExtractionKind.qrFound);
      expect(result.qrRaw, 'upi://pay?pa=chai@okaxis&am=40');
      expect(result.decodeMethodUsed, 'MOBILE_SCANNER_NORMALIZED');
      expect(decodedNormalizedWidth, 1800);
      expect(nativeDecoder.calls, 1);
      // All temporary PNG files inside cacheDir must be cleaned up.
      expect(workTempDir.listSync(), isEmpty);
    });

    test('Stage 2 multi-pass falls back to pure-Dart zxing2 and decodes dark-mode inverted QR screenshot', () async {
      const payload = 'upi://pay?pa=besc0m@okaxis&pn=BESCOM&am=4850';
      final invertedQr = _renderQrBitmap(payload, darkModeInverted: true);
      final inputFile =
          File('${sourceDir.path}${Platform.pathSeparator}dark_qr.png')
            ..writeAsBytesSync(img.encodePng(invertedQr));

      final nativeAlwaysEmpty = _FakeNativeQrDecoder((_) => null);
      final pipeline = ImageIntelligencePipeline(
        nativeQrDecoder: nativeAlwaysEmpty,
        tempDirProvider: () async => workTempDir,
      );

      final result = await pipeline.extractFromFile(inputFile.path);

      expect(result.kind, ImageExtractionKind.qrFound);
      expect(result.qrRaw, payload);
      expect(result.decodeMethodUsed, contains('INVERTED'));
      expect(nativeAlwaysEmpty.calls, 4); // Passes A, B, C1, C2 tried cleanly.
      expect(workTempDir.listSync(), isEmpty);
    });

    test('Stage 2 decodes cropped center QR embedded inside full-screen phone screenshot', () async {
      const payload = 'upi://pay?pa=dmart.retail@icici&am=650';
      final qr = _renderQrBitmap(payload, scale: 3, quietZone: 12);
      final screen = img.Image(width: 600, height: 1000, numChannels: 4);
      img.fill(screen, color: img.ColorRgba8(32, 41, 56, 255));
      img.compositeImage(
        screen,
        qr,
        dstX: (600 - qr.width) ~/ 2,
        dstY: (1000 - qr.height) ~/ 2,
      );

      final inputFile =
          File('${sourceDir.path}${Platform.pathSeparator}fullscreen.png')
            ..writeAsBytesSync(img.encodePng(screen));

      final nativeNull = _FakeNativeQrDecoder((_) => null);
      final pipeline = ImageIntelligencePipeline(
        nativeQrDecoder: nativeNull,
        tempDirProvider: () async => workTempDir,
      );

      final result = await pipeline.extractFromFile(inputFile.path);

      expect(result.kind, ImageExtractionKind.qrFound);
      expect(result.qrRaw, payload);
      expect(workTempDir.listSync(), isEmpty);
    });

    test('Stage 3 OCR sorts scrambled Y/X lines, retries grayscale contrast, repairs PSP handle, sets needsUserConfirm, and closes recognizer', () async {
      final blankImg = img.Image(width: 400, height: 400, numChannels: 4);
      img.fill(blankImg, color: img.ColorRgba8(245, 245, 245, 255));
      final inputFile =
          File('${sourceDir.path}${Platform.pathSeparator}receipt.png')
            ..writeAsBytesSync(img.encodePng(blankImg));

      // Call 1 returns nearly empty -> triggers grayscale contrast retry (Call 2).
      // Call 2 has out-of-order Y/X bounding boxes + spaced/corrupted PSP handle.
      late _FakeOcrRecognizer createdRecognizer;
      final pipeline = ImageIntelligencePipeline(
        nativeQrDecoder: _FakeNativeQrDecoder((_) => null),
        ocrRecognizerFactory: () {
          createdRecognizer = _FakeOcrRecognizer([
            const OcrRecognizedDocument(rawText: 'hi', lines: []),
            const OcrRecognizedDocument(
              rawText: 'scrambled raw order',
              lines: [
                OcrLineBox(text: '435698765432', left: 160, top: 205, right: 320, bottom: 225),
                OcrLineBox(text: 'To:', left: 20, top: 100, right: 60, bottom: 120),
                OcrLineBox(text: 'besc0m @ okax1s', left: 70, top: 102, right: 240, bottom: 122),
                OcrLineBox(text: 'UTR', left: 20, top: 204, right: 70, bottom: 224),
                OcrLineBox(text: '₹4,850.00', left: 20, top: 150, right: 130, bottom: 175),
                OcrLineBox(text: 'support@gmail.com', left: 20, top: 260, right: 210, bottom: 280),
              ],
            ),
          ]);
          return createdRecognizer;
        },
        tempDirProvider: () async => workTempDir,
      );

      final result = await pipeline.extractFromFile(inputFile.path);

      expect(createdRecognizer.calls, 2);
      expect(createdRecognizer.closed, isTrue);
      expect(result.kind, ImageExtractionKind.ocrTextFound);
      expect(result.decodeMethodUsed, 'MLKIT_OCR_ENHANCED_GRAYSCALE');
      expect(result.ocrLines, [
        'To: besc0m @ okax1s',
        '₹4,850.00',
        'UTR 435698765432',
        'support@gmail.com',
      ]);
      // Preserves fraud homoglyph "besc0m" while fixing "@ okax1s" -> "@okaxis" and skips gmail.com.
      expect(result.extractedTextResult?.primaryCandidate?.payeeVpa, 'besc0m@okaxis');
      expect(result.receiptFields?.vpa, 'besc0m@okaxis');
      expect(result.receiptFields?.amount, 4850.0);
      expect(result.receiptFields?.utr12, '435698765432');
      expect(result.needsUserConfirm, isTrue);
      expect(workTempDir.listSync(), isEmpty);
    });
  });

  group('ScanCheckScreen gallery OCR fallback integration', () {
    testWidgets('proceeds smoothly to Verdict when gallery image has no QR but OCR finds clean VPA', (
      WidgetTester tester,
    ) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.runAsync(() async {
        await rootBundle.loadString('assets/mock/scenarios.json');
        await rootBundle.loadString('assets/mock/mule_graph_seed.json');
        await rootBundle.loadString('assets/mock/forum_seed.json');
      });

      final ocrResult = ImageExtractionResult(
        kind: ImageExtractionKind.ocrTextFound,
        decodeMethodUsed: 'MLKIT_OCR_SPATIAL',
        ocrLines: const ['Pay BESCOM besc0m@okaxis INR 4850'],
        extractedTextResult:
            TextIntelligenceExtractor.extract('Pay BESCOM besc0m@okaxis INR 4850'),
        confidence: 0.85,
        needsUserConfirm: false,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            qrScanGatewayProvider.overrideWithValue(
              _FakeGalleryPipelineGateway(ocrResult),
            ),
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

      await tester.ensureVisible(find.byKey(const Key('home_tile_check_image')));
      await tester.tap(find.byKey(const Key('home_tile_check_image')));
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pumpAndSettle();

      expect(find.text('Verdict'), findsOneWidget);
      expect(find.textContaining('besc0m@okaxis'), findsWidgets);
    });
  });
}
