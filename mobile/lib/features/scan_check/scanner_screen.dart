import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart'
    show MobileScannerBarcodeException;

import '../../core/network/dio_client.dart';
import '../../core/parsers/image_intelligence_pipeline.dart';
import '../../core/parsers/sms_parser.dart';
import '../../core/parsers/text_intelligence_extractor.dart';
import '../../core/parsers/upi_uri_parser.dart';
import '../../core/recovery/recovery_models.dart';
import '../../core/theme/daylight_stone_theme.dart';
import '../../core/widgets/live_checklist_sheet.dart';
import '../../data/models/models.dart';
import '../../data/repositories/repository_providers.dart';
import '../../router/app_router.dart';
import '../verdict/verdict_screen.dart';
import 'qr_scanner_panel.dart';
import 'scan_check_controller.dart';

/// Full-screen dedicated `/scanner` route keeping hardware camera off `Home`
/// while preserving the 10-second inactivity auto-shutoff and lifecycle guards.
class ScannerScreen extends ConsumerStatefulWidget {
  const ScannerScreen({
    super.key,
    this.idleDuration = const Duration(seconds: 10),
  });

  final Duration idleDuration;

  @override
  ConsumerState<ScannerScreen> createState() => _ScannerScreenState();
}

class _ScannerScreenState extends ConsumerState<ScannerScreen> {
  final _pasteFocusNode = FocusNode();
  bool _isBusyAnalyzing = false;
  bool _isGalleryPicking = false;
  bool _checklistVisible = false;
  bool _checklistIsImage = true;
  int _activeChecklistStage = 0;
  int _clientSeq = 1;
  String? _bannerError;

  @override
  void dispose() {
    _pasteFocusNode.dispose();
    super.dispose();
  }

  Future<void> _onGalleryPick() async {
    if (_isGalleryPicking || _isBusyAnalyzing) return;
    setState(() {
      _isGalleryPicking = true;
      _checklistVisible = true;
      _checklistIsImage = true;
      _activeChecklistStage = 0;
      _bannerError = null;
    });

    try {
      final gateway = ref.read(qrScanGatewayProvider);
      if (gateway case final QrImageIntelligenceGateway pipelineGateway) {
        if (!mounted) return;
        setState(() => _activeChecklistStage = 1);
        final result = await pipelineGateway.pickAndExtractGalleryImage();
        if (!mounted) return;
        if (result == null) {
          setState(() {
            _checklistVisible = false;
            _isGalleryPicking = false;
          });
          return;
        }

        if (result.kind == ImageExtractionKind.qrFound &&
            (result.qrRaw ?? '').isNotEmpty) {
          setState(() {
            _isGalleryPicking = false;
            _activeChecklistStage = 3;
          });
          await _analyzeRawInput(
            result.qrRaw!,
            callerSource: 'GALLERY_QR',
            fromImage: true,
          );
          return;
        }

        if (result.kind == ImageExtractionKind.ocrTextFound) {
          setState(() {
            _isGalleryPicking = false;
            _activeChecklistStage = 2;
          });
          await _handleOcrFallback(result);
          return;
        }

        setState(() {
          _checklistVisible = false;
          _isGalleryPicking = false;
          _bannerError = result.failureReason ??
              'No readable QR code or UPI text found in the selected image.';
        });
        return;
      }

      if (!mounted) return;
      setState(() => _activeChecklistStage = 1);
      final raw = await gateway.pickAndDecodeGalleryQr();
      if (!mounted) return;
      if (raw == null) {
        setState(() {
          _checklistVisible = false;
          _isGalleryPicking = false;
        });
        return;
      }
      if (raw.isEmpty) {
        setState(() {
          _checklistVisible = false;
          _isGalleryPicking = false;
          _bannerError = 'No readable QR code found in the selected image.';
        });
        return;
      }
      setState(() {
        _isGalleryPicking = false;
        _activeChecklistStage = 3;
      });
      await _analyzeRawInput(
        raw,
        callerSource: 'GALLERY_QR',
        fromImage: true,
      );
    } on PlatformException catch (error) {
      if (!mounted) return;
      setState(() {
        _checklistVisible = false;
        _bannerError = error.message ?? 'Could not open gallery image picker.';
      });
    } on MobileScannerBarcodeException catch (error) {
      if (!mounted) return;
      setState(() {
        _checklistVisible = false;
        _bannerError =
            error.message ?? 'Could not decode a QR code from this image.';
      });
    } finally {
      if (mounted) {
        setState(() => _isGalleryPicking = false);
      }
    }
  }

  Future<void> _handleOcrFallback(ImageExtractionResult result) async {
    final textResult = result.extractedTextResult;
    final ocrJoined = result.ocrLines.join('\n').trim();

    if (textResult?.classification == ExtractedMessageType.debitSms) {
      final rawForSms =
          ocrJoined.isNotEmpty ? ocrJoined : (textResult?.rawInput ?? '');
      if (!mounted) return;
      setState(() {
        _checklistVisible = false;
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

    final primary = textResult?.primaryCandidate;
    if (primary != null && primary.isPayableUpiCandidate) {
      await _analyzeCandidate(
        primary,
        callerSource: 'GALLERY_OCR',
        extractedViaOcr: true,
      );
      return;
    }

    if (!mounted) return;
    setState(() {
      _checklistVisible = false;
      _bannerError =
          'No payable UPI ID found in screenshot. Try pasting text directly.';
    });
  }

  Future<void> _onOpenPasteSheet() async {
    if (_isBusyAnalyzing) return;
    _pasteFocusNode.requestFocus();
    final pasteController = TextEditingController();
    try {
      final submitted = await showModalBottomSheet<String>(
        context: context,
        isScrollControlled: true,
        backgroundColor: AppColors.card,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        builder: (sheetCtx) {
          final bottomInset = MediaQuery.viewInsetsOf(sheetCtx).bottom;
          return SafeArea(
            top: false,
            child: Padding(
              padding: EdgeInsets.fromLTRB(20, 16, 20, 20 + bottomInset),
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
                    'Paste UPI Link, ID, or SMS',
                    style: AppText.sans(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    key: const Key('scanner_paste_sheet_input'),
                    controller: pasteController,
                    autofocus: true,
                    maxLines: 3,
                    minLines: 1,
                    style: AppText.mono(fontSize: 13),
                    decoration: const InputDecoration(
                      hintText: 'upi://pay?pa=... or VPA or debit SMS',
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      OutlinedButton.icon(
                        onPressed: () async {
                          final data = await Clipboard.getData('text/plain');
                          final text = data?.text?.trim() ?? '';
                          if (text.isNotEmpty) {
                            pasteController.text = text;
                          }
                        },
                        icon: const Icon(Icons.content_paste_rounded, size: 17),
                        label: const Text('Paste'),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: ElevatedButton(
                          key: const Key('scanner_paste_sheet_submit'),
                          onPressed: () =>
                              Navigator.of(sheetCtx).pop(pasteController.text),
                          child: const Text('Check Now'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          );
        },
      );
      if (!mounted || submitted == null || submitted.trim().isEmpty) return;
      await _checkTextInput(submitted);
    } finally {
      _pasteFocusNode.unfocus();
      pasteController.dispose();
    }
  }

  Future<void> _checkTextInput(String rawText) async {
    final extraction = TextIntelligenceExtractor.extract(rawText);
    if (extraction.classification == ExtractedMessageType.debitSms) {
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

    final primary = extraction.primaryCandidate;
    if (primary != null && primary.isPayableUpiCandidate) {
      await _analyzeCandidate(primary, callerSource: 'SCANNER_PASTE');
      return;
    }

    setState(() {
      _bannerError = extraction.ignoredReason ??
          'Unrecognized UPI link, VPA, or 10-digit mobile number.';
    });
  }

  Future<void> _analyzeCandidate(
    ExtractedCandidate candidate, {
    required String callerSource,
    bool extractedViaOcr = false,
  }) async {
    final toggles = ref.read(demoContextTogglesProvider);
    final txId = 'TXN_SCAN_${(_clientSeq++).toString().padLeft(3, '0')}';
    final req = candidate.toAnalyzeRequest(
      txId: txId,
      callerSource: callerSource,
      context: toggles.toAnalyzeContext(),
      timestamp: toggles.effectiveTimestamp(),
    );
    await _runAnalyze(
      req,
      isImage: extractedViaOcr,
      extractedViaOcr: extractedViaOcr,
    );
  }

  Future<void> _analyzeRawInput(
    String rawInput, {
    required String callerSource,
    bool fromImage = false,
  }) async {
    if (_isBusyAnalyzing) return;
    final parsed = UpiUriParser.parse(rawInput);
    if (!parsed.isValid) {
      setState(() {
        _checklistVisible = false;
        _bannerError = parsed.errorReason ?? 'Invalid UPI link, VPA, or ID.';
      });
      return;
    }
    final toggles = ref.read(demoContextTogglesProvider);
    final txId = 'TXN_SCAN_${(_clientSeq++).toString().padLeft(3, '0')}';
    final request = parsed.toAnalyzeRequest(
      txId: txId,
      callerSource: callerSource,
      context: toggles.toAnalyzeContext(),
      timestamp: toggles.effectiveTimestamp(),
    );
    await _runAnalyze(request, isImage: true, fromCameraOrImage: fromImage);
  }

  Future<void> _runAnalyze(
    AnalyzeRequest request, {
    bool isImage = true,
    bool extractedViaOcr = false,
    bool fromCameraOrImage = true,
  }) async {
    setState(() {
      _isBusyAnalyzing = true;
      _checklistVisible = true;
      _checklistIsImage = isImage || fromCameraOrImage;
      _activeChecklistStage = 3;
      _bannerError = null;
    });

    try {
      if (mounted) {
        setState(() => _activeChecklistStage = isImage ? 4 : 3);
      }
      final verdict =
          await ref.read(fraudRepositoryProvider).analyzeTransaction(request);
      if (!mounted) return;
      setState(() {
        _isBusyAnalyzing = false;
        _checklistVisible = false;
      });
      await context.push(
        AppRoutes.verdict,
        extra: VerdictRouteArgs(
          request: request,
          verdict: verdict,
          extractedViaOcr: extractedViaOcr,
        ),
      );
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() {
        _isBusyAnalyzing = false;
        _checklistVisible = false;
        _bannerError = error.message;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _isBusyAnalyzing = false;
        _checklistVisible = false;
        _bannerError = 'Analysis failed: $error';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final isRouteVisible = ref.watch(scanRouteVisibleProvider);
    final gateway = ref.watch(qrScanGatewayProvider);

    return Scaffold(
      key: const Key('scanner_screen'),
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          QrScannerPanel(
            gateway: gateway,
            isRouteVisible: isRouteVisible,
            isBusyAnalyzing: _isBusyAnalyzing,
            isGalleryPicking: _isGalleryPicking,
            pasteFocusNode: _pasteFocusNode,
            idleDuration: widget.idleDuration,
            showFloatingChrome: true,
            onClose: () {
              if (context.canPop()) {
                context.pop();
              } else {
                context.go(AppRoutes.scan);
              }
            },
            onGalleryPressed: _onGalleryPick,
            onPastePressed: _onOpenPasteSheet,
            onQrDetected: (raw) =>
                _analyzeRawInput(raw, callerSource: 'CAMERA_QR'),
          ),
          if (_bannerError != null && !_checklistVisible)
            Positioned(
              left: 16,
              right: 16,
              bottom: MediaQuery.paddingOf(context).bottom + 102,
              child: Material(
                color: AppColors.card,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                  side: const BorderSide(color: AppColors.hairline),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          const Icon(
                            Icons.info_outline_rounded,
                            size: 18,
                            color: AppColors.dangerText,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              _bannerError!,
                              style: AppText.sans(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: AppColors.ink,
                              ),
                            ),
                          ),
                          IconButton(
                            onPressed: () =>
                                setState(() => _bannerError = null),
                            icon: const Icon(Icons.close, size: 17),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          if (_checklistVisible)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: LiveChecklistSheet(
                title: 'Inspecting QR…',
                subtitle: 'Checking recipient & velocity signals',
                sourceChip: 'SCANNER',
                animate: false,
                steps: LiveChecklistSheet.buildAnalysisSteps(
                  activeStageIndex: _activeChecklistStage,
                  isImage: _checklistIsImage,
                ),
                onCancel: () {
                  setState(() {
                    _checklistVisible = false;
                    _isBusyAnalyzing = false;
                    _isGalleryPicking = false;
                  });
                },
              ),
            ),
        ],
      ),
    );
  }
}
