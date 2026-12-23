import '../../data/models/models.dart';

/// Unified prefill payload passed to `/dossier` from Verdict or Post-Debit.
class DossierInput {
  const DossierInput({
    this.txId = '',
    this.payeeVpa = '',
    this.payeeName = '',
    this.amountInr = 0,
    this.utr12 = '',
    this.riskScore,
    this.riskTier,
    this.reasonCodes = const [],
    this.notes = '',
    required this.timestamp,
  });

  factory DossierInput.fromVerdict({
    required AnalyzeRequest request,
    required RiskVerdict verdict,
  }) {
    return DossierInput(
      txId: verdict.txId.isNotEmpty ? verdict.txId : request.txId,
      payeeVpa:
          request.payeeVpa.isNotEmpty ? request.payeeVpa : verdict.payeeVpa,
      payeeName: request.untrustedPn.isNotEmpty
          ? request.untrustedPn
          : verdict.verifiedLegalName,
      amountInr: request.amountInr > 0 ? request.amountInr : verdict.amountInr,
      riskScore: verdict.riskScore,
      riskTier: verdict.riskTier,
      reasonCodes: verdict.reasonCodes,
      notes: 'Flagged during pre-payment check (${verdict.recommendedAction.wireValue}).',
      timestamp: request.timestamp,
    );
  }

  final String txId;
  final String payeeVpa;
  final String payeeName;
  final double amountInr;
  final String utr12;
  final int? riskScore;
  final RiskTier? riskTier;
  final List<ReasonCode> reasonCodes;
  final String notes;
  final DateTime timestamp;
}
