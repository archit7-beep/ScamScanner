import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models/models.dart';

/// Auto-fill handoff passed when redirecting from Confirm Fraud / Verdict to Forum Composer.
@immutable
class ForumReportPrefill {
  const ForumReportPrefill({
    required this.vpaOrPayee,
    required this.payeeName,
    required this.amountInr,
    required this.utr12,
    required this.scamCategory,
    required this.description,
    this.evidenceImagePaths = const [],
    this.openComposerOnOpen = true,
  });

  final String vpaOrPayee;
  final String payeeName;
  final double amountInr;
  final String utr12;
  final String scamCategory;
  final String description;
  final List<String> evidenceImagePaths;
  final bool openComposerOnOpen;

  /// Maps Verdict signals & reasons cleanly to a Forum report category and summary.
  factory ForumReportPrefill.fromVerdict({
    required AnalyzeRequest request,
    required RiskVerdict verdict,
    String utr12 = '',
    List<String> evidenceImagePaths = const [],
    bool openComposerOnOpen = true,
  }) {
    final primaryVpa = request.payeeVpa.trim().isNotEmpty
        ? request.payeeVpa.trim()
        : verdict.payeeVpa.trim();
    final payeeName = request.untrustedPn.trim().isNotEmpty
        ? request.untrustedPn.trim()
        : verdict.verifiedLegalName.trim();
    final amount =
        request.amountInr > 0 ? request.amountInr : verdict.amountInr;

    final category = _guessScamCategory(request: request, verdict: verdict);
    final topReasons = verdict.reasonCodes
        .take(2)
        .map((r) => r.label.trim())
        .where((s) => s.isNotEmpty)
        .join('; ');

    final summary = [
      'Flagged by ScamScanner (Risk Score ${verdict.riskScore}/100 · ${verdict.riskTier.wireValue}).',
      if (topReasons.isNotEmpty) 'Top signals: $topReasons.',
      if (primaryVpa.isNotEmpty) 'Target VPA: $primaryVpa.',
    ].join(' ');

    return ForumReportPrefill(
      vpaOrPayee: primaryVpa.isNotEmpty ? primaryVpa : payeeName,
      payeeName: payeeName,
      amountInr: amount,
      utr12: utr12,
      scamCategory: category,
      description: summary,
      evidenceImagePaths: List<String>.unmodifiable(evidenceImagePaths),
      openComposerOnOpen: openComposerOnOpen,
    );
  }

  static String _guessScamCategory({
    required AnalyzeRequest request,
    required RiskVerdict verdict,
  }) {
    final joinedCodes = verdict.reasonCodes
        .map((r) => '${r.code} ${r.label}')
        .join(' ')
        .toUpperCase();

    if (request.txnType.toUpperCase() == 'MANDATE' ||
        joinedCodes.contains('MANDATE')) {
      return 'AutoPay Trap';
    }
    if (joinedCodes.contains('HOMOGLYPH') ||
        joinedCodes.contains('BRAND') ||
        joinedCodes.contains('FAKE_BILL') ||
        joinedCodes.contains('KYC')) {
      return 'Fake Bill / KYC';
    }
    if (joinedCodes.contains('ACTIVE_CALL') ||
        joinedCodes.contains('DIGITAL_ARREST') ||
        joinedCodes.contains('SIM_SWAP') ||
        request.context.isActiveCall) {
      return 'Digital Arrest';
    }
    if (joinedCodes.contains('TASK')) {
      return 'Task Scam';
    }
    return 'QR Phish';
  }
}

class ForumReportPrefillNotifier extends Notifier<ForumReportPrefill?> {
  @override
  ForumReportPrefill? build() => null;

  void setPrefill(ForumReportPrefill? prefill) {
    state = prefill;
  }

  ForumReportPrefill? consume() {
    final current = state;
    if (current != null) {
      state = null;
    }
    return current;
  }
}

final forumReportPrefillProvider =
    NotifierProvider<ForumReportPrefillNotifier, ForumReportPrefill?>(
  ForumReportPrefillNotifier.new,
);

/// Simple monotonic trigger so the FloatingPillDock compose button can open the
/// Report a Scam Composer when Forum is the active tab.
class ForumComposerTriggerNotifier extends Notifier<int> {
  @override
  int build() => 0;

  void triggerOpen() => state = state + 1;
}

final forumComposerTriggerProvider =
    NotifierProvider<ForumComposerTriggerNotifier, int>(
  ForumComposerTriggerNotifier.new,
);
