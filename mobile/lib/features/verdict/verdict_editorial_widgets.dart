import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../core/theme/daylight_stone_theme.dart';
import '../../data/models/models.dart';

/// Inline character diff for lookalike VPAs underlining substituted characters
/// (e.g., `0` in `besc0m@okaxis` in `#C0342B`) and showing matched brand below.
class ProofreaderXrayCard extends StatelessWidget {
  const ProofreaderXrayCard({
    super.key,
    required this.vpa,
    required this.untrustedPn,
    required this.reasonCodes,
  });

  final String vpa;
  final String untrustedPn;
  final List<ReasonCode> reasonCodes;

  static ({String ghostBrand, Set<int> suspiciousIndices})? analyzeLookalike({
    required String vpa,
    required String untrustedPn,
    required List<ReasonCode> reasonCodes,
  }) {
    final trimmed = vpa.trim();
    if (trimmed.isEmpty || !trimmed.contains('@')) return null;

    final hasHomoglyphReason = reasonCodes.any((r) {
      final upper = '${r.code} ${r.label}'.toUpperCase();
      return upper.contains('HOMOGLYPH') ||
          upper.contains('LOOKALIKE') ||
          upper.contains('IMPERSONAT') ||
          upper.contains('TYPO');
    });

    final local = trimmed.split('@').first;
    final indices = <int>{};
    for (var i = 0; i < local.length; i++) {
      final ch = local[i];
      if (ch == '0' || ch == '1' || ch == '3' || ch == '5') {
        indices.add(i);
      }
    }

    if (!hasHomoglyphReason && indices.isEmpty) return null;

    var ghost = local
        .replaceAll('0', 'o')
        .replaceAll('1', 'i')
        .replaceAll('3', 'e')
        .replaceAll('5', 's');
    if (ghost == local && untrustedPn.trim().isNotEmpty) {
      ghost = untrustedPn.trim().toLowerCase().split(RegExp(r'\s+')).first;
    }

    if (indices.isEmpty && ghost == local) return null;
    return (
      ghostBrand: ghost,
      suspiciousIndices: indices,
    );
  }

  @override
  Widget build(BuildContext context) {
    final match = analyzeLookalike(
      vpa: vpa,
      untrustedPn: untrustedPn,
      reasonCodes: reasonCodes,
    );
    if (match == null) return const SizedBox.shrink();

    return Container(
      key: const Key('verdict_proofreader_xray'),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.cautionBg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: AppColors.cautionText.withValues(alpha: 0.25),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Lookalike Character Check',
            style: AppText.sans(
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              color: AppColors.cautionText,
            ),
          ),
          const SizedBox(height: 6),
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            children: List.generate(vpa.length, (i) {
              final ch = vpa[i];
              final isSuspicious = match.suspiciousIndices.contains(i);
              if (!isSuspicious) {
                return Text(
                  ch,
                  style: AppText.mono(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w600,
                    color: AppColors.ink,
                  ),
                );
              }
              return Container(
                padding: const EdgeInsets.symmetric(horizontal: 2),
                decoration: const BoxDecoration(
                  color: AppColors.dangerBg,
                  border: Border(
                    bottom: BorderSide(
                      color: AppColors.dangerText,
                      width: 2.2,
                    ),
                  ),
                ),
                child: Text(
                  ch,
                  style: AppText.mono(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w700,
                    color: AppColors.dangerText,
                  ),
                ),
              );
            }),
          ),
          const SizedBox(height: 4),
          Text(
            'Closest real brand spelling: ${match.ghostBrand}',
            style: AppText.mono(
              fontSize: 11.5,
              color: AppColors.inkSecondary,
            ),
          ),
        ],
      ),
    );
  }
}

/// Calm Daylight Stone 30-second forced pause cooling sheet for Medium risk.
/// Thin `#F26419` progress bar, numeric countdown, 3 checkboxes, Proceed locked
/// until `0s`.
class TearTicketCountdownModal extends StatefulWidget {
  const TearTicketCountdownModal({
    super.key,
    required this.verdict,
  });

  final RiskVerdict verdict;

  @override
  State<TearTicketCountdownModal> createState() =>
      _TearTicketCountdownModalState();
}

class _TearTicketCountdownModalState extends State<TearTicketCountdownModal> {
  static const int _initialSeconds = 30;
  int _secondsRemaining = _initialSeconds;
  Timer? _timer;
  final List<bool> _checks = [false, false, false];

  static const List<String> _checkLabels = [
    'Nobody on a call told me to pay',
    'Not for a refund or prize',
    'Payee name matches intent',
  ];

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      if (_secondsRemaining <= 1) {
        timer.cancel();
        setState(() => _secondsRemaining = 0);
      } else {
        setState(() => _secondsRemaining--);
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  String _formatClock(int seconds) {
    final s = seconds.clamp(0, 59).toString().padLeft(2, '0');
    return '00:$s';
  }

  @override
  Widget build(BuildContext context) {
    final unlocked = _secondsRemaining == 0;
    final progress = unlocked
        ? 0.0
        : (_secondsRemaining / _initialSeconds).clamp(0.0, 1.0);

    return Dialog(
      backgroundColor: AppColors.card,
      insetPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 18),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(24),
        side: const BorderSide(color: AppColors.hairline),
      ),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: Container(
          key: const Key('verdict_tear_ticket_modal'),
          color: AppColors.card,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Thin `#F26419` cooling progress bar
                Align(
                  alignment: Alignment.centerLeft,
                  child: FractionallySizedBox(
                    widthFactor: progress,
                    child: Container(
                      height: 3.5,
                      color: unlocked ? AppColors.safeText : AppColors.accent,
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 18, 20, 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: unlocked
                                  ? AppColors.safeBg
                                  : AppColors.cautionBg,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              unlocked ? 'Pause complete' : '30-second pause',
                              style: AppText.sans(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: unlocked
                                    ? AppColors.safeText
                                    : AppColors.cautionText,
                              ),
                            ),
                          ),
                          const Spacer(),
                          Text(
                            _formatClock(_secondsRemaining),
                            key: const Key('countdown_timer_label'),
                            style: AppText.mono(
                              fontSize: 20,
                              fontWeight: FontWeight.w700,
                              color: unlocked
                                  ? AppColors.safeText
                                  : AppColors.cautionText,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Text(
                        'Wait before sending',
                        style: AppText.sans(
                          fontSize: 20,
                          fontWeight: FontWeight.w700,
                          color: AppColors.ink,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Hang up if anyone is instructing you on a phone call right now.',
                        style: AppText.sans(
                          fontSize: 13.5,
                          color: AppColors.inkSecondary,
                          height: 1.4,
                        ),
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1),
                ...List.generate(_checkLabels.length, (i) {
                  return InkWell(
                    key: Key('tear_ticket_check_$i'),
                    onTap: () => setState(() => _checks[i] = !_checks[i]),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 20,
                        vertical: 12,
                      ),
                      decoration: const BoxDecoration(
                        border: Border(
                          bottom: BorderSide(color: AppColors.hairline, width: 1),
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            _checks[i]
                                ? Icons.check_box_rounded
                                : Icons.check_box_outline_blank_rounded,
                            size: 20,
                            color: _checks[i]
                                ? AppColors.ink
                                : AppColors.inkMuted,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              _checkLabels[i],
                              style: AppText.sans(
                                fontSize: 13.5,
                                color: AppColors.ink,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                }),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 14, 20, 18),
                  child: Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          key: const Key('countdown_cancel_button'),
                          onPressed: () => Navigator.of(context).pop(false),
                          child: const Text('Cancel'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: ElevatedButton(
                          key: const Key('countdown_proceed_button'),
                          onPressed: unlocked
                              ? () => Navigator.of(context).pop(true)
                              : null,
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppColors.ink,
                            foregroundColor: AppColors.card,
                            disabledBackgroundColor: AppColors.cardSubtle,
                            disabledForegroundColor: AppColors.inkMuted,
                          ),
                          child: Text(
                            unlocked
                                ? 'Proceed'
                                : 'Wait (${_secondsRemaining}s)',
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// High-contrast Daylight Stone Vernacular Parent Warning Poster (`अA`)
/// switchable across Hindi, Marathi, Tamil, Telugu, and Bengali.
Future<void> showVernacularPosterOverlay(
  BuildContext context, {
  required RiskTier riskTier,
}) {
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Vernacular Warning Poster',
    barrierColor: AppColors.card,
    transitionDuration: AppMotion.shutterSnap,
    pageBuilder: (dialogContext, _, _) => _VernacularPosterScreen(
      riskTier: riskTier,
    ),
  );
}

class _VernacularPosterScreen extends StatefulWidget {
  const _VernacularPosterScreen({required this.riskTier});

  final RiskTier riskTier;

  @override
  State<_VernacularPosterScreen> createState() =>
      _VernacularPosterScreenState();
}

class _VernacularPosterScreenState extends State<_VernacularPosterScreen> {
  String _selectedCode = 'hi';

  static const List<
      ({String code, String chip, String headline, String subline})> _locales = [
    (
      code: 'hi',
      chip: 'हिन्दी',
      headline: 'सतर्क रहें',
      subline: 'कॉल पर किसी के कहने पर पैसे न भेजें। पहले जांचें।',
    ),
    (
      code: 'mr',
      chip: 'मराठी',
      headline: 'सावधान राहा',
      subline: 'कॉलवर कोणी सांगितल्यास पैसे पाठवू नका. आधी तपासा.',
    ),
    (
      code: 'ta',
      chip: 'தமிழ்',
      headline: 'எச்சரிக்கை',
      subline: 'அழைப்பில் யாராவது சொன்னால் உடனே பணம் அனுப்பாதீர்கள்.',
    ),
    (
      code: 'te',
      chip: 'తెలుగు',
      headline: 'జాగ్రత్త',
      subline: 'కాల్‌లో ఎవరైనా చెబితే వెంటనే డబ్బు పంపకండి.',
    ),
    (
      code: 'bn',
      chip: 'বাংলা',
      headline: 'সতর্ক থাকুন',
      subline: 'ফোনে কারো কথায় টাকা পাঠাবেন না। আগে যাচাই করুন।',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final active = _locales.firstWhere(
      (l) => l.code == _selectedCode,
      orElse: () => _locales.first,
    );
    final isHigh = widget.riskTier == RiskTier.high;
    final bannerColor = isHigh ? AppColors.dangerText : AppColors.accent;
    final cardWash = isHigh ? AppColors.dangerBg : AppColors.cautionBg;

    return Scaffold(
      key: const Key('vernacular_poster_overlay'),
      backgroundColor: AppColors.card,
      body: SafeArea(
        child: InkWell(
          onTap: () => Navigator.of(context).pop(),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 14, 12, 12),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: bannerColor,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        isHigh ? 'HIGH SCAM ALERT' : 'PAUSE & CHECK',
                        style: AppText.sans(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.6,
                          color: AppColors.card,
                        ),
                      ),
                    ),
                    const Spacer(),
                    IconButton(
                      key: const Key('vernacular_poster_close'),
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(
                        Icons.close_rounded,
                        color: AppColors.ink,
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                decoration: const BoxDecoration(
                  color: AppColors.cardSubtle,
                  border: Border(
                    top: BorderSide(color: AppColors.hairline),
                    bottom: BorderSide(color: AppColors.hairline),
                  ),
                ),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                child: Row(
                  children: _locales.map((item) {
                    final selected = item.code == _selectedCode;
                    return Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 3),
                        child: InkWell(
                          key: Key('lang_chip_${item.code}'),
                          borderRadius: BorderRadius.circular(999),
                          onTap: () =>
                              setState(() => _selectedCode = item.code),
                          child: Container(
                            padding: const EdgeInsets.symmetric(vertical: 8),
                            decoration: BoxDecoration(
                              color: selected ? AppColors.ink : AppColors.card,
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(
                                color: selected
                                    ? AppColors.ink
                                    : AppColors.hairline,
                              ),
                            ),
                            child: Text(
                              item.chip,
                              textAlign: TextAlign.center,
                              style: AppText.sans(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                                color: selected
                                    ? AppColors.card
                                    : AppColors.inkSecondary,
                              ),
                            ),
                          ),
                        ),
                      ),
                    );
                  }).toList(),
                ),
              ),
              const Spacer(),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: Container(
                  padding: const EdgeInsets.all(24),
                  decoration: BoxDecoration(
                    color: cardWash,
                    borderRadius: BorderRadius.circular(24),
                    border: Border.all(
                      color: bannerColor.withValues(alpha: 0.35),
                      width: 1.5,
                    ),
                  ),
                  child: Column(
                    children: [
                      Icon(
                        Icons.warning_amber_rounded,
                        size: 46,
                        color: bannerColor,
                      ),
                      const SizedBox(height: 12),
                      Text(
                        active.headline,
                        key: const Key('vernacular_poster_headline'),
                        textAlign: TextAlign.center,
                        style: AppText.sans(
                          fontSize: 38,
                          fontWeight: FontWeight.w800,
                          color: bannerColor,
                          height: 1.15,
                        ),
                      ),
                      const SizedBox(height: 16),
                      Text(
                        active.subline,
                        textAlign: TextAlign.center,
                        style: AppText.sans(
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                          color: AppColors.ink,
                          height: 1.45,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const Spacer(),
              Container(
                padding: const EdgeInsets.symmetric(vertical: 16),
                decoration: const BoxDecoration(
                  border: Border(
                    top: BorderSide(color: AppColors.hairline),
                  ),
                ),
                child: Text(
                  'Tap anywhere to return to verdict',
                  textAlign: TextAlign.center,
                  style: AppText.sans(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: AppColors.inkSecondary,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
