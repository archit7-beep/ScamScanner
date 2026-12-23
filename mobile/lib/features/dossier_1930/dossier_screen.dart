import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/recovery/recovery_providers.dart';
import '../../core/theme/daylight_stone_theme.dart';
import '../../data/models/models.dart';
import 'dossier_models.dart';
import 'dossier_pdf_generator.dart';

/// Testable share abstraction over `share_plus` v13 [SharePlus].
abstract class DossierShareGateway {
  Future<ShareResult> sharePdf({
    required Uint8List bytes,
    required String fileName,
    required String subject,
    required String text,
  });
}

class SharePlusDossierGateway implements DossierShareGateway {
  const SharePlusDossierGateway();

  @override
  Future<ShareResult> sharePdf({
    required Uint8List bytes,
    required String fileName,
    required String subject,
    required String text,
  }) {
    return SharePlus.instance.share(
      ShareParams(
        files: [
          XFile.fromData(
            bytes,
            mimeType: 'application/pdf',
            name: fileName,
          ),
        ],
        fileNameOverrides: [fileName],
        subject: subject,
        text: text,
      ),
    );
  }
}

final dossierShareGatewayProvider = Provider<DossierShareGateway>((ref) {
  return const SharePlusDossierGateway();
});

class Dossier1930Screen extends ConsumerStatefulWidget {
  const Dossier1930Screen({
    super.key,
    this.initialInput,
  });

  final DossierInput? initialInput;

  @override
  ConsumerState<Dossier1930Screen> createState() => _Dossier1930ScreenState();
}

class _Dossier1930ScreenState extends ConsumerState<Dossier1930Screen> {
  final _vpaController = TextEditingController();
  final _payeeNameController = TextEditingController();
  final _amountController = TextEditingController();
  final _utrController = TextEditingController();
  final _notesController = TextEditingController();

  late final DateTime _incidentTimestamp;
  late final String _txId;
  late final int? _riskScore;
  late final RiskTier? _riskTier;
  late final List<ReasonCode> _reasonCodes;

  bool _isGenerating = false;
  int? _lastPdfBytes;
  String? _statusMessage;
  bool _statusIsError = false;

  @override
  void initState() {
    super.initState();
    final input = widget.initialInput;
    _vpaController.text = input?.payeeVpa ?? '';
    _payeeNameController.text = input?.payeeName ?? '';
    _amountController.text = (input != null && input.amountInr > 0)
        ? (input.amountInr % 1 == 0
            ? input.amountInr.toInt().toString()
            : input.amountInr.toStringAsFixed(2))
        : '';
    _utrController.text = input?.utr12 ?? '';
    _notesController.text = input?.notes ?? '';
    _incidentTimestamp = input?.timestamp ?? DateTime.now();
    _txId = input?.txId ?? 'DOSSIER_MANUAL';
    _riskScore = input?.riskScore;
    _riskTier = input?.riskTier;
    _reasonCodes = input?.reasonCodes ?? const [];
  }

  @override
  void dispose() {
    _vpaController.dispose();
    _payeeNameController.dispose();
    _amountController.dispose();
    _utrController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  DossierInput _buildCurrentInput() {
    final amount =
        double.tryParse(_amountController.text.trim().replaceAll(',', '')) ?? 0;
    return DossierInput(
      txId: _txId,
      payeeVpa: _vpaController.text.trim(),
      payeeName: _payeeNameController.text.trim(),
      amountInr: amount,
      utr12: _utrController.text.trim(),
      riskScore: _riskScore,
      riskTier: _riskTier,
      reasonCodes: _reasonCodes,
      notes: _notesController.text.trim(),
      timestamp: _incidentTimestamp,
    );
  }

  Future<void> _onGenerateAndSharePdf() async {
    setState(() {
      _isGenerating = true;
      _statusMessage = null;
      _statusIsError = false;
    });

    try {
      final input = _buildCurrentInput();
      final bytes = await DossierPdfGenerator.buildPdf(input);
      final utrSuffix = input.utr12.isNotEmpty
          ? input.utr12
          : input.txId.replaceAll(' ', '_');
      final fileName = 'upi_1930_dossier_$utrSuffix.pdf';

      final result = await ref.read(dossierShareGatewayProvider).sharePdf(
            bytes: bytes,
            fileName: fileName,
            subject: '1930 UPI Incident Dossier ($utrSuffix)',
            text: DossierPdfGenerator.disclaimerText,
          );

      try {
        await ref.read(scanHistoryProvider.notifier).recordEntry(
              kind: 'PDF',
              title: input.payeeName.isNotEmpty
                  ? '1930 Dossier · ${input.payeeName}'
                  : '1930 Incident Dossier',
              subtitle: input.utr12.isNotEmpty
                  ? 'UTR ${input.utr12}'
                  : (input.payeeVpa.isNotEmpty ? input.payeeVpa : fileName),
              riskScore: input.riskScore ?? 75,
            );
      } catch (_) {
        // Non-critical history logging must never interrupt PDF share flow.
      }

      if (!mounted) return;
      setState(() {
        _lastPdfBytes = bytes.length;
        _statusMessage = result.status == ShareResultStatus.dismissed
            ? 'PDF generated (${bytes.length} bytes). Share sheet closed.'
            : 'PDF generated (${bytes.length} bytes) and ready to submit.';
        _statusIsError = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _statusMessage = 'PDF export failed: $error';
        _statusIsError = true;
      });
    } finally {
      if (mounted) {
        setState(() => _isGenerating = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.canvas,
      appBar: AppBar(
        title: Text(
          '1930 Incident Dossier',
          style: AppText.sans(fontSize: 18, fontWeight: FontWeight.w700),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
        children: [
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: AppColors.cautionBg,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: AppColors.cautionText.withValues(alpha: 0.25),
              ),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(
                  Icons.info_outline_rounded,
                  color: AppColors.cautionText,
                  size: 18,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    DossierPdfGenerator.disclaimerText,
                    style: AppText.sans(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: AppColors.ink,
                      height: 1.4,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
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
                Text(
                  'Incident Details',
                  style: AppText.sans(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: AppColors.ink,
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  key: const Key('dossier_vpa_field'),
                  controller: _vpaController,
                  style: AppText.mono(fontSize: 13),
                  decoration: const InputDecoration(
                    labelText: 'Suspect Payee VPA',
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  key: const Key('dossier_payee_name_field'),
                  controller: _payeeNameController,
                  decoration: const InputDecoration(
                    labelText: 'Payee Name',
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        key: const Key('dossier_amount_field'),
                        controller: _amountController,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        style: AppText.mono(fontSize: 13),
                        decoration: const InputDecoration(
                          labelText: 'Amount (INR)',
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        key: const Key('dossier_utr_field'),
                        controller: _utrController,
                        maxLength: 12,
                        keyboardType: TextInputType.number,
                        style: AppText.mono(fontSize: 13),
                        decoration: const InputDecoration(
                          labelText: '12-digit UTR',
                          counterText: '',
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                TextField(
                  key: const Key('dossier_notes_field'),
                  controller: _notesController,
                  maxLines: 3,
                  minLines: 2,
                  decoration: const InputDecoration(
                    labelText: 'Incident Notes / Context',
                  ),
                ),
              ],
            ),
          ),
          if (_reasonCodes.isNotEmpty) ...[
            const SizedBox(height: 14),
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
                  Text(
                    'Risk Evidence (${_riskScore ?? 0}/100 ${_riskTier?.wireValue ?? ''})',
                    style: AppText.sans(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w700,
                      color: AppColors.ink,
                    ),
                  ),
                  const SizedBox(height: 8),
                  ..._reasonCodes.map(
                    (r) => Padding(
                      padding: const EdgeInsets.only(bottom: 5),
                      child: Text(
                        '• [${r.code}] ${r.label} (+${r.points} pts)',
                        style: AppText.mono(
                          fontSize: 11.5,
                          color: AppColors.inkSecondary,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 14),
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
                Text(
                  'Immediate Recovery Checklist',
                  style: AppText.sans(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                    color: AppColors.ink,
                  ),
                ),
                const SizedBox(height: 8),
                ...DossierPdfGenerator.recoveryChecklist.map(
                  (item) => Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Text(
                      item,
                      style: AppText.sans(
                        fontSize: 13,
                        color: AppColors.inkSecondary,
                        height: 1.4,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (_statusMessage != null) ...[
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(13),
              decoration: BoxDecoration(
                color: _statusIsError ? AppColors.dangerBg : AppColors.safeBg,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: (_statusIsError
                          ? AppColors.dangerText
                          : AppColors.safeText)
                      .withValues(alpha: 0.35),
                ),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      _statusMessage!,
                      style: AppText.sans(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: _statusIsError
                            ? AppColors.dangerText
                            : AppColors.safeText,
                      ),
                    ),
                  ),
                  if (_lastPdfBytes != null)
                    Text(
                      '$_lastPdfBytes B',
                      style: AppText.mono(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: AppColors.safeText,
                      ),
                    ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 16),
          ElevatedButton.icon(
            key: const Key('dossier_share_pdf_button'),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.accent,
              foregroundColor: AppColors.card,
              minimumSize: const Size.fromHeight(50),
            ),
            onPressed: _isGenerating ? null : _onGenerateAndSharePdf,
            icon: _isGenerating
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: AppColors.card,
                    ),
                  )
                : const Icon(Icons.ios_share_rounded, size: 18),
            label: Text(
              _isGenerating
                  ? 'Building PDF…'
                  : 'Generate & Share 1930 PDF',
            ),
          ),
        ],
      ),
    );
  }
}
