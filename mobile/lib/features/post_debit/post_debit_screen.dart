import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/auth/account_provider.dart';
import '../../core/config/app_preferences_provider.dart';
import '../../core/network/dio_client.dart';
import '../../core/parsers/image_intelligence_pipeline.dart';
import '../../core/parsers/sms_parser.dart';
import '../../core/parsers/text_intelligence_extractor.dart';
import '../../core/recovery/bank_helpline_registry.dart';
import '../../core/recovery/recovery_models.dart';
import '../../core/recovery/recovery_providers.dart';
import '../../core/recovery/sms_authenticity_checker.dart';
import '../../core/share/shared_intake_coordinator.dart';
import '../../core/theme/daylight_stone_theme.dart';
import '../../data/models/models.dart';
import '../../data/repositories/repository_providers.dart';
import '../../router/app_router.dart';
import '../dossier_1930/dossier_models.dart';
import '../forum/evidence_lightbox.dart';
import '../forum/forum_prefill_provider.dart';
import '../forum/thread_detail_screen.dart';
import '../scan_check/qr_scanner_panel.dart';
import '../settings/saved_account_suffixes_sheet.dart';
import '../verdict/score_breakdown_card.dart';
import 'recovery_case_tracker_view.dart';

/// Testable phone dialer gateway launching ONLY verified numbers from
/// `bank_helplines.json` or `1930`. Falls back cleanly to clipboard copy.
abstract interface class RecoveryDialerGateway {
  Future<bool> dialNumber(String verifiedNumber);
}

class UrlLauncherRecoveryDialer implements RecoveryDialerGateway {
  const UrlLauncherRecoveryDialer();

  @override
  Future<bool> dialNumber(String verifiedNumber) async {
    final clean = verifiedNumber.replaceAll(RegExp(r'[^\d+]'), '');
    if (clean.isEmpty) return false;
    final uri = Uri(scheme: 'tel', path: clean);
    try {
      return await launchUrl(uri, mode: LaunchMode.externalApplication);
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }
}

final recoveryDialerProvider = Provider<RecoveryDialerGateway>((ref) {
  return const UrlLauncherRecoveryDialer();
});

class PostDebitScreen extends ConsumerStatefulWidget {
  const PostDebitScreen({
    super.key,
    this.initialArgs,
  });

  final RecoveryRouteArgs? initialArgs;

  @override
  ConsumerState<PostDebitScreen> createState() => _PostDebitScreenState();
}

class _PostDebitScreenState extends ConsumerState<PostDebitScreen> {
  final _smsController = TextEditingController();
  final _amountController = TextEditingController();
  final _utrController = TextEditingController();
  final _vpaController = TextEditingController();
  final _payeeNameController = TextEditingController();
  final _noteController = TextEditingController();
  final _inlineAckController = TextEditingController();
  final _inlineSrController = TextEditingController();

  ParsedSmsDebit? _parsedSms;
  TextIntelligenceResult? _smsIntelligence;
  SmsSenderSource _senderSource = SmsSenderSource.unknown;
  String? _senderHeaderLabel;
  String? _attachedScreenshotPath;
  OccupationCategory? _selectedCategory;
  bool _isSubmittingTag = false;
  bool _isAttachingReceipt = false;
  String? _tagFeedback;
  bool _tagFeedbackIsError = false;
  ApiException? _apiError;
  int _tagSeq = 1;
  int _appliedPrefillVersion = -1;
  int _selectedTab = 0; // 0 = Current Alert, 1 = Saved Cases, 2 = History
  bool _filterTodayOnly = false;
  String? _activeCaseId;

  // Golden-Hour interactive state
  final Map<String, DateTime> _goldenStampTimes = <String, DateTime>{};
  final Set<String> _copiedChips = <String>{};
  final Set<int> _checkedScriptLines = <int>{};

  @override
  void initState() {
    super.initState();
    final args = widget.initialArgs;
    if (args != null) {
      _selectedTab =
          args.initialTabIndex ?? (args.openSavedCases ? 1 : 0);
      _attachedScreenshotPath = args.screenshotPath;
      if (args.senderHeaderHint != null &&
          args.senderHeaderHint!.trim().isNotEmpty) {
        final inferred = SmsAuthenticityChecker.inferSenderHeaderHint(
          [args.senderHeaderHint!.trim()],
        );
        if (inferred != null) {
          _senderSource = inferred.source;
          _senderHeaderLabel = inferred.headerLabel;
        } else {
          _senderHeaderLabel = args.senderHeaderHint!.trim();
        }
      }
      if (args.rawText != null && args.rawText!.trim().isNotEmpty) {
        _setControllerText(_smsController, args.rawText!.trim());
        _populateFromRawSms(
          args.rawText!.trim(),
          preParsed: args.parsedDebit,
          preIntel: args.intelligence,
          triggerSetState: false,
          recordHistory: true,
        );
      }
    }
  }

  void _setControllerText(TextEditingController controller, String nextText) {
    controller.value = TextEditingValue(
      text: nextText,
      selection: TextSelection.collapsed(offset: nextText.length),
    );
  }

  String _formatInrValue(double value) =>
      value % 1 == 0 ? value.toInt().toString() : value.toStringAsFixed(2);

  void _populateFromRawSms(
    String rawText, {
    ParsedSmsDebit? preParsed,
    TextIntelligenceResult? preIntel,
    bool triggerSetState = true,
    bool recordHistory = true,
  }) {
    final result = SmsParser.parseWithIntelligence(rawText);
    final parsed = preParsed ?? result.debit;
    final intel = preIntel ?? result.intelligence;

    void apply() {
      _parsedSms = parsed;
      _smsIntelligence = intel;
      _tagFeedback = null;
      _apiError = null;
      _activeCaseId = null;
      if (parsed.isValidDebit) {
        _setControllerText(
          _amountController,
          parsed.amountInr != null ? _formatInrValue(parsed.amountInr!) : '',
        );
        _setControllerText(_utrController, parsed.utr12 ?? '');
        _setControllerText(_vpaController, parsed.payeeVpa ?? '');
        _setControllerText(_payeeNameController, parsed.payeeName ?? '');
      } else {
        _setControllerText(_amountController, '');
        _setControllerText(_utrController, '');
        _setControllerText(_vpaController, '');
        _setControllerText(_payeeNameController, '');
      }
    }

    if (triggerSetState) {
      setState(apply);
    } else {
      apply();
    }

    if (recordHistory && parsed.isValidDebit) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final amountStr = parsed.amountInr != null
            ? '₹${_formatInrValue(parsed.amountInr!)}'
            : 'Debit alert';
        final title = (parsed.payeeName ?? '').isNotEmpty
            ? '${parsed.payeeName} · $amountStr'
            : '${parsed.bankName ?? 'Bank'} $amountStr';
        final subtitle = (parsed.utr12 ?? '').isNotEmpty
            ? 'UTR ${parsed.utr12}'
            : (parsed.payeeVpa ?? rawText.trim());
        unawaited(
          ref.read(scanHistoryProvider.notifier).recordEntry(
                kind: 'SMS',
                title: title,
                subtitle: subtitle,
                riskScore: 55,
                isSmsAlert: true,
              ),
        );
      });
    }
  }

  void _applySharedPrefillIfAny(SharedPostDebitPrefill? prefill) {
    if (widget.initialArgs != null) return;
    if (prefill == null || prefill.version == _appliedPrefillVersion) return;
    _appliedPrefillVersion = prefill.version;
    _setControllerText(_smsController, prefill.rawSmsText);
    _populateFromRawSms(
      prefill.rawSmsText,
      preParsed: prefill.debit,
      preIntel: prefill.intelligence,
      triggerSetState: false,
    );
  }

  @override
  void dispose() {
    _smsController.dispose();
    _amountController.dispose();
    _utrController.dispose();
    _vpaController.dispose();
    _payeeNameController.dispose();
    _noteController.dispose();
    _inlineAckController.dispose();
    _inlineSrController.dispose();
    super.dispose();
  }

  void _handleBackNavigation() {
    if (widget.initialArgs?.fromShare == true) {
      ref.read(sharedIntakeCoordinatorProvider.notifier).clearNotifications();
      context.go(AppRoutes.scan);
      return;
    }
    if (context.canPop()) {
      context.pop();
    } else {
      context.go(AppRoutes.scan);
    }
  }

  Future<void> _onPasteSms() async {
    final data = await Clipboard.getData('text/plain');
    final text = data?.text?.trim() ?? '';
    if (!mounted) return;
    if (text.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Clipboard is empty.')),
      );
      return;
    }
    _setControllerText(_smsController, text);
    _populateFromRawSms(text);
  }

  void _parseSmsText() {
    _populateFromRawSms(_smsController.text);
  }

  Future<void> _attachReceiptScreenshot() async {
    if (_isAttachingReceipt) return;
    setState(() => _isAttachingReceipt = true);
    try {
      final pickedPath = await ref.read(forumMediaGatewayProvider).pickImagePath();
      if (!mounted || pickedPath == null || pickedPath.trim().isEmpty) return;

      final cleanPath = pickedPath.trim();
      final overridePipeline = ref.read(sharedImagePipelineProvider);
      ImageExtractionResult extraction;
      if (overridePipeline != null) {
        extraction = await overridePipeline.extractFromFile(
          cleanPath,
          preferOcr: true,
        );
      } else {
        final gateway = ref.read(qrScanGatewayProvider);
        if (gateway is QrImageIntelligenceGateway) {
          extraction = await (gateway as QrImageIntelligenceGateway)
              .extractFromImageFile(cleanPath);
        } else {
          final qrRaw = await gateway.decodeImageFile(cleanPath);
          extraction = ImageExtractionResult(
            kind: (qrRaw != null && qrRaw.isNotEmpty)
                ? ImageExtractionKind.qrFound
                : ImageExtractionKind.emptyOrUnreadable,
            qrRaw: qrRaw,
            extractedTextResult: qrRaw != null
                ? TextIntelligenceExtractor.extract(qrRaw)
                : null,
          );
        }
      }
      if (!mounted) return;

      final receiptVpa = extraction.receiptFields?.vpa ??
          extraction.extractedTextResult?.primaryCandidate?.payeeVpa ??
          '';
      final receiptUtr = extraction.receiptFields?.utr12 ??
          extraction.extractedTextResult?.utr12 ??
          '';

      setState(() {
        _attachedScreenshotPath = cleanPath;
        if (_vpaController.text.trim().isEmpty && receiptVpa.isNotEmpty) {
          _setControllerText(_vpaController, receiptVpa);
        }
        if (_utrController.text.trim().isEmpty && receiptUtr.isNotEmpty) {
          _setControllerText(_utrController, receiptUtr);
        }
      });

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            receiptVpa.isNotEmpty
                ? 'Attached screenshot and extracted VPA $receiptVpa.'
                : 'Attached screenshot to recovery packet.',
          ),
        ),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not attach screenshot: $error')),
      );
    } finally {
      if (mounted) setState(() => _isAttachingReceipt = false);
    }
  }

  Future<void> _copyChipValue(
    String chipId,
    String label,
    String value,
  ) async {
    final trimmed = value.trim();
    if (trimmed.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: trimmed));
    if (!mounted) return;
    setState(() => _copiedChips.add(chipId));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Copied $label: $trimmed')),
    );
  }

  Future<void> _toggleGoldenStamp(String stepId) async {
    final haptics = ref.read(activeAppPreferencesProvider).hapticsEnabled;
    await AppMotion.inkThud(enabled: haptics);
    if (!mounted) return;
    setState(() {
      if (_goldenStampTimes.containsKey(stepId)) {
        _goldenStampTimes.remove(stepId);
      } else {
        _goldenStampTimes[stepId] = DateTime.now();
      }
    });

    if (_activeCaseId != null) {
      await ref.read(recoveryCasesProvider.notifier).toggleChecklist(
            _activeCaseId!,
            dialed1930:
                stepId == '1930' ? _goldenStampTimes.containsKey('1930') : null,
            filedCybercrimePortal: stepId == 'PORTAL'
                ? _goldenStampTimes.containsKey('PORTAL')
                : null,
            contactedBank:
                stepId == 'BANK' ? _goldenStampTimes.containsKey('BANK') : null,
            postedForumWarning: stepId == 'FORUM'
                ? _goldenStampTimes.containsKey('FORUM')
                : null,
          );
    }
  }

  String _formatStampClock(DateTime dt) {
    final hh = dt.hour.toString().padLeft(2, '0');
    final mm = dt.minute.toString().padLeft(2, '0');
    return '$hh:$mm';
  }

  String _groupUtrForSpeech(String utr) {
    final digits = utr.trim();
    if (digits.length != 12) return digits;
    return '${digits.substring(0, 4)} · ${digits.substring(4, 8)} · ${digits.substring(8, 12)}';
  }

  Future<void> _dialVerifiedNumber(
    String label,
    String verifiedNumber, {
    bool is1930 = false,
  }) async {
    final launched = await ref.read(recoveryDialerProvider).dialNumber(
          verifiedNumber,
        );
    if (!mounted) return;
    if (!launched) {
      await Clipboard.setData(ClipboardData(text: verifiedNumber));
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Copied $label ($verifiedNumber) — paste into Phone dialer.',
          ),
        ),
      );
    }
    if (is1930 && _activeCaseId != null) {
      await ref
          .read(recoveryCasesProvider.notifier)
          .toggleChecklist(_activeCaseId!, dialed1930: true);
    }
  }

  Future<void> _saveToCaseTracker(SmsAuthenticityResult? authenticity) async {
    final now = DateTime.now();
    final existingId = _activeCaseId;
    final amount =
        double.tryParse(_amountController.text.trim().replaceAll(',', ''));

    final existingCases = ref.read(recoveryCasesProvider).value ?? const [];
    final previous = existingId != null
        ? existingCases.where((c) => c.id == existingId).firstOrNull
        : null;

    final caseItem = RecoveryCase(
      id: existingId ?? 'case_${now.microsecondsSinceEpoch}',
      createdAt: previous?.createdAt ?? now,
      updatedAt: now,
      rawSmsText: _smsController.text.trim(),
      amountInr: amount,
      utr12: _utrController.text.trim(),
      payeeName: _payeeNameController.text.trim(),
      payeeVpa: _vpaController.text.trim(),
      bankName: _parsedSms?.bankName,
      maskedAccount: _parsedSms?.maskedAccount,
      dateRaw: _parsedSms?.dateRaw,
      screenshotPath: _attachedScreenshotPath,
      authenticityStatus: authenticity?.status.wireValue ?? 'VERIFY_MANUALLY',
      dialed1930:
          _goldenStampTimes.containsKey('1930') || (previous?.dialed1930 ?? false),
      filedCybercrimePortal: _goldenStampTimes.containsKey('PORTAL') ||
          (previous?.filedCybercrimePortal ?? false),
      contactedBank:
          _goldenStampTimes.containsKey('BANK') || (previous?.contactedBank ?? false),
      postedForumWarning: _goldenStampTimes.containsKey('FORUM') ||
          (previous?.postedForumWarning ?? false),
      ack1930Number: _inlineAckController.text.trim().isNotEmpty
          ? _inlineAckController.text.trim()
          : (previous?.ack1930Number ?? ''),
      bankSrNumber: _inlineSrController.text.trim().isNotEmpty
          ? _inlineSrController.text.trim()
          : (previous?.bankSrNumber ?? ''),
      notes: _noteController.text.trim(),
    );

    final saved =
        await ref.read(recoveryCasesProvider.notifier).saveOrUpdateCase(caseItem);
    if (!mounted) return;
    setState(() {
      _activeCaseId = saved.id;
      _selectedTab = 1;
    });
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Saved to Recovery Case Tracker.'),
      ),
    );
  }

  Future<void> _onSelectOccupationChip(OccupationCategory category) async {
    setState(() {
      _selectedCategory = category;
      _isSubmittingTag = true;
      _tagFeedback = null;
      _tagFeedbackIsError = false;
      _apiError = null;
    });

    final amount =
        double.tryParse(_amountController.text.trim().replaceAll(',', '')) ?? 0;
    final tag = OccupationTag(
      txId: 'TAG_POST_${(_tagSeq++).toString().padLeft(3, '0')}',
      utr: _utrController.text.trim(),
      payeeVpa: _vpaController.text.trim(),
      amountInr: amount,
      category: category,
      note: _noteController.text.trim(),
      timestamp: DateTime.now(),
    );

    try {
      await ref.read(fraudRepositoryProvider).submitOccupationTag(tag);
      await ref.read(accountControllerProvider.notifier).recordOccupationTagAdded();
      if (!mounted) return;
      setState(() {
        _tagFeedback = 'Tagged as ${category.label}.';
        _tagFeedbackIsError = false;
      });
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() {
        _apiError = error;
        _tagFeedback = error.message;
        _tagFeedbackIsError = true;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _tagFeedback = 'Failed to save tag: $error';
        _tagFeedbackIsError = true;
      });
    } finally {
      if (mounted) {
        setState(() => _isSubmittingTag = false);
      }
    }
  }

  void _openForumComposer(SmsAuthenticityResult? authenticity) {
    final vpa = _vpaController.text.trim();
    final payee = _payeeNameController.text.trim();
    final utr = _utrController.text.trim();
    final amount =
        double.tryParse(_amountController.text.trim().replaceAll(',', '')) ?? 0;
    final isSpoofed =
        authenticity?.status == SmsAuthenticityStatus.likelySpoofed;

    final summaryParts = <String>[
      if (isSpoofed)
        'Suspicious / spoofed debit SMS flagged on Recovery Hub.'
      else
        'Unauthorized debit SMS reported via Recovery Hub.',
      if (_parsedSms?.bankName != null && _parsedSms!.bankName!.isNotEmpty)
        'Bank claimed: ${_parsedSms!.bankName}.',
      if (authenticity != null && authenticity.suspiciousCallbacks.isNotEmpty)
        'Suspicious callback numbers in SMS: ${authenticity.suspiciousCallbacks.join(', ')}.',
      if (authenticity != null && authenticity.suspiciousUrls.isNotEmpty)
        'Links found: ${authenticity.suspiciousUrls.join(', ')}.',
      if (_noteController.text.trim().isNotEmpty) _noteController.text.trim(),
    ];

    ref.read(forumReportPrefillProvider.notifier).setPrefill(
          ForumReportPrefill(
            vpaOrPayee: vpa.isNotEmpty
                ? vpa
                : (authenticity?.suspiciousCallbacks.firstOrNull ?? payee),
            payeeName: payee,
            amountInr: amount,
            utr12: utr,
            scamCategory: isSpoofed ? 'Fake Bill / KYC' : 'QR Phish',
            description: summaryParts.join(' '),
            evidenceImagePaths: _attachedScreenshotPath != null &&
                    _attachedScreenshotPath!.isNotEmpty
                ? [_attachedScreenshotPath!]
                : const [],
            openComposerOnOpen: true,
          ),
        );
    context.go(AppRoutes.forum);
  }

  void _openDossier(SmsAuthenticityResult? authenticity) {
    final amount =
        double.tryParse(_amountController.text.trim().replaceAll(',', '')) ?? 0;
    final categoryNote = _selectedCategory != null
        ? 'Category: ${_selectedCategory!.label}. '
        : '';
    final authNote = authenticity != null
        ? 'SMS Authenticity: ${authenticity.status.wireValue}. '
        : '';
    final userNote = _noteController.text.trim();
    final combinedNotes = '$categoryNote$authNote$userNote'.trim();

    final prefill = DossierInput(
      txId: 'POST_DEBIT_${DateTime.now().millisecondsSinceEpoch}',
      payeeVpa: _vpaController.text.trim(),
      payeeName: _payeeNameController.text.trim(),
      amountInr: amount,
      utr12: _utrController.text.trim(),
      reasonCodes: [
        if (_selectedCategory == OccupationCategory.suspicious)
          const ReasonCode(
            code: 'POST_DEBIT_SUSPICIOUS',
            label: 'User flagged post-debit transaction as suspicious',
            points: 75,
          ),
        if (authenticity != null)
          ...authenticity.scoreBreakdown.scoredFactors
              .where((f) => f.direction == ScoreFactorDirection.increase)
              .map(
                (f) => ReasonCode(
                  code: f.id,
                  label: f.label,
                  points: f.weightOrPoints,
                ),
              ),
      ],
      notes: combinedNotes,
      timestamp: DateTime.now(),
    );

    context.push(AppRoutes.dossier, extra: prefill);
  }

  bool _isSameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  @override
  Widget build(BuildContext context) {
    final sharedPrefill = ref.watch(sharedPostDebitPrefillProvider);
    _applySharedPrefillIfAny(sharedPrefill);

    final registryAsync = ref.watch(bankHelplineRegistryProvider);
    final registry = registryAsync.value ?? BankHelplineRegistry.defaultSeed();
    final savedSuffixes =
        ref.watch(savedAccountSuffixesProvider).value ?? const [];
    final forumReports =
        ref.watch(recoveryForumReportsProvider).value ?? const [];
    final allSavedCases = ref.watch(recoveryCasesProvider).value ?? const [];
    final allHistory = ref.watch(scanHistoryProvider).value ?? const [];

    final now = DateTime.now();
    final filteredCases = _filterTodayOnly
        ? allSavedCases.where((c) => _isSameDay(c.createdAt, now)).toList()
        : allSavedCases;
    final filteredHistory = _filterTodayOnly
        ? allHistory.where((h) => _isSameDay(h.createdAt, now)).toList()
        : allHistory;

    final SmsAuthenticityResult? authenticity =
        (_parsedSms != null && _parsedSms!.isValidDebit)
            ? SmsAuthenticityChecker.evaluate(
                rawSmsText: _smsController.text,
                parsedDebit: _parsedSms!,
                registry: registry,
                senderSource: _senderSource,
                savedSuffixes: savedSuffixes,
                forumReports: forumReports,
              )
            : null;

    return PopScope(
      canPop: widget.initialArgs?.fromShare != true,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _handleBackNavigation();
      },
      child: Scaffold(
        backgroundColor: AppColors.canvas,
        appBar: AppBar(
          backgroundColor: AppColors.canvas,
          leading: IconButton(
            key: const Key('recovery_back_button'),
            tooltip: 'Back',
            onPressed: _handleBackNavigation,
            icon: const Icon(Icons.arrow_back_rounded),
          ),
          title: Text(
            'Recovery & 1930',
            style: AppText.sans(fontSize: 18, fontWeight: FontWeight.w700),
          ),
        ),
        body: Column(
          children: [
            // Segmented pill bar (Current Alert | Saved Cases | History)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
              child: Container(
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  color: AppColors.card,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: AppColors.hairline),
                ),
                child: Row(
                  children: [
                    _SegmentPill(
                      pillKey: const Key('recovery_tab_current'),
                      label: 'Current Alert',
                      selected: _selectedTab == 0,
                      onTap: () => setState(() => _selectedTab = 0),
                    ),
                    _SegmentPill(
                      pillKey: const Key('recovery_tab_cases'),
                      label: allSavedCases.isEmpty
                          ? 'Saved Cases'
                          : 'Saved Cases (${allSavedCases.length})',
                      selected: _selectedTab == 1,
                      onTap: () => setState(() => _selectedTab = 1),
                    ),
                    _SegmentPill(
                      pillKey: const Key('recovery_tab_history'),
                      label: 'History',
                      selected: _selectedTab == 2,
                      onTap: () => setState(() => _selectedTab = 2),
                    ),
                  ],
                ),
              ),
            ),
            if (_selectedTab != 0)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                child: Row(
                  children: [
                    _TimeFilterPill(
                      pillKey: const Key('recovery_filter_all'),
                      label: 'All',
                      selected: !_filterTodayOnly,
                      onTap: () => setState(() => _filterTodayOnly = false),
                    ),
                    const SizedBox(width: 8),
                    _TimeFilterPill(
                      pillKey: const Key('recovery_filter_today'),
                      label: 'Today',
                      selected: _filterTodayOnly,
                      onTap: () => setState(() => _filterTodayOnly = true),
                    ),
                  ],
                ),
              ),
            Expanded(
              child: switch (_selectedTab) {
                0 => _buildCurrentAlertScroll(registry, authenticity),
                1 => RecoveryCaseTrackerView(cases: filteredCases),
                _ => _HistoryListView(entries: filteredHistory),
              },
            ),
          ],
        ),
        bottomNavigationBar: _selectedTab == 0
            ? _buildStickyFooter(registry, authenticity)
            : null,
      ),
    );
  }

  Widget _buildStickyFooter(
    BankHelplineRegistry registry,
    SmsAuthenticityResult? authenticity,
  ) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
      decoration: const BoxDecoration(
        color: AppColors.card,
        border: Border(
          top: BorderSide(color: AppColors.hairline),
        ),
      ),
      child: SafeArea(
        top: false,
        child: Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                key: const Key('post_debit_generate_dossier_button'),
                onPressed: () => _openDossier(authenticity),
                icon: const Icon(Icons.picture_as_pdf_outlined, size: 17),
                label: const Text('1930 PDF'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: ElevatedButton.icon(
                key: const Key('recovery_dial_1930_button'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.accent,
                  foregroundColor: AppColors.card,
                ),
                onPressed: () => _dialVerifiedNumber(
                  'National Cybercrime Helpline',
                  registry.national.cybercrimeHelpline,
                  is1930: true,
                ),
                icon: const Icon(Icons.call_rounded, size: 17),
                label: Text('Dial ${registry.national.cybercrimeHelpline}'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCurrentAlertScroll(
    BankHelplineRegistry registry,
    SmsAuthenticityResult? authenticity,
  ) {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildSmsInputCard(),
          if (_parsedSms != null && !_parsedSms!.isValidDebit) ...[
            const SizedBox(height: 12),
            _IgnoredSmsBanner(
              reason: _parsedSms!.rejectionReason ??
                  'SMS did not match a confirmed UPI debit.',
            ),
          ],
          if (authenticity != null) ...[
            const SizedBox(height: 12),
            _buildAuthenticityStatusCard(authenticity),
            if (authenticity.status == SmsAuthenticityStatus.likelySpoofed) ...[
              const SizedBox(height: 12),
              _buildSpoofedWarningCard(authenticity),
            ],
            const SizedBox(height: 12),
            _buildGoldenHourCards(registry, authenticity),
          ],
          const SizedBox(height: 12),
          _buildEditableReviewCard(),
          if (authenticity != null) ...[
            const SizedBox(height: 12),
            _buildProofreaderCard(authenticity),
            const SizedBox(height: 12),
            ScoreBreakdownCard(
              breakdown: authenticity.scoreBreakdown,
              title: 'Authenticity breakdown',
              lowLegendLabel: '0–34 Consistent',
              mediumLegendLabel: '35–69 Verify',
              highLegendLabel: '70–100 Spoofed',
            ),
          ],
          const SizedBox(height: 12),
          _buildOccupationChipsCard(),
        ],
      ),
    );
  }

  List<({String label, Color color})> _buildMarginAnnotations(
    SmsAuthenticityResult result,
  ) {
    final bank = _parsedSms?.bankName?.trim();
    final notes = <({String label, Color color})>[];

    if (result.verifiedCallbacks.isNotEmpty) {
      notes.add((
        label: bank != null && bank.isNotEmpty
            ? 'Matches $bank helpline list'
            : 'Matches registry helpline',
        color: AppColors.safeText,
      ));
    }
    if (result.suspiciousCallbacks.isNotEmpty) {
      notes.add((
        label: bank != null && bank.isNotEmpty
            ? 'Not in $bank list — do not call'
            : 'Unknown callback — do not call',
        color: AppColors.dangerText,
      ));
    }
    if (result.suspiciousUrls.isNotEmpty) {
      notes.add((
        label: 'Injected URL / APK link — do not open',
        color: AppColors.dangerText,
      ));
    }
    if (result.ydddMatched == true) {
      notes.add((
        label: 'Year+Day UTR digits match date',
        color: AppColors.safeText,
      ));
    } else if (result.ydddMatched == false) {
      notes.add((
        label: 'Year+Day differs (${result.expectedYddd ?? "verify inside bank"})',
        color: AppColors.cautionText,
      ));
    }
    if (result.accountMismatch) {
      notes.add((
        label: 'Saved account last-4 mismatch',
        color: AppColors.dangerText,
      ));
    }
    return notes;
  }

  Widget _buildSmsInputCard() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.hairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text(
                'Bank Debit SMS',
                style: AppText.sans(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: AppColors.ink,
                ),
              ),
              const Spacer(),
              TextButton.icon(
                onPressed: _onPasteSms,
                icon: const Icon(Icons.content_paste_rounded, size: 15),
                label: const Text('Paste'),
              ),
            ],
          ),
          Text(
            'Pre-debit reminders, scheduled mandates, credits, and OTP messages are ignored.',
            style: AppText.sans(fontSize: 12.5, color: AppColors.inkSecondary),
          ),
          const SizedBox(height: 10),
          TextField(
            key: const Key('post_debit_sms_input'),
            controller: _smsController,
            maxLines: 4,
            minLines: 2,
            style: AppText.mono(fontSize: 12.5),
            decoration: const InputDecoration(
              hintText:
                  'e.g. Dear UPI user A/C X5924 debited by 10.00 on date 14Dec26 trf to MERCHANT Refno 634871318704 ... -SBI',
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: ElevatedButton.icon(
                  key: const Key('post_debit_parse_button'),
                  onPressed: _parseSmsText,
                  icon: const Icon(Icons.manage_search_rounded, size: 17),
                  label: const Text('Extract & Verify'),
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton(
                onPressed: () {
                  const sample =
                      'Dear UPI user A/C X5924 debited by 10.00 on date 14Dec26 trf to Jai Bhawani medi Refno 634871318704 If not u? call-1800111109 for other services-18001234-SBI';
                  _setControllerText(_smsController, sample);
                  _populateFromRawSms(sample);
                },
                child: const Text('Sample'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildAuthenticityStatusCard(SmsAuthenticityResult result) {
    final (fg, bg, icon) = switch (result.status) {
      SmsAuthenticityStatus.consistentFormat => (
          AppColors.safeText,
          AppColors.safeBg,
          Icons.verified_outlined,
        ),
      SmsAuthenticityStatus.verifyManually => (
          AppColors.cautionText,
          AppColors.cautionBg,
          Icons.help_outline_rounded,
        ),
      SmsAuthenticityStatus.likelySpoofed => (
          AppColors.dangerText,
          AppColors.dangerBg,
          Icons.gpp_bad_outlined,
        ),
    };

    return Column(
      key: const Key('recovery_authenticity_card'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: AppColors.card,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppColors.hairline),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: bg,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(icon, size: 15, color: fg),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        result.headline,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppText.sans(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: fg,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              Text(
                result.disclaimer,
                style: AppText.sans(
                  fontSize: 13,
                  color: AppColors.inkSecondary,
                  height: 1.4,
                ),
              ),
            ],
          ),
        ),
        if (result.accountMismatch) ...[
          const SizedBox(height: 10),
          Container(
            key: const Key('recovery_account_mismatch_banner'),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: AppColors.dangerBg,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: AppColors.dangerText.withValues(alpha: 0.35),
              ),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.warning_amber_rounded,
                  color: AppColors.dangerText,
                  size: 18,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Account last-4 does not match your saved account suffix.',
                    style: AppText.sans(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: AppColors.ink,
                    ),
                  ),
                ),
                TextButton(
                  onPressed: () => showSavedAccountSuffixesSheet(context),
                  child: const Text('Manage'),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildSpoofedWarningCard(SmsAuthenticityResult result) {
    return Container(
      key: const Key('recovery_spoof_banner'),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.dangerBg,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: AppColors.dangerText.withValues(alpha: 0.35),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(
                Icons.phone_disabled_rounded,
                color: AppColors.dangerText,
                size: 19,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Do NOT call numbers in this SMS',
                  style: AppText.sans(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: AppColors.dangerText,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            '1. Open your real bank or UPI app to verify your balance.\n'
            '2. Never dial callback numbers or open links/APKs inside this message.\n'
            '3. Report fake numbers on Sanchar Saathi Chakshu or cybercrime.gov.in.',
            style: AppText.sans(
              fontSize: 12.5,
              color: AppColors.ink,
              height: 1.45,
            ),
          ),
          const SizedBox(height: 12),
          ElevatedButton.icon(
            key: const Key('recovery_spoof_report_forum_button'),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.dangerText,
              foregroundColor: AppColors.card,
            ),
            onPressed: () => _openForumComposer(result),
            icon: const Icon(Icons.flag_outlined, size: 17),
            label: const Text('Report to Forum'),
          ),
        ],
      ),
    );
  }

  Widget _buildProofreaderCard(SmsAuthenticityResult result) {
    final marginNotes = _buildMarginAnnotations(result);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.hairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                'SMS Proofreader',
                style: AppText.sans(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: AppColors.ink,
                ),
              ),
              const Spacer(),
              if (_senderHeaderLabel != null &&
                  _senderHeaderLabel!.isNotEmpty)
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: AppColors.cardSubtle,
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: AppColors.hairline),
                  ),
                  child: Text(
                    'OCR HEADER: $_senderHeaderLabel',
                    style: AppText.mono(fontSize: 10.5),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: SmsSenderSource.values.map((source) {
              final selected = _senderSource == source;
              final displayLabel = switch (source) {
                SmsSenderSource.dltHeader => 'Bank Header',
                SmsSenderSource.tenDigitNumber => '10-Digit No.',
                SmsSenderSource.whatsappEmail => 'WhatsApp',
                SmsSenderSource.unknown => 'Unsure',
              };
              return ChoiceChip(
                key: Key('recovery_source_${source.wireValue}'),
                label: Text(displayLabel),
                selected: selected,
                showCheckmark: false,
                selectedColor: AppColors.ink,
                backgroundColor: AppColors.cardSubtle,
                labelStyle: AppText.sans(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: selected ? AppColors.card : AppColors.ink,
                ),
                side: BorderSide(
                  color: selected ? AppColors.ink : AppColors.hairline,
                ),
                onSelected: (_) => setState(() => _senderSource = source),
              );
            }).toList(),
          ),
          const SizedBox(height: 12),
          Container(
            key: const Key('recovery_highlight_box'),
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppColors.cardSubtle,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppColors.hairline),
            ),
            child: Text.rich(
              TextSpan(
                children: result.highlightSpans.map((span) {
                  return switch (span.kind) {
                    SmsHighlightKind.normal => TextSpan(
                        text: span.text,
                        style: AppText.mono(
                          fontSize: 12,
                          color: AppColors.ink,
                        ),
                      ),
                    SmsHighlightKind.verifiedHelpline => TextSpan(
                        text: span.text,
                        style: AppText.mono(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: AppColors.safeText,
                        ).copyWith(
                          backgroundColor: AppColors.safeBg,
                          decoration: TextDecoration.underline,
                          decorationColor: AppColors.safeText,
                        ),
                      ),
                    SmsHighlightKind.suspiciousCallback ||
                    SmsHighlightKind.suspiciousLink =>
                      TextSpan(
                        text: span.text,
                        style: AppText.mono(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: AppColors.dangerText,
                        ).copyWith(
                          backgroundColor: AppColors.dangerBg,
                          decoration: TextDecoration.underline,
                          decorationColor: AppColors.dangerText,
                        ),
                      ),
                    SmsHighlightKind.matchedUtr => TextSpan(
                        text: span.text,
                        style: AppText.mono(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: AppColors.ink,
                        ).copyWith(
                          backgroundColor: AppColors.card,
                          decoration: TextDecoration.underline,
                          decorationColor: AppColors.hairlineStrong,
                        ),
                      ),
                  };
                }).toList(),
              ),
            ),
          ),
          if (marginNotes.isNotEmpty) ...[
            const SizedBox(height: 10),
            ...marginNotes.map(
              (note) => Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Row(
                  children: [
                    Icon(Icons.circle, size: 6, color: note.color),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        note.label,
                        style: AppText.sans(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: note.color,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildGoldenHourCards(
    BankHelplineRegistry registry,
    SmsAuthenticityResult authenticity,
  ) {
    final bankEntry = authenticity.matchedBankEntry;
    final officialCallNumber = bankEntry?.callHelplines.firstOrNull;
    final officialSmsNumber = bankEntry?.smsBlockNumbers.firstOrNull;
    final bankDialTarget = officialCallNumber ?? officialSmsNumber;

    final amountVal = _amountController.text.trim();
    final utrVal = _utrController.text.trim();
    final dateVal = (_parsedSms?.dateRaw ?? '').trim();
    final bankVal = (_parsedSms?.bankName ?? '').trim();
    final acctVal = (_parsedSms?.maskedAccount ?? '').trim();
    final bankAcctDisplay = [
      if (bankVal.isNotEmpty) bankVal,
      if (acctVal.isNotEmpty) acctVal,
    ].join(' ');
    final payeeDisplay = _vpaController.text.trim().isNotEmpty
        ? _vpaController.text.trim()
        : _payeeNameController.text.trim();

    final scriptLines = <String>[
      '1. "Namaste, I am reporting an unauthorized UPI debit of ${amountVal.isNotEmpty ? '₹$amountVal' : '[amount]'}."',
      '2. "Date & Account: ${dateVal.isNotEmpty ? dateVal : '[date]'} · ${bankAcctDisplay.isNotEmpty ? bankAcctDisplay : '[bank + last 4]'}."',
      '3. "12-digit UTR / Ref: ${utrVal.isNotEmpty ? _groupUtrForSpeech(utrVal) : '[12-digit UTR]'}."',
      '4. "Destination Payee / VPA: ${payeeDisplay.isNotEmpty ? payeeDisplay : '[payee]'}."',
      '5. "Please freeze the destination account immediately under RBI / 1930 Golden-Hour protocol."',
    ];

    const stampSteps = <({String label, String id, String keyId})>[
      (label: 'Call 1930', id: '1930', keyId: 'recovery_stamp_1930'),
      (
        label: 'File on cybercrime.gov.in',
        id: 'PORTAL',
        keyId: 'recovery_stamp_portal',
      ),
      (label: 'Notify official bank', id: 'BANK', keyId: 'recovery_stamp_bank'),
      (label: 'Post warning', id: 'FORUM', keyId: 'recovery_stamp_forum'),
    ];

    final utrCopied = _copiedChips.contains('utr');

    return Column(
      key: const Key('recovery_golden_hour_card'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Oversized 4-4-4 Grouped UTR Card
        if (utrVal.isNotEmpty) ...[
          InkWell(
            key: const Key('recovery_copy_chip_utr'),
            borderRadius: BorderRadius.circular(16),
            onTap: () => _copyChipValue('utr', 'UTR', utrVal),
            child: Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: utrCopied ? AppColors.safeBg : AppColors.card,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: utrCopied
                      ? AppColors.safeText.withValues(alpha: 0.35)
                      : AppColors.hairline,
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          '12-digit UTR · Read aloud to 1930',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppText.sans(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: utrCopied
                                ? AppColors.safeText
                                : AppColors.inkSecondary,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: utrCopied
                              ? AppColors.safeText
                              : AppColors.cardSubtle,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          utrCopied ? 'Copied ✓' : 'Copy',
                          style: AppText.sans(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: utrCopied ? AppColors.card : AppColors.ink,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    _groupUtrForSpeech(utrVal),
                    style: AppText.mono(
                      fontSize: 25,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 1.0,
                      color: AppColors.ink,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
        ],
        // Interactive Golden-Hour Checklist Card
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: AppColors.card,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppColors.hairline),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Golden-Hour Checklist',
                style: AppText.sans(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: AppColors.ink,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Tap each step as you finish to log the timestamp.',
                style: AppText.sans(
                  fontSize: 12.5,
                  color: AppColors.inkSecondary,
                ),
              ),
              const SizedBox(height: 12),
              Column(
                key: const Key('recovery_golden_stamps_row'),
                children: List.generate(stampSteps.length, (i) {
                  final step = stampSteps[i];
                  final stampedAt = _goldenStampTimes[step.id];
                  final stamped = stampedAt != null;
                  return Padding(
                    padding: EdgeInsets.only(
                      bottom: i < stampSteps.length - 1 ? 8 : 0,
                    ),
                    child: InkWell(
                      key: Key(step.keyId),
                      borderRadius: BorderRadius.circular(12),
                      onTap: () => _toggleGoldenStamp(step.id),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 11,
                        ),
                        decoration: BoxDecoration(
                          color: stamped
                              ? AppColors.safeBg
                              : AppColors.cardSubtle,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: stamped
                                ? AppColors.safeText.withValues(alpha: 0.35)
                                : AppColors.hairline,
                          ),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              stamped
                                  ? Icons.check_circle_rounded
                                  : Icons.radio_button_unchecked_rounded,
                              size: 19,
                              color: stamped
                                  ? AppColors.safeText
                                  : AppColors.inkMuted,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                step.label,
                                style: AppText.sans(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w600,
                                  color: AppColors.ink,
                                ),
                              ),
                            ),
                            Text(
                              stamped
                                  ? _formatStampClock(stampedAt)
                                  : 'Pending',
                              style: AppText.mono(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: stamped
                                    ? AppColors.safeText
                                    : AppColors.inkMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                }),
              ),
              if (amountVal.isNotEmpty ||
                  dateVal.isNotEmpty ||
                  bankAcctDisplay.isNotEmpty ||
                  payeeDisplay.isNotEmpty) ...[
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    if (amountVal.isNotEmpty)
                      _CopyFieldChip(
                        chipKey: const Key('recovery_copy_chip_amount'),
                        label: 'Amount',
                        value: '₹$amountVal',
                        copied: _copiedChips.contains('amount'),
                        onTap: () =>
                            _copyChipValue('amount', 'Amount', amountVal),
                      ),
                    if (dateVal.isNotEmpty)
                      _CopyFieldChip(
                        chipKey: const Key('recovery_copy_chip_date'),
                        label: 'Date',
                        value: dateVal,
                        copied: _copiedChips.contains('date'),
                        onTap: () => _copyChipValue('date', 'Date', dateVal),
                      ),
                    if (bankAcctDisplay.isNotEmpty)
                      _CopyFieldChip(
                        chipKey: const Key('recovery_copy_chip_account'),
                        label: 'Bank + A/C',
                        value: bankAcctDisplay,
                        copied: _copiedChips.contains('account'),
                        onTap: () => _copyChipValue(
                          'account',
                          'Bank + A/C',
                          bankAcctDisplay,
                        ),
                      ),
                    if (payeeDisplay.isNotEmpty)
                      _CopyFieldChip(
                        chipKey: const Key('recovery_copy_chip_payee'),
                        label: 'Payee / VPA',
                        value: payeeDisplay,
                        copied: _copiedChips.contains('payee'),
                        onTap: () => _copyChipValue(
                          'payee',
                          'Payee / VPA',
                          payeeDisplay,
                        ),
                      ),
                  ],
                ),
              ],
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      key: const Key('recovery_inline_ack_input'),
                      controller: _inlineAckController,
                      style: AppText.mono(fontSize: 12.5),
                      decoration: const InputDecoration(
                        labelText: '1930 Ack No.',
                        isDense: true,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      key: const Key('recovery_inline_sr_input'),
                      controller: _inlineSrController,
                      style: AppText.mono(fontSize: 12.5),
                      decoration: const InputDecoration(
                        labelText: 'Bank SR No.',
                        isDense: true,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              // Compact official bank + Save Case + Post to Forum actions
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      key: const Key('recovery_dial_bank_button'),
                      onPressed: bankDialTarget != null
                          ? () => _dialVerifiedNumber(
                                '${bankEntry!.bankName} Official Helpline',
                                bankDialTarget,
                              )
                          : null,
                      icon: const Icon(
                        Icons.account_balance_outlined,
                        size: 16,
                      ),
                      label: Text(
                        bankEntry != null
                            ? (officialCallNumber != null
                                ? 'Call ${bankEntry.bankName}'
                                : 'Block ${bankEntry.bankName}')
                            : 'Bank Not Listed',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      key: const Key('recovery_save_case_button'),
                      onPressed: () => _saveToCaseTracker(authenticity),
                      icon: const Icon(Icons.bookmark_add_outlined, size: 16),
                      label: const Text('Save Case'),
                    ),
                  ),
                ],
              ),
              if (bankEntry == null && bankVal.isNotEmpty) ...[
                const SizedBox(height: 6),
                Text(
                  '$bankVal helpline is not in offline registry (${BankHelplineRegistry.statusNotInRegistry}). Check official bank app or back of card.',
                  style: AppText.sans(
                    fontSize: 11.5,
                    color: AppColors.cautionText,
                  ),
                ),
              ] else if (bankEntry != null &&
                  officialCallNumber == null &&
                  officialSmsNumber != null) ...[
                const SizedBox(height: 6),
                Text(
                  '${bankEntry.bankName} verified SMS Block number: $officialSmsNumber (${bankEntry.verificationStatus}).',
                  style: AppText.mono(
                    fontSize: 11,
                    color: AppColors.inkSecondary,
                  ),
                ),
              ],
              const SizedBox(height: 8),
              OutlinedButton.icon(
                key: const Key('recovery_report_forum_button'),
                onPressed: () => _openForumComposer(authenticity),
                icon: const Icon(Icons.forum_outlined, size: 16),
                label: const Text('Post to Forum'),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        // Collapsible 1930 Call Script
        Material(
          color: AppColors.card,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: const BorderSide(color: AppColors.hairline),
          ),
          clipBehavior: Clip.antiAlias,
          child: Theme(
            data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
            child: ExpansionTile(
              key: const Key('recovery_interactive_script'),
              tilePadding:
                  const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
              title: Text(
                '1930 Call Script',
                style: AppText.sans(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w700,
                  color: AppColors.ink,
                ),
              ),
              subtitle: Text(
                'Tap each line while reading aloud',
                style: AppText.sans(
                  fontSize: 12,
                  color: AppColors.inkSecondary,
                ),
              ),
              children: [
                const Divider(height: 1),
                ...List.generate(scriptLines.length, (i) {
                  final done = _checkedScriptLines.contains(i);
                  return InkWell(
                    key: Key('recovery_script_line_$i'),
                    onTap: () {
                      setState(() {
                        if (done) {
                          _checkedScriptLines.remove(i);
                        } else {
                          _checkedScriptLines.add(i);
                        }
                      });
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        border: i < scriptLines.length - 1
                            ? const Border(
                                bottom: BorderSide(
                                  color: AppColors.hairline,
                                  width: 1,
                                ),
                              )
                            : null,
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(
                            done
                                ? Icons.check_circle_rounded
                                : Icons.radio_button_unchecked_rounded,
                            size: 16,
                            color: done
                                ? AppColors.safeText
                                : AppColors.inkMuted,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              scriptLines[i],
                              style: AppText.sans(
                                fontSize: 13,
                                color: done
                                    ? AppColors.inkMuted
                                    : AppColors.ink,
                                height: 1.4,
                              ).copyWith(
                                decoration:
                                    done ? TextDecoration.lineThrough : null,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                }),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildEditableReviewCard() {
    final parsed = _parsedSms;
    final vpaMissing =
        parsed?.vpaMissing == true && _vpaController.text.trim().isEmpty;
    final extractedPayeeName = _payeeNameController.text.trim();
    final hasExtractedNameWithoutVpa =
        vpaMissing && extractedPayeeName.isNotEmpty;

    final metadataPills = <({String label, IconData icon})>[
      if (parsed?.bankName != null && parsed!.bankName!.isNotEmpty)
        (
          label: 'Bank: ${parsed.bankName}',
          icon: Icons.account_balance_outlined,
        ),
      if (parsed?.maskedAccount != null && parsed!.maskedAccount!.isNotEmpty)
        (
          label: 'Acct: ${parsed.maskedAccount}',
          icon: Icons.credit_card_outlined,
        ),
      if (parsed?.dateRaw != null && parsed!.dateRaw!.isNotEmpty)
        (
          label: 'Date: ${parsed.dateRaw}',
          icon: Icons.calendar_today_outlined,
        ),
      if (parsed?.balanceInr != null)
        (
          label: 'Bal: INR ${parsed!.balanceInr!.toStringAsFixed(2)}',
          icon: Icons.savings_outlined,
        ),
    ];

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.hairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Transaction Details',
                  style: AppText.sans(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: AppColors.ink,
                  ),
                ),
              ),
              if (vpaMissing)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.cautionBg,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    hasExtractedNameWithoutVpa
                        ? 'VPA not in SMS — name extracted'
                        : 'VPA missing',
                    style: AppText.sans(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                      color: AppColors.cautionText,
                    ),
                  ),
                ),
            ],
          ),
          if (hasExtractedNameWithoutVpa) ...[
            const SizedBox(height: 10),
            Container(
              key: const Key('post_debit_extracted_payee_callout'),
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.cardSubtle,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppColors.hairline),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Extracted Payee Name',
                    style: AppText.sans(
                      fontSize: 11,
                      color: AppColors.inkSecondary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    extractedPayeeName,
                    style: AppText.sans(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: AppColors.ink,
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (metadataPills.isNotEmpty) ...[
            const SizedBox(height: 10),
            Wrap(
              key: const Key('post_debit_metadata_chips'),
              spacing: 6,
              runSpacing: 6,
              children: metadataPills.map((item) {
                return Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.cardSubtle,
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: AppColors.hairline),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        item.icon,
                        size: 12,
                        color: AppColors.inkSecondary,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        item.label,
                        style: AppText.mono(
                          fontSize: 11,
                          color: AppColors.inkSecondary,
                        ),
                      ),
                    ],
                  ),
                );
              }).toList(),
            ),
          ],
          const SizedBox(height: 12),
          TextField(
            key: const Key('post_debit_amount_field'),
            controller: _amountController,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            style: AppText.mono(fontSize: 13.5),
            decoration: const InputDecoration(
              labelText: 'Amount (INR)',
              prefixText: '₹ ',
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            key: const Key('post_debit_utr_field'),
            controller: _utrController,
            keyboardType: TextInputType.number,
            maxLength: 12,
            style: AppText.mono(fontSize: 13.5),
            decoration: const InputDecoration(
              labelText: '12-digit UTR / RRN',
              counterText: '',
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            key: const Key('post_debit_vpa_field'),
            controller: _vpaController,
            style: AppText.mono(fontSize: 13.5),
            decoration: InputDecoration(
              labelText: 'Payee VPA (optional)',
              helperText: vpaMissing
                  ? 'VPA omitted in SMS — enter manually or attach receipt.'
                  : null,
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              OutlinedButton.icon(
                key: const Key('recovery_attach_receipt_button'),
                onPressed:
                    _isAttachingReceipt ? null : _attachReceiptScreenshot,
                icon: const Icon(Icons.add_photo_alternate_outlined, size: 17),
                label: Text(
                  _isAttachingReceipt
                      ? 'Scanning Receipt…'
                      : 'Attach Receipt',
                ),
              ),
              if (_attachedScreenshotPath != null &&
                  _attachedScreenshotPath!.isNotEmpty)
                TextButton(
                  onPressed: () => showEvidenceLightbox(
                    context,
                    attachments: [
                      ForumAttachment.fromPathOrUrl(
                        id: 'recovery_receipt',
                        pathOrUrl: _attachedScreenshotPath!,
                        caption: 'Attached receipt / SMS screenshot',
                      ),
                    ],
                  ),
                  child: const Text('Preview'),
                ),
            ],
          ),
          if ((_smsIntelligence?.allCandidates
                      .where((c) => c.isPayableUpiCandidate)
                      .length ??
                  0) >
              1) ...[
            const SizedBox(height: 8),
            Wrap(
              key: const Key('post_debit_candidate_chips'),
              spacing: 6,
              runSpacing: 6,
              children: _smsIntelligence!.allCandidates
                  .where((c) => c.isPayableUpiCandidate)
                  .map(
                    (c) => ActionChip(
                      key: Key('post_debit_candidate_chip_${c.id}'),
                      label: Text(
                        c.payeeVpa,
                        style: AppText.mono(fontSize: 11),
                      ),
                      onPressed: () {
                        setState(() => _vpaController.text = c.payeeVpa);
                      },
                    ),
                  )
                  .toList(),
            ),
          ],
          const SizedBox(height: 10),
          TextField(
            key: const Key('post_debit_payee_name_field'),
            controller: _payeeNameController,
            decoration: const InputDecoration(
              labelText: 'Payee Name (optional)',
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildOccupationChipsCard() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.hairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Tag Payment Type',
            style: AppText.sans(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: AppColors.ink,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Categorize legitimate debits or mark suspicious ones.',
            style: AppText.sans(fontSize: 12.5, color: AppColors.inkSecondary),
          ),
          const SizedBox(height: 10),
          TextField(
            key: const Key('post_debit_note_field'),
            controller: _noteController,
            maxLines: 1,
            decoration: const InputDecoration(
              labelText: 'Optional 1-line note',
              hintText: 'e.g. Caller claimed KYC update',
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: OccupationCategory.values.map((category) {
              final selected = _selectedCategory == category;
              final isSuspicious = category == OccupationCategory.suspicious;
              final shortLabel = switch (category) {
                OccupationCategory.shopFood => 'Shop/Food',
                OccupationCategory.friendFamily => 'Friend',
                OccupationCategory.deliveryService => 'Delivery',
                OccupationCategory.suspicious => 'Suspicious',
              };
              return ChoiceChip(
                key: Key('occupation_chip_${category.wireValue}'),
                label: Text(shortLabel),
                selected: selected,
                showCheckmark: false,
                selectedColor: isSuspicious
                    ? AppColors.dangerBg
                    : AppColors.ink,
                backgroundColor: AppColors.cardSubtle,
                labelStyle: AppText.sans(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: selected
                      ? (isSuspicious ? AppColors.dangerText : AppColors.card)
                      : AppColors.ink,
                ),
                side: BorderSide(
                  color: selected
                      ? (isSuspicious
                          ? AppColors.dangerText.withValues(alpha: 0.4)
                          : AppColors.ink)
                      : AppColors.hairline,
                ),
                onSelected: _isSubmittingTag
                    ? null
                    : (_) => _onSelectOccupationChip(category),
              );
            }).toList(),
          ),
          if (_tagFeedback != null) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                Icon(
                  _tagFeedbackIsError
                      ? Icons.error_outline_rounded
                      : Icons.check_circle_outline_rounded,
                  size: 16,
                  color: _tagFeedbackIsError
                      ? AppColors.dangerText
                      : AppColors.safeText,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    _tagFeedback!,
                    style: AppText.sans(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: _tagFeedbackIsError
                          ? AppColors.dangerText
                          : AppColors.safeText,
                    ),
                  ),
                ),
                if (_apiError != null && _apiError!.isRetryable)
                  TextButton(
                    onPressed: _selectedCategory != null
                        ? () => _onSelectOccupationChip(_selectedCategory!)
                        : null,
                    child: const Text('Retry'),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _SegmentPill extends StatelessWidget {
  const _SegmentPill({
    required this.pillKey,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final Key pillKey;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Material(
        color: selected ? AppColors.ink : Colors.transparent,
        borderRadius: BorderRadius.circular(999),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: pillKey,
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 6),
            child: Text(
              label,
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppText.sans(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: selected ? AppColors.card : AppColors.inkSecondary,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _TimeFilterPill extends StatelessWidget {
  const _TimeFilterPill({
    required this.pillKey,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final Key pillKey;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? AppColors.ink : AppColors.card,
      shape: StadiumBorder(
        side: BorderSide(
          color: selected ? AppColors.ink : AppColors.hairline,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: pillKey,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          child: Text(
            label,
            style: AppText.sans(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: selected ? AppColors.card : AppColors.inkSecondary,
            ),
          ),
        ),
      ),
    );
  }
}

class _HistoryListView extends ConsumerWidget {
  const _HistoryListView({required this.entries});

  final List<ScanHistoryEntry> entries;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (entries.isEmpty) {
      return Center(
        key: const Key('recovery_history_empty'),
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 56,
                height: 56,
                decoration: BoxDecoration(
                  color: AppColors.card,
                  shape: BoxShape.circle,
                  border: Border.all(color: AppColors.hairline),
                ),
                child: const Icon(
                  Icons.history_rounded,
                  size: 26,
                  color: AppColors.inkMuted,
                ),
              ),
              const SizedBox(height: 14),
              Text(
                'No scan history yet',
                style: AppText.sans(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                  color: AppColors.ink,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'Your recent QR scans, links, SMS checks, and 1930 dossiers will appear here.',
                textAlign: TextAlign.center,
                style: AppText.sans(
                  fontSize: 13.5,
                  color: AppColors.inkSecondary,
                  height: 1.4,
                ),
              ),
            ],
          ),
        ),
      );
    }

    return ListView.separated(
      key: const Key('recovery_history_list'),
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
      itemCount: entries.length,
      separatorBuilder: (_, _) => const SizedBox(height: 10),
      itemBuilder: (context, index) {
        final item = entries[index];
        final isHigh = item.riskScore >= 70;
        final isMed = item.riskScore >= 35 && item.riskScore < 70;
        final badgeBg = isHigh
            ? AppColors.dangerBg
            : (isMed ? AppColors.cautionBg : AppColors.safeBg);
        final badgeFg = isHigh
            ? AppColors.dangerText
            : (isMed ? AppColors.cautionText : AppColors.safeText);

        return Material(
          key: Key('recovery_history_row_${item.id}'),
          color: AppColors.card,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: const BorderSide(color: AppColors.hairline),
          ),
          clipBehavior: Clip.antiAlias,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: badgeBg,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Center(
                    child: Text(
                      item.kind,
                      style: AppText.mono(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: badgeFg,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppText.sans(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w700,
                          color: AppColors.ink,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        item.subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppText.mono(
                          fontSize: 11.5,
                          color: AppColors.inkSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                IconButton(
                  tooltip: 'Remove from history',
                  onPressed: () =>
                      ref.read(scanHistoryProvider.notifier).removeEntry(item.id),
                  icon: const Icon(
                    Icons.delete_outline_rounded,
                    size: 18,
                    color: AppColors.inkMuted,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _CopyFieldChip extends StatelessWidget {
  const _CopyFieldChip({
    required this.chipKey,
    required this.label,
    required this.value,
    required this.onTap,
    this.copied = false,
  });

  final Key chipKey;
  final String label;
  final String value;
  final VoidCallback onTap;
  final bool copied;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      key: chipKey,
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
        decoration: BoxDecoration(
          color: copied ? AppColors.safeBg : AppColors.cardSubtle,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: copied
                ? AppColors.safeText.withValues(alpha: 0.35)
                : AppColors.hairline,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  label,
                  style: AppText.sans(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w600,
                    color: copied ? AppColors.safeText : AppColors.inkMuted,
                  ),
                ),
                const SizedBox(width: 4),
                Icon(
                  copied ? Icons.check_circle_rounded : Icons.copy_rounded,
                  size: 11,
                  color: copied ? AppColors.safeText : AppColors.inkMuted,
                ),
              ],
            ),
            const SizedBox(height: 2),
            Text(
              value,
              style: AppText.mono(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: AppColors.ink,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _IgnoredSmsBanner extends StatelessWidget {
  const _IgnoredSmsBanner({required this.reason});

  final String reason;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const Key('post_debit_ignored_banner'),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.cautionBg,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: AppColors.cautionText.withValues(alpha: 0.3),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(
            Icons.filter_alt_off_rounded,
            color: AppColors.cautionText,
            size: 19,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'SMS Ignored (Not a Confirmed Debit)',
                  style: AppText.sans(
                    fontWeight: FontWeight.w700,
                    fontSize: 13.5,
                    color: AppColors.cautionText,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  reason,
                  style: AppText.sans(
                    fontSize: 12.5,
                    color: AppColors.ink,
                    height: 1.35,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
