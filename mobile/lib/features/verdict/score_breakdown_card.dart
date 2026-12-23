import 'dart:convert';

import 'package:material_ui/material_ui.dart';

import '../../core/theme/daylight_stone_theme.dart';
import '../../data/models/models.dart';

/// Expandable "Score math" accounting ledger card in Daylight Stone tokens.
class ScoreBreakdownCard extends StatefulWidget {
  const ScoreBreakdownCard({
    super.key,
    required this.breakdown,
    this.isFromMock = false,
    this.title = 'Score math',
    this.lowLegendLabel = '0–34 Low',
    this.mediumLegendLabel = '35–69 Caution',
    this.highLegendLabel = '70–100 High',
    this.initiallyExpanded = false,
  });

  final ScoreBreakdown breakdown;
  final bool isFromMock;
  final String title;
  final String lowLegendLabel;
  final String mediumLegendLabel;
  final String highLegendLabel;
  final bool initiallyExpanded;

  @override
  State<ScoreBreakdownCard> createState() => _ScoreBreakdownCardState();
}

class _ScoreBreakdownCardState extends State<ScoreBreakdownCard> {
  bool _showTechnicalSignals = false;

  @override
  Widget build(BuildContext context) {
    final breakdown = widget.breakdown;
    final badgeText = breakdown.isExactApiBreakdown
        ? 'Live API Breakdown'
        : 'Local Pre-Check Signal';

    final tierBg = switch (breakdown.riskTier) {
      RiskTier.low => AppColors.safeBg,
      RiskTier.medium => AppColors.cautionBg,
      RiskTier.high => AppColors.dangerBg,
    };
    final tierFg = AppColors.textForTier(breakdown.riskTier);
    final scored = breakdown.scoredFactors;
    final localSignals = breakdown.localPreCheckSignals;

    final ledgerBody = Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (widget.initiallyExpanded) ...[
            Row(
              children: [
                Text(
                  widget.title,
                  style: AppText.sans(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                    color: AppColors.ink,
                  ),
                ),
                const Spacer(),
                _ScorePill(
                  key: const Key('verdict_score_math_pill'),
                  score: breakdown.clampedTotal,
                  bg: tierBg,
                  fg: tierFg,
                ),
              ],
            ),
            const SizedBox(height: 10),
          ],
          // Compact stacked summary bar + 1-line equation caption
          Column(
            key: const Key('verdict_equation_strip'),
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _CategoryStackedBar(
                baseScore: breakdown.baseScore,
                factors: scored,
              ),
              const SizedBox(height: 7),
              Text(
                _buildConciseEquation(breakdown, scored),
                style: AppText.mono(
                  fontSize: 11.5,
                  color: AppColors.inkSecondary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(vertical: 8),
            decoration: const BoxDecoration(
              border: Border(
                bottom: BorderSide(color: AppColors.hairline, width: 1),
              ),
            ),
            child: Row(
              children: [
                Text(
                  'Base baseline',
                  style: AppText.sans(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: AppColors.inkSecondary,
                  ),
                ),
                const Spacer(),
                Text(
                  '${breakdown.baseScore}',
                  style: AppText.mono(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: AppColors.ink,
                  ),
                ),
              ],
            ),
          ),
          ...scored.map((factor) {
            final isDecrease =
                factor.direction == ScoreFactorDirection.decrease;
            final deltaColor = isDecrease
                ? AppColors.safeText
                : AppColors.textForTier(breakdown.riskTier);
            final signChar = isDecrease ? '-' : '+';

            return Container(
              padding: const EdgeInsets.symmetric(vertical: 10),
              decoration: const BoxDecoration(
                border: Border(
                  bottom: BorderSide(color: AppColors.hairline, width: 1),
                ),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          factor.label,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: AppText.sans(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: AppColors.ink,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          _categoryDisplayName(factor.category),
                          style: AppText.sans(
                            fontSize: 11,
                            color: AppColors.inkMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Text(
                    '$signChar${factor.weightOrPoints}',
                    style: AppText.mono(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: deltaColor,
                    ),
                  ),
                ],
              ),
            );
          }),
          const SizedBox(height: 14),
          _UnifiedThresholdTrack(
            score: breakdown.clampedTotal,
            lowLabel: widget.lowLegendLabel,
            mediumLabel: widget.mediumLegendLabel,
            highLabel: widget.highLegendLabel,
          ),
          const SizedBox(height: 10),
          InkWell(
            key: const Key('verdict_raw_signals_toggle'),
            borderRadius: BorderRadius.circular(10),
            onTap: () =>
                setState(() => _showTechnicalSignals = !_showTechnicalSignals),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 2),
              child: Row(
                children: [
                  Icon(
                    _showTechnicalSignals
                        ? Icons.expand_less_rounded
                        : Icons.code_rounded,
                    size: 16,
                    color: AppColors.inkSecondary,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    _showTechnicalSignals
                        ? 'Hide Technical signals'
                        : 'Technical signals',
                    style: AppText.sans(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: AppColors.inkSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (_showTechnicalSignals) ...[
            const SizedBox(height: 6),
            Container(
              key: const Key('verdict_raw_signals_inspector'),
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
                  if (scored.isNotEmpty) ...[
                    ...scored.map(
                      (f) => Padding(
                        padding: const EdgeInsets.only(bottom: 4),
                        child: Text(
                          '${f.id}: ${f.rawSignal}',
                          style: AppText.mono(
                            fontSize: 11,
                            color: AppColors.inkSecondary,
                          ),
                        ),
                      ),
                    ),
                  ],
                  if (localSignals.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    ...localSignals.map(
                      (sig) => Padding(
                        padding: const EdgeInsets.only(bottom: 4),
                        child: Text(
                          '${sig.id}: ${sig.rawSignal}',
                          style: AppText.mono(
                            fontSize: 11,
                            color: AppColors.cautionText,
                          ),
                        ),
                      ),
                    ),
                  ],
                  if (breakdown.rawSignals.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    SelectableText(
                      const JsonEncoder.withIndent('  ')
                          .convert(breakdown.rawSignals),
                      style: AppText.mono(
                        fontSize: 10.5,
                        color: AppColors.inkMuted,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ],
      ),
    );

    if (widget.initiallyExpanded) {
      return Container(
        key: const Key('verdict_score_breakdown_card'),
        decoration: BoxDecoration(
          color: AppColors.card,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.hairline),
        ),
        child: ledgerBody,
      );
    }

    return Material(
      color: AppColors.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: AppColors.hairline),
      ),
      clipBehavior: Clip.antiAlias,
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          key: const Key('verdict_score_breakdown_card'),
          tilePadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          childrenPadding: EdgeInsets.zero,
          title: Row(
            children: [
              Expanded(
                child: Text(
                  widget.title,
                  style: AppText.sans(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                    color: AppColors.ink,
                  ),
                ),
              ),
              _ScorePill(
                key: const Key('verdict_score_math_pill'),
                score: breakdown.clampedTotal,
                bg: tierBg,
                fg: tierFg,
              ),
            ],
          ),
          subtitle: Text(
            badgeText,
            style: AppText.sans(
              fontSize: 11.5,
              color: AppColors.inkSecondary,
            ),
          ),
          children: [ledgerBody],
        ),
      ),
    );
  }

  static String _categoryDisplayName(ScoreFactorCategory category) {
    return switch (category) {
      ScoreFactorCategory.rule => 'Rule',
      ScoreFactorCategory.context => 'Context',
      ScoreFactorCategory.community => 'Community',
      ScoreFactorCategory.behavior => 'Behavior',
      ScoreFactorCategory.ml => 'ML',
      ScoreFactorCategory.override => 'Override',
    };
  }

  static String _buildConciseEquation(
    ScoreBreakdown breakdown,
    List<ScoreFactor> scored,
  ) {
    var rulesSum = 0;
    var contextSum = 0;
    var otherSum = 0;
    for (final f in scored) {
      final pts = f.signedPoints;
      if (f.category == ScoreFactorCategory.rule) {
        rulesSum += pts;
      } else if (f.category == ScoreFactorCategory.context) {
        contextSum += pts;
      } else {
        otherSum += pts;
      }
    }
    final parts = <String>['Base ${breakdown.baseScore}'];
    if (rulesSum != 0) {
      parts.add('Rules ${rulesSum > 0 ? '+$rulesSum' : '$rulesSum'}');
    }
    if (contextSum != 0) {
      parts.add('Context ${contextSum > 0 ? '+$contextSum' : '$contextSum'}');
    }
    if (otherSum != 0) {
      parts.add('Signals ${otherSum > 0 ? '+$otherSum' : '$otherSum'}');
    }
    final raw = breakdown.rawUnclampedTotal;
    final suffix = breakdown.wasClamped
        ? '$raw (capped at ${breakdown.clampedTotal})'
        : '${breakdown.clampedTotal}';
    return '${parts.join(' + ')} = $suffix';
  }
}

class _ScorePill extends StatelessWidget {
  const _ScorePill({
    super.key,
    required this.score,
    required this.bg,
    required this.fg,
  });

  final int score;
  final Color bg;
  final Color fg;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        '$score / 100',
        style: AppText.mono(
          fontSize: 11.5,
          fontWeight: FontWeight.w700,
          color: fg,
        ),
      ),
    );
  }
}

class _CategoryStackedBar extends StatelessWidget {
  const _CategoryStackedBar({
    required this.baseScore,
    required this.factors,
  });

  final int baseScore;
  final List<ScoreFactor> factors;

  @override
  Widget build(BuildContext context) {
    var rules = 0;
    var contextPts = 0;
    var other = baseScore > 0 ? baseScore : 0;
    for (final f in factors) {
      if (f.direction == ScoreFactorDirection.decrease) continue;
      if (f.category == ScoreFactorCategory.rule) {
        rules += f.weightOrPoints;
      } else if (f.category == ScoreFactorCategory.context) {
        contextPts += f.weightOrPoints;
      } else {
        other += f.weightOrPoints;
      }
    }
    final total = rules + contextPts + other;
    final scale = total > 100 ? total : 100;
    final rulesFlex = (rules * 100 / scale).round().clamp(0, 100);
    final contextFlex = (contextPts * 100 / scale).round().clamp(0, 100);
    final otherFlex = (other * 100 / scale).round().clamp(0, 100);
    final restFlex = (100 - rulesFlex - contextFlex - otherFlex).clamp(0, 100);

    return ClipRRect(
      borderRadius: BorderRadius.circular(999),
      child: SizedBox(
        height: 7,
        child: Row(
          children: [
            if (rulesFlex > 0)
              Expanded(
                flex: rulesFlex,
                child: const ColoredBox(color: AppColors.dangerText),
              ),
            if (contextFlex > 0)
              Expanded(
                flex: contextFlex,
                child: const ColoredBox(color: Color(0xFFD9822B)),
              ),
            if (otherFlex > 0)
              Expanded(
                flex: otherFlex,
                child: const ColoredBox(color: AppColors.inkSecondary),
              ),
            if (restFlex > 0)
              Expanded(
                flex: restFlex,
                child: const ColoredBox(color: AppColors.hairline),
              ),
          ],
        ),
      ),
    );
  }
}

class _UnifiedThresholdTrack extends StatelessWidget {
  const _UnifiedThresholdTrack({
    required this.score,
    required this.lowLabel,
    required this.mediumLabel,
    required this.highLabel,
  });

  final int score;
  final String lowLabel;
  final String mediumLabel;
  final String highLabel;

  @override
  Widget build(BuildContext context) {
    final normalized = (score / 100).clamp(0.0, 1.0);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth;
            final markerLeft = (normalized * width - 5).clamp(0.0, width - 10);
            return SizedBox(
              height: 14,
              child: Stack(
                alignment: Alignment.centerLeft,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(999),
                    child: const SizedBox(
                      height: 5,
                      child: Row(
                        children: [
                          Expanded(
                            flex: 34,
                            child: ColoredBox(color: AppColors.safeText),
                          ),
                          Expanded(
                            flex: 35,
                            child: ColoredBox(color: Color(0xFFD9822B)),
                          ),
                          Expanded(
                            flex: 31,
                            child: ColoredBox(color: AppColors.dangerText),
                          ),
                        ],
                      ),
                    ),
                  ),
                  Positioned(
                    left: markerLeft,
                    child: Container(
                      key: const Key('verdict_threshold_marker'),
                      width: 10,
                      height: 10,
                      decoration: BoxDecoration(
                        color: AppColors.ink,
                        shape: BoxShape.circle,
                        border: Border.all(color: AppColors.card, width: 1.5),
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
        const SizedBox(height: 5),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              lowLabel,
              style: AppText.mono(fontSize: 10, color: AppColors.inkSecondary),
            ),
            Text(
              mediumLabel,
              style: AppText.mono(fontSize: 10, color: AppColors.inkSecondary),
            ),
            Text(
              highLabel,
              style: AppText.mono(fontSize: 10, color: AppColors.inkSecondary),
            ),
          ],
        ),
      ],
    );
  }
}
