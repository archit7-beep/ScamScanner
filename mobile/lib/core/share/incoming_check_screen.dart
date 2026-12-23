import 'dart:io' show File;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/models/models.dart';
import '../../data/repositories/repository_providers.dart';
import '../../features/dossier_1930/dossier_models.dart';
import '../../features/forum/thread_detail_screen.dart';
import '../../router/app_router.dart';
import '../auth/account_provider.dart';
import '../network/dio_client.dart';
import '../parsers/text_intelligence_extractor.dart';
import '../theme/daylight_stone_theme.dart';
import '../widgets/live_checklist_sheet.dart';
import 'shared_intake_coordinator.dart';

/// Destination route `/incoming-check` handling cold/warm Android Share & deep-link flows.
class IncomingCheckScreen extends ConsumerStatefulWidget {
  const IncomingCheckScreen({super.key});

  @override
  ConsumerState<IncomingCheckScreen> createState() =>
      _IncomingCheckScreenState();
}

class _IncomingCheckScreenState extends ConsumerState<IncomingCheckScreen> {
  // Post-debit editable review controllers when DEBIT_SMS arrives via Share Sheet.
  final _amountController = TextEditingController();
  final _utrController = TextEditingController();
  final _vpaController = TextEditingController();
  final _payeeController = TextEditingController();
  final _noteController = TextEditingController();

  int _seededEventVersion = -1;
  OccupationCategory? _selectedCategory;
  bool _submittingTag = false;
  String? _tagFeedback;

  @override
  void dispose() {
    _amountController.dispose();
    _utrController.dispose();
    _vpaController.dispose();
    _payeeController.dispose();
    _noteController.dispose();
    super.dispose();
  }

  void _setControllerText(TextEditingController c, String nextText) {
    c.value = TextEditingValue(
      text: nextText,
      selection: TextSelection.collapsed(offset: nextText.length),
    );
  }

  void _syncDebitControllers(ShareIntentState state) {
    if (state.stage != SharedIntakeStage.debitSmsReady) return;
    if (_seededEventVersion == state.eventVersion) return;
    _seededEventVersion = state.eventVersion;
    final debit = state.debitSms;
    if (debit == null) return;

    _setControllerText(
      _amountController,
      debit.amountInr != null
          ? (debit.amountInr! % 1 == 0
              ? debit.amountInr!.toInt().toString()
              : debit.amountInr!.toStringAsFixed(2))
          : '',
    );
    _setControllerText(_utrController, debit.utr12 ?? '');
    _setControllerText(_vpaController, debit.payeeVpa ?? '');
    _setControllerText(_payeeController, debit.payeeName ?? '');
    _tagFeedback = null;
    _selectedCategory = null;
  }

  void _goHome() {
    ref.read(sharedIntakeCoordinatorProvider.notifier).clearNotifications();
    context.go(AppRoutes.scan);
  }

  Future<void> _pickAnotherImage() async {
    final path = await ref.read(forumMediaGatewayProvider).pickImagePath();
    if (!mounted || path == null || path.trim().isEmpty) return;
    await ref
        .read(sharedIntakeCoordinatorProvider.notifier)
        .processReplacementImagePath(path.trim());
  }

  Future<void> _selectOccupationChip(
    ShareIntentState state,
    OccupationCategory category,
  ) async {
    setState(() {
      _selectedCategory = category;
      _submittingTag = true;
      _tagFeedback = null;
    });

    final amount =
        double.tryParse(_amountController.text.trim().replaceAll(',', '')) ?? 0;
    final tag = OccupationTag(
      txId: 'TAG_SHARE_${DateTime.now().millisecondsSinceEpoch}',
      utr: _utrController.text.trim(),
      payeeVpa: _vpaController.text.trim(),
      amountInr: amount,
      category: category,
      note: _noteController.text.trim(),
      timestamp: DateTime.now(),
    );

    try {
      await ref.read(fraudRepositoryProvider).submitOccupationTag(tag);
      await ref
          .read(accountControllerProvider.notifier)
          .recordOccupationTagAdded();
      if (!mounted) return;
      setState(() => _tagFeedback = 'Tagged as ${category.label}.');
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() => _tagFeedback = error.message);
    } finally {
      if (mounted) setState(() => _submittingTag = false);
    }
  }

  void _openDossier(ShareIntentState state) {
    final amount =
        double.tryParse(_amountController.text.trim().replaceAll(',', '')) ?? 0;
    final vpa = _vpaController.text.trim();
    final utr = _utrController.text.trim();
    final payee = _payeeController.text.trim();
    final categoryLabel = _selectedCategory?.label ?? '';
    final summary = [
      'Shared bank debit SMS processed via ScamScanner.',
      if (categoryLabel.isNotEmpty) 'Occupation / Fraud Tag: $categoryLabel.',
      if (_noteController.text.trim().isNotEmpty) _noteController.text.trim(),
    ].join(' ');

    final input = DossierInput(
      txId: 'TXN_SHARE_${DateTime.now().millisecondsSinceEpoch}',
      payeeVpa: vpa,
      payeeName: payee,
      amountInr: amount,
      utr12: utr,
      riskScore: _selectedCategory == OccupationCategory.suspicious ? 80 : 40,
      notes: summary,
      reasonCodes: const [
        ReasonCode(
          code: 'SHARED_DEBIT_SMS',
          label: 'Shared Debit SMS Intake',
          points: 0,
        ),
      ],
      timestamp: DateTime.now(),
    );
    context.pushReplacement(AppRoutes.dossier, extra: input);
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(sharedIntakeCoordinatorProvider);
    _syncDebitControllers(state);

    final referrer = state.lastPayload?.referrer;
    final callerSource = state.lastPayload?.callerSource ?? 'EXTERNAL_SHARE';
    final screenH = MediaQuery.sizeOf(context).height;

    final isAnalyzing = state.stage == SharedIntakeStage.analyzing;
    final isImage = state.lastPayload?.kind == IncomingIntentKind.sendImage;
    final statusLower = (state.lastStatusMessage ?? '').toLowerCase();
    final isScoring = statusLower.contains('checking ') ||
        statusLower.contains('verdict') ||
        statusLower.contains('scoring');

    final int activeStageIndex = isImage
        ? (isScoring ? 4 : 2)
        : (isScoring ? 3 : 2);

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _goHome();
      },
      child: Scaffold(
        backgroundColor: AppColors.canvas,
        body: SafeArea(
          bottom: false,
          child: Stack(
            children: [
              // Calm Daylight Stone backdrop showing shared image or text preview
              Positioned.fill(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Text(
                            'Incoming Share',
                            style: AppText.sans(
                              fontSize: 18,
                              fontWeight: FontWeight.w700,
                              color: AppColors.ink,
                            ),
                          ),
                          const Spacer(),
                          Material(
                            color: AppColors.card,
                            shape: const CircleBorder(
                              side: BorderSide(color: AppColors.hairline),
                            ),
                            child: InkWell(
                              key: const Key('incoming_tray_close_button'),
                              customBorder: const CircleBorder(),
                              onTap: _goHome,
                              child: const SizedBox(
                                width: 40,
                                height: 40,
                                child: Icon(
                                  Icons.close_rounded,
                                  size: 20,
                                  color: AppColors.ink,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      _SourceBanner(
                        callerSource: callerSource,
                        referrer: referrer,
                        skippedNotice: state.extraImagesSkippedNotice,
                      ),
                      const SizedBox(height: 12),
                      _SharedItemPreviewCard(
                        imagePath: state.lastPayload?.imagePath,
                        rawText:
                            state.lastPayload?.rawText ?? state.prefillText,
                      ),
                    ],
                  ),
                ),
              ),
              if (isAnalyzing)
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: KeyedSubtree(
                    key: const Key('incoming_scanner_tray'),
                    child: KeyedSubtree(
                      key: const Key('incoming_analyzing_card'),
                      child: LiveChecklistSheet(
                        title: 'Inspecting shared item…',
                        subtitle: state.lastStatusMessage,
                        sourceChip: callerSource,
                        animate: false,
                        steps: LiveChecklistSheet.buildAnalysisSteps(
                          activeStageIndex: activeStageIndex,
                          isImage: isImage,
                        ),
                        onCancel: _goHome,
                      ),
                    ),
                  ),
                )
              else if (state.stage != SharedIntakeStage.idle &&
                  state.stage != SharedIntakeStage.completed)
                Align(
                  alignment: Alignment.bottomCenter,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      maxHeight: screenH * 0.78,
                      minHeight: screenH * 0.36,
                    ),
                    child: Container(
                      key: const Key('incoming_scanner_tray'),
                      width: double.infinity,
                      decoration: BoxDecoration(
                        color: AppColors.card.withValues(alpha: 0.98),
                        borderRadius: const BorderRadius.vertical(
                          top: Radius.circular(24),
                        ),
                        border: const Border(
                          top: BorderSide(color: AppColors.hairline, width: 1),
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.08),
                            blurRadius: 24,
                            offset: const Offset(0, -6),
                          ),
                        ],
                      ),
                      child: SafeArea(
                        top: false,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const SizedBox(height: 10),
                            Container(
                              width: 36,
                              height: 4,
                              decoration: BoxDecoration(
                                color: AppColors.hairlineStrong,
                                borderRadius: BorderRadius.circular(999),
                              ),
                            ),
                            const SizedBox(height: 8),
                            Flexible(
                              child: ListView(
                                shrinkWrap: true,
                                padding: const EdgeInsets.fromLTRB(
                                  16,
                                  8,
                                  16,
                                  20,
                                ),
                                children: [
                                  switch (state.stage) {
                                    SharedIntakeStage.analyzing ||
                                    SharedIntakeStage.idle ||
                                    SharedIntakeStage.completed =>
                                      const SizedBox.shrink(),
                                    SharedIntakeStage.candidatePicker =>
                                      _buildCandidatePickerCard(state),
                                    SharedIntakeStage.debitSmsReady =>
                                      _buildDebitSmsResultCard(state),
                                    SharedIntakeStage.ignoredMessage =>
                                      _buildIgnoredCard(state),
                                    SharedIntakeStage.unreadableImage =>
                                      _buildUnreadableCard(state),
                                    SharedIntakeStage.noSignal =>
                                      _buildNoSignalCard(state),
                                    SharedIntakeStage.error =>
                                      _buildErrorCard(state),
                                  },
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCandidatePickerCard(ShareIntentState state) {
    return Container(
      key: const Key('incoming_candidate_picker_card'),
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
            state.lastStatusMessage ??
                'Multiple payment IDs or links found — pick one to check:',
            style: AppText.sans(fontSize: 15.5, fontWeight: FontWeight.w700),
          ),
          if (state.extractedViaOcr) ...[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: AppColors.accentSoft,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                'EXTRACTED VIA OCR',
                style: AppText.mono(
                  fontSize: 10,
                  fontWeight: FontWeight.w600,
                  color: AppColors.accent,
                ),
              ),
            ),
          ],
          if ((state.prefillText ?? '').isNotEmpty) ...[
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: AppColors.cardSubtle,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppColors.hairline),
              ),
              child: Text(
                state.prefillText!,
                maxLines: 4,
                overflow: TextOverflow.ellipsis,
                style: AppText.mono(
                  fontSize: 11.5,
                  color: AppColors.inkSecondary,
                ),
              ),
            ),
          ],
          const SizedBox(height: 12),
          ...List.generate(state.mergedCandidates.length, (index) {
            final candidate = state.mergedCandidates[index];
            return Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Material(
                color: AppColors.cardSubtle,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                  side: const BorderSide(color: AppColors.hairline),
                ),
                clipBehavior: Clip.antiAlias,
                child: ListTile(
                  key: Key('incoming_candidate_$index'),
                  leading: Icon(
                    candidate.kind == ExtractedCandidateKind.url
                        ? Icons.link
                        : candidate.kind == ExtractedCandidateKind.phone
                            ? Icons.phone_outlined
                            : Icons.account_balance_wallet_outlined,
                    size: 18,
                    color: AppColors.inkSecondary,
                  ),
                  title: Text(
                    candidate.displayLabel,
                    style: AppText.mono(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  subtitle: Text(
                    '${candidate.kind.label}'
                    '${candidate.amountInr != null ? ' · INR ${candidate.amountInr!.toStringAsFixed(0)}' : ''}',
                    style: AppText.sans(
                      fontSize: 12,
                      color: AppColors.inkSecondary,
                    ),
                  ),
                  trailing: const Icon(
                    Icons.chevron_right_rounded,
                    color: AppColors.inkMuted,
                  ),
                  onTap: () => ref
                      .read(sharedIntakeCoordinatorProvider.notifier)
                      .analyzeCandidate(candidate),
                ),
              ),
            );
          }),
          const SizedBox(height: 4),
          OutlinedButton(
            key: const Key('incoming_home_button'),
            onPressed: _goHome,
            child: const Text('Cancel & Return Home'),
          ),
        ],
      ),
    );
  }

  Widget _buildDebitSmsResultCard(ShareIntentState state) {
    final debit = state.debitSms;
    final vpaMissing =
        (debit?.vpaMissing ?? true) && _vpaController.text.trim().isEmpty;

    return Container(
      key: const Key('incoming_debit_sms_card'),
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
              const Icon(
                Icons.receipt_long_outlined,
                size: 19,
                color: AppColors.cautionText,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Post-Debit Alert Pre-Filled',
                  style: AppText.sans(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w700,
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
                    (vpaMissing && _payeeController.text.trim().isNotEmpty)
                        ? 'VPA not in SMS — name extracted'
                        : 'VPA MISSING',
                    style: AppText.mono(
                      fontSize: 10,
                      fontWeight: FontWeight.w600,
                      color: AppColors.cautionText,
                    ),
                  ),
                ),
            ],
          ),
          if (debit != null &&
              (debit.bankName != null ||
                  debit.maskedAccount != null ||
                  debit.dateRaw != null ||
                  debit.balanceInr != null)) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                if (debit.bankName != null)
                  Chip(
                    visualDensity: VisualDensity.compact,
                    label: Text(
                      'Bank: ${debit.bankName}',
                      style: AppText.mono(fontSize: 10.5),
                    ),
                  ),
                if (debit.maskedAccount != null)
                  Chip(
                    visualDensity: VisualDensity.compact,
                    label: Text(
                      'Acct: ${debit.maskedAccount}',
                      style: AppText.mono(fontSize: 10.5),
                    ),
                  ),
                if (debit.dateRaw != null)
                  Chip(
                    visualDensity: VisualDensity.compact,
                    label: Text(
                      'Date: ${debit.dateRaw}',
                      style: AppText.mono(fontSize: 10.5),
                    ),
                  ),
                if (debit.balanceInr != null)
                  Chip(
                    visualDensity: VisualDensity.compact,
                    label: Text(
                      'Bal: INR ${debit.balanceInr!.toStringAsFixed(2)}',
                      style: AppText.mono(fontSize: 10.5),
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
                  key: const Key('incoming_debit_amount_field'),
                  controller: _amountController,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  style: AppText.mono(fontSize: 13),
                  decoration: const InputDecoration(labelText: 'Amount (INR)'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: TextField(
                  key: const Key('incoming_debit_utr_field'),
                  controller: _utrController,
                  style: AppText.mono(fontSize: 13),
                  decoration: const InputDecoration(labelText: '12-digit UTR'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          TextField(
            key: const Key('incoming_debit_vpa_field'),
            controller: _vpaController,
            style: AppText.mono(fontSize: 13),
            decoration: const InputDecoration(
              labelText: 'Optional Counterparty VPA',
              hintText: 'Add VPA if SMS masked it',
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            key: const Key('incoming_debit_payee_field'),
            controller: _payeeController,
            decoration: const InputDecoration(labelText: 'Optional Payee Name'),
          ),
          const SizedBox(height: 12),
          Text(
            '1-TAP OCCUPATION / RECOVERY TAG',
            style: AppText.indexLabel(),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: OccupationCategory.values.map((cat) {
              return ChoiceChip(
                key: Key('incoming_occupation_${cat.wireValue}'),
                label: Text(cat.label),
                selected: _selectedCategory == cat,
                onSelected: _submittingTag
                    ? null
                    : (_) => _selectOccupationChip(state, cat),
              );
            }).toList(),
          ),
          if (_tagFeedback != null) ...[
            const SizedBox(height: 8),
            Text(
              _tagFeedback!,
              style: AppText.sans(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: AppColors.safeText,
              ),
            ),
          ],
          const SizedBox(height: 10),
          TextField(
            controller: _noteController,
            decoration: const InputDecoration(
              labelText: 'Optional 1-line note',
            ),
          ),
          const SizedBox(height: 14),
          FilledButton.icon(
            key: const Key('incoming_generate_dossier_button'),
            onPressed: () => _openDossier(state),
            icon: const Icon(Icons.picture_as_pdf_outlined, size: 18),
            label: const Text('Generate 1930 Dossier'),
          ),
          const SizedBox(height: 8),
          OutlinedButton(
            key: const Key('incoming_home_button'),
            onPressed: _goHome,
            child: const Text('Back to Home'),
          ),
        ],
      ),
    );
  }

  Widget _buildIgnoredCard(ShareIntentState state) {
    final fallbackCandidate = state.mergedCandidates.isNotEmpty
        ? state.mergedCandidates.first
        : state.textResult?.primaryCandidate;

    return Container(
      key: const Key('incoming_ignored_card'),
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
              const Icon(
                Icons.info_outline_rounded,
                size: 20,
                color: AppColors.cautionText,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Credit / Reminder / OTP Ignored',
                  style: AppText.sans(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            state.lastStatusMessage ??
                'This message appears to be an OTP, incoming credit, or upcoming pre-debit/mandate reminder rather than a pay demand.',
            style: AppText.sans(
              fontSize: 13.5,
              color: AppColors.inkSecondary,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 14),
          if (fallbackCandidate != null) ...[
            FilledButton.icon(
              key: const Key('incoming_check_ignored_id_button'),
              onPressed: () => ref
                  .read(sharedIntakeCoordinatorProvider.notifier)
                  .analyzeCandidate(fallbackCandidate),
              icon: const Icon(Icons.shield_outlined, size: 18),
              label: Text('Check ${fallbackCandidate.displayLabel} anyway'),
            ),
            const SizedBox(height: 8),
          ],
          OutlinedButton(
            key: const Key('incoming_home_button'),
            onPressed: _goHome,
            child: const Text('Back to Home'),
          ),
        ],
      ),
    );
  }

  Widget _buildUnreadableCard(ShareIntentState state) {
    return Container(
      key: const Key('incoming_unreadable_card'),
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
              const Icon(
                Icons.image_not_supported_outlined,
                size: 20,
                color: AppColors.cautionText,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Could Not Read Payment QR or Text',
                  style: AppText.sans(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            state.lastError ??
                'Try cropping closer around the QR code, picking another screenshot, or pasting the payment link.',
            style: AppText.sans(
              fontSize: 13.5,
              color: AppColors.inkSecondary,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton.icon(
                key: const Key('incoming_retry_crop_button'),
                onPressed: () => ref
                    .read(sharedIntakeCoordinatorProvider.notifier)
                    .retryLastAction(),
                icon: const Icon(Icons.refresh, size: 17),
                label: const Text('Retry / Crop'),
              ),
              OutlinedButton.icon(
                key: const Key('incoming_pick_another_button'),
                onPressed: _pickAnotherImage,
                icon: const Icon(Icons.photo_library_outlined, size: 17),
                label: const Text('Pick Another'),
              ),
              OutlinedButton.icon(
                key: const Key('incoming_paste_text_button'),
                onPressed: _goHome,
                icon: const Icon(Icons.content_paste, size: 17),
                label: const Text('Paste Text'),
              ),
              TextButton(
                key: const Key('incoming_home_button'),
                onPressed: _goHome,
                child: const Text('Home'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildNoSignalCard(ShareIntentState state) {
    return Container(
      key: const Key('incoming_no_signal_card'),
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
            'No UPI ID or Payment Link Detected',
            style: AppText.sans(fontSize: 15.5, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 8),
          Text(
            state.lastError ??
                'Shared text did not contain a readable upi:// URI, VPA, phone number, or bank debit UTR.',
            style: AppText.sans(
              fontSize: 13.5,
              color: AppColors.inkSecondary,
            ),
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton(
                key: const Key('incoming_home_button'),
                onPressed: _goHome,
                child: const Text('Back to Home'),
              ),
              OutlinedButton(
                onPressed: () {
                  ref
                      .read(sharedIntakeCoordinatorProvider.notifier)
                      .clearNotifications();
                  context.go(AppRoutes.recovery);
                },
                child: const Text('Open Recovery Hub'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildErrorCard(ShareIntentState state) {
    final apiError = state.apiError;
    return Container(
      key: const Key('incoming_error_card'),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.dangerBg,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.dangerText.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(
                Icons.cloud_off_outlined,
                size: 20,
                color: AppColors.dangerText,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  apiError?.type == ApiErrorType.unauthorized
                      ? 'API Authentication Failed (${apiError?.statusCode ?? 401})'
                      : 'Risk Check Interrupted',
                  style: AppText.sans(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w700,
                    color: AppColors.dangerText,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            state.lastError ?? 'Could not complete live API risk check.',
            style: AppText.sans(
              fontSize: 13.5,
              color: AppColors.ink,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton.icon(
                key: const Key('incoming_retry_api_button'),
                onPressed: () => ref
                    .read(sharedIntakeCoordinatorProvider.notifier)
                    .retryLastAction(),
                icon: const Icon(Icons.refresh, size: 17),
                label: const Text('Retry'),
              ),
              TextButton(
                key: const Key('incoming_home_button'),
                onPressed: _goHome,
                child: const Text('Home'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _SharedItemPreviewCard extends StatelessWidget {
  const _SharedItemPreviewCard({
    this.imagePath,
    this.rawText,
  });

  final String? imagePath;
  final String? rawText;

  @override
  Widget build(BuildContext context) {
    final cleanPath = imagePath?.trim() ?? '';
    final cleanText = rawText?.trim() ?? '';

    if (cleanPath.isNotEmpty) {
      return Container(
        key: const Key('incoming_preview_image'),
        height: 220,
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: AppColors.card,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: AppColors.hairline),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: Image.file(
            File(cleanPath),
            fit: BoxFit.contain,
            errorBuilder: (context, _, _) => Container(
              color: AppColors.cardSubtle,
              alignment: Alignment.center,
              padding: const EdgeInsets.all(16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.image_outlined,
                    size: 32,
                    color: AppColors.inkMuted,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    cleanPath.split(RegExp(r'[/\\]')).last,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.mono(
                      fontSize: 12,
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

    if (cleanText.isNotEmpty) {
      return Container(
        key: const Key('incoming_preview_text'),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: AppColors.card,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.hairline),
        ),
        child: Text(
          cleanText,
          maxLines: 6,
          overflow: TextOverflow.ellipsis,
          style: AppText.mono(
            fontSize: 12.5,
            color: AppColors.inkSecondary,
            height: 1.45,
          ),
        ),
      );
    }

    return const SizedBox.shrink();
  }
}

class _SourceBanner extends StatelessWidget {
  const _SourceBanner({
    required this.callerSource,
    this.referrer,
    this.skippedNotice,
  });

  final String callerSource;
  final String? referrer;
  final String? skippedNotice;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.hairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 6,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              const Icon(
                Icons.share_outlined,
                size: 15,
                color: AppColors.inkSecondary,
              ),
              Text(
                'Source: $callerSource',
                style: AppText.mono(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
              if (referrer != null && referrer!.isNotEmpty)
                Text(
                  '· $referrer',
                  style: AppText.mono(
                    fontSize: 11.5,
                    color: AppColors.inkSecondary,
                  ),
                ),
            ],
          ),
          if (skippedNotice != null) ...[
            const SizedBox(height: 5),
            Text(
              skippedNotice!,
              style: AppText.sans(
                fontSize: 12,
                color: AppColors.cautionText,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
