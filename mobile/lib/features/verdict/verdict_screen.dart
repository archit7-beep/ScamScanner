import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/config/app_preferences_provider.dart';
import '../../core/network/dio_client.dart';
import '../../core/notifications/alert_service_provider.dart';
import '../../core/recovery/recovery_providers.dart';
import '../../core/theme/daylight_stone_theme.dart';
import '../../core/widgets/action_confirmation_overlay.dart';
import '../../data/mappers/api_mapper.dart';
import '../../data/models/models.dart';
import '../../data/repositories/repository_providers.dart';
import '../../router/app_router.dart';
import '../forum/forum_prefill_provider.dart';
import 'mule_graph_painter.dart';
import 'score_breakdown_card.dart';
import 'verdict_editorial_widgets.dart';

/// Arguments passed when pushing `/verdict`.
class VerdictRouteArgs {
  const VerdictRouteArgs({
    required this.request,
    required this.verdict,
    this.extractedViaOcr = false,
    this.ocrLooksLikeReceipt = false,
    this.extractionMethodLabel,
    this.referrerLabel,
    this.utr12 = '',
    this.evidenceImagePaths = const [],
  });

  final AnalyzeRequest request;
  final RiskVerdict verdict;
  final bool extractedViaOcr;
  final bool ocrLooksLikeReceipt;
  final String? extractionMethodLabel;
  final String? referrerLabel;
  final String utr12;
  final List<String> evidenceImagePaths;
}

class VerdictScreen extends ConsumerStatefulWidget {
  const VerdictScreen({
    super.key,
    required this.args,
  });

  final VerdictRouteArgs? args;

  @override
  ConsumerState<VerdictScreen> createState() => _VerdictScreenState();
}

class _VerdictScreenState extends ConsumerState<VerdictScreen> {
  static bool get _isTestEnv =>
      Platform.environment.containsKey('FLUTTER_TEST') ||
      WidgetsBinding.instance.runtimeType
          .toString()
          .contains('TestWidgetsFlutterBinding');

  FeedbackDecision? _submittedFeedback;
  bool _submittingFeedback = false;
  bool _coolingHoldActive = false;
  bool _alertDispatched = false;
  bool _historyRecorded = false;
  bool _holdingFakeFlip = false;
  String? _feedbackBannerMessage;

  @override
  void initState() {
    super.initState();
    final args = widget.args;
    final verdict = args?.verdict;
    if (args != null && verdict != null) {
      _coolingHoldActive =
          verdict.riskTier == RiskTier.high && !verdict.isLocalStopBlock;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _dispatchSilentAlertIfPermitted(verdict);
        _recordHistoryEntry(args.request, verdict);
      });
    }
  }

  Future<void> _recordHistoryEntry(
    AnalyzeRequest request,
    RiskVerdict verdict,
  ) async {
    if (_historyRecorded || !mounted) return;
    _historyRecorded = true;
    final raw = request.rawUri.trim();
    final kind = raw.toLowerCase().startsWith('http')
        ? 'URL'
        : 'QR';
    final vpa = request.payeeVpa.isNotEmpty
        ? request.payeeVpa
        : verdict.payeeVpa;
    final title = verdict.verifiedLegalName.trim().isNotEmpty
        ? verdict.verifiedLegalName.trim()
        : (vpa.isNotEmpty ? vpa : 'Payment check');
    final subtitle = vpa.isNotEmpty ? vpa : raw;
    try {
      await ref.read(scanHistoryProvider.notifier).recordEntry(
            kind: kind,
            title: title,
            subtitle: subtitle,
            riskScore: verdict.riskScore,
          );
    } catch (_) {
      // Non-critical history logging must never interrupt verdict presentation.
    }
  }

  Future<void> _dispatchSilentAlertIfPermitted(RiskVerdict verdict) async {
    if (_alertDispatched || !mounted) return;
    _alertDispatched = true;
    if (verdict.riskTier == RiskTier.low) return;
    if (!ref.read(activeAppPreferencesProvider).alertsEnabled) return;

    final alertService = ref.read(alertServiceProvider);
    final enabled = await alertService.areNotificationsEnabled();
    if (!enabled) return;
    await alertService.showRiskAlert(verdict);
  }

  void _openForumReportComposer(
    AnalyzeRequest request,
    RiskVerdict verdict,
  ) {
    final prefill = ForumReportPrefill.fromVerdict(
      request: request,
      verdict: verdict,
      utr12: widget.args?.utr12 ?? '',
      evidenceImagePaths: widget.args?.evidenceImagePaths ?? const [],
      openComposerOnOpen: true,
    );
    ref.read(forumReportPrefillProvider.notifier).setPrefill(prefill);
    GoRouter.maybeOf(context)?.go(AppRoutes.forum);
  }

  Future<void> _handleFeedback(
    AnalyzeRequest request,
    RiskVerdict verdict,
    FeedbackDecision decision,
  ) async {
    setState(() {
      _submittingFeedback = true;
      _feedbackBannerMessage = null;
    });

    try {
      await ref.read(fraudRepositoryProvider).submitFeedback(
            txId: verdict.txId.isNotEmpty ? verdict.txId : request.txId,
            decision: decision,
            payeeVpa: request.payeeVpa.isNotEmpty
                ? request.payeeVpa
                : verdict.payeeVpa,
          );
      if (!mounted) return;
      setState(() => _submittedFeedback = decision);

      final hapticsEnabled =
          ref.read(activeAppPreferencesProvider).hapticsEnabled;
      final duration = ref.read(confirmationOverlayDurationProvider);

      if (decision == FeedbackDecision.markSafe) {
        await showActionConfirmationOverlay(
          context,
          variant: ConfirmationOverlayVariant.markSafe,
          title: 'Marked safe.',
          subtitle: 'Feedback saved · Thank you for verifying',
          footerText: 'RETURNING TO HOME',
          hapticsEnabled: hapticsEnabled,
          duration: duration,
        );
        if (!mounted) return;
        GoRouter.maybeOf(context)?.go(AppRoutes.scan);
      } else {
        await showActionConfirmationOverlay(
          context,
          variant: ConfirmationOverlayVariant.confirmFraud,
          title: 'Confirmed fraud.',
          subtitle: 'Preparing report with extracted details…',
          footerText: 'OPENING FORUM COMPOSER',
          hapticsEnabled: hapticsEnabled,
          duration: duration,
        );
        if (!mounted) return;
        _openForumReportComposer(request, verdict);
      }
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() => _feedbackBannerMessage = error.message);
    } catch (error) {
      if (!mounted) return;
      setState(() => _feedbackBannerMessage = 'Feedback error: $error');
    } finally {
      if (mounted) {
        setState(() => _submittingFeedback = false);
      }
    }
  }

  Future<void> _openMediumCountdownModal(RiskVerdict verdict) async {
    final approved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => TearTicketCountdownModal(verdict: verdict),
    );

    if (approved == true && mounted) {
      await _showProceedConfirmationAndGoHome();
    }
  }

  Future<void> _handleLowProceed() async {
    await _showProceedConfirmationAndGoHome();
  }

  Future<void> _showProceedConfirmationAndGoHome() async {
    final hapticsEnabled =
        ref.read(activeAppPreferencesProvider).hapticsEnabled;
    final duration = ref.read(confirmationOverlayDurationProvider);
    await showActionConfirmationOverlay(
      context,
      variant: ConfirmationOverlayVariant.proceedSafe,
      title: 'Proceeding.',
      subtitle: 'Verify recipient details inside your UPI app',
      footerText: 'RETURNING TO HOME',
      hapticsEnabled: hapticsEnabled,
      duration: duration,
    );
    if (!mounted) return;
    GoRouter.maybeOf(context)?.go(AppRoutes.scan);
  }

  void _showRawJsonDialog(AnalyzeRequest request, RiskVerdict verdict) {
    final payload = {
      'tx_id': verdict.txId,
      'raw_uri': request.rawUri,
      'payee_vpa': request.payeeVpa,
      'untrusted_pn': request.untrustedPn,
      'txn_type': request.txnType,
      'amount_inr': request.amountInr,
      'risk_score': verdict.riskScore,
      'risk_tier': verdict.riskTier.wireValue,
      'raw_signals': verdict.scoreBreakdown?.rawSignals ?? const {},
    };
    final pretty = const JsonEncoder.withIndent('  ').convert(payload);

    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        key: const Key('verdict_raw_panel'),
        backgroundColor: AppColors.card,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: const BorderSide(color: AppColors.hairline),
        ),
        title: Text(
          'Raw Payload',
          style: AppText.sans(fontSize: 17, fontWeight: FontWeight.w700),
        ),
        content: SizedBox(
          width: 420,
          child: SingleChildScrollView(
            child: SelectableText(
              pretty,
              style: AppText.mono(fontSize: 11, color: AppColors.inkSecondary),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () {
              Clipboard.setData(ClipboardData(text: pretty));
              Navigator.of(dialogContext).pop();
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('Copied raw verdict JSON.')),
              );
            },
            child: const Text('Copy'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  void _copyVerdictSummary(AnalyzeRequest request, RiskVerdict verdict) {
    final vpa = request.payeeVpa.isNotEmpty ? request.payeeVpa : verdict.payeeVpa;
    final text = [
      'ScamScanner Verdict (${verdict.riskTier.wireValue} · ${verdict.riskScore}/100)',
      'Verified Name: ${verdict.verifiedLegalName}',
      if (vpa.isNotEmpty) 'VPA: $vpa',
      if (verdict.reasonCodes.isNotEmpty)
        'Flags: ${verdict.reasonCodes.map((r) => r.label).join('; ')}',
    ].join('\n');
    Clipboard.setData(ClipboardData(text: text));
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Copied verdict summary.')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final args = widget.args;
    if (args == null) {
      return Scaffold(
        backgroundColor: AppColors.canvas,
        appBar: AppBar(title: const Text('Verdict')),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text(
              'No transaction verdict selected. Run a check from Home.',
              textAlign: TextAlign.center,
              style: AppText.sans(color: AppColors.inkMuted),
            ),
          ),
        ),
      );
    }

    final request = args.request;
    final verdict = args.verdict;
    final router = GoRouter.maybeOf(context);
    final canPopRoute =
        (router?.canPop() ?? false) || Navigator.of(context).canPop();
    final safeTop = MediaQuery.paddingOf(context).top;

    final vpa = request.payeeVpa.isNotEmpty ? request.payeeVpa : verdict.payeeVpa;
    final untrustedPn = request.untrustedPn.isNotEmpty
        ? request.untrustedPn
        : verdict.untrustedPayeeName;
    final cleanPn = untrustedPn.trim().replaceAll(RegExp(r'\s+'), ' ');

    final tierPillLabel = switch (verdict.riskTier) {
      RiskTier.high => 'High Scam Risk',
      RiskTier.medium => 'Caution',
      RiskTier.low => 'Low Risk',
    };
    final tierFg = AppColors.textForTier(verdict.riskTier);
    final tierBg = AppColors.backgroundForTier(verdict.riskTier);

    final amountValue =
        request.amountInr > 0 ? request.amountInr : verdict.amountInr;
    final amountText = amountValue > 0
        ? '₹${amountValue % 1 == 0 ? amountValue.toInt() : amountValue.toStringAsFixed(2)}'
        : 'Not set';

    final signalCount = verdict.scoreBreakdown?.scoredFactors.length ??
        verdict.reasonCodes.length;
    final sourceSummary = verdict.isFromMock
        ? 'Local pre-check'
        : 'Live ${verdict.latencyMs.toStringAsFixed(1)} ms';
    final summarySubline = signalCount > 0
        ? '$signalCount ${signalCount == 1 ? 'signal' : 'signals'} flagged · $sourceSummary'
        : 'No flags detected · $sourceSummary';

    final previewImagePath = args.evidenceImagePaths.isNotEmpty
        ? args.evidenceImagePaths.first
        : null;
    final headerHeight = safeTop + 104.0;

    return PopScope(
      canPop: canPopRoute,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && context.mounted) {
          GoRouter.maybeOf(context)?.go(AppRoutes.scan);
        }
      },
      child: Scaffold(
        backgroundColor: AppColors.card,
        body: Stack(
          children: [
            SingleChildScrollView(
              padding: const EdgeInsets.only(bottom: 24),
              child: Stack(
                children: [
                  // Top Preview Band (#ECECE8 or cropped local screenshot preview)
                  SizedBox(
                    height: headerHeight,
                    width: double.infinity,
                    child: DecoratedBox(
                      decoration: const BoxDecoration(
                        color: Color(0xFFECECE8),
                      ),
                      child: previewImagePath != null &&
                              File(previewImagePath).existsSync()
                          ? Opacity(
                              opacity: 0.72,
                              child: Image.file(
                                File(previewImagePath),
                                fit: BoxFit.cover,
                                errorBuilder: (_, _, _) =>
                                    const SizedBox.shrink(),
                              ),
                            )
                          : Center(
                              child: Padding(
                                padding: EdgeInsets.only(top: safeTop * 0.4),
                                child: Text(
                                  vpa.isNotEmpty ? vpa : 'Payment Check',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: AppText.mono(
                                    fontSize: 12,
                                    color: AppColors.inkMuted,
                                  ),
                                ),
                              ),
                            ),
                    ),
                  ),
                  // Overlapping #FFFFFF Rounded-Top Sheet (24px corners, ~24dp overlap)
                  Container(
                    margin: EdgeInsets.only(top: headerHeight - 24),
                    decoration: const BoxDecoration(
                      color: AppColors.card,
                      borderRadius: BorderRadius.vertical(
                        top: Radius.circular(24),
                      ),
                    ),
                    padding: const EdgeInsets.fromLTRB(20, 20, 20, 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        // Semantic pill + optional OCR/referrer chips
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Container(
                              key: const Key('verdict_tier_badge'),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 11,
                                vertical: 5,
                              ),
                              decoration: BoxDecoration(
                                color: tierBg,
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(
                                tierPillLabel,
                                style: AppText.sans(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: tierFg,
                                ),
                              ),
                            ),
                            if (args.extractedViaOcr)
                              Container(
                                key: const Key('verdict_extracted_ocr_chip'),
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
                                  'OCR Extracted',
                                  style: AppText.sans(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w600,
                                    color: AppColors.inkSecondary,
                                  ),
                                ),
                              ),
                            if (args.referrerLabel != null &&
                                args.referrerLabel!.isNotEmpty)
                              Container(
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
                                  'Via ${args.referrerLabel}',
                                  style: AppText.sans(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w600,
                                    color: AppColors.inkSecondary,
                                  ),
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        // Bold payee/domain headline + struck-through untrusted pn
                        Text(
                          _holdingFakeFlip
                              ? (cleanPn.isNotEmpty
                                  ? cleanPn
                                  : 'No QR claimed name')
                              : verdict.verifiedLegalName,
                          key: const Key('verdict_verified_legal_name'),
                          style: AppText.sans(
                            fontSize: 22,
                            fontWeight: FontWeight.w800,
                            color: _holdingFakeFlip
                                ? AppColors.dangerText
                                : AppColors.ink,
                            letterSpacing: -0.4,
                          ),
                        ),
                        if (cleanPn.isNotEmpty) ...[
                          const SizedBox(height: 6),
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  cleanPn,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: AppText.sans(
                                    fontSize: 13.5,
                                    color: AppColors.inkSecondary,
                                  ).copyWith(
                                    decoration: _holdingFakeFlip
                                        ? TextDecoration.none
                                        : TextDecoration.lineThrough,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              GestureDetector(
                                key: const Key('verdict_fake_vs_real_hold'),
                                onTapDown: (_) =>
                                    setState(() => _holdingFakeFlip = true),
                                onTapUp: (_) =>
                                    setState(() => _holdingFakeFlip = false),
                                onTapCancel: () =>
                                    setState(() => _holdingFakeFlip = false),
                                onLongPressStart: (_) =>
                                    setState(() => _holdingFakeFlip = true),
                                onLongPressEnd: (_) =>
                                    setState(() => _holdingFakeFlip = false),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 5,
                                  ),
                                  decoration: BoxDecoration(
                                    color: _holdingFakeFlip
                                        ? AppColors.dangerBg
                                        : AppColors.cardSubtle,
                                    borderRadius: BorderRadius.circular(999),
                                    border: Border.all(
                                      color: _holdingFakeFlip
                                          ? AppColors.dangerText
                                              .withValues(alpha: 0.4)
                                          : AppColors.hairline,
                                    ),
                                  ),
                                  child: Text(
                                    _holdingFakeFlip
                                        ? 'Showing QR claim'
                                        : 'QR claimed',
                                    style: AppText.sans(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w600,
                                      color: _holdingFakeFlip
                                          ? AppColors.dangerText
                                          : AppColors.inkSecondary,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                        const SizedBox(height: 18),
                        // Score Row: oversized tabular numeral + concise summary
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            _isTestEnv
                                ? Text(
                                    '${verdict.riskScore}',
                                    key: const Key('verdict_risk_score'),
                                    style: AppText.mono(
                                      fontSize: 52,
                                      fontWeight: FontWeight.w700,
                                      color: tierFg,
                                      letterSpacing: -1.5,
                                      height: 0.95,
                                    ),
                                  )
                                : TweenAnimationBuilder<int>(
                                    tween: IntTween(
                                      begin: 0,
                                      end: verdict.riskScore,
                                    ),
                                    duration: const Duration(milliseconds: 400),
                                    curve: Curves.easeOutCubic,
                                    builder: (_, value, _) => Text(
                                      '$value',
                                      key: const Key('verdict_risk_score'),
                                      style: AppText.mono(
                                        fontSize: 52,
                                        fontWeight: FontWeight.w700,
                                        color: tierFg,
                                        letterSpacing: -1.5,
                                        height: 0.95,
                                      ),
                                    ),
                                  ),
                            const SizedBox(width: 4),
                            Padding(
                              padding: const EdgeInsets.only(top: 18),
                              child: Text(
                                '/100',
                                style: AppText.mono(
                                  fontSize: 13,
                                  color: AppColors.inkMuted,
                                ),
                              ),
                            ),
                            const SizedBox(width: 16),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    summarySubline,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: AppText.sans(
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w600,
                                      color: AppColors.ink,
                                      height: 1.35,
                                    ),
                                  ),
                                  const SizedBox(height: 3),
                                  Text(
                                    verdict.recommendedAction.wireValue
                                        .replaceAll('_', ' '),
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
                          ],
                        ),
                        const SizedBox(height: 18),
                        // Calm High-Risk / Stop Switch callout inside sheet
                        if (verdict.isLocalStopBlock)
                          _StopSwitchCallout(
                            payeeVpa: vpa,
                            onGenerateDossier: () => context.push(
                              AppRoutes.dossier,
                              extra: {'request': request, 'verdict': verdict},
                            ),
                          )
                        else if (verdict.riskTier == RiskTier.high)
                          _HighRiskCallout(
                            coolingHoldActive: _coolingHoldActive,
                            onReportForum: () =>
                                _openForumReportComposer(request, verdict),
                            onGenerateDossier: () => context.push(
                              AppRoutes.dossier,
                              extra: {'request': request, 'verdict': verdict},
                            ),
                          ),
                        if (verdict.isLocalStopBlock ||
                            verdict.riskTier == RiskTier.high)
                          const SizedBox(height: 16),
                        // 2x2 Signal Breakdown Grid
                        _SignalBreakdownGrid(
                          request: request,
                          verdict: verdict,
                          vpa: vpa,
                        ),
                        const SizedBox(height: 16),
                        // Lookalike diff & Mule cluster trail (when present)
                        ProofreaderXrayCard(
                          vpa: vpa,
                          untrustedPn: untrustedPn,
                          reasonCodes: verdict.reasonCodes,
                        ),
                        if (ProofreaderXrayCard.analyzeLookalike(
                              vpa: vpa,
                              untrustedPn: untrustedPn,
                              reasonCodes: verdict.reasonCodes,
                            ) !=
                            null)
                          const SizedBox(height: 14),
                        if (verdict.muleGraph.isNotEmpty) ...[
                          MuleGraphCard(graph: verdict.muleGraph),
                          const SizedBox(height: 14),
                        ],
                        // Clean Key-Value Metadata Table
                        Container(
                          decoration: BoxDecoration(
                            color: AppColors.cardSubtle,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: AppColors.hairline),
                          ),
                          child: Column(
                            children: [
                              _MetaRow(
                                label: 'VPA',
                                value: vpa.isNotEmpty ? vpa : 'Not detected',
                                mono: true,
                              ),
                              _MetaRow(
                                label: 'Verified Name',
                                value: verdict.verifiedLegalName,
                              ),
                              _MetaRow(
                                label: 'Amount',
                                value: amountText,
                                mono: true,
                              ),
                              _MetaRow(
                                label: 'Source',
                                value: verdict.isFromMock
                                    ? 'Local pre-check'
                                    : 'Live check',
                              ),
                              _MetaRow(
                                label: 'Check Time',
                                value:
                                    '${ApiMapper.formatLocal12HourTime(request.timestamp)} '
                                    '(${ApiMapper.isLateNightWindow(request.timestamp) ? "Late-night window" : "Normal hours"})',
                                mono: true,
                              ),
                              _MetaRow(
                                label: 'Latency',
                                value:
                                    '${verdict.latencyMs.toStringAsFixed(1)} ms',
                                mono: true,
                                showDivider: false,
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 14),
                        // Expandable "Score math" Ledger
                        if (verdict.scoreBreakdown != null)
                          ScoreBreakdownCard(
                            breakdown: verdict.scoreBreakdown!,
                            isFromMock: verdict.isFromMock,
                          ),
                        if (args.ocrLooksLikeReceipt &&
                            verdict.riskTier != RiskTier.high &&
                            !verdict.isLocalStopBlock) ...[
                          const SizedBox(height: 14),
                          Row(
                            children: [
                              Expanded(
                                child: OutlinedButton.icon(
                                  key: const Key('verdict_ocr_forum_button'),
                                  onPressed: () =>
                                      _openForumReportComposer(request, verdict),
                                  icon: const Icon(Icons.flag_outlined, size: 17),
                                  label: const Text('Post to Forum'),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: OutlinedButton.icon(
                                  key: const Key('verdict_ocr_dossier_button'),
                                  onPressed: () => context.push(
                                    AppRoutes.dossier,
                                    extra: {
                                      'request': request,
                                      'verdict': verdict,
                                    },
                                  ),
                                  icon: const Icon(
                                    Icons.picture_as_pdf_outlined,
                                    size: 17,
                                  ),
                                  label: const Text('1930 Kit'),
                                ),
                              ),
                            ],
                          ),
                        ],
                        if (_feedbackBannerMessage != null) ...[
                          const SizedBox(height: 12),
                          Text(
                            _feedbackBannerMessage!,
                            style: AppText.sans(
                              fontSize: 12.5,
                              color: AppColors.dangerText,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
            // Floating white `<`, `अA`, and `...` buttons over top preview band
            Positioned(
              top: safeTop + 10,
              left: 16,
              right: 16,
              child: Row(
                children: [
                  _FloatingWhiteIconBtn(
                    buttonKey: const Key('verdict_back_button'),
                    tooltip: 'Back',
                    icon: Icons.arrow_back_rounded,
                    onTap: () {
                      if (canPopRoute) {
                        context.pop();
                      } else {
                        GoRouter.maybeOf(context)?.go(AppRoutes.scan);
                      }
                    },
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Center(
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.card.withValues(alpha: 0.9),
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(color: AppColors.hairline),
                        ),
                        child: Text(
                          'Verdict',
                          style: AppText.sans(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: AppColors.ink,
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  if (verdict.riskTier != RiskTier.low) ...[
                    _FloatingWhiteChipBtn(
                      buttonKey: const Key('verdict_vernacular_button'),
                      tooltip: 'Regional language warning',
                      label: 'अA',
                      onTap: () => showVernacularPosterOverlay(
                        context,
                        riskTier: verdict.riskTier,
                      ),
                    ),
                    const SizedBox(width: 8),
                  ],
                  Material(
                    color: AppColors.card,
                    shape: const CircleBorder(
                      side: BorderSide(color: AppColors.hairline),
                    ),
                    child: PopupMenuButton<String>(
                      key: const Key('verdict_more_menu_button'),
                      icon: const Icon(
                        Icons.more_horiz_rounded,
                        color: AppColors.ink,
                        size: 20,
                      ),
                      color: AppColors.card,
                      onSelected: (choice) {
                        switch (choice) {
                          case 'raw_json':
                            _showRawJsonDialog(request, verdict);
                          case 'copy_details':
                            _copyVerdictSummary(request, verdict);
                          case 'proceed_anyway':
                            if (verdict.isLocalStopBlock) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text(
                                    'Blocked while UPI Stop Switch is ON.',
                                  ),
                                ),
                              );
                            } else {
                              _showProceedConfirmationAndGoHome();
                            }
                          case 'mark_safe':
                            _handleFeedback(
                              request,
                              verdict,
                              FeedbackDecision.markSafe,
                            );
                          case 'confirm_fraud':
                            _handleFeedback(
                              request,
                              verdict,
                              FeedbackDecision.confirmFraud,
                            );
                        }
                      },
                      itemBuilder: (_) => [
                        const PopupMenuItem(
                          value: 'raw_json',
                          child: Text('Raw JSON'),
                        ),
                        const PopupMenuItem(
                          value: 'copy_details',
                          child: Text('Copy details'),
                        ),
                        if (verdict.riskTier == RiskTier.high &&
                            !verdict.isLocalStopBlock)
                          const PopupMenuItem(
                            value: 'proceed_anyway',
                            child: Text('Proceed anyway'),
                          ),
                        if (verdict.riskTier == RiskTier.medium)
                          const PopupMenuItem(
                            value: 'mark_safe',
                            child: Text('Mark Safe'),
                          ),
                        if (verdict.riskTier == RiskTier.low)
                          const PopupMenuItem(
                            value: 'confirm_fraud',
                            child: Text('Confirm Fraud'),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        bottomNavigationBar: _buildStickyFooter(request, verdict),
      ),
    );
  }

  Widget _buildStickyFooter(AnalyzeRequest request, RiskVerdict verdict) {
    final isHighOrStop =
        verdict.isLocalStopBlock || verdict.riskTier == RiskTier.high;

    late final Widget leftBtn;
    late final Widget rightBtn;

    if (isHighOrStop) {
      leftBtn = OutlinedButton(
        key: const Key('verdict_mark_safe_button'),
        onPressed: _submittingFeedback
            ? null
            : () => _handleFeedback(
                  request,
                  verdict,
                  FeedbackDecision.markSafe,
                ),
        child: Text(
          _submittedFeedback == FeedbackDecision.markSafe
              ? 'Marked Safe'
              : 'Mark Safe',
        ),
      );
      rightBtn = ElevatedButton(
        key: const Key('verdict_confirm_fraud_button'),
        onPressed: _submittingFeedback
            ? null
            : () => _handleFeedback(
                  request,
                  verdict,
                  FeedbackDecision.confirmFraud,
                ),
        style: ElevatedButton.styleFrom(
          backgroundColor: AppColors.accent,
          foregroundColor: AppColors.card,
        ),
        child: const Text('Confirm Fraud'),
      );
    } else if (verdict.riskTier == RiskTier.medium) {
      leftBtn = OutlinedButton(
        key: const Key('verdict_medium_pause_button'),
        onPressed: () => _openMediumCountdownModal(verdict),
        child: const Text('Proceed'),
      );
      rightBtn = ElevatedButton(
        key: const Key('verdict_confirm_fraud_button'),
        onPressed: _submittingFeedback
            ? null
            : () => _handleFeedback(
                  request,
                  verdict,
                  FeedbackDecision.confirmFraud,
                ),
        style: ElevatedButton.styleFrom(
          backgroundColor: AppColors.accent,
          foregroundColor: AppColors.card,
        ),
        child: const Text('Confirm Fraud'),
      );
    } else {
      leftBtn = OutlinedButton(
        key: const Key('verdict_mark_safe_button'),
        onPressed: _submittingFeedback
            ? null
            : () => _handleFeedback(
                  request,
                  verdict,
                  FeedbackDecision.markSafe,
                ),
        child: Text(
          _submittedFeedback == FeedbackDecision.markSafe
              ? 'Marked Safe'
              : 'Mark Safe',
        ),
      );
      rightBtn = ElevatedButton(
        key: const Key('verdict_low_proceed_button'),
        onPressed: _handleLowProceed,
        style: ElevatedButton.styleFrom(
          backgroundColor: AppColors.ink,
          foregroundColor: AppColors.card,
        ),
        child: const Text('Proceed'),
      );
    }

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
            Expanded(child: leftBtn),
            const SizedBox(width: 10),
            Expanded(child: rightBtn),
          ],
        ),
      ),
    );
  }
}

class _FloatingWhiteIconBtn extends StatelessWidget {
  const _FloatingWhiteIconBtn({
    required this.buttonKey,
    required this.tooltip,
    required this.icon,
    required this.onTap,
  });

  final Key buttonKey;
  final String tooltip;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.card,
      shape: const CircleBorder(
        side: BorderSide(color: AppColors.hairline),
      ),
      child: IconButton(
        key: buttonKey,
        tooltip: tooltip,
        onPressed: onTap,
        icon: Icon(icon, size: 20, color: AppColors.ink),
      ),
    );
  }
}

class _FloatingWhiteChipBtn extends StatelessWidget {
  const _FloatingWhiteChipBtn({
    required this.buttonKey,
    required this.tooltip,
    required this.label,
    required this.onTap,
  });

  final Key buttonKey;
  final String tooltip;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: AppColors.card,
        shape: const StadiumBorder(
          side: BorderSide(color: AppColors.hairline),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: buttonKey,
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
            child: Text(
              label,
              style: AppText.sans(
                fontSize: 13.5,
                fontWeight: FontWeight.w700,
                color: AppColors.ink,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SignalBreakdownGrid extends StatelessWidget {
  const _SignalBreakdownGrid({
    required this.request,
    required this.verdict,
    required this.vpa,
  });

  final AnalyzeRequest request;
  final RiskVerdict verdict;
  final String vpa;

  @override
  Widget build(BuildContext context) {
    final lookalike = ProofreaderXrayCard.analyzeLookalike(
          vpa: vpa,
          untrustedPn: request.untrustedPn,
          reasonCodes: verdict.reasonCodes,
        ) !=
        null;
    final payeeMatch = lookalike
        ? ('Lookalike', 'Impersonation', RiskTier.high)
        : verdict.communityStatus == CommunityStatus.verifiedMerchant
            ? ('Verified', 'Official', RiskTier.low)
            : verdict.riskTier == RiskTier.high
                ? ('Suspicious', 'Flagged', RiskTier.high)
                : ('Standard', 'Unverified', RiskTier.medium);

    final txnUpper = request.txnType.toUpperCase();
    final paymentType = txnUpper.contains('MANDATE')
        ? ('AutoPay', 'Recurring', RiskTier.high)
        : txnUpper.contains('COLLECT')
            ? ('Collect Req', 'Pull request', RiskTier.medium)
            : ('Pay Now', 'One-time', RiskTier.low);

    final ctx = request.context;
    final activeSignals = <String>[
      if (ctx.isActiveCall) 'On Call',
      if (ctx.simChanged24h) 'SIM Swap',
      if (ctx.isNewDevice) 'New Device',
      if (ApiMapper.isLateNightWindow(request.timestamp))
        'Late Night (${ApiMapper.formatLocal12HourTime(request.timestamp)})',
      if (ctx.stopSwitchActive) 'Stop Switch',
    ];
    final callerContext = activeSignals.isEmpty
        ? ('Normal', 'Clean', RiskTier.low)
        : (
            activeSignals.first,
            '${activeSignals.length} active',
            activeSignals.length >= 2 || ctx.stopSwitchActive
                ? RiskTier.high
                : RiskTier.medium,
          );

    final community = switch (verdict.communityStatus) {
      CommunityStatus.verifiedMerchant => ('Verified', 'Safe', RiskTier.low),
      CommunityStatus.evidenceWeightedBlock => (
          'Block Listed',
          'Evidence backed',
          RiskTier.high,
        ),
      CommunityStatus.unverifiedCaution => (
          'Reports Found',
          'Caution',
          RiskTier.medium,
        ),
      _ => ('No Reports', 'Unknown', RiskTier.medium),
    };

    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: _SignalGridTile(
                label: 'Payee Match',
                value: payeeMatch.$1,
                pill: payeeMatch.$2,
                tier: payeeMatch.$3,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _SignalGridTile(
                label: 'Payment Type',
                value: paymentType.$1,
                pill: paymentType.$2,
                tier: paymentType.$3,
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: _SignalGridTile(
                label: 'Caller Context',
                value: callerContext.$1,
                pill: callerContext.$2,
                tier: callerContext.$3,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _SignalGridTile(
                label: 'Community',
                value: community.$1,
                pill: community.$2,
                tier: community.$3,
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _SignalGridTile extends StatelessWidget {
  const _SignalGridTile({
    required this.label,
    required this.value,
    required this.pill,
    required this.tier,
  });

  final String label;
  final String value;
  final String pill;
  final RiskTier tier;

  @override
  Widget build(BuildContext context) {
    final bg = AppColors.backgroundForTier(tier);
    final fg = AppColors.textForTier(tier);

    return Container(
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: AppColors.cardSubtle,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.hairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: AppText.sans(
              fontSize: 11.5,
              color: AppColors.inkSecondary,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppText.sans(
              fontSize: 14.5,
              fontWeight: FontWeight.w700,
              color: AppColors.ink,
            ),
          ),
          const SizedBox(height: 6),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(999),
            ),
            child: Text(
              pill,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppText.sans(
                fontSize: 10,
                fontWeight: FontWeight.w700,
                color: fg,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _MetaRow extends StatelessWidget {
  const _MetaRow({
    required this.label,
    required this.value,
    this.mono = false,
    this.showDivider = true,
  });

  final String label;
  final String value;
  final bool mono;
  final bool showDivider;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      decoration: BoxDecoration(
        border: showDivider
            ? const Border(
                bottom: BorderSide(color: AppColors.hairline, width: 1),
              )
            : null,
      ),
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
              textAlign: TextAlign.end,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: mono
                  ? AppText.mono(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: AppColors.ink,
                    )
                  : AppText.sans(
                      fontSize: 12.5,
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

class _HighRiskCallout extends StatelessWidget {
  const _HighRiskCallout({
    required this.coolingHoldActive,
    required this.onReportForum,
    required this.onGenerateDossier,
  });

  final bool coolingHoldActive;
  final VoidCallback onReportForum;
  final VoidCallback onGenerateDossier;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const Key('verdict_vault_envelope'),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.dangerBg,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: AppColors.dangerText.withValues(alpha: 0.28),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            coolingHoldActive
                ? '1-hour cooling hold recommended'
                : 'High risk action options',
            style: AppText.sans(
              fontSize: 13.5,
              fontWeight: FontWeight.w700,
              color: AppColors.dangerText,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Do not enter your UPI PIN or approve AutoPay for this request.',
            style: AppText.sans(
              fontSize: 12.5,
              color: AppColors.ink,
              height: 1.35,
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  key: const Key('verdict_report_forum_button'),
                  onPressed: onReportForum,
                  style: OutlinedButton.styleFrom(
                    backgroundColor: AppColors.card,
                    foregroundColor: AppColors.ink,
                    padding: const EdgeInsets.symmetric(vertical: 10),
                  ),
                  icon: const Icon(Icons.flag_outlined, size: 16),
                  label: const Text('Forum'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: ElevatedButton.icon(
                  key: const Key('verdict_generate_dossier_button'),
                  onPressed: onGenerateDossier,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.dangerText,
                    foregroundColor: AppColors.card,
                    padding: const EdgeInsets.symmetric(vertical: 10),
                  ),
                  icon: const Icon(Icons.picture_as_pdf_outlined, size: 16),
                  label: const Text('1930 Kit'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _StopSwitchCallout extends StatelessWidget {
  const _StopSwitchCallout({
    required this.payeeVpa,
    required this.onGenerateDossier,
  });

  final String payeeVpa;
  final VoidCallback onGenerateDossier;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const Key('verdict_stop_switch_banner'),
      padding: const EdgeInsets.all(14),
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
          Text(
            'UPI Stop Switch Active — Local Channel Disabled',
            style: AppText.sans(
              fontSize: 13.5,
              fontWeight: FontWeight.w700,
              color: AppColors.dangerText,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Disable the Stop Switch in Demo Context before allowing checks${payeeVpa.isNotEmpty ? ' for $payeeVpa' : ''}.',
            style: AppText.sans(
              fontSize: 12.5,
              color: AppColors.ink,
              height: 1.35,
            ),
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            key: const Key('verdict_stop_dossier_button'),
            onPressed: onGenerateDossier,
            style: OutlinedButton.styleFrom(
              backgroundColor: AppColors.card,
              foregroundColor: AppColors.ink,
            ),
            icon: const Icon(Icons.picture_as_pdf_outlined, size: 17),
            label: const Text('Generate 1930 Dossier'),
          ),
        ],
      ),
    );
  }
}
