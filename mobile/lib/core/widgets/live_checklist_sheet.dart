import 'package:material_ui/material_ui.dart';

import '../theme/daylight_stone_theme.dart';

enum ChecklistStepStatus {
  pending,
  active,
  done,
  error,
}

@immutable
class LiveChecklistStep {
  const LiveChecklistStep({
    required this.label,
    required this.status,
    this.detail,
  });

  final String label;
  final ChecklistStepStatus status;
  final String? detail;
}

/// Translucent-white (`96%`) 24px-top-radius live analysis checklist shared
/// across `/scanner` and `/incoming-check`. Uses only finite transitions so
/// widget tests never hang on `pumpAndSettle()`.
class LiveChecklistSheet extends StatelessWidget {
  const LiveChecklistSheet({
    super.key,
    required this.title,
    required this.steps,
    this.subtitle,
    this.sourceChip,
    this.onCancel,
    this.animate = true,
  });

  final String title;
  final String? subtitle;
  final String? sourceChip;
  final List<LiveChecklistStep> steps;
  final VoidCallback? onCancel;
  final bool animate;

  /// Canonical 5-stage analysis list matching live pipeline progress.
  static List<LiveChecklistStep> buildAnalysisSteps({
    required int activeStageIndex,
    bool isImage = true,
    bool hasError = false,
  }) {
    final labels = isImage
        ? const [
            'Reading item',
            'Scanning QR',
            'Extracting text / OCR',
            'Checking lookalikes & helplines',
            'Scoring risk',
          ]
        : const [
            'Reading item',
            'Extracting IDs & links',
            'Checking lookalikes & helplines',
            'Scoring risk',
          ];

    return List<LiveChecklistStep>.generate(labels.length, (i) {
      final ChecklistStepStatus status;
      if (hasError && i == activeStageIndex) {
        status = ChecklistStepStatus.error;
      } else if (i < activeStageIndex) {
        status = ChecklistStepStatus.done;
      } else if (i == activeStageIndex) {
        status = ChecklistStepStatus.active;
      } else {
        status = ChecklistStepStatus.pending;
      }
      return LiveChecklistStep(label: labels[i], status: status);
    });
  }

  @override
  Widget build(BuildContext context) {
    final effectiveAnimate =
        animate && !MediaQuery.disableAnimationsOf(context);
    final total = steps.isEmpty ? 1 : steps.length;
    final doneCount = steps
        .where((s) => s.status == ChecklistStepStatus.done)
        .length;
    final hasActive = steps.any((s) => s.status == ChecklistStepStatus.active);
    final progress =
        ((doneCount + (hasActive ? 0.5 : 0.0)) / total).clamp(0.08, 1.0);
    final transitionDuration =
        effectiveAnimate ? AppMotion.fast : Duration.zero;

    return Container(
      key: const Key('live_checklist_sheet'),
      width: double.infinity,
      decoration: BoxDecoration(
        color: AppColors.card.withValues(alpha: 0.96),
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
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
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: AppColors.hairlineStrong,
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: AppText.sans(
                            fontSize: 20,
                            fontWeight: FontWeight.w700,
                            color: AppColors.ink,
                            letterSpacing: -0.4,
                          ),
                        ),
                        if (subtitle != null && subtitle!.isNotEmpty) ...[
                          const SizedBox(height: 2),
                          Text(
                            subtitle!,
                            style: AppText.sans(
                              fontSize: 13,
                              color: AppColors.inkSecondary,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (sourceChip != null && sourceChip!.isNotEmpty)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.cardSubtle,
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(color: AppColors.hairline),
                      ),
                      child: Text(
                        sourceChip!,
                        style: AppText.mono(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w600,
                          color: AppColors.inkSecondary,
                        ),
                      ),
                    ),
                  if (onCancel != null) ...[
                    const SizedBox(width: 6),
                    IconButton(
                      key: const Key('live_checklist_close_button'),
                      onPressed: onCancel,
                      icon: const Icon(
                        Icons.close_rounded,
                        color: AppColors.inkSecondary,
                      ),
                      tooltip: 'Cancel',
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 12),
              ClipRRect(
                borderRadius: BorderRadius.circular(999),
                child: LinearProgressIndicator(
                  value: progress,
                  minHeight: 3,
                  backgroundColor: AppColors.hairline,
                  color: AppColors.accent,
                ),
              ),
              const SizedBox(height: 14),
              ...steps.map(
                (step) => Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: AnimatedContainer(
                    duration: transitionDuration,
                    curve: AppMotion.crispCurve,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: step.status == ChecklistStepStatus.active
                          ? AppColors.accentSoft
                          : AppColors.cardSubtle,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: step.status == ChecklistStepStatus.active
                            ? AppColors.accent.withValues(alpha: 0.35)
                            : AppColors.hairline,
                      ),
                    ),
                    child: Row(
                      children: [
                        _ChecklistStatusGlyph(
                          status: step.status,
                          duration: transitionDuration,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                step.label,
                                style: AppText.sans(
                                  fontSize: 13.5,
                                  fontWeight:
                                      step.status == ChecklistStepStatus.active
                                          ? FontWeight.w700
                                          : FontWeight.w600,
                                  color: step.status ==
                                          ChecklistStepStatus.pending
                                      ? AppColors.inkMuted
                                      : (step.status ==
                                              ChecklistStepStatus.error
                                          ? AppColors.dangerText
                                          : AppColors.ink),
                                ),
                              ),
                              if (step.detail != null &&
                                  step.detail!.isNotEmpty) ...[
                                const SizedBox(height: 2),
                                Text(
                                  step.detail!,
                                  style: AppText.sans(
                                    fontSize: 11.5,
                                    color: AppColors.inkSecondary,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                        if (step.status == ChecklistStepStatus.done)
                          Text(
                            'DONE',
                            style: AppText.mono(
                              fontSize: 10,
                              fontWeight: FontWeight.w600,
                              color: AppColors.safeText,
                            ),
                          ),
                      ],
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
}

class _ChecklistStatusGlyph extends StatelessWidget {
  const _ChecklistStatusGlyph({
    required this.status,
    required this.duration,
  });

  final ChecklistStepStatus status;
  final Duration duration;

  @override
  Widget build(BuildContext context) {
    return AnimatedSwitcher(
      duration: duration,
      switchInCurve: AppMotion.crispCurve,
      switchOutCurve: AppMotion.crispCurve,
      child: switch (status) {
        ChecklistStepStatus.done => Container(
            key: const ValueKey('done'),
            width: 20,
            height: 20,
            decoration: const BoxDecoration(
              color: AppColors.safeBg,
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.check_rounded,
              size: 14,
              color: AppColors.safeText,
            ),
          ),
        ChecklistStepStatus.active => Container(
            key: const ValueKey('active'),
            width: 20,
            height: 20,
            decoration: BoxDecoration(
              color: AppColors.card,
              shape: BoxShape.circle,
              border: Border.all(color: AppColors.accent, width: 2),
            ),
            child: Center(
              child: Container(
                width: 6,
                height: 6,
                decoration: const BoxDecoration(
                  color: AppColors.accent,
                  shape: BoxShape.circle,
                ),
              ),
            ),
          ),
        ChecklistStepStatus.error => Container(
            key: const ValueKey('error'),
            width: 20,
            height: 20,
            decoration: const BoxDecoration(
              color: AppColors.dangerBg,
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.close_rounded,
              size: 14,
              color: AppColors.dangerText,
            ),
          ),
        ChecklistStepStatus.pending => Container(
            key: const ValueKey('pending'),
            width: 20,
            height: 20,
            decoration: BoxDecoration(
              color: AppColors.card,
              shape: BoxShape.circle,
              border: Border.all(color: AppColors.hairlineStrong, width: 1.3),
            ),
          ),
      },
    );
  }
}
