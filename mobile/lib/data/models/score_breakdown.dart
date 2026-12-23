import 'package:flutter/foundation.dart';

import 'risk_verdict.dart';

enum ScoreFactorCategory {
  rule('RULE', 'Rule Flags'),
  behavior('BEHAVIOR', 'Behavior'),
  community('COMMUNITY', 'Community'),
  context('CONTEXT', 'Context'),
  ml('ML', 'ML Engine'),
  override('OVERRIDE', 'Override');

  const ScoreFactorCategory(this.wireValue, this.label);
  final String wireValue;
  final String label;

  static ScoreFactorCategory fromWire(String? raw) {
    switch ((raw ?? '').trim().toUpperCase()) {
      case 'RULE':
      case 'RULES':
        return ScoreFactorCategory.rule;
      case 'BEHAVIOR':
      case 'BEHAVIOUR':
      case 'VELOCITY':
        return ScoreFactorCategory.behavior;
      case 'COMMUNITY':
      case 'FORUM':
        return ScoreFactorCategory.community;
      case 'CONTEXT':
      case 'DEVICE':
        return ScoreFactorCategory.context;
      case 'ML':
      case 'MODEL':
        return ScoreFactorCategory.ml;
      case 'OVERRIDE':
      case 'LOCAL_BLOCK':
        return ScoreFactorCategory.override;
      default:
        return ScoreFactorCategory.rule;
    }
  }
}

enum ScoreFactorDirection {
  increase('INCREASE'),
  decrease('DECREASE');

  const ScoreFactorDirection(this.wireValue);
  final String wireValue;

  static ScoreFactorDirection fromWire(String? raw, {required int numericValue}) {
    switch ((raw ?? '').trim().toUpperCase()) {
      case 'DECREASE':
      case 'PROTECTIVE':
      case 'MITIGATING':
      case 'NEGATIVE':
        return ScoreFactorDirection.decrease;
      case 'INCREASE':
      case 'RISK':
      case 'POSITIVE':
        return ScoreFactorDirection.increase;
      default:
        return numericValue < 0
            ? ScoreFactorDirection.decrease
            : ScoreFactorDirection.increase;
    }
  }
}

enum ScoreFactorSource {
  apiVerified('API_VERIFIED'),
  localHeuristic('LOCAL_HEURISTIC');

  const ScoreFactorSource(this.wireValue);
  final String wireValue;

  static ScoreFactorSource fromWire(String? raw) {
    switch ((raw ?? '').trim().toUpperCase()) {
      case 'API_VERIFIED':
      case 'API':
        return ScoreFactorSource.apiVerified;
      case 'LOCAL_HEURISTIC':
      case 'LOCAL':
      default:
        return ScoreFactorSource.localHeuristic;
    }
  }
}

/// Individual additive or subtractive factor explaining part of a risk score.
@immutable
class ScoreFactor {
  const ScoreFactor({
    required this.id,
    required this.category,
    required this.label,
    required this.rawSignal,
    required this.weightOrPoints,
    required this.direction,
    required this.source,
  });

  final String id;
  final ScoreFactorCategory category;
  final String label;
  final String rawSignal;

  /// Positive magnitude of points contributed (or `0` for unweighed advisory signals).
  final int weightOrPoints;
  final ScoreFactorDirection direction;
  final ScoreFactorSource source;

  /// Signed contribution applied to `baseScore` before 0–100 clamping.
  int get signedPoints =>
      direction == ScoreFactorDirection.decrease ? -weightOrPoints : weightOrPoints;

  Map<String, dynamic> toJson() => {
        'id': id,
        'category': category.wireValue,
        'label': label,
        'raw_signal': rawSignal,
        'weight_or_points': weightOrPoints,
        'signed_points': signedPoints,
        'direction': direction.wireValue,
        'source': source.wireValue,
      };
}

/// Transparent arithmetic breakdown explaining how a [RiskVerdict.riskScore]
/// was computed and clamped to 0–100.
@immutable
class ScoreBreakdown {
  const ScoreBreakdown({
    required this.baseScore,
    required this.factors,
    required this.clampedTotal,
    required this.riskTier,
    required this.actionReason,
    required this.scoringSourceLabel,
    this.isExactApiBreakdown = false,
    this.rawSignals = const {},
  });

  final int baseScore;
  final List<ScoreFactor> factors;
  final int clampedTotal;
  final RiskTier riskTier;
  final String actionReason;
  final String scoringSourceLabel;

  /// `true` when weights came directly from a structured API/deterministic score
  /// breakdown; `false` when a live API omitted per-factor weights.
  final bool isExactApiBreakdown;

  /// Raw request/response signal snapshot rendered in the collapsible inspector.
  final Map<String, dynamic> rawSignals;

  int get rawUnclampedTotal =>
      baseScore + factors.fold<int>(0, (sum, f) => sum + f.signedPoints);

  bool get wasClamped => rawUnclampedTotal != clampedTotal;

  List<ScoreFactor> get scoredFactors =>
      factors.where((f) => f.weightOrPoints != 0).toList(growable: false);

  List<ScoreFactor> get localPreCheckSignals => factors
      .where(
        (f) =>
            f.source == ScoreFactorSource.localHeuristic &&
            f.weightOrPoints == 0,
      )
      .toList(growable: false);

  Map<ScoreFactorCategory, int> get categoryNetDeltas {
    final map = <ScoreFactorCategory, int>{};
    for (final factor in scoredFactors) {
      map[factor.category] = (map[factor.category] ?? 0) + factor.signedPoints;
    }
    return map;
  }

  /// Formats a human-readable equation strip, e.g.:
  /// `Base 10 + Rule Flags (+56) + Context (+22) = 88 / 100`.
  String formatEquationStrip() {
    final parts = <String>['Base $baseScore'];
    final deltas = categoryNetDeltas;
    for (final category in ScoreFactorCategory.values) {
      final delta = deltas[category];
      if (delta == null || delta == 0) continue;
      final sign = delta > 0 ? '+' : '-';
      parts.add('${category.label} ($sign${delta.abs()})');
    }
    final raw = rawUnclampedTotal;
    if (raw != clampedTotal) {
      return '${parts.join(' + ')} = $raw -> clamped to $clampedTotal / 100';
    }
    return '${parts.join(' + ')} = $clampedTotal / 100';
  }

  Map<String, dynamic> toJson() => {
        'base_score': baseScore,
        'raw_unclamped_total': rawUnclampedTotal,
        'clamped_total': clampedTotal,
        'risk_tier': riskTier.wireValue,
        'action_reason': actionReason,
        'scoring_source_label': scoringSourceLabel,
        'is_exact_api_breakdown': isExactApiBreakdown,
        'factors': factors.map((f) => f.toJson()).toList(growable: false),
        'raw_signals': rawSignals,
      };
}
