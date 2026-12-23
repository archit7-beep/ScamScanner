import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/recovery/recovery_models.dart';
import '../../core/recovery/recovery_providers.dart';
import '../../core/theme/daylight_stone_theme.dart';
import '../../data/models/forum_report.dart';
import '../../data/models/reason_code.dart';
import '../../router/app_router.dart';
import '../dossier_1930/dossier_models.dart';
import '../forum/evidence_lightbox.dart';

/// Saved incident cases list rendered inside `/recovery` (`Saved Cases` tab)
/// in Daylight Stone bordered `#FFFFFF` `16px` cards.
class RecoveryCaseTrackerView extends ConsumerWidget {
  const RecoveryCaseTrackerView({
    super.key,
    required this.cases,
    this.emptyTitle = 'No saved recovery cases yet',
    this.emptySubtitle =
        'Paste or share a bank debit SMS, inspect it in Current Alert, and tap Save Case to track 1930 and bank escalation progress.',
  });

  final List<RecoveryCase> cases;
  final String emptyTitle;
  final String emptySubtitle;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (cases.isEmpty) {
      return Center(
        key: const Key('recovery_cases_empty'),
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
                  Icons.folder_open_rounded,
                  size: 26,
                  color: AppColors.inkMuted,
                ),
              ),
              const SizedBox(height: 14),
              Text(
                emptyTitle,
                textAlign: TextAlign.center,
                style: AppText.sans(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                  color: AppColors.ink,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                emptySubtitle,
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
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
      itemCount: cases.length,
      separatorBuilder: (_, _) => const SizedBox(height: 12),
      itemBuilder: (context, index) {
        return _RecoveryCaseCard(recoveryCase: cases[index]);
      },
    );
  }
}

class _RecoveryCaseCard extends ConsumerStatefulWidget {
  const _RecoveryCaseCard({required this.recoveryCase});

  final RecoveryCase recoveryCase;

  @override
  ConsumerState<_RecoveryCaseCard> createState() => _RecoveryCaseCardState();
}

class _RecoveryCaseCardState extends ConsumerState<_RecoveryCaseCard> {
  late final TextEditingController _ackController;
  late final TextEditingController _bankSrController;
  bool _expanded = false;

  @override
  void initState() {
    super.initState();
    _ackController = TextEditingController(
      text: widget.recoveryCase.ack1930Number,
    );
    _bankSrController = TextEditingController(
      text: widget.recoveryCase.bankSrNumber,
    );
  }

  @override
  void didUpdateWidget(covariant _RecoveryCaseCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.recoveryCase.id != widget.recoveryCase.id ||
        (oldWidget.recoveryCase.ack1930Number !=
                widget.recoveryCase.ack1930Number &&
            _ackController.text != widget.recoveryCase.ack1930Number)) {
      _ackController.text = widget.recoveryCase.ack1930Number;
    }
    if (oldWidget.recoveryCase.id != widget.recoveryCase.id ||
        (oldWidget.recoveryCase.bankSrNumber !=
                widget.recoveryCase.bankSrNumber &&
            _bankSrController.text != widget.recoveryCase.bankSrNumber)) {
      _bankSrController.text = widget.recoveryCase.bankSrNumber;
    }
  }

  @override
  void dispose() {
    _ackController.dispose();
    _bankSrController.dispose();
    super.dispose();
  }

  String _formatDate(DateTime dt) {
    final dd = dt.day.toString().padLeft(2, '0');
    final mm = dt.month.toString().padLeft(2, '0');
    final hh = dt.hour.toString().padLeft(2, '0');
    final min = dt.minute.toString().padLeft(2, '0');
    return '$dd/$mm/${dt.year} $hh:$min';
  }

  Future<void> _saveNumbers() async {
    await ref.read(recoveryCasesProvider.notifier).updateAckNumbers(
          widget.recoveryCase.id,
          ack1930Number: _ackController.text.trim(),
          bankSrNumber: _bankSrController.text.trim(),
        );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Saved 1930 Ack & Bank SR numbers.')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.recoveryCase;
    final notifier = ref.read(recoveryCasesProvider.notifier);
    final amountText = item.amountInr != null
        ? '₹${item.amountInr! % 1 == 0 ? item.amountInr!.toInt() : item.amountInr!.toStringAsFixed(2)}'
        : 'Amount N/A';
    final payeeTitle = item.payeeName.isNotEmpty
        ? item.payeeName
        : (item.payeeVpa.isNotEmpty ? item.payeeVpa : 'Unauthorized Debit');
    final subtitleParts = [
      amountText,
      if (item.bankName != null && item.bankName!.isNotEmpty) item.bankName!,
      if (item.maskedAccount != null && item.maskedAccount!.isNotEmpty)
        item.maskedAccount!,
      if (item.utr12.isNotEmpty) 'UTR ${item.utr12}',
    ].join(' · ');

    return Material(
      key: Key('recovery_case_card_${item.id}'),
      color: AppColors.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: AppColors.hairline),
      ),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: () => setState(() => _expanded = !_expanded),
              child: Row(
                children: [
                  Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      color: AppColors.dangerBg,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Center(
                      child: Text(
                        'SMS',
                        style: AppText.mono(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: AppColors.dangerText,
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
                          payeeTitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppText.sans(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: AppColors.ink,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          subtitleParts,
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
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.cardSubtle,
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(color: AppColors.hairline),
                    ),
                    child: Text(
                      '${item.completedChecklistCount}/4',
                      style: AppText.mono(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: AppColors.ink,
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  Icon(
                    _expanded
                        ? Icons.keyboard_arrow_up_rounded
                        : Icons.chevron_right_rounded,
                    size: 20,
                    color: AppColors.inkMuted,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Saved ${_formatDate(item.createdAt)}${item.payeeVpa.isNotEmpty ? ' · ${item.payeeVpa}' : ''}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppText.sans(
                fontSize: 12,
                color: AppColors.inkMuted,
              ),
            ),
            if (item.screenshotPath != null &&
                item.screenshotPath!.isNotEmpty) ...[
              const SizedBox(height: 8),
              GestureDetector(
                onTap: () => showEvidenceLightbox(
                  context,
                  attachments: [
                    ForumAttachment.fromPathOrUrl(
                      id: '${item.id}_shot',
                      pathOrUrl: item.screenshotPath!,
                      caption: 'Attached debit/receipt screenshot',
                    ),
                  ],
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.image_outlined,
                      size: 15,
                      color: AppColors.accent,
                    ),
                    const SizedBox(width: 5),
                    Text(
                      'View attached screenshot',
                      style: AppText.sans(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: AppColors.accent,
                      ),
                    ),
                  ],
                ),
              ),
            ],
            const Divider(height: 20),
            CheckboxListTile(
              key: Key('case_${item.id}_dialed_1930'),
              dense: true,
              contentPadding: EdgeInsets.zero,
              activeColor: AppColors.ink,
              title: Text(
                'Dialed 1930 Cybercrime Helpline',
                style: AppText.sans(fontSize: 13, color: AppColors.ink),
              ),
              value: item.dialed1930,
              onChanged: (v) => notifier.toggleChecklist(
                item.id,
                dialed1930: v ?? false,
              ),
            ),
            CheckboxListTile(
              key: Key('case_${item.id}_filed_portal'),
              dense: true,
              contentPadding: EdgeInsets.zero,
              activeColor: AppColors.ink,
              title: Text(
                'Filed complaint on cybercrime.gov.in',
                style: AppText.sans(fontSize: 13, color: AppColors.ink),
              ),
              value: item.filedCybercrimePortal,
              onChanged: (v) => notifier.toggleChecklist(
                item.id,
                filedCybercrimePortal: v ?? false,
              ),
            ),
            CheckboxListTile(
              key: Key('case_${item.id}_contacted_bank'),
              dense: true,
              contentPadding: EdgeInsets.zero,
              activeColor: AppColors.ink,
              title: Text(
                'Contacted Bank Nodal / Dispute Desk',
                style: AppText.sans(fontSize: 13, color: AppColors.ink),
              ),
              value: item.contactedBank,
              onChanged: (v) => notifier.toggleChecklist(
                item.id,
                contactedBank: v ?? false,
              ),
            ),
            CheckboxListTile(
              key: Key('case_${item.id}_posted_forum'),
              dense: true,
              contentPadding: EdgeInsets.zero,
              activeColor: AppColors.ink,
              title: Text(
                'Posted Community Warning on Forum',
                style: AppText.sans(fontSize: 13, color: AppColors.ink),
              ),
              value: item.postedForumWarning,
              onChanged: (v) => notifier.toggleChecklist(
                item.id,
                postedForumWarning: v ?? false,
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    key: Key('case_${item.id}_ack_input'),
                    controller: _ackController,
                    style: AppText.mono(fontSize: 12.5),
                    decoration: const InputDecoration(
                      labelText: '1930 Ack No.',
                      isDense: true,
                    ),
                    onChanged: (value) => notifier.updateAckNumbers(
                      item.id,
                      ack1930Number: value,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    key: Key('case_${item.id}_sr_input'),
                    controller: _bankSrController,
                    style: AppText.mono(fontSize: 12.5),
                    decoration: const InputDecoration(
                      labelText: 'Bank SR No.',
                      isDense: true,
                    ),
                    onChanged: (value) => notifier.updateAckNumbers(
                      item.id,
                      bankSrNumber: value,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                OutlinedButton.icon(
                  key: Key('case_${item.id}_save_ack_button'),
                  onPressed: _saveNumbers,
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                  ),
                  icon: const Icon(Icons.save_outlined, size: 15),
                  label: const Text('Save Ref Numbers'),
                ),
                OutlinedButton.icon(
                  onPressed: () {
                    context.push(
                      AppRoutes.dossier,
                      extra: DossierInput(
                        txId: item.id,
                        payeeVpa: item.payeeVpa,
                        payeeName: item.payeeName,
                        amountInr: item.amountInr ?? 0,
                        utr12: item.utr12,
                        notes: [
                          item.notes,
                          if (item.ack1930Number.isNotEmpty)
                            '1930 Ack: ${item.ack1930Number}',
                          if (item.bankSrNumber.isNotEmpty)
                            'Bank SR: ${item.bankSrNumber}',
                        ].where((s) => s.isNotEmpty).join(' | '),
                        reasonCodes: [
                          ReasonCode(
                            code: 'RECOVERY_${item.authenticityStatus}',
                            label: 'SMS Check: ${item.authenticityStatus}',
                            points: 60,
                          ),
                        ],
                        timestamp: item.createdAt,
                      ),
                    );
                  },
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                  ),
                  icon: const Icon(Icons.picture_as_pdf_outlined, size: 15),
                  label: const Text('1930 PDF'),
                ),
                TextButton.icon(
                  onPressed: () {
                    Clipboard.setData(
                      ClipboardData(
                        text:
                            'UTR: ${item.utr12} | Ack: ${item.ack1930Number}',
                      ),
                    );
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Copied case summary.')),
                    );
                  },
                  icon: const Icon(Icons.copy_rounded, size: 14),
                  label: const Text('Copy'),
                ),
                TextButton(
                  onPressed: () => notifier.deleteCase(item.id),
                  style: TextButton.styleFrom(
                    foregroundColor: AppColors.dangerText,
                  ),
                  child: const Text('Delete'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
