import 'dart:async';

import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart'
    show MobileScannerBarcodeException;

import '../../core/auth/account_provider.dart';
import '../../core/config/api_config_provider.dart';
import '../../core/config/app_preferences_provider.dart';
import '../../core/network/dio_client.dart';
import '../../core/parsers/image_intelligence_pipeline.dart';
import '../../core/parsers/sms_parser.dart';
import '../../core/parsers/text_intelligence_extractor.dart';
import '../../core/parsers/upi_uri_parser.dart';
import '../../core/recovery/recovery_models.dart';
import '../../core/recovery/recovery_providers.dart';
import '../../core/share/shared_intake_coordinator.dart';
import '../../core/theme/daylight_stone_theme.dart';
import '../../core/widgets/live_checklist_sheet.dart';
import '../../data/models/models.dart';
import '../../data/repositories/repository_providers.dart';
import '../../router/app_router.dart';
import '../verdict/verdict_screen.dart';
import 'qr_scanner_panel.dart';
import 'scan_check_controller.dart';

export 'qr_scanner_panel.dart'
    show
        MobileScannerQrGateway,
        QrCameraSnapshot,
        QrCameraStatus,
        QrImageIntelligenceGateway,
        QrScanGateway,
        QrScannerLifecycleAdapter,
        QrScannerPanel,
        qrScanGatewayProvider;
export 'scanner_screen.dart' show ScannerScreen;

/// Daylight Stone `Home` tab (`0 = Home`): serene 2x2 utility hub with live
/// camera kept off Home onto dedicated `/scanner`.
class ScanCheckScreen extends ConsumerStatefulWidget {
  const ScanCheckScreen({super.key});

  @override
  ConsumerState<ScanCheckScreen> createState() => _ScanCheckScreenState();
}

class _ScanCheckScreenState extends ConsumerState<ScanCheckScreen> {
  final _pasteController = TextEditingController();
  final _pasteFocusNode = FocusNode();
  String? _inputError;
  ApiException? _apiError;
  bool _isAnalyzing = false;
  bool _isGalleryPicking = false;
  bool _showGalleryChecklist = false;
  int _galleryChecklistStage = 0;
  int _clientSeq = 1;
  _BackendHealthMode _healthMode = _BackendHealthMode.waking;
  int? _healthStatusCode;
  double? _healthLatencyMs;
  String? _healthError;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _checkLostGalleryPick();
      unawaited(_pingBackendHealth());
    });
  }

  Future<void> _pingBackendHealth() async {
    if (!mounted) return;
    setState(() {
      _healthMode = _BackendHealthMode.waking;
      _healthError = null;
    });
    final sw = Stopwatch()..start();
    try {
      final result = await ref.read(fraudRepositoryProvider).checkHealth();
      sw.stop();
      if (!mounted) return;
      final latency =
          result.latencyMs > 0 ? result.latencyMs : sw.elapsedMilliseconds.toDouble();
      setState(() {
        _healthLatencyMs = latency;
        _healthStatusCode = 200;
        _healthError = null;
        _healthMode = latency > 2500
            ? _BackendHealthMode.waking
            : _BackendHealthMode.live;
      });
    } on ApiException catch (error) {
      sw.stop();
      if (!mounted) return;
      setState(() {
        _healthLatencyMs = sw.elapsedMilliseconds.toDouble();
        _healthStatusCode = error.statusCode;
        _healthError = error.message;
        _healthMode = _BackendHealthMode.offline;
      });
    } catch (error) {
      sw.stop();
      if (!mounted) return;
      setState(() {
        _healthLatencyMs = sw.elapsedMilliseconds.toDouble();
        _healthStatusCode = null;
        _healthError = error.toString();
        _healthMode = _BackendHealthMode.offline;
      });
    }
  }

  void _openBackendDiagnosticSheet() {
    unawaited(_pingBackendHealth());
    final endpoint = '${ref.read(activeApiConfigProvider).normalizedBaseUrl}/health';
    showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      backgroundColor: AppColors.card,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetCtx) {
        final (statusText, dotColor) = switch (_healthMode) {
          _BackendHealthMode.live => ('Connected', AppColors.safeText),
          _BackendHealthMode.waking => ('Waking', AppColors.cautionText),
          _BackendHealthMode.offline => ('Unreachable', AppColors.dangerText),
        };
        return SafeArea(
          top: false,
          child: Padding(
            key: const Key('home_backend_diagnostic_sheet'),
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 22),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 36,
                    height: 4,
                    decoration: BoxDecoration(
                      color: AppColors.hairlineStrong,
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: dotColor,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      statusText,
                      style: AppText.sans(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        color: AppColors.ink,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                _DiagnosticRow(
                  label: 'HTTP status',
                  value: _healthStatusCode != null ? '$_healthStatusCode' : '—',
                ),
                const Divider(height: 1),
                _DiagnosticRow(
                  label: 'Latency',
                  value: _healthLatencyMs != null
                      ? '${_healthLatencyMs!.round()} ms'
                      : '—',
                ),
                const Divider(height: 1),
                _DiagnosticRow(
                  label: 'Endpoint',
                  value: endpoint,
                ),
                if (_healthError != null && _healthError!.isNotEmpty) ...[
                  const Divider(height: 1),
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Text(
                      _healthError!,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: AppText.sans(
                        fontSize: 12.5,
                        color: AppColors.dangerText,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  void dispose() {
    _pasteController.dispose();
    _pasteFocusNode.dispose();
    super.dispose();
  }

  Future<void> _checkLostGalleryPick() async {
    if (!mounted) return;
    try {
      final gateway = ref.read(qrScanGatewayProvider);
      final raw = await gateway.retrieveLostGalleryQr();
      if (!mounted || raw == null) return;
      if (raw.isEmpty) {
        setState(() {
          _inputError = 'No readable QR code found in the selected image.';
        });
        return;
      }
      await _analyzeRawInput(raw, callerSource: 'GALLERY_QR');
    } on MissingPluginException {
      // Non-Android host test environments do not register image_picker channel.
    } on UnimplementedError {
      // retrieveLostData() throws UnimplementedError on non-Android hosts.
    } on MobileScannerBarcodeException catch (error) {
      if (!mounted) return;
      setState(() => _inputError = error.toString());
    }
  }

  Future<void> _onPickFromGallery() async {
    if (kDebugMode) {
      debugPrint(
        '[HOME_TAP] checkImage tapped busy=${_isGalleryPicking || _isAnalyzing} '
        '(picking=$_isGalleryPicking, analyzing=$_isAnalyzing)',
      );
    }
    if (_isGalleryPicking || _isAnalyzing) return;
    setState(() {
      _isGalleryPicking = true;
      _showGalleryChecklist = true;
      _galleryChecklistStage = 0;
      _inputError = null;
      _apiError = null;
    });

    String? decodedQr;
    ImageExtractionResult? ocrResult;

    try {
      final gateway = ref.read(qrScanGatewayProvider);
      if (gateway case final QrImageIntelligenceGateway pipelineGateway) {
        if (mounted) setState(() => _galleryChecklistStage = 1);
        final result = await pipelineGateway.pickAndExtractGalleryImage();
        if (!mounted || result == null) return;

        if (result.kind == ImageExtractionKind.qrFound &&
            result.qrRaw != null &&
            result.qrRaw!.isNotEmpty) {
          if (mounted) setState(() => _galleryChecklistStage = 3);
          decodedQr = result.qrRaw!;
        } else if (result.kind == ImageExtractionKind.ocrTextFound) {
          if (mounted) setState(() => _galleryChecklistStage = 2);
          ocrResult = result;
        } else if (mounted) {
          setState(() {
            _inputError = result.failureReason ??
                'No readable QR code or UPI text found in the selected image.';
          });
        }
      } else {
        if (mounted) setState(() => _galleryChecklistStage = 1);
        final raw = await gateway.pickAndDecodeGalleryQr();
        if (!mounted || raw == null) {
          // Cancelled by user; finally will clear busy flags.
        } else if (raw.isEmpty) {
          setState(() {
            _inputError = 'No readable QR code found in the selected image.';
          });
        } else {
          setState(() => _galleryChecklistStage = 3);
          decodedQr = raw;
        }
      }
    } on PlatformException catch (error) {
      if (!mounted) return;
      setState(() {
        _inputError = error.message ?? 'Could not open gallery image picker.';
      });
    } on MobileScannerBarcodeException catch (error) {
      if (!mounted) return;
      setState(() {
        _inputError =
            error.message ?? 'Could not decode a QR code from this image.';
      });
    } on UnsupportedError catch (error) {
      if (!mounted) return;
      setState(() {
        _inputError = error.message ?? 'Image QR scanning is unsupported here.';
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _inputError = 'Could not inspect image: $error';
      });
    } finally {
      if (kDebugMode) {
        debugPrint('[HOME_STATE] reset galleryPicking=false checklist=false');
      }
      // Always release gallery-picking and checklist overlay BEFORE navigating
      // or opening follow-up sheets so returning to Home never leaves buttons locked.
      if (mounted) {
        setState(() {
          _isGalleryPicking = false;
          _showGalleryChecklist = false;
        });
      }
    }

    if (!mounted) return;
    if (decodedQr != null) {
      await _analyzeRawInput(decodedQr, callerSource: 'GALLERY_QR');
    } else if (ocrResult != null) {
      await _handleImageOcrFallbackResult(ocrResult);
    }
  }

  Future<void> _handleImageOcrFallbackResult(
    ImageExtractionResult result,
  ) async {
    final textResult = result.extractedTextResult;
    final ocrJoined = result.ocrLines.join('\n').trim();

    if (textResult?.classification == ExtractedMessageType.debitSms) {
      final rawForSms =
          ocrJoined.isNotEmpty ? ocrJoined : (textResult?.rawInput ?? '');
      if (!mounted) return;
      setState(() {
        _showGalleryChecklist = false;
        _isGalleryPicking = false;
      });
      await context.push(
        AppRoutes.recovery,
        extra: RecoveryRouteArgs(
          rawText: rawForSms,
          parsedDebit: SmsParser.parse(rawForSms),
          intelligence: textResult,
          screenshotPath: result.sourceImagePath,
          senderHeaderHint: result.senderHeaderHint,
        ),
      );
      return;
    }

    final candidates = textResult?.allCandidates ?? const [];
    final ocrSingleLine = result.ocrLines.join(' ');
    if (ocrSingleLine.isNotEmpty) {
      _pasteController.text =
          textResult?.primaryCandidate?.normalizedUri ?? ocrSingleLine;
    }

    if (candidates.length >= 2) {
      setState(() {
        _showGalleryChecklist = false;
        _isGalleryPicking = false;
      });
      await _showCandidatePickerSheet(
        candidates: candidates,
        notes: [
          'No QR barcode decoded; on-device OCR extracted ${candidates.length} candidates.',
          if (result.needsUserConfirm)
            'OCR repaired a banking handle; confirm candidate before checking.',
          ...?textResult?.extractionNotes,
        ],
      );
      return;
    }

    final primary = textResult?.primaryCandidate;
    if (primary != null &&
        primary.isPayableUpiCandidate &&
        !result.needsUserConfirm) {
      await _analyzeCandidate(primary, callerSource: 'GALLERY_OCR');
      return;
    }

    if (!mounted) return;
    setState(() => _showGalleryChecklist = false);
    if (candidates.isNotEmpty) {
      await _showCandidatePickerSheet(
        candidates: candidates,
        notes: [
          if (result.needsUserConfirm)
            'OCR auto-repaired VPA spelling — tap candidate below to verify.'
          else
            'No QR found; tap extracted target below to verify.',
          ...?textResult?.extractionNotes,
        ],
      );
    } else {
      setState(() {
        _inputError =
            'No payable UPI ID decoded. Receipt text placed into the input bar.';
      });
    }
  }

  /// Explicit tap-only clipboard read (never called automatically on launch).
  Future<void> _onCheckCopiedText() async {
    if (kDebugMode) {
      debugPrint('[HOME_TAP] pasteClipboard tapped busy=$_isAnalyzing');
    }
    if (_isAnalyzing) return;
    try {
      final data = await Clipboard.getData('text/plain');
      final text = data?.text?.trim() ?? '';
      if (!mounted) return;
      if (text.isEmpty) {
        setState(() => _inputError = 'Clipboard is empty.');
        return;
      }
      _pasteController.text = text;
      setState(() => _inputError = null);
      await _onCheckPastedInput();
    } on PlatformException catch (error) {
      if (!mounted) return;
      setState(() {
        _inputError = error.message ?? 'Could not read clipboard.';
      });
    }
  }

  Future<void> _onCheckPastedInput() async {
    if (kDebugMode) {
      debugPrint(
        '[HOME_TAP] upiSubmit tapped busy=$_isAnalyzing '
        'textLen=${_pasteController.text.length}',
      );
    }
    final rawText = _pasteController.text;
    final extraction = TextIntelligenceExtractor.extract(rawText);

    if (extraction.classification == ExtractedMessageType.debitSms) {
      setState(() => _inputError = null);
      await context.push(
        AppRoutes.recovery,
        extra: RecoveryRouteArgs(
          rawText: rawText,
          parsedDebit: SmsParser.parse(rawText),
          intelligence: extraction,
        ),
      );
      return;
    }

    if (extraction.classification ==
        ExtractedMessageType.creditOrReminderIgnored) {
      setState(() => _inputError = null);
      await _showIgnoredMessageSheet(extraction);
      return;
    }

    if (extraction.allCandidates.isEmpty) {
      setState(() {
        _inputError = 'Unrecognized UPI link, VPA, or 10-digit mobile number.';
      });
      return;
    }

    if (extraction.allCandidates.length == 1) {
      final only = extraction.primaryCandidate!;
      if (!only.isPayableUpiCandidate) {
        await _showCandidatePickerSheet(
          candidates: extraction.allCandidates,
          notes: [
            'External web/shortener link (${only.displayLabel}) found without a upi:// ID. Never enter a UPI PIN on a website.',
            ...extraction.extractionNotes,
          ],
        );
        return;
      }
      setState(() => _inputError = null);
      await _analyzeCandidate(only, callerSource: 'MANUAL_PASTE');
      return;
    }

    setState(() => _inputError = null);
    await _showCandidatePickerSheet(
      candidates: extraction.allCandidates,
      notes: extraction.extractionNotes,
    );
  }

  Future<void> _showIgnoredMessageSheet(
    TextIntelligenceResult extraction,
  ) async {
    final payableFallback = extraction.allCandidates
        .where((c) => c.isPayableUpiCandidate)
        .firstOrNull;
    await showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      backgroundColor: AppColors.card,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetCtx) {
        return SafeArea(
          top: false,
          child: Padding(
            key: const Key('home_ignored_sheet'),
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 22),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 36,
                    height: 4,
                    decoration: BoxDecoration(
                      color: AppColors.hairlineStrong,
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  'Message Ignored',
                  style: AppText.sans(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  extraction.ignoredReason ??
                      'This looks like a pre-debit reminder, credit alert, or OTP rather than an outgoing payment request.',
                  style: AppText.sans(
                    fontSize: 13.5,
                    color: AppColors.inkSecondary,
                    height: 1.45,
                  ),
                ),
                const SizedBox(height: 16),
                if (payableFallback != null) ...[
                  ElevatedButton(
                    key: const Key('scan_check_ignored_anyway_button'),
                    onPressed: () {
                      Navigator.of(sheetCtx).pop();
                      unawaited(
                        _analyzeCandidate(
                          payableFallback,
                          callerSource: 'MANUAL_PASTE',
                        ),
                      );
                    },
                    child: Text('Check ${payableFallback.displayLabel} anyway'),
                  ),
                  const SizedBox(height: 8),
                ],
                OutlinedButton(
                  onPressed: () => Navigator.of(sheetCtx).pop(),
                  child: const Text('Dismiss'),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _showCandidatePickerSheet({
    required List<ExtractedCandidate> candidates,
    required List<String> notes,
  }) async {
    await showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      backgroundColor: AppColors.card,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetCtx) {
        return SafeArea(
          top: false,
          child: SingleChildScrollView(
            key: const Key('home_candidate_picker_sheet'),
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 36,
                    height: 4,
                    decoration: BoxDecoration(
                      color: AppColors.hairlineStrong,
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  'Detected Targets',
                  style: AppText.sans(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (notes.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  ...notes.map(
                    (n) => Text(
                      n,
                      style: AppText.sans(
                        fontSize: 12.5,
                        color: AppColors.inkSecondary,
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                Wrap(
                  key: const Key('scan_multi_candidate_chips'),
                  spacing: 8,
                  runSpacing: 8,
                  children: candidates.map((cand) {
                    return ActionChip(
                      key: Key('scan_candidate_chip_${cand.id}'),
                      label: Text(
                        cand.displayLabel,
                        style: AppText.mono(fontSize: 12),
                      ),
                      onPressed: () {
                        Navigator.of(sheetCtx).pop();
                        unawaited(
                          _analyzeCandidate(
                            cand,
                            callerSource: 'MANUAL_PASTE',
                          ),
                        );
                      },
                    );
                  }).toList(),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _analyzeCandidate(
    ExtractedCandidate candidate, {
    required String callerSource,
  }) async {
    if (_isAnalyzing) return;
    if (!candidate.isPayableUpiCandidate) {
      setState(() {
        _inputError =
            'External URL (${candidate.displayLabel}) cannot be checked on UPI rails. Never enter a UPI PIN on websites.';
      });
      return;
    }
    final toggles = ref.read(demoContextTogglesProvider);
    final clock = ref.read(appClockProvider);
    final txId = 'TXN_CLIENT_${(_clientSeq++).toString().padLeft(3, '0')}';
    final request = candidate.toAnalyzeRequest(
      txId: txId,
      callerSource: callerSource,
      context: toggles.toAnalyzeContext(),
      timestamp: toggles.effectiveTimestamp(clock: clock),
    );
    await _runAnalyze(request);
  }

  Future<void> _analyzeRawInput(
    String rawInput, {
    required String callerSource,
  }) async {
    if (_isAnalyzing) return;
    final parsed = UpiUriParser.parse(rawInput);
    if (!parsed.isValid) {
      setState(() {
        _inputError = parsed.errorReason ?? 'Invalid UPI link, VPA, or number.';
      });
      return;
    }

    final toggles = ref.read(demoContextTogglesProvider);
    final clock = ref.read(appClockProvider);
    final txId = 'TXN_CLIENT_${(_clientSeq++).toString().padLeft(3, '0')}';
    final request = parsed.toAnalyzeRequest(
      txId: txId,
      callerSource: callerSource,
      context: toggles.toAnalyzeContext(),
      timestamp: toggles.effectiveTimestamp(clock: clock),
    );
    await _runAnalyze(request);
  }

  Future<void> _onScenarioTap(DemoScenarioPreset preset) async {
    if (_isAnalyzing) return;
    final toggles = ref.read(demoContextTogglesProvider);
    final clock = ref.read(appClockProvider);
    final txId = 'TXN_DEMO_${(_clientSeq++).toString().padLeft(3, '0')}';
    final request = preset.toRequest(
      txId: txId,
      toggles: toggles,
      clock: clock,
    );
    await _runAnalyze(request);
  }

  Future<void> _runAnalyze(AnalyzeRequest request) async {
    setState(() {
      _isAnalyzing = true;
      _inputError = null;
      _apiError = null;
    });

    RiskVerdict? verdict;
    try {
      final repo = ref.read(fraudRepositoryProvider);
      verdict = await repo.analyzeTransaction(request);
      if (!mounted) return;
      unawaited(
        ref.read(scanHistoryProvider.notifier).recordEntry(
              kind: request.callerSource.contains('SMS') ? 'SMS' : 'QR',
              title: request.payeeVpa.isNotEmpty
                  ? request.payeeVpa
                  : request.rawUri,
              subtitle: request.amountInr > 0
                  ? '₹${request.amountInr.toStringAsFixed(0)}'
                  : verdict.verifiedLegalName,
              riskScore: verdict.riskScore,
              isSmsAlert: false,
            ),
      );
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() {
        _showGalleryChecklist = false;
        _apiError = error;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _showGalleryChecklist = false;
        _apiError = ApiException(
          type: ApiErrorType.unknown,
          message: 'Analysis failed: $error',
          isRetryable: true,
        );
      });
    } finally {
      if (kDebugMode) {
        debugPrint('[HOME_STATE] reset busy=false');
      }
      if (mounted) {
        setState(() {
          _isAnalyzing = false;
          _showGalleryChecklist = false;
        });
      }
    }

    if (!mounted || verdict == null) return;
    await context.push(
      AppRoutes.verdict,
      extra: VerdictRouteArgs(request: request, verdict: verdict),
    );
  }

  Future<void> _openHelpAndDemoSheet() async {
    await showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      backgroundColor: AppColors.card,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetCtx) {
        return Consumer(
          builder: (context, sheetRef, _) {
            final toggles = sheetRef.watch(demoContextTogglesProvider);
            final notifier =
                sheetRef.read(demoContextTogglesProvider.notifier);
            final scenariosAsync = sheetRef.watch(demoScenariosProvider);
            final scenarios =
                scenariosAsync.value ?? const <DemoScenarioPreset>[];

            return SafeArea(
              top: false,
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.sizeOf(context).height * 0.82,
                ),
                child: SingleChildScrollView(
                  key: const Key('home_help_sheet'),
                  padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Center(
                        child: Container(
                          width: 36,
                          height: 4,
                          decoration: BoxDecoration(
                            color: AppColors.hairlineStrong,
                            borderRadius: BorderRadius.circular(999),
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              'Demo Signals & Test Presets',
                              style: AppText.sans(
                                fontSize: 18,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          if (toggles.activeCount > 0)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 9,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: AppColors.accentSoft,
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(
                                '${toggles.activeCount} active',
                                style: AppText.mono(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  color: AppColors.accent,
                                ),
                              ),
                            ),
                          TextButton(
                            key: const Key('context_sheet_done_button'),
                            onPressed: () => Navigator.of(sheetCtx).pop(),
                            child: const Text('Done'),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Toggle simulated risk signals or run one-tap offline scenarios.',
                        style: AppText.sans(
                          fontSize: 13,
                          color: AppColors.inkSecondary,
                        ),
                      ),
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          _DemoToggleChip(
                            chipKey: const Key('toggle_active_call'),
                            label: 'Active Call',
                            selected: toggles.isActiveCall,
                            onSelected: notifier.toggleActiveCall,
                          ),
                          _DemoToggleChip(
                            chipKey: const Key('toggle_sim_swap'),
                            label: 'SIM Swap <24h',
                            selected: toggles.simChanged24h,
                            onSelected: notifier.toggleSimSwap,
                          ),
                          _DemoToggleChip(
                            chipKey: const Key('toggle_new_device'),
                            label: 'New Device',
                            selected: toggles.isNewDevice,
                            onSelected: notifier.toggleNewDevice,
                          ),
                          _DemoToggleChip(
                            chipKey: const Key('toggle_3am_clock'),
                            label: '3:00 AM Clock',
                            selected: toggles.is3AmClock,
                            onSelected: notifier.toggle3AmClock,
                          ),
                          _DemoToggleChip(
                            chipKey: const Key('toggle_stop_switch'),
                            label: 'UPI Stop Switch',
                            selected: toggles.stopSwitchActive,
                            isDanger: true,
                            onSelected: notifier.toggleStopSwitch,
                          ),
                        ],
                      ),
                      if (scenarios.isNotEmpty) ...[
                        const SizedBox(height: 18),
                        Text(
                          'ONE-TAP TEST SCENARIOS',
                          style: AppText.indexLabel(),
                        ),
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: scenarios.map((preset) {
                            return ActionChip(
                              key: Key('scenario_chip_${preset.id}'),
                              label: Text(
                                preset.title,
                                style: AppText.sans(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              onPressed: () {
                                Navigator.of(sheetCtx).pop();
                                unawaited(_onScenarioTap(preset));
                              },
                            );
                          }).toList(),
                        ),
                      ],
                      const SizedBox(height: 18),
                      const Divider(height: 1),
                      const SizedBox(height: 8),
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(
                          Icons.info_outline_rounded,
                          color: AppColors.inkSecondary,
                        ),
                        title: Text(
                          'Assumptions & Limitations',
                          style: AppText.sans(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        trailing: const Icon(Icons.chevron_right_rounded),
                        onTap: () {
                          Navigator.of(sheetCtx).pop();
                          context.push(AppRoutes.settingsLimitations);
                        },
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  Future<void> _openQuickCheckSheet() async {
    await showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      backgroundColor: AppColors.card,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetCtx) {
        return SafeArea(
          top: false,
          child: Padding(
            key: const Key('home_quick_check_sheet'),
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 22),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 36,
                    height: 4,
                    decoration: BoxDecoration(
                      color: AppColors.hairlineStrong,
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  'Quick Check',
                  style: AppText.sans(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 10),
                ListTile(
                  key: const Key('quick_check_camera'),
                  contentPadding: EdgeInsets.zero,
                  leading: const CircleAvatar(
                    backgroundColor: AppColors.cardSubtle,
                    child: Icon(
                      Icons.qr_code_scanner_rounded,
                      color: AppColors.ink,
                    ),
                  ),
                  title: const Text('Launch live camera'),
                  subtitle: const Text('Full-screen QR scanner'),
                  onTap: () {
                    Navigator.of(sheetCtx).pop();
                    context.push(AppRoutes.scanner);
                  },
                ),
                ListTile(
                  key: const Key('quick_check_image'),
                  contentPadding: EdgeInsets.zero,
                  leading: const CircleAvatar(
                    backgroundColor: AppColors.cardSubtle,
                    child: Icon(
                      Icons.photo_library_outlined,
                      color: AppColors.ink,
                    ),
                  ),
                  title: const Text('Check image or screenshot'),
                  subtitle: const Text('QR decode + on-device OCR'),
                  onTap: () {
                    Navigator.of(sheetCtx).pop();
                    unawaited(_onPickFromGallery());
                  },
                ),
                ListTile(
                  key: const Key('quick_check_paste'),
                  contentPadding: EdgeInsets.zero,
                  leading: const CircleAvatar(
                    backgroundColor: AppColors.cardSubtle,
                    child: Icon(Icons.link_rounded, color: AppColors.ink),
                  ),
                  title: const Text('Paste text or UPI link'),
                  subtitle: const Text('Focus input bar below'),
                  onTap: () {
                    Navigator.of(sheetCtx).pop();
                    _pasteFocusNode.requestFocus();
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  String _greetingLine(UserAccount? account) {
    if (account == null || !account.isSignedIn) {
      return 'ScamScanner,';
    }
    final first = account.displayName.trim().split(RegExp(r'\s+')).first;
    if (first.isEmpty) return 'ScamScanner,';
    return 'Hi $first,';
  }

  @override
  Widget build(BuildContext context) {
    final toggles = ref.watch(demoContextTogglesProvider);
    ref.watch(demoScenariosProvider);
    final recoveryCases = ref.watch(recoveryCasesProvider).value ?? const [];
    final scanHistory =
        ref.watch(scanHistoryProvider).value ?? const <ScanHistoryEntry>[];
    final account = ref.watch(currentAccountStateProvider).activeAccount;
    final hapticsEnabled = ref.watch(activeAppPreferencesProvider).hapticsEnabled;
    final savedCount = recoveryCases.length;
    final busyAnalyzing = _isAnalyzing || _isGalleryPicking;

    ref.listen<ShareIntentState>(shareIntentCoordinatorProvider, (prev, next) {
      if (next.eventVersion == prev?.eventVersion) return;
      if (next.prefillText != null && next.prefillText!.isNotEmpty) {
        _pasteController.text = next.prefillText!;
      }
    });

    ref.listen<int>(homeQuickCheckTriggerProvider, (prev, next) {
      if (next != prev) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) {
            unawaited(_openQuickCheckSheet());
          }
        });
      }
    });

    final safeBottom = MediaQuery.paddingOf(context).bottom;

    return Scaffold(
      backgroundColor: AppColors.canvas,
      resizeToAvoidBottomInset: true,
      body: Stack(
        children: [
          SafeArea(
            bottom: false,
            child: SingleChildScrollView(
              key: const Key('home_scroll_view'),
              physics: const AlwaysScrollableScrollPhysics(),
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: EdgeInsets.fromLTRB(20, 12, 20, safeBottom + 96),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Top row: Help `?` circle on left, compact backend status pill on right
                  Row(
                    children: [
                      _HeaderCircleButton(
                        buttonKey: const Key('home_help_button'),
                        tooltip: 'Demo context & scenarios',
                        onTap: _openHelpAndDemoSheet,
                        child: Stack(
                          clipBehavior: Clip.none,
                          children: [
                            const Icon(
                              Icons.help_outline_rounded,
                              size: 20,
                              color: AppColors.ink,
                            ),
                            if (toggles.activeCount > 0)
                              Positioned(
                                right: -3,
                                top: -3,
                                child: Container(
                                  width: 8,
                                  height: 8,
                                  decoration: const BoxDecoration(
                                    color: AppColors.accent,
                                    shape: BoxShape.circle,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                      const Spacer(),
                      _BackendStatusPill(
                        mode: _healthMode,
                        onTap: _openBackendDiagnosticSheet,
                      ),
                    ],
                  ),
                  const SizedBox(height: 22),
                  // Two-tone generous greeting
                  Text(
                    _greetingLine(account),
                    key: const Key('home_greeting_prefix'),
                    style: AppText.sans(
                      fontSize: 25,
                      fontWeight: FontWeight.w500,
                      color: AppColors.inkMuted,
                      letterSpacing: -0.5,
                      height: 1.15,
                    ),
                  ),
                  Text(
                    'What are we checking?',
                    key: const Key('home_greeting_title'),
                    style: AppText.sans(
                      fontSize: 28,
                      fontWeight: FontWeight.w700,
                      color: AppColors.ink,
                      letterSpacing: -0.8,
                      height: 1.18,
                    ),
                  ),
                  const SizedBox(height: 18),
                  if (_apiError != null) ...[
                    _ApiErrorCard(
                      error: _apiError!,
                      onDismiss: () => setState(() => _apiError = null),
                    ),
                    const SizedBox(height: 12),
                  ] else if (toggles.stopSwitchActive) ...[
                    Container(
                      key: const Key('home_stop_switch_chip'),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.dangerBg,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: AppColors.dangerText.withValues(alpha: 0.35),
                        ),
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.block_rounded,
                            size: 16,
                            color: AppColors.dangerText,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'UPI Stop Switch is ON (checks blocked)',
                              style: AppText.sans(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: AppColors.dangerText,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],
                  // 2x2 Utility Grid
                  Row(
                    children: [
                      Expanded(
                        child: _HomeActionTile(
                          tileKey: const Key('home_tile_scan_qr'),
                          icon: Icons.qr_code_scanner_rounded,
                          title: 'Scan QR',
                          subtitle: 'Camera viewfinder',
                          hapticsEnabled: hapticsEnabled,
                          onTap: () => context.push(AppRoutes.scanner),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: _HomeActionTile(
                          tileKey: const Key('home_tile_check_image'),
                          icon: Icons.photo_library_outlined,
                          title: 'Check Image',
                          subtitle: 'Screenshots, QR photos',
                          hapticsEnabled: hapticsEnabled,
                          onTap: busyAnalyzing ? null : _onPickFromGallery,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: _HomeActionTile(
                          tileKey: const Key('home_tile_check_sms'),
                          icon: Icons.sms_outlined,
                          title: 'Check SMS',
                          subtitle: 'Spoof test & 1930 help',
                          hapticsEnabled: hapticsEnabled,
                          onTap: () => context.push(
                            AppRoutes.recovery,
                            extra: const RecoveryRouteArgs(
                              openSavedCases: false,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: _HomeActionTile(
                          tileKey: const Key('home_tile_cases'),
                          icon: Icons.folder_outlined,
                          title: 'Cases & History',
                          subtitle: 'Saved alerts, PDF kit',
                          hapticsEnabled: hapticsEnabled,
                          badgeCount: savedCount,
                          badgeKey: const Key('home_cases_badge'),
                          onTap: () => context.push(
                            AppRoutes.recovery,
                            extra: const RecoveryRouteArgs(
                              openSavedCases: true,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  _RecentChecksSection(
                    entries: scanHistory.take(3).toList(growable: false),
                    onSeeAll: () => context.push(
                      AppRoutes.recovery,
                      extra: const RecoveryRouteArgs(
                        openSavedCases: true,
                        initialTabIndex: 2,
                      ),
                    ),
                    onTapEntry: (entry) {
                      if (entry.isSmsAlert || entry.kind == 'SMS') {
                        context.push(
                          AppRoutes.recovery,
                          extra: const RecoveryRouteArgs(
                            openSavedCases: true,
                          ),
                        );
                      } else {
                        unawaited(
                          _analyzeRawInput(
                            entry.title,
                            callerSource: 'RECENT_HISTORY',
                          ),
                        );
                      }
                    },
                    onTapHint: (hint) {
                      if (hint == 'Debit SMS') {
                        context.push(
                          AppRoutes.recovery,
                          extra: const RecoveryRouteArgs(
                            openSavedCases: false,
                          ),
                        );
                        return;
                      }
                      if (hint == 'upi:// link' &&
                          _pasteController.text.isEmpty) {
                        _pasteController.text = 'upi://pay?pa=';
                        _pasteController.selection = TextSelection.collapsed(
                          offset: _pasteController.text.length,
                        );
                      }
                      _pasteFocusNode.requestFocus();
                    },
                  ),
                  const SizedBox(height: 12),
                  _Emergency1930Strip(
                    onTap: () => context.push(
                      AppRoutes.recovery,
                      extra: const RecoveryRouteArgs(
                        openSavedCases: false,
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  // Unified scrolling #FFFFFF pill paste bar
                  _BottomPastePillBar(
                    controller: _pasteController,
                    focusNode: _pasteFocusNode,
                    busy: busyAnalyzing,
                    errorText: _inputError,
                    onChanged: (_) {
                      if (_inputError != null) {
                        setState(() => _inputError = null);
                      }
                    },
                    onSubmitted: _onCheckPastedInput,
                    onPasteFromClipboard: _onCheckCopiedText,
                  ),
                ],
              ),
            ),
          ),
          if (_showGalleryChecklist)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: LiveChecklistSheet(
                title: 'Inspecting image…',
                subtitle: 'Running QR decode and OCR extraction',
                sourceChip: 'IMAGE',
                animate: false,
                steps: LiveChecklistSheet.buildAnalysisSteps(
                  activeStageIndex: _galleryChecklistStage,
                  isImage: true,
                ),
                onCancel: () {
                  setState(() {
                    _showGalleryChecklist = false;
                    _isGalleryPicking = false;
                    _isAnalyzing = false;
                  });
                },
              ),
            ),
        ],
      ),
    );
  }
}

class _HeaderCircleButton extends StatelessWidget {
  const _HeaderCircleButton({
    required this.buttonKey,
    required this.tooltip,
    required this.onTap,
    required this.child,
  });

  final Key buttonKey;
  final String tooltip;
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.card,
      shape: const CircleBorder(
        side: BorderSide(color: AppColors.hairline, width: 1),
      ),
      child: InkWell(
        key: buttonKey,
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: Tooltip(
          message: tooltip,
          child: SizedBox(
            width: 42,
            height: 42,
            child: Center(child: child),
          ),
        ),
      ),
    );
  }
}

class _HomeActionTile extends StatefulWidget {
  const _HomeActionTile({
    required this.tileKey,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.hapticsEnabled = true,
    this.badgeCount = 0,
    this.badgeKey,
  });

  final Key tileKey;
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback? onTap;
  final bool hapticsEnabled;
  final int badgeCount;
  final Key? badgeKey;

  @override
  State<_HomeActionTile> createState() => _HomeActionTileState();
}

class _HomeActionTileState extends State<_HomeActionTile> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTapDown: widget.onTap == null
          ? null
          : (_) => setState(() => _pressed = true),
      onTapUp: (_) => setState(() => _pressed = false),
      onTapCancel: () => setState(() => _pressed = false),
      child: AnimatedScale(
        scale: _pressed ? 0.97 : 1.0,
        duration: const Duration(milliseconds: 110),
        curve: AppMotion.crispCurve,
        child: Material(
          color: AppColors.card,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: const BorderSide(color: AppColors.hairline, width: 1),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            key: widget.tileKey,
            onTap: widget.onTap == null
                ? null
                : () {
                    unawaited(
                      AppMotion.selectionTap(enabled: widget.hapticsEnabled),
                    );
                    widget.onTap!();
                  },
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 18, 16, 18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: 38,
                        height: 38,
                        decoration: BoxDecoration(
                          color: AppColors.cardSubtle,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: AppColors.hairline),
                        ),
                        child: Icon(widget.icon, size: 20, color: AppColors.ink),
                      ),
                      const Spacer(),
                      if (widget.badgeCount > 0)
                        Container(
                          key: widget.badgeKey,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.accent,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            '${widget.badgeCount}',
                            style: AppText.mono(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700,
                              color: AppColors.card,
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  Text(
                    widget.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.sans(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w700,
                      color: AppColors.ink,
                      letterSpacing: -0.2,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    widget.subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.sans(
                      fontSize: 12.5,
                      color: AppColors.inkSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _BottomPastePillBar extends StatelessWidget {
  const _BottomPastePillBar({
    required this.controller,
    required this.focusNode,
    required this.busy,
    required this.errorText,
    required this.onChanged,
    required this.onSubmitted,
    required this.onPasteFromClipboard,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final bool busy;
  final String? errorText;
  final ValueChanged<String> onChanged;
  final VoidCallback onSubmitted;
  final VoidCallback onPasteFromClipboard;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (errorText != null) ...[
          Padding(
            padding: const EdgeInsets.only(left: 12, bottom: 5),
            child: Text(
              errorText!,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: AppText.sans(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: AppColors.dangerText,
              ),
            ),
          ),
        ],
        Container(
          padding: const EdgeInsets.fromLTRB(14, 5, 6, 5),
          decoration: BoxDecoration(
            color: AppColors.card,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: errorText != null
                  ? AppColors.dangerText
                  : AppColors.hairline,
              width: 1,
            ),
          ),
          child: Row(
            children: [
              const Icon(
                Icons.link_rounded,
                size: 19,
                color: AppColors.inkMuted,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  key: const Key('scan_paste_input'),
                  controller: controller,
                  focusNode: focusNode,
                  textInputAction: TextInputAction.search,
                  style: AppText.sans(fontSize: 13.5),
                  decoration: const InputDecoration(
                    hintText: 'Paste link, UPI ID, or SMS',
                    filled: false,
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    errorBorder: InputBorder.none,
                    focusedErrorBorder: InputBorder.none,
                    isDense: true,
                    contentPadding: EdgeInsets.symmetric(vertical: 8),
                  ),
                  onChanged: onChanged,
                  onSubmitted: (_) {
                    if (!busy) onSubmitted();
                  },
                ),
              ),
              IconButton(
                key: const Key('scan_check_copied_button'),
                tooltip: 'Paste from clipboard',
                onPressed: busy ? null : onPasteFromClipboard,
                visualDensity: VisualDensity.compact,
                icon: const Icon(
                  Icons.content_paste_rounded,
                  size: 18,
                  color: AppColors.inkSecondary,
                ),
              ),
              const SizedBox(width: 2),
              Material(
                color: AppColors.ink,
                shape: const CircleBorder(),
                child: InkWell(
                  key: const Key('scan_check_link_button'),
                  customBorder: const CircleBorder(),
                  onTap: busy ? null : onSubmitted,
                  child: const SizedBox(
                    width: 36,
                    height: 36,
                    child: Icon(
                      Icons.arrow_forward_rounded,
                      size: 18,
                      color: AppColors.card,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _DemoToggleChip extends StatelessWidget {
  const _DemoToggleChip({
    required this.chipKey,
    required this.label,
    required this.selected,
    required this.onSelected,
    this.isDanger = false,
  });

  final Key chipKey;
  final String label;
  final bool selected;
  final ValueChanged<bool> onSelected;
  final bool isDanger;

  @override
  Widget build(BuildContext context) {
    final activeBg = isDanger ? AppColors.dangerText : AppColors.ink;
    return FilterChip(
      key: chipKey,
      selected: selected,
      showCheckmark: false,
      backgroundColor: AppColors.cardSubtle,
      selectedColor: activeBg,
      side: BorderSide(
        color: selected
            ? activeBg
            : (isDanger ? AppColors.dangerText : AppColors.hairline),
      ),
      label: Text(
        label,
        style: AppText.sans(
          fontSize: 12.5,
          fontWeight: FontWeight.w600,
          color: selected
              ? AppColors.card
              : (isDanger ? AppColors.dangerText : AppColors.ink),
        ),
      ),
      onSelected: onSelected,
    );
  }
}

class _ApiErrorCard extends StatelessWidget {
  const _ApiErrorCard({
    required this.error,
    required this.onDismiss,
  });

  final ApiException error;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final isAuth = error.type == ApiErrorType.unauthorized;
    final fg = isAuth ? AppColors.dangerText : AppColors.cautionText;
    final bg = isAuth ? AppColors.dangerBg : AppColors.cautionBg;

    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: fg.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.error_outline_rounded, size: 18, color: fg),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  error.message,
                  style: AppText.sans(
                    fontWeight: FontWeight.w600,
                    fontSize: 13,
                    color: fg,
                  ),
                ),
              ),
            ],
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton(
                onPressed: onDismiss,
                child: const Text('Dismiss'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _RecentChecksSection extends StatelessWidget {
  const _RecentChecksSection({
    required this.entries,
    required this.onSeeAll,
    required this.onTapEntry,
    required this.onTapHint,
  });

  final List<ScanHistoryEntry> entries;
  final VoidCallback onSeeAll;
  final ValueChanged<ScanHistoryEntry> onTapEntry;
  final ValueChanged<String> onTapHint;

  @override
  Widget build(BuildContext context) {
    return Column(
      key: const Key('home_recent_checks_section'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Text(
              'Recent checks',
              style: AppText.sans(
                fontSize: 13.5,
                fontWeight: FontWeight.w700,
                color: AppColors.ink,
              ),
            ),
            const Spacer(),
            InkWell(
              key: const Key('home_recent_see_all'),
              borderRadius: BorderRadius.circular(8),
              onTap: onSeeAll,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                child: Text(
                  'See all',
                  style: AppText.sans(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: AppColors.inkSecondary,
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (entries.isEmpty)
          Container(
            key: const Key('home_recent_empty_card'),
            padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
            decoration: BoxDecoration(
              color: AppColors.card,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppColors.hairline),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'No checks yet — scan a QR or paste a link',
                  style: AppText.sans(
                    fontSize: 13,
                    color: AppColors.inkSecondary,
                  ),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: ['upi:// link', 'UPI ID', 'Debit SMS']
                      .map(
                        (label) => InkWell(
                          onTap: () => onTapHint(label),
                          borderRadius: BorderRadius.circular(999),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.cardSubtle,
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(color: AppColors.hairline),
                            ),
                            child: Text(
                              label,
                              style: AppText.mono(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: AppColors.inkSecondary,
                              ),
                            ),
                          ),
                        ),
                      )
                      .toList(),
                ),
              ],
            ),
          )
        else
          Container(
            key: const Key('home_recent_list_card'),
            decoration: BoxDecoration(
              color: AppColors.card,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppColors.hairline),
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                for (var i = 0; i < entries.length; i++) ...[
                  if (i > 0)
                    const Divider(
                      height: 1,
                      thickness: 1,
                      color: AppColors.hairline,
                    ),
                  _RecentHistoryRow(
                    entry: entries[i],
                    onTap: () => onTapEntry(entries[i]),
                  ),
                ],
              ],
            ),
          ),
      ],
    );
  }
}

class _RecentHistoryRow extends StatelessWidget {
  const _RecentHistoryRow({
    required this.entry,
    required this.onTap,
  });

  final ScanHistoryEntry entry;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tier = RiskTier.fromScore(entry.riskScore);
    final (pillLabel, pillBg, pillFg) = switch (tier) {
      RiskTier.low => ('Low', AppColors.safeBg, AppColors.safeText),
      RiskTier.medium => ('Caution', AppColors.cautionBg, AppColors.cautionText),
      RiskTier.high => ('High', AppColors.dangerBg, AppColors.dangerText),
    };
    final icon = switch (entry.kind.toUpperCase()) {
      'SMS' => Icons.sms_outlined,
      'URL' => Icons.link_rounded,
      'PDF' => Icons.picture_as_pdf_outlined,
      _ => Icons.qr_code_rounded,
    };

    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        child: Row(
          children: [
            Icon(icon, size: 18, color: AppColors.inkMuted),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    entry.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.sans(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: AppColors.ink,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${entry.subtitle} · ${_formatAge(entry.createdAt)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.mono(
                      fontSize: 11,
                      color: AppColors.inkMuted,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
              decoration: BoxDecoration(
                color: pillBg,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                pillLabel,
                style: AppText.sans(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: pillFg,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  static String _formatAge(DateTime ts) {
    final diff = DateTime.now().difference(ts);
    if (diff.inMinutes < 1) return 'now';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m';
    if (diff.inHours < 24) return '${diff.inHours}h';
    return '${diff.inDays}d';
  }
}

class _Emergency1930Strip extends StatelessWidget {
  const _Emergency1930Strip({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: AppColors.hairline),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: const Key('home_emergency_1930_strip'),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
          child: Row(
            children: [
              Container(
                width: 28,
                height: 28,
                decoration: BoxDecoration(
                  color: AppColors.accentSoft,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Icon(
                  Icons.phone_in_talk_outlined,
                  size: 16,
                  color: AppColors.accent,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Lost money? Call 1930',
                  style: AppText.sans(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: AppColors.ink,
                  ),
                ),
              ),
              Text(
                'Recovery',
                style: AppText.sans(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: AppColors.inkSecondary,
                ),
              ),
              const SizedBox(width: 2),
              const Icon(
                Icons.chevron_right_rounded,
                size: 18,
                color: AppColors.inkMuted,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

enum _BackendHealthMode { live, waking, offline }

class _BackendStatusPill extends StatelessWidget {
  const _BackendStatusPill({
    required this.mode,
    required this.onTap,
  });

  final _BackendHealthMode mode;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final (label, dotColor) = switch (mode) {
      _BackendHealthMode.live => ('Live', AppColors.safeText),
      _BackendHealthMode.waking => ('Waking', AppColors.cautionText),
      _BackendHealthMode.offline => ('Offline', AppColors.dangerText),
    };

    return Material(
      color: AppColors.card,
      shape: const StadiumBorder(
        side: BorderSide(color: AppColors.hairline, width: 1),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: const Key('home_backend_status_pill'),
        onTap: onTap,
        child: SizedBox(
          height: 28,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  key: const Key('home_backend_status_dot'),
                  width: 6,
                  height: 6,
                  decoration: BoxDecoration(
                    color: dotColor,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 6),
                Text(
                  label,
                  style: AppText.sans(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: AppColors.inkSecondary,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _DiagnosticRow extends StatelessWidget {
  const _DiagnosticRow({
    required this.label,
    required this.value,
  });

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        children: [
          Text(
            label,
            style: AppText.sans(
              fontSize: 12.5,
              color: AppColors.inkSecondary,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              value,
              textAlign: TextAlign.right,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppText.mono(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: AppColors.ink,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
