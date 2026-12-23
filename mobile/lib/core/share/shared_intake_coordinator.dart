import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../data/models/models.dart';
import '../../data/repositories/repository_providers.dart';
import '../../features/scan_check/qr_scanner_panel.dart';
import '../../features/scan_check/scan_check_controller.dart';
import '../../features/verdict/verdict_screen.dart';
import '../../router/app_router.dart';
import '../network/dio_client.dart';
import '../parsers/image_intelligence_pipeline.dart';
import '../parsers/sms_parser.dart';
import '../parsers/text_intelligence_extractor.dart';
import '../parsers/upi_uri_parser.dart';
import '../recovery/recovery_models.dart';
import '../recovery/sms_authenticity_checker.dart';

const String kShareIntentChannelName = 'com.upishield.upi_shield_app/share_intent';

enum IncomingIntentKind {
  viewUri('VIEW_URI'),
  sendText('SEND_TEXT'),
  sendImage('SEND_IMAGE');

  const IncomingIntentKind(this.wireAction);
  final String wireAction;

  static IncomingIntentKind? fromWireAction(String? action) {
    for (final kind in IncomingIntentKind.values) {
      if (kind.wireAction == action) {
        return kind;
      }
    }
    return null;
  }
}

/// Sanitized share / deep-link payload forwarded from Android `MainActivity.kt`.
class IncomingIntentPayload {
  const IncomingIntentPayload({
    required this.kind,
    this.rawText,
    this.imagePath,
    this.referrer,
    this.callerSource = 'EXTERNAL_SHARE',
    this.extraImagesSkipped = 0,
    this.isMultipleSend = false,
  });

  factory IncomingIntentPayload.fromMap(Map<Object?, Object?> raw) {
    final action = raw['action']?.toString();
    final kind = IncomingIntentKind.fromWireAction(action) ??
        (raw['imagePath'] != null
            ? IncomingIntentKind.sendImage
            : IncomingIntentKind.sendText);
    final rawRef = raw['referrer']?.toString().trim();
    final refHost =
        (rawRef == null || rawRef.isEmpty || rawRef == 'UNKNOWN') ? null : rawRef;
    final source = raw['callerSource']?.toString().trim();
    final skippedRaw = raw['extraImagesSkipped'];
    final extraSkipped = skippedRaw is num ? skippedRaw.toInt() : 0;

    return IncomingIntentPayload(
      kind: kind,
      rawText: raw['rawText']?.toString(),
      imagePath: raw['imagePath']?.toString(),
      referrer: refHost,
      callerSource: (source == null || source.isEmpty)
          ? (kind == IncomingIntentKind.viewUri
              ? 'EXTERNAL_VIEW'
              : 'EXTERNAL_SHARE')
          : source,
      extraImagesSkipped: extraSkipped < 0 ? 0 : extraSkipped,
      isMultipleSend: raw['isMultipleSend'] == true,
    );
  }

  final IncomingIntentKind kind;
  final String? rawText;
  final String? imagePath;
  final String? referrer;
  final String callerSource;
  final int extraImagesSkipped;
  final bool isMultipleSend;

  String get dedupSignature =>
      '${kind.wireAction}|${(imagePath ?? '').trim()}|${(rawText ?? '').trim()}';
}

/// Abstraction over the Android MethodChannel bridge for clean unit & widget tests.
abstract class ShareIntentGateway {
  Future<IncomingIntentPayload?> consumeInitialShare();
  void setNewIntentHandler(
    Future<void> Function(IncomingIntentPayload payload) handler,
  );
  Future<void> clearSharedFile(String path);
  void dispose();
}

class MethodChannelShareIntentGateway implements ShareIntentGateway {
  MethodChannelShareIntentGateway({
    MethodChannel? channel,
  }) : _channel = channel ?? const MethodChannel(kShareIntentChannelName);

  final MethodChannel _channel;
  Future<void> Function(IncomingIntentPayload payload)? _handler;

  @override
  Future<IncomingIntentPayload?> consumeInitialShare() async {
    try {
      final result = await _channel.invokeMapMethod<Object?, Object?>(
        'consumeInitialShare',
      );
      if (result == null) return null;
      return IncomingIntentPayload.fromMap(result);
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  @override
  void setNewIntentHandler(
    Future<void> Function(IncomingIntentPayload payload) handler,
  ) {
    _handler = handler;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onNewIntent' && call.arguments is Map) {
        final payload = IncomingIntentPayload.fromMap(
          call.arguments as Map<Object?, Object?>,
        );
        final handler = _handler;
        if (handler != null) {
          unawaited(handler(payload));
        }
      }
      return null;
    });
  }

  @override
  Future<void> clearSharedFile(String path) async {
    if (path.trim().isEmpty) return;
    try {
      await _channel.invokeMethod<bool>('clearSharedFile', {'path': path});
    } on MissingPluginException {
      // Host unit tests do not register platform channels.
    } on PlatformException {
      // Native side also prunes files >24h old on startup.
    }
  }

  @override
  void dispose() {
    _handler = null;
    _channel.setMethodCallHandler(null);
  }
}

final shareIntentGatewayProvider = Provider<ShareIntentGateway>((ref) {
  final gateway = MethodChannelShareIntentGateway();
  ref.onDispose(gateway.dispose);
  return gateway;
});

/// Optional override hook for testing `ImageIntelligencePipeline` branches directly.
final sharedImagePipelineProvider = Provider<ImageIntelligencePipeline?>((ref) {
  return null;
});

enum SharedIntakeStage {
  idle,
  analyzing,
  candidatePicker,
  debitSmsReady,
  ignoredMessage,
  unreadableImage,
  noSignal,
  error,
  completed,
}

/// Optional handoff state synchronizing shared debit SMS into the Recover tab.
class SharedPostDebitPrefill {
  const SharedPostDebitPrefill({
    required this.rawSmsText,
    required this.debit,
    required this.intelligence,
    required this.version,
  });

  final String rawSmsText;
  final ParsedSmsDebit debit;
  final TextIntelligenceResult intelligence;
  final int version;
}

class SharedPostDebitPrefillNotifier extends Notifier<SharedPostDebitPrefill?> {
  @override
  SharedPostDebitPrefill? build() => null;

  void setPrefill(SharedPostDebitPrefill? next) {
    state = next;
  }
}

final sharedPostDebitPrefillProvider =
    NotifierProvider<SharedPostDebitPrefillNotifier, SharedPostDebitPrefill?>(
  SharedPostDebitPrefillNotifier.new,
);

/// UI & routing state for `/incoming-check` and share-intent processing.
class ShareIntentState {
  const ShareIntentState({
    this.stage = SharedIntakeStage.idle,
    this.isProcessing = false,
    this.lastStatusMessage,
    this.lastError,
    this.apiError,
    this.prefillText,
    this.lastPayload,
    this.imageResult,
    this.textResult,
    this.mergedCandidates = const [],
    this.debitSms,
    this.extractedViaOcr = false,
    this.ocrLooksLikeReceipt = false,
    this.extraImagesSkippedNotice,
    this.failedRequest,
    this.pendingTempImagePath,
    this.eventVersion = 0,
  });

  final SharedIntakeStage stage;
  final bool isProcessing;
  final String? lastStatusMessage;
  final String? lastError;
  final ApiException? apiError;
  final String? prefillText;
  final IncomingIntentPayload? lastPayload;
  final ImageExtractionResult? imageResult;
  final TextIntelligenceResult? textResult;
  final List<ExtractedCandidate> mergedCandidates;
  final ParsedSmsDebit? debitSms;
  final bool extractedViaOcr;
  final bool ocrLooksLikeReceipt;
  final String? extraImagesSkippedNotice;
  final AnalyzeRequest? failedRequest;
  final String? pendingTempImagePath;
  final int eventVersion;

  ShareIntentState copyWith({
    SharedIntakeStage? stage,
    bool? isProcessing,
    String? lastStatusMessage,
    String? lastError,
    bool clearLastError = false,
    ApiException? apiError,
    bool clearApiError = false,
    String? prefillText,
    IncomingIntentPayload? lastPayload,
    ImageExtractionResult? imageResult,
    TextIntelligenceResult? textResult,
    List<ExtractedCandidate>? mergedCandidates,
    ParsedSmsDebit? debitSms,
    bool? extractedViaOcr,
    bool? ocrLooksLikeReceipt,
    String? extraImagesSkippedNotice,
    AnalyzeRequest? failedRequest,
    bool clearFailedRequest = false,
    String? pendingTempImagePath,
    bool clearPendingTempImagePath = false,
    int? eventVersion,
  }) {
    return ShareIntentState(
      stage: stage ?? this.stage,
      isProcessing: isProcessing ?? this.isProcessing,
      lastStatusMessage: lastStatusMessage ?? this.lastStatusMessage,
      lastError: clearLastError ? null : (lastError ?? this.lastError),
      apiError: clearApiError ? null : (apiError ?? this.apiError),
      prefillText: prefillText ?? this.prefillText,
      lastPayload: lastPayload ?? this.lastPayload,
      imageResult: imageResult ?? this.imageResult,
      textResult: textResult ?? this.textResult,
      mergedCandidates: mergedCandidates ?? this.mergedCandidates,
      debitSms: debitSms ?? this.debitSms,
      extractedViaOcr: extractedViaOcr ?? this.extractedViaOcr,
      ocrLooksLikeReceipt: ocrLooksLikeReceipt ?? this.ocrLooksLikeReceipt,
      extraImagesSkippedNotice:
          extraImagesSkippedNotice ?? this.extraImagesSkippedNotice,
      failedRequest:
          clearFailedRequest ? null : (failedRequest ?? this.failedRequest),
      pendingTempImagePath: clearPendingTempImagePath
          ? null
          : (pendingTempImagePath ?? this.pendingTempImagePath),
      eventVersion: eventVersion ?? this.eventVersion,
    );
  }
}

final sharedIntakeCoordinatorProvider =
    NotifierProvider<SharedIntakeCoordinator, ShareIntentState>(
  SharedIntakeCoordinator.new,
);

/// Backward-compatible provider alias kept for existing callers/tests.
final shareIntentCoordinatorProvider = sharedIntakeCoordinatorProvider;

class SharedIntakeCoordinator extends Notifier<ShareIntentState> {
  static const Duration _dedupWindow = Duration(milliseconds: 2500);

  bool _started = false;
  int _activeToken = 0;
  String? _lastSignature;
  DateTime? _lastHandledAt;
  String? _pendingTempImagePath;
  DateTime Function() _clock = DateTime.now;

  @override
  ShareIntentState build() {
    final gateway = ref.read(shareIntentGatewayProvider);
    ref.onDispose(() {
      final leftover = _pendingTempImagePath;
      _pendingTempImagePath = null;
      if (leftover != null && leftover.isNotEmpty) {
        unawaited(gateway.clearSharedFile(leftover));
      }
    });
    return const ShareIntentState();
  }

  /// Overrides wall clock cleanly inside unit tests for dedup verification.
  void setTestClock(DateTime Function() clock) {
    _clock = clock;
  }

  /// Subscribes to warm-start intents and consumes any cold-start intent once.
  Future<void> start() async {
    if (_started) return;
    _started = true;

    final gateway = ref.read(shareIntentGatewayProvider);
    gateway.setNewIntentHandler(handleIncomingIntent);

    final initial = await gateway.consumeInitialShare();
    if (initial != null) {
      await handleIncomingIntent(initial);
    }
  }

  void clearNotifications() {
    final pendingPath = _pendingTempImagePath;
    _pendingTempImagePath = null;
    if (pendingPath != null && pendingPath.isNotEmpty) {
      unawaited(ref.read(shareIntentGatewayProvider).clearSharedFile(pendingPath));
    }
    state = ShareIntentState(
      eventVersion: state.eventVersion,
      lastPayload: state.lastPayload,
      prefillText: state.prefillText,
    );
  }

  Future<void> _releasePreviousTempFile(String? nextPath) async {
    final prev = _pendingTempImagePath;
    if (prev != null && prev.isNotEmpty && prev != nextPath) {
      _pendingTempImagePath = null;
      await ref.read(shareIntentGatewayProvider).clearSharedFile(prev);
    }
  }

  void _openIncomingCheckRoute(GoRouter router) {
    String currentPath = '';
    if (router.routerDelegate.currentConfiguration.matches.isNotEmpty) {
      currentPath = router.state.uri.path;
    }
    if (currentPath == AppRoutes.incomingCheck) {
      return;
    }
    router.go(AppRoutes.incomingCheck);
  }

  Future<void> handleIncomingIntent(
    IncomingIntentPayload payload, {
    bool bypassDedup = false,
  }) async {
    final now = _clock();
    final sig = payload.dedupSignature;
    if (!bypassDedup &&
        _lastSignature == sig &&
        _lastHandledAt != null &&
        now.difference(_lastHandledAt!) < _dedupWindow) {
      return;
    }
    _lastSignature = sig;
    _lastHandledAt = now;

    final token = ++_activeToken;
    await _releasePreviousTempFile(payload.imagePath);

    final router = ref.read(appRouterProvider);
    _openIncomingCheckRoute(router);

    final skippedNotice = payload.extraImagesSkipped > 0
        ? 'Multi-image share: checked first image (${payload.extraImagesSkipped} additional skipped).'
        : null;

    _pendingTempImagePath = payload.imagePath;
    state = ShareIntentState(
      stage: SharedIntakeStage.analyzing,
      isProcessing: true,
      lastStatusMessage: payload.kind == IncomingIntentKind.sendImage
          ? 'Checking shared image...'
          : 'Analyzing shared UPI message...',
      lastPayload: payload,
      extraImagesSkippedNotice: skippedNotice,
      pendingTempImagePath: payload.imagePath,
      eventVersion: state.eventVersion + 1,
    );
    if (token != _activeToken) return;

    if (payload.kind == IncomingIntentKind.sendImage) {
      await _processImageShare(payload, token: token, router: router);
    } else {
      await _processTextShare(payload, token: token, router: router);
    }
  }

  Future<void> _processImageShare(
    IncomingIntentPayload payload, {
    required int token,
    required GoRouter router,
  }) async {
    final path = payload.imagePath;
    if (path == null || path.trim().isEmpty) {
      state = state.copyWith(
        stage: SharedIntakeStage.unreadableImage,
        isProcessing: false,
        lastError: 'Shared image could not be accessed safely.',
        eventVersion: state.eventVersion + 1,
      );
      return;
    }

    ImageExtractionResult extraction;
    try {
      extraction = await _extractImage(path);
    } catch (error) {
      if (token != _activeToken) return;
      state = state.copyWith(
        stage: SharedIntakeStage.unreadableImage,
        isProcessing: false,
        lastError: 'Could not read shared image: $error',
        eventVersion: state.eventVersion + 1,
      );
      return;
    }
    if (token != _activeToken) return;

    final captionRaw = (payload.rawText ?? '').trim();
    final TextIntelligenceResult? captionIntel = captionRaw.isNotEmpty
        ? TextIntelligenceExtractor.extract(captionRaw)
        : null;

    // Image + caption rule 1: prioritize decoded QR whenever present.
    if (extraction.kind == ImageExtractionKind.qrFound &&
        (extraction.qrRaw ?? '').trim().isNotEmpty) {
      await _releaseTempImageNow();
      final qrRaw = extraction.qrRaw!.trim();
      final parsed = UpiUriParser.parseSharedText(qrRaw);
      final qrTextIntel = TextIntelligenceExtractor.extract(qrRaw);

      if (parsed.isValid) {
        final req = parsed.toAnalyzeRequest(
          txId: 'TXN_INTENT_${_clock().millisecondsSinceEpoch}',
          callerSource: payload.callerSource,
          context: ref.read(demoContextTogglesProvider).toAnalyzeContext(),
          timestamp: ref.read(demoContextTogglesProvider).effectiveTimestamp(),
        );
        await _analyzeAndNavigateToVerdict(
          request: req,
          token: token,
          router: router,
          extractedViaOcr: false,
          ocrLooksLikeReceipt: false,
          extractionMethodLabel: extraction.decodeMethodUsed,
          prefillText: parsed.rawUri,
        );
        return;
      }

      // Non-UPI QR string: merge QR URL/IDs with any caption candidates cleanly.
      final combined = _dedupCandidates([
        ...qrTextIntel.allCandidates,
        ...?captionIntel?.allCandidates,
      ]);
      if (combined.length == 1) {
        await analyzeCandidate(
          combined.first,
          extractedViaOcr: false,
          ocrLooksLikeReceipt: false,
        );
        return;
      }
      if (combined.length >= 2) {
        state = state.copyWith(
          stage: SharedIntakeStage.candidatePicker,
          isProcessing: false,
          imageResult: extraction,
          textResult: qrTextIntel,
          mergedCandidates: combined,
          prefillText: qrRaw,
          extractedViaOcr: false,
          lastStatusMessage: 'Select a payment ID or link to check',
          eventVersion: state.eventVersion + 1,
        );
        return;
      }
    }

    // Rule 2: No QR found -> inspect OCR output merged with optional caption text.
    final ocrIntel = extraction.extractedTextResult;
    final receiptFields = extraction.receiptFields;
    final ocrLooksLikeReceipt = (receiptFields?.amount != null) ||
        (receiptFields?.utr12 != null) ||
        (ocrIntel?.utr12 != null) ||
        (ocrIntel?.classification == ExtractedMessageType.debitSms);

    // If OCR itself decoded a bank debit SMS screenshot, replace straight to /recovery.
    if (ocrIntel?.classification == ExtractedMessageType.debitSms) {
      final ocrTextJoined = extraction.ocrLines.isNotEmpty
          ? extraction.ocrLines.join('\n')
          : ocrIntel!.normalizedText;
      final hint = extraction.senderHeaderHint ??
          SmsAuthenticityChecker.inferSenderHeaderHint(extraction.ocrLines)
              ?.headerLabel;
      _navigateToRecoveryFromShare(
        router: router,
        rawText: ocrTextJoined,
        intelligence: ocrIntel!,
        screenshotPath: extraction.sourceImagePath ?? path,
        senderHeaderHint: hint,
      );
      return;
    }

    // If caption text is a confirmed bank debit SMS, replace straight to /recovery.
    // Pure OCR screenshots proceed through candidate analysis -> Verdict ("Extracted via OCR").
    if (captionIntel?.classification == ExtractedMessageType.debitSms) {
      _navigateToRecoveryFromShare(
        router: router,
        rawText: captionRaw,
        intelligence: captionIntel!,
        screenshotPath: extraction.sourceImagePath ?? path,
        senderHeaderHint: extraction.senderHeaderHint,
      );
      return;
    }

    final ocrCandidates = ocrIntel?.allCandidates ?? const <ExtractedCandidate>[];
    final captionCandidates =
        captionIntel?.allCandidates ?? const <ExtractedCandidate>[];
    final merged = _dedupCandidates([...ocrCandidates, ...captionCandidates]);
    final cameFromOcr = ocrCandidates.isNotEmpty;

    if (merged.length == 1) {
      await _releaseTempImageNow();
      final candidate = merged.first;
      await analyzeCandidate(
        candidate,
        extractedViaOcr: cameFromOcr,
        ocrLooksLikeReceipt: ocrLooksLikeReceipt,
        imageResult: extraction,
        textResult: ocrIntel ?? captionIntel,
      );
      return;
    }

    if (merged.length >= 2) {
      await _releaseTempImageNow();
      state = state.copyWith(
        stage: SharedIntakeStage.candidatePicker,
        isProcessing: false,
        imageResult: extraction,
        textResult: ocrIntel ?? captionIntel,
        mergedCandidates: merged,
        extractedViaOcr: cameFromOcr,
        ocrLooksLikeReceipt: ocrLooksLikeReceipt,
        prefillText: (ocrIntel?.normalizedText ?? captionRaw).trim(),
        lastStatusMessage: cameFromOcr
            ? 'Multiple IDs extracted via OCR — choose one to inspect'
            : 'Multiple IDs found in image + caption',
        eventVersion: state.eventVersion + 1,
      );
      return;
    }

    // Rule 3: Caption alone was an ignored pre-debit/credit/OTP notice.
    if (captionIntel?.classification ==
        ExtractedMessageType.creditOrReminderIgnored) {
      await _releaseTempImageNow();
      state = state.copyWith(
        stage: SharedIntakeStage.ignoredMessage,
        isProcessing: false,
        imageResult: extraction,
        textResult: captionIntel,
        prefillText: captionRaw,
        lastStatusMessage: captionIntel?.ignoredReason,
        eventVersion: state.eventVersion + 1,
      );
      return;
    }

    // Rule 4: Empty or unreadable image -> keep temp file available briefly for Retry/Crop.
    state = state.copyWith(
      stage: SharedIntakeStage.unreadableImage,
      isProcessing: false,
      imageResult: extraction,
      textResult: ocrIntel ?? captionIntel,
      lastError: extraction.failureReason ??
          'No readable UPI QR code or payment text found in the shared image.',
      prefillText: captionRaw.isNotEmpty ? captionRaw : null,
      eventVersion: state.eventVersion + 1,
    );
  }

  Future<void> _processTextShare(
    IncomingIntentPayload payload, {
    required int token,
    required GoRouter router,
  }) async {
    final raw = (payload.rawText ?? '').trim();
    if (raw.isEmpty) {
      state = state.copyWith(
        stage: SharedIntakeStage.noSignal,
        isProcessing: false,
        lastError: 'Shared text was empty.',
        eventVersion: state.eventVersion + 1,
      );
      return;
    }

    final intel = TextIntelligenceExtractor.extract(raw);
    if (token != _activeToken) return;

    switch (intel.classification) {
      case ExtractedMessageType.debitSms:
        _navigateToRecoveryFromShare(
          router: router,
          rawText: raw,
          intelligence: intel,
        );
        return;

      case ExtractedMessageType.creditOrReminderIgnored:
        state = state.copyWith(
          stage: SharedIntakeStage.ignoredMessage,
          isProcessing: false,
          textResult: intel,
          mergedCandidates: intel.allCandidates,
          prefillText: raw,
          lastStatusMessage: intel.ignoredReason ??
              'Message looks like a credit, OTP, or mandate reminder.',
          eventVersion: state.eventVersion + 1,
        );
        return;

      case ExtractedMessageType.upiUri:
      case ExtractedMessageType.scamChatWithIdOrLink:
      case ExtractedMessageType.plainVpaOrPhone:
        if (intel.allCandidates.length >= 2) {
          state = state.copyWith(
            stage: SharedIntakeStage.candidatePicker,
            isProcessing: false,
            textResult: intel,
            mergedCandidates: intel.allCandidates,
            prefillText: raw,
            lastStatusMessage:
                'Found ${intel.allCandidates.length} payment IDs/links. Select one to check:',
            eventVersion: state.eventVersion + 1,
          );
          return;
        }
        final single = intel.primaryCandidate;
        if (single != null) {
          await analyzeCandidate(
            single,
            extractedViaOcr: false,
            ocrLooksLikeReceipt: false,
            textResult: intel,
          );
          return;
        }
        break;

      case ExtractedMessageType.noSignalFound:
        break;
    }

    state = state.copyWith(
      stage: SharedIntakeStage.noSignal,
      isProcessing: false,
      textResult: intel,
      prefillText: raw,
      lastError:
          'No UPI ID, phone number, or payment link detected in shared text.',
      eventVersion: state.eventVersion + 1,
    );
  }

  void _navigateToRecoveryFromShare({
    required GoRouter router,
    required String rawText,
    required TextIntelligenceResult intelligence,
    String? screenshotPath,
    String? senderHeaderHint,
  }) {
    final smsResult = SmsParser.parseWithIntelligence(rawText);
    final version = state.eventVersion + 1;
    ref.read(sharedPostDebitPrefillProvider.notifier).setPrefill(
          SharedPostDebitPrefill(
            rawSmsText: rawText,
            debit: smsResult.debit,
            intelligence: intelligence,
            version: version,
          ),
        );
    state = state.copyWith(
      stage: SharedIntakeStage.completed,
      isProcessing: false,
      textResult: intelligence,
      debitSms: smsResult.debit,
      prefillText: rawText,
      clearPendingTempImagePath: screenshotPath == null,
      lastStatusMessage: 'Debit SMS extracted — opened Recovery & 1930 Hub.',
      eventVersion: version,
    );
    router.go(
      AppRoutes.recovery,
      extra: RecoveryRouteArgs(
        rawText: rawText,
        parsedDebit: smsResult.debit,
        intelligence: intelligence,
        screenshotPath: screenshotPath,
        senderHeaderHint: senderHeaderHint,
        fromShare: true,
      ),
    );
  }

  Future<ImageExtractionResult> _extractImage(String path) async {
    final overridePipeline = ref.read(sharedImagePipelineProvider);
    if (overridePipeline != null) {
      return overridePipeline.extractFromFile(path);
    }

    final gateway = ref.read(qrScanGatewayProvider);
    if (gateway is QrImageIntelligenceGateway) {
      return (gateway as QrImageIntelligenceGateway).extractFromImageFile(path);
    }

    final legacyQr = await gateway.decodeImageFile(path);
    if (legacyQr != null && legacyQr.trim().isNotEmpty) {
      return ImageExtractionResult(
        kind: ImageExtractionKind.qrFound,
        qrRaw: legacyQr.trim(),
        decodeMethodUsed: 'GATEWAY_QR',
        confidence: 1.0,
      );
    }

    return const ImageExtractionResult(
      kind: ImageExtractionKind.emptyOrUnreadable,
      failureReason: 'No readable UPI QR code or payment text found in image.',
    );
  }

  Future<void> _releaseTempImageNow() async {
    final tempPath = _pendingTempImagePath;
    _pendingTempImagePath = null;
    if (tempPath != null && tempPath.isNotEmpty) {
      await ref.read(shareIntentGatewayProvider).clearSharedFile(tempPath);
      state = state.copyWith(clearPendingTempImagePath: true);
    }
  }

  List<ExtractedCandidate> _dedupCandidates(List<ExtractedCandidate> input) {
    final seen = <String>{};
    final out = <ExtractedCandidate>[];
    for (final c in input) {
      final key =
          '${c.kind.wireValue}|${c.normalizedUri.trim().toLowerCase()}|${c.payeeVpa.trim().toLowerCase()}';
      if (seen.add(key)) {
        out.add(c);
      }
    }
    return List<ExtractedCandidate>.unmodifiable(out);
  }

  /// Analyzes a single extracted [ExtractedCandidate] and navigates straight to Verdict.
  Future<void> analyzeCandidate(
    ExtractedCandidate candidate, {
    bool? extractedViaOcr,
    bool? ocrLooksLikeReceipt,
    ImageExtractionResult? imageResult,
    TextIntelligenceResult? textResult,
  }) async {
    final token = _activeToken;
    final router = ref.read(appRouterProvider);
    final payload = state.lastPayload;
    final toggles = ref.read(demoContextTogglesProvider);

    final req = candidate.toAnalyzeRequest(
      txId: 'TXN_INTENT_${_clock().millisecondsSinceEpoch}',
      callerSource: payload?.callerSource ?? 'EXTERNAL_SHARE',
      context: toggles.toAnalyzeContext(),
      timestamp: toggles.effectiveTimestamp(),
    );

    state = state.copyWith(
      stage: SharedIntakeStage.analyzing,
      isProcessing: true,
      clearLastError: true,
      clearApiError: true,
      imageResult: imageResult,
      textResult: textResult,
      lastStatusMessage: 'Checking ${candidate.displayLabel}...',
      eventVersion: state.eventVersion + 1,
    );

    await _analyzeAndNavigateToVerdict(
      request: req,
      token: token,
      router: router,
      extractedViaOcr: extractedViaOcr ?? state.extractedViaOcr,
      ocrLooksLikeReceipt: ocrLooksLikeReceipt ?? state.ocrLooksLikeReceipt,
      extractionMethodLabel:
          (extractedViaOcr ?? state.extractedViaOcr) ? 'OCR' : imageResult?.decodeMethodUsed,
      prefillText: candidate.normalizedUri,
    );
  }

  Future<void> _analyzeAndNavigateToVerdict({
    required AnalyzeRequest request,
    required int token,
    required GoRouter router,
    required bool extractedViaOcr,
    required bool ocrLooksLikeReceipt,
    String? extractionMethodLabel,
    String? prefillText,
  }) async {
    try {
      final verdict =
          await ref.read(fraudRepositoryProvider).analyzeTransaction(request);
      if (token != _activeToken) return;

      final referrerLabel = state.lastPayload?.referrer;
      await _releaseTempImageNow();

      state = state.copyWith(
        stage: SharedIntakeStage.completed,
        isProcessing: false,
        prefillText: prefillText,
        extractedViaOcr: extractedViaOcr,
        ocrLooksLikeReceipt: ocrLooksLikeReceipt,
        clearFailedRequest: true,
        clearApiError: true,
        clearLastError: true,
        lastStatusMessage: 'Checked ${request.payeeVpa.isNotEmpty ? request.payeeVpa : request.rawUri}',
        eventVersion: state.eventVersion + 1,
      );

      final args = VerdictRouteArgs(
        request: request,
        verdict: verdict,
        extractedViaOcr: extractedViaOcr,
        ocrLooksLikeReceipt: ocrLooksLikeReceipt,
        extractionMethodLabel: extractionMethodLabel,
        referrerLabel: referrerLabel,
        utr12: state.textResult?.utr12 ??
            state.imageResult?.receiptFields?.utr12 ??
            '',
      );

      // Single atomic navigation to /scan/verdict: Scan Home sits cleanly underneath
      // so pressing Back from Verdict always returns straight to Scan Home.
      router.go(AppRoutes.verdictFromShare, extra: args);
    } on ApiException catch (error) {
      if (token != _activeToken) return;
      state = state.copyWith(
        stage: SharedIntakeStage.error,
        isProcessing: false,
        apiError: error,
        lastError: error.message,
        failedRequest: request,
        prefillText: prefillText,
        extractedViaOcr: extractedViaOcr,
        ocrLooksLikeReceipt: ocrLooksLikeReceipt,
        eventVersion: state.eventVersion + 1,
      );
    } catch (error) {
      if (token != _activeToken) return;
      state = state.copyWith(
        stage: SharedIntakeStage.error,
        isProcessing: false,
        lastError: 'Intent risk check failed: $error',
        failedRequest: request,
        prefillText: prefillText,
        eventVersion: state.eventVersion + 1,
      );
    }
  }

  /// Retries last unreadable image or failed API check cleanly.
  Future<void> retryLastAction() async {
    final failedReq = state.failedRequest;
    if (failedReq != null) {
      await _analyzeAndNavigateToVerdict(
        request: failedReq,
        token: ++_activeToken,
        router: ref.read(appRouterProvider),
        extractedViaOcr: state.extractedViaOcr,
        ocrLooksLikeReceipt: state.ocrLooksLikeReceipt,
        prefillText: state.prefillText,
      );
      return;
    }

    final lastPayload = state.lastPayload;
    if (lastPayload != null) {
      await handleIncomingIntent(lastPayload, bypassDedup: true);
    }
  }

  /// Lets the user pick a replacement gallery image directly inside `/incoming-check`.
  Future<void> pickReplacementImage() async {
    final picked = await ref.read(qrScanGatewayProvider).pickAndDecodeGalleryQr();
    if (picked != null && picked.trim().isNotEmpty) {
      final parsed = UpiUriParser.parseSharedText(picked);
      if (parsed.isValid) {
        await handleIncomingIntent(
          IncomingIntentPayload(
            kind: IncomingIntentKind.sendText,
            rawText: parsed.rawUri,
            callerSource: 'GALLERY_QR',
          ),
          bypassDedup: true,
        );
        return;
      }
    }
  }

  /// Re-evaluates a cropped/reselected local image file directly.
  Future<void> processReplacementImagePath(String imagePath) async {
    await handleIncomingIntent(
      IncomingIntentPayload(
        kind: IncomingIntentKind.sendImage,
        imagePath: imagePath,
        callerSource: state.lastPayload?.callerSource ?? 'GALLERY_SHARE',
      ),
      bypassDedup: true,
    );
  }
}
