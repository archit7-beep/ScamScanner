import 'package:flutter/foundation.dart';

import 'mule_graph.dart';
import 'reason_code.dart';
import 'score_breakdown.dart';

enum RiskTier {
  low('LOW'),
  medium('MEDIUM'),
  high('HIGH');

  const RiskTier(this.wireValue);
  final String wireValue;

  static RiskTier fromScore(int score) {
    if (score >= 70) return RiskTier.high;
    if (score >= 35) return RiskTier.medium;
    return RiskTier.low;
  }
}

enum RecommendedAction {
  allow('ALLOW'),
  countdown30s('RECOMMEND_30S_PAUSE'),
  hold1Hr('RECOMMEND_1HR_HOLD'),
  block('BLOCK');

  const RecommendedAction(this.wireValue);
  final String wireValue;
}

enum CommunityStatus {
  verifiedMerchant('VERIFIED_MERCHANT'),
  unverifiedCaution('UNVERIFIED_CAUTION'),
  evidenceWeightedBlock('EVIDENCE_WEIGHTED_BLOCK'),
  unknown('UNKNOWN');

  const CommunityStatus(this.wireValue);
  final String wireValue;
}

enum FeedbackDecision {
  confirmFraud('CONFIRM_FRAUD'),
  markSafe('MARK_SAFE'),
  revoke('REVOKE');

  const FeedbackDecision(this.wireValue);
  final String wireValue;
}

/// Normalized UI-facing risk verdict produced from either Mock or Remote repo.
@immutable
class RiskVerdict {
  const RiskVerdict({
    required this.txId,
    required this.riskScore,
    required this.riskTier,
    required this.recommendedAction,
    required this.verifiedLegalName,
    required this.communityStatus,
    required this.reasonCodes,
    required this.latencyMs,
    this.muleGraph = MuleGraph.empty,
    this.isFromMock = false,
    this.isLocalStopBlock = false,
    this.payeeVpa = '',
    this.untrustedPayeeName = '',
    this.amountInr = 0,
    this.scoreBreakdown,
  });

  final String txId;
  final int riskScore;
  final RiskTier riskTier;
  final RecommendedAction recommendedAction;
  final String verifiedLegalName;
  final CommunityStatus communityStatus;
  final List<ReasonCode> reasonCodes;
  final double latencyMs;
  final MuleGraph muleGraph;
  final bool isFromMock;
  final bool isLocalStopBlock;
  final String payeeVpa;
  final String untrustedPayeeName;
  final double amountInr;
  final ScoreBreakdown? scoreBreakdown;

  RiskVerdict copyWith({
    String? txId,
    int? riskScore,
    RiskTier? riskTier,
    RecommendedAction? recommendedAction,
    String? verifiedLegalName,
    CommunityStatus? communityStatus,
    List<ReasonCode>? reasonCodes,
    double? latencyMs,
    MuleGraph? muleGraph,
    bool? isFromMock,
    bool? isLocalStopBlock,
    String? payeeVpa,
    String? untrustedPayeeName,
    double? amountInr,
    ScoreBreakdown? scoreBreakdown,
  }) {
    return RiskVerdict(
      txId: txId ?? this.txId,
      riskScore: riskScore ?? this.riskScore,
      riskTier: riskTier ?? this.riskTier,
      recommendedAction: recommendedAction ?? this.recommendedAction,
      verifiedLegalName: verifiedLegalName ?? this.verifiedLegalName,
      communityStatus: communityStatus ?? this.communityStatus,
      reasonCodes: reasonCodes ?? this.reasonCodes,
      latencyMs: latencyMs ?? this.latencyMs,
      muleGraph: muleGraph ?? this.muleGraph,
      isFromMock: isFromMock ?? this.isFromMock,
      isLocalStopBlock: isLocalStopBlock ?? this.isLocalStopBlock,
      payeeVpa: payeeVpa ?? this.payeeVpa,
      untrustedPayeeName: untrustedPayeeName ?? this.untrustedPayeeName,
      amountInr: amountInr ?? this.amountInr,
      scoreBreakdown: scoreBreakdown ?? this.scoreBreakdown,
    );
  }
}
