import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:image/image.dart' as img;
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:path_provider/path_provider.dart';
import 'package:zxing2/qrcode.dart' as zqr;
import 'package:zxing2/zxing2.dart'
    show
        BinaryBitmap,
        GlobalHistogramBinarizer,
        HybridBinarizer,
        RGBLuminanceSource,
        ReaderException;

import '../recovery/sms_authenticity_checker.dart';
import 'receipt_ocr_parser.dart';
import 'text_intelligence_extractor.dart';

enum ImageExtractionKind {
  qrFound('QR_FOUND'),
  ocrTextFound('OCR_TEXT_FOUND'),
  emptyOrUnreadable('EMPTY_OR_UNREADABLE');

  const ImageExtractionKind(this.wireValue);
  final String wireValue;
}

@immutable
class OcrLineBox {
  const OcrLineBox({
    required this.text,
    required this.left,
    required this.top,
    required this.right,
    required this.bottom,
  });

  final String text;
  final double left;
  final double top;
  final double right;
  final double bottom;

  double get height => (bottom - top).abs();
}

@immutable
class OcrRecognizedDocument {
  const OcrRecognizedDocument({
    required this.rawText,
    required this.lines,
  });

  final String rawText;
  final List<OcrLineBox> lines;
}

/// Injectable ML Kit / OCR line recognizer accepting ONLY local file paths.
abstract interface class OcrLineRecognizer {
  Future<OcrRecognizedDocument> recognizeFromPath(String imagePath);
  Future<void> close();
}

/// Production on-device recognizer using `InputImage.fromFilePath`.
class MlKitOcrLineRecognizer implements OcrLineRecognizer {
  MlKitOcrLineRecognizer({TextRecognizer? recognizer})
      : _recognizer = recognizer ??
            TextRecognizer(script: TextRecognitionScript.latin);

  final TextRecognizer _recognizer;

  @override
  Future<OcrRecognizedDocument> recognizeFromPath(String imagePath) async {
    final inputImage = InputImage.fromFilePath(imagePath);
    final recognized = await _recognizer.processImage(inputImage);
    final boxes = <OcrLineBox>[];
    for (final block in recognized.blocks) {
      for (final line in block.lines) {
        final text = line.text.trim();
        if (text.isEmpty) continue;
        final rect = line.boundingBox;
        boxes.add(
          OcrLineBox(
            text: text,
            left: rect.left,
            top: rect.top,
            right: rect.right,
            bottom: rect.bottom,
          ),
        );
      }
    }
    return OcrRecognizedDocument(rawText: recognized.text, lines: boxes);
  }

  @override
  Future<void> close() => _recognizer.close();
}

/// Injectable native QR decoder (wrapping `mobile_scanner` `analyzeImage`).
abstract interface class NativeQrFileDecoder {
  Future<String?> decodeImageFile(String imagePath);
}

class MobileScannerNativeQrDecoder implements NativeQrFileDecoder {
  MobileScannerNativeQrDecoder({MobileScannerController? controller})
      : _controller = controller,
        _ownsController = controller == null;

  MobileScannerController? _controller;
  final bool _ownsController;

  @override
  Future<String?> decodeImageFile(String imagePath) async {
    // Verified in mobile_scanner 7.5.1 source: analyzeImage invokes platform channel
    // directly without requiring MobileScanner widget attach().
    final controller = _controller ??= MobileScannerController(
      autoStart: false,
      formats: const [BarcodeFormat.qrCode],
    );
    final capture = await controller.analyzeImage(
      imagePath,
      formats: const [BarcodeFormat.qrCode],
    );
    if (capture == null || capture.barcodes.isEmpty) {
      return null;
    }
    for (final barcode in capture.barcodes) {
      final raw = barcode.rawValue?.trim();
      if (raw != null && raw.isNotEmpty) {
        return raw;
      }
    }
    return null;
  }

  Future<void> dispose() async {
    if (_ownsController) {
      final controller = _controller;
      _controller = null;
      await controller?.dispose();
    }
  }
}

class ImageExtractionResult {
  const ImageExtractionResult({
    required this.kind,
    this.qrRaw,
    this.decodeMethodUsed,
    this.ocrLines = const [],
    this.extractedTextResult,
    this.receiptFields,
    this.confidence = 0.0,
    this.needsUserConfirm = false,
    this.failureReason,
    this.sourceImagePath,
    this.senderHeaderHint,
  });

  final ImageExtractionKind kind;
  final String? qrRaw;
  final String? decodeMethodUsed;
  final List<String> ocrLines;
  final TextIntelligenceResult? extractedTextResult;
  final ReceiptOcrResult? receiptFields;
  final double confidence;
  final bool needsUserConfirm;
  final String? failureReason;
  final String? sourceImagePath;
  final String? senderHeaderHint;
}

/// Three-stage on-device image pipeline:
/// 1. EXIF-bake, downscale (~1800px max), write temp PNGs in `cacheDir` & delete safely.
/// 2. Multi-pass QR decode (raw -> contrast+quiet-zone -> crops -> pure-Dart zxing2 + inverted).
/// 3. Spatial Y/X ML Kit OCR (`InputImage.fromFilePath`) + careful PSP typo repair + extraction.
class ImageIntelligencePipeline {
  ImageIntelligencePipeline({
    this._nativeQrDecoder,
    this._ocrRecognizerFactory,
    Future<Directory> Function()? tempDirProvider,
    this.perPassTimeout = const Duration(seconds: 4),
    this.maxDimension = 1800,
  }) : _tempDirProvider = tempDirProvider ?? getTemporaryDirectory;

  final NativeQrFileDecoder? _nativeQrDecoder;
  final OcrLineRecognizer? Function()? _ocrRecognizerFactory;
  final Future<Directory> Function() _tempDirProvider;
  final Duration perPassTimeout;
  final int maxDimension;

  static const List<String> knownPspHandles = [
    'okaxis',
    'okhdfcbank',
    'okicici',
    'oksbi',
    'ybl',
    'ibl',
    'axl',
    'paytm',
    'ptyes',
    'ptsbi',
    'pthdfc',
    'ptaxis',
    'apl',
    'upi',
    'jio',
    'airtel',
    'kotak',
    'idfcbank',
    'indus',
    'federal',
  ];

  static final RegExp _spacedAtRegex = RegExp(
    r'\b([A-Za-z0-9._-]{2,64})\s*@\s*([A-Za-z0-9-]{2,32})(?![.\w-])',
  );

  static final RegExp _handleAfterAtRegex = RegExp(
    r'\b([A-Za-z0-9._-]{2,64})@([A-Za-z0-9-]{2,32})(?![.\w-])',
  );

  Future<ImageExtractionResult> extractFromFile(
    String imagePath, {
    bool preferOcr = false,
  }) async {
    final sourceFile = File(imagePath);
    if (!await sourceFile.exists()) {
      return const ImageExtractionResult(
        kind: ImageExtractionKind.emptyOrUnreadable,
        failureReason: 'Selected image file could not be read.',
      );
    }

    final Uint8List rawBytes;
    try {
      rawBytes = await sourceFile.readAsBytes();
    } catch (error) {
      return ImageExtractionResult(
        kind: ImageExtractionKind.emptyOrUnreadable,
        failureReason: 'Failed reading image bytes: $error',
      );
    }

    final decoded = img.decodeImage(rawBytes);
    if (decoded == null) {
      return const ImageExtractionResult(
        kind: ImageExtractionKind.emptyOrUnreadable,
        failureReason: 'Unsupported or corrupted image format.',
      );
    }

    final tempFiles = <File>[];
    final ownedNativeDecoder = _nativeQrDecoder == null
        ? MobileScannerNativeQrDecoder()
        : null;
    final nativeDecoder = _nativeQrDecoder ?? ownedNativeDecoder!;

    try {
      final workDir = await _safeTempDir();
      final prefix = 'upi_img_${DateTime.now().microsecondsSinceEpoch}';
      var stepIndex = 0;

      Future<File> writeTempPng(img.Image image) async {
        final file = File(
          '${workDir.path}${Platform.pathSeparator}${prefix}_${stepIndex++}.png',
        );
        await file.writeAsBytes(img.encodePng(image), flush: true);
        tempFiles.add(file);
        return file;
      }

      // Stage 1: Bake EXIF orientation and cap max edge to ~1800px.
      var normalized = img.bakeOrientation(decoded);
      final longestEdge = math.max(normalized.width, normalized.height);
      if (longestEdge > maxDimension) {
        if (normalized.width >= normalized.height) {
          normalized = img.copyResize(
            normalized,
            width: maxDimension,
            interpolation: img.Interpolation.average,
          );
        } else {
          normalized = img.copyResize(
            normalized,
            height: maxDimension,
            interpolation: img.Interpolation.average,
          );
        }
      }

      final normalizedFile = await writeTempPng(normalized);

      if (!preferOcr) {
        final qrMatch = await _runMultiPassQr(
          normalized: normalized,
          normalizedFile: normalizedFile,
          nativeDecoder: nativeDecoder,
          writeTempPng: writeTempPng,
        );
        if (qrMatch != null) {
          final textResult = TextIntelligenceExtractor.extract(qrMatch.payload);
          return ImageExtractionResult(
            kind: ImageExtractionKind.qrFound,
            qrRaw: qrMatch.payload,
            decodeMethodUsed: qrMatch.method,
            extractedTextResult: textResult,
            confidence: qrMatch.confidence,
            needsUserConfirm: false,
          );
        }
      }

      // Stage 3: On-device ML Kit OCR fallback (or primary path for receipt OCR).
      final ocrResult = await _runOcrStage(
        sourceImagePath: imagePath,
        normalized: normalized,
        normalizedFile: normalizedFile,
        writeTempPng: writeTempPng,
      );
      if (ocrResult.kind != ImageExtractionKind.emptyOrUnreadable) {
        return ocrResult;
      }

      if (preferOcr) {
        final fallbackQr = await _runMultiPassQr(
          normalized: normalized,
          normalizedFile: normalizedFile,
          nativeDecoder: nativeDecoder,
          writeTempPng: writeTempPng,
        );
        if (fallbackQr != null) {
          final textResult = TextIntelligenceExtractor.extract(
            fallbackQr.payload,
          );
          return ImageExtractionResult(
            kind: ImageExtractionKind.qrFound,
            qrRaw: fallbackQr.payload,
            decodeMethodUsed: fallbackQr.method,
            extractedTextResult: textResult,
            confidence: fallbackQr.confidence,
            needsUserConfirm: false,
          );
        }
      }

      return ocrResult;
    } finally {
      await ownedNativeDecoder?.dispose();
      for (final temp in tempFiles) {
        try {
          if (await temp.exists()) {
            await temp.delete();
          }
        } catch (_) {
          // Best-effort temp file cleanup inside cacheDir.
        }
      }
    }
  }

  Future<Directory> _safeTempDir() async {
    try {
      return await _tempDirProvider();
    } on MissingPluginException {
      return Directory.systemTemp;
    } on PlatformException {
      return Directory.systemTemp;
    }
  }

  Future<({String payload, String method, double confidence})?> _runMultiPassQr({
    required img.Image normalized,
    required File normalizedFile,
    required NativeQrFileDecoder nativeDecoder,
    required Future<File> Function(img.Image image) writeTempPng,
  }) async {
    // Pass A: native analyzeImage on EXIF-normalized PNG.
    final passA = await _tryNativeDecode(nativeDecoder, normalizedFile.path);
    if (passA != null) {
      return (
        payload: passA,
        method: 'MOBILE_SCANNER_NORMALIZED',
        confidence: 0.98,
      );
    }

    // Pass B: Grayscale + contrast stretch + white quiet-zone border.
    final contrastWithBorder = _addQuietZoneBorder(
      img.contrast(
        img.grayscale(img.Image.from(normalized)),
        contrast: 150,
      ),
      padding: 28,
    );
    final passBFile = await writeTempPng(contrastWithBorder);
    final passB = await _tryNativeDecode(nativeDecoder, passBFile.path);
    if (passB != null) {
      return (
        payload: passB,
        method: 'MOBILE_SCANNER_ENHANCED_BORDER',
        confidence: 0.93,
      );
    }

    // Pass C: Center 70% square crop + vertical-middle crop (full-screen app QRs).
    final centerCrop = _addQuietZoneBorder(
      _cropCenterSquare(normalized, ratio: 0.70),
      padding: 24,
    );
    final centerFile = await writeTempPng(centerCrop);
    final passC1 = await _tryNativeDecode(nativeDecoder, centerFile.path);
    if (passC1 != null) {
      return (
        payload: passC1,
        method: 'MOBILE_SCANNER_CROP_CENTER_70',
        confidence: 0.91,
      );
    }

    final midCrop = _addQuietZoneBorder(
      _cropVerticalMiddle(normalized),
      padding: 24,
    );
    final midFile = await writeTempPng(midCrop);
    final passC2 = await _tryNativeDecode(nativeDecoder, midFile.path);
    if (passC2 != null) {
      return (
        payload: passC2,
        method: 'MOBILE_SCANNER_CROP_VERTICAL_MID',
        confidence: 0.89,
      );
    }

    // Pass D: Pure-Dart zxing2 across normalized, center crop, and inverted (dark-mode) bitmaps.
    final zxingCandidates = <({String method, img.Image bitmap, double confidence})>[
      (method: 'ZXING2_NORMALIZED', bitmap: normalized, confidence: 0.94),
      (method: 'ZXING2_CROP_CENTER_70', bitmap: centerCrop, confidence: 0.90),
      (
        method: 'ZXING2_INVERTED',
        bitmap: _addQuietZoneBorder(
          img.invert(img.Image.from(normalized)),
          padding: 20,
        ),
        confidence: 0.88,
      ),
      (
        method: 'ZXING2_CROP_INVERTED',
        bitmap: _addQuietZoneBorder(
          img.invert(img.Image.from(centerCrop)),
          padding: 20,
        ),
        confidence: 0.86,
      ),
      (
        method: 'ZXING2_CONTRAST_BORDER',
        bitmap: contrastWithBorder,
        confidence: 0.85,
      ),
    ];

    for (final candidate in zxingCandidates) {
      final decoded = await _tryZxingDecodeWithTimeout(candidate.bitmap);
      if (decoded != null) {
        return (
          payload: decoded,
          method: candidate.method,
          confidence: candidate.confidence,
        );
      }
    }

    return null;
  }

  Future<String?> _tryNativeDecode(
    NativeQrFileDecoder decoder,
    String filePath,
  ) async {
    try {
      final result = await decoder.decodeImageFile(filePath).timeout(perPassTimeout);
      final trimmed = result?.trim();
      if (trimmed == null || trimmed.isEmpty) {
        return null;
      }
      return trimmed;
    } on TimeoutException {
      return null;
    } on MissingPluginException {
      return null;
    } on UnsupportedError {
      return null;
    } on MobileScannerBarcodeException {
      return null;
    } on PlatformException {
      return null;
    } catch (_) {
      return null;
    }
  }

  Future<String?> _tryZxingDecodeWithTimeout(img.Image image) async {
    try {
      return await Future<String?>(() => tryDecodeQrWithZxing2(image))
          .timeout(perPassTimeout);
    } on TimeoutException {
      return null;
    }
  }

  /// Pure-Dart `zxing2` QR decode trying both `HybridBinarizer` and `GlobalHistogramBinarizer`.
  static String? tryDecodeQrWithZxing2(img.Image image) {
    final width = image.width;
    final height = image.height;
    if (width <= 0 || height <= 0) return null;

    final pixels = Int32List(width * height);
    var idx = 0;
    for (var y = 0; y < height; y++) {
      for (var x = 0; x < width; x++) {
        final p = image.getPixel(x, y);
        final r = p.r.toInt().clamp(0, 255);
        final g = p.g.toInt().clamp(0, 255);
        final b = p.b.toInt().clamp(0, 255);
        pixels[idx++] = 0xFF000000 | (r << 16) | (g << 8) | b;
      }
    }

    final source = RGBLuminanceSource(width, height, pixels);
    final reader = zqr.QRCodeReader();

    for (final binarizer in [
      HybridBinarizer(source),
      GlobalHistogramBinarizer(source),
    ]) {
      try {
        final result = reader.decode(BinaryBitmap(binarizer));
        final text = result.text.trim();
        if (text.isNotEmpty) {
          return text;
        }
      } on ReaderException {
        // Expected when QR is not present or needs inverted/cropped pass.
      } catch (_) {
        // Guard malformed bitmap decode errors without aborting remaining passes.
      }
    }
    return null;
  }

  Future<ImageExtractionResult> _runOcrStage({
    required String sourceImagePath,
    required img.Image normalized,
    required File normalizedFile,
    required Future<File> Function(img.Image image) writeTempPng,
  }) async {
    final recognizer = _ocrRecognizerFactory?.call() ?? MlKitOcrLineRecognizer();
    var methodUsed = 'MLKIT_OCR_SPATIAL';
    try {
      var doc = await recognizer
          .recognizeFromPath(normalizedFile.path)
          .timeout(perPassTimeout * 2);

      var sortedLines = sortLinesSpatially(doc.lines);
      final compactLength = sortedLines.join('').replaceAll(RegExp(r'\s+'), '').length;
      if (sortedLines.isEmpty || compactLength < 8) {
        final enhancedGray = img.contrast(
          img.grayscale(img.Image.from(normalized)),
          contrast: 155,
        );
        final enhancedFile = await writeTempPng(enhancedGray);
        doc = await recognizer
            .recognizeFromPath(enhancedFile.path)
            .timeout(perPassTimeout * 2);
        final retrySorted = sortLinesSpatially(doc.lines);
        if (retrySorted.isNotEmpty) {
          sortedLines = retrySorted;
          methodUsed = 'MLKIT_OCR_ENHANCED_GRAYSCALE';
        }
      }

      final joinedText = sortedLines.isNotEmpty
          ? sortedLines.join('\n')
          : doc.rawText;
      final repaired = repairOcrCandidateText(joinedText);
      final extracted = TextIntelligenceExtractor.extract(repaired.text);
      final receipt = ReceiptOcrParser.parseText(
        repaired.text,
        needsUserConfirm: repaired.wasAutoCorrected,
      );

      final hasSignal = extracted.hasActionableCandidate ||
          extracted.classification == ExtractedMessageType.debitSms ||
          receipt.amount != null ||
          receipt.utr12 != null ||
          (receipt.vpa != null && receipt.vpa!.isNotEmpty);

      if (!hasSignal && joinedText.trim().isEmpty) {
        return const ImageExtractionResult(
          kind: ImageExtractionKind.emptyOrUnreadable,
          failureReason: 'No QR code or readable UPI text detected in the image.',
        );
      }

      if (!hasSignal) {
        return ImageExtractionResult(
          kind: ImageExtractionKind.emptyOrUnreadable,
          decodeMethodUsed: methodUsed,
          ocrLines: sortedLines,
          extractedTextResult: extracted,
          receiptFields: receipt,
          confidence: 0.25,
          needsUserConfirm: repaired.wasAutoCorrected,
          failureReason:
              'Text was detected, but no valid upi:// link, VPA, UTR, or amount could be matched.',
          sourceImagePath: sourceImagePath,
        );
      }

      final hint = SmsAuthenticityChecker.inferSenderHeaderHint(sortedLines);

      return ImageExtractionResult(
        kind: ImageExtractionKind.ocrTextFound,
        decodeMethodUsed: methodUsed,
        ocrLines: sortedLines,
        extractedTextResult: extracted,
        receiptFields: receipt,
        confidence: extracted.hasActionableCandidate ? 0.82 : 0.68,
        needsUserConfirm: repaired.wasAutoCorrected,
        sourceImagePath: sourceImagePath,
        senderHeaderHint: hint?.headerLabel,
      );
    } on TimeoutException {
      return const ImageExtractionResult(
        kind: ImageExtractionKind.emptyOrUnreadable,
        failureReason: 'On-device OCR timed out before reading image.',
      );
    } on MissingPluginException {
      return const ImageExtractionResult(
        kind: ImageExtractionKind.emptyOrUnreadable,
        failureReason: 'ML Kit OCR plugin unavailable in this environment.',
      );
    } on PlatformException catch (error) {
      return ImageExtractionResult(
        kind: ImageExtractionKind.emptyOrUnreadable,
        failureReason: error.message ?? 'Could not run OCR on image.',
      );
    } finally {
      try {
        await recognizer.close();
      } catch (_) {
        // Ignore close errors cleanly on partial recognizer init.
      }
    }
  }

  /// Groups [OcrLineBox] items into visual horizontal bands (Y) and orders each row left-to-right (X).
  static List<String> sortLinesSpatially(List<OcrLineBox> lines) {
    if (lines.isEmpty) return const [];

    final nonEmpty = lines.where((l) => l.text.trim().isNotEmpty).toList();
    if (nonEmpty.isEmpty) return const [];

    final heights = nonEmpty
        .map((l) => l.height > 0 ? l.height : 20.0)
        .toList()
      ..sort();
    final medianHeight = heights[heights.length ~/ 2];
    final yBandTolerance = (medianHeight * 0.55).clamp(6.0, 28.0);

    nonEmpty.sort((a, b) {
      final dy = a.top.compareTo(b.top);
      return dy != 0 ? dy : a.left.compareTo(b.left);
    });

    final rows = <List<OcrLineBox>>[];
    for (final line in nonEmpty) {
      if (rows.isEmpty) {
        rows.add([line]);
        continue;
      }
      final currentRow = rows.last;
      final rowAnchorY = currentRow.first.top;
      if ((line.top - rowAnchorY).abs() <= yBandTolerance) {
        currentRow.add(line);
      } else {
        rows.add([line]);
      }
    }

    final result = <String>[];
    for (final row in rows) {
      row.sort((a, b) => a.left.compareTo(b.left));
      final combined = row.map((l) => l.text.trim()).join(' ').trim();
      if (combined.isNotEmpty) {
        result.add(combined);
      }
    }
    return result;
  }

  /// Repairs common OCR artifacts strictly inside UPI/URL candidates (spaces around `@`,
  /// wrapped lines, and corrupted PSP handles after `@`) while NEVER rewriting payee prefixes
  /// like lookalike `besc0m`. Marks [wasAutoCorrected] `true` whenever altered.
  static ({String text, bool wasAutoCorrected}) repairOcrCandidateText(
    String rawText,
  ) {
    var text = TextIntelligenceExtractor.normalizeText(rawText);
    final baseline = text;
    var repaired = false;

    // 1. Repair spaces around '@' when followed by a plausible PSP/domain suffix.
    text = text.replaceAllMapped(_spacedAtRegex, (m) {
      final left = m.group(1)!;
      final right = m.group(2)!;
      final fullOriginal = m.group(0)!;
      final matchedHandle = _fuzzyMatchPspHandle(right);
      if (matchedHandle != null || !right.contains('.')) {
        final targetRight = matchedHandle ?? right.toLowerCase();
        final candidate = '$left@$targetRight';
        if (candidate != fullOriginal) {
          repaired = true;
        }
        return candidate;
      }
      return fullOriginal;
    });

    // 2. Fuzzy-repair known Indian PSP handles strictly AFTER '@'.
    text = text.replaceAllMapped(_handleAfterAtRegex, (m) {
      final prefix = m.group(1)!;
      final rawHandle = m.group(2)!;
      final lowerHandle = rawHandle.toLowerCase();
      if (knownPspHandles.contains(lowerHandle)) {
        return '$prefix@$lowerHandle';
      }
      final matched = _fuzzyMatchPspHandle(lowerHandle);
      if (matched != null && matched != lowerHandle) {
        repaired = true;
        return '$prefix@$matched';
      }
      return m.group(0)!;
    });

    return (text: text, wasAutoCorrected: repaired && text != baseline);
  }

  static String? _fuzzyMatchPspHandle(String candidate) {
    final cleaned = candidate.trim().toLowerCase();
    if (knownPspHandles.contains(cleaned)) {
      return cleaned;
    }

    // Apply common OCR digit->letter confusions in PSP handles only (e.g. okax1s -> okaxis, 0ksbi -> oksbi, yb1 -> ybl).
    final ocrNormalized = cleaned
        .replaceAll('0', 'o')
        .replaceAll('1', 'l')
        .replaceAll('5', 's');
    if (knownPspHandles.contains(ocrNormalized)) {
      return ocrNormalized;
    }
    // Also try 1 -> i (okicici -> okic1ci).
    final ocrNormalizedI = cleaned
        .replaceAll('0', 'o')
        .replaceAll('1', 'i')
        .replaceAll('5', 's');
    if (knownPspHandles.contains(ocrNormalizedI)) {
      return ocrNormalizedI;
    }

    String? bestHandle;
    var bestDistance = 99;
    for (final handle in knownPspHandles) {
      final maxAllowed = handle.length <= 4 ? 1 : 2;
      final dist = _levenshtein(ocrNormalizedI, handle);
      if (dist <= maxAllowed && dist < bestDistance) {
        bestDistance = dist;
        bestHandle = handle;
      }
    }
    return bestHandle;
  }

  static int _levenshtein(String a, String b) {
    if (a == b) return 0;
    if (a.isEmpty) return b.length;
    if (b.isEmpty) return a.length;

    var prev = List<int>.generate(b.length + 1, (i) => i);
    for (var i = 0; i < a.length; i++) {
      final curr = List<int>.filled(b.length + 1, 0);
      curr[0] = i + 1;
      for (var j = 0; j < b.length; j++) {
        final cost = a.codeUnitAt(i) == b.codeUnitAt(j) ? 0 : 1;
        curr[j + 1] = math.min(
          math.min(curr[j] + 1, prev[j + 1] + 1),
          prev[j] + cost,
        );
      }
      prev = curr;
    }
    return prev[b.length];
  }

  static img.Image _cropCenterSquare(img.Image src, {required double ratio}) {
    final minEdge = math.min(src.width, src.height);
    final side = (minEdge * ratio).round().clamp(1, minEdge).toInt();
    final x = ((src.width - side) / 2).round().clamp(0, math.max(0, src.width - side)).toInt();
    final y = ((src.height - side) / 2).round().clamp(0, math.max(0, src.height - side)).toInt();
    return img.copyCrop(src, x: x, y: y, width: side, height: side);
  }

  static img.Image _cropVerticalMiddle(img.Image src) {
    final cropY = (src.height * 0.20).round().clamp(0, math.max(0, src.height - 1)).toInt();
    final cropH = (src.height * 0.55).round().clamp(1, math.max(1, src.height - cropY)).toInt();
    final cropX = (src.width * 0.08).round().clamp(0, math.max(0, src.width - 1)).toInt();
    final cropW = (src.width * 0.84).round().clamp(1, math.max(1, src.width - cropX)).toInt();
    return img.copyCrop(src, x: cropX, y: cropY, width: cropW, height: cropH);
  }

  static img.Image _addQuietZoneBorder(img.Image src, {int padding = 24}) {
    final canvas = img.Image(
      width: src.width + padding * 2,
      height: src.height + padding * 2,
      numChannels: 4,
    );
    img.fill(canvas, color: img.ColorRgba8(255, 255, 255, 255));
    img.compositeImage(canvas, src, dstX: padding, dstY: padding);
    return canvas;
  }
}
