import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/daylight_stone_theme.dart';

enum ConfirmationOverlayVariant {
  proceedSafe('CLEAR', 'Proceeding.'),
  markSafe('VERIFIED SAFE', 'Marked safe.'),
  confirmFraud('FLAGGED FRAUD', 'Confirmed fraud.');

  const ConfirmationOverlayVariant(this.stampLabel, this.serifHeadline);
  final String stampLabel;
  final String serifHeadline;
}

/// Optional duration override for faster widget tests.
final confirmationOverlayDurationProvider = Provider<Duration>((ref) {
  return const Duration(milliseconds: 1350);
});

/// Calm Daylight Stone single-stroke confirmation veil.
Future<void> showActionConfirmationOverlay(
  BuildContext context, {
  required ConfirmationOverlayVariant variant,
  required String title,
  required String subtitle,
  required String footerText,
  bool hapticsEnabled = true,
  Duration duration = const Duration(milliseconds: 1350),
  bool instantForTests = false,
}) {
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: title,
    barrierColor: Colors.transparent,
    transitionDuration: const Duration(milliseconds: 160),
    pageBuilder: (dialogContext, _, _) {
      return ActionConfirmationOverlay(
        variant: variant,
        title: title,
        subtitle: subtitle,
        footerText: footerText,
        hapticsEnabled: hapticsEnabled,
        duration:
            instantForTests ? const Duration(milliseconds: 120) : duration,
        onComplete: () {
          if (Navigator.of(dialogContext).canPop()) {
            Navigator.of(dialogContext).pop();
          }
        },
      );
    },
  );
}

class ActionConfirmationOverlay extends StatefulWidget {
  const ActionConfirmationOverlay({
    super.key,
    required this.variant,
    required this.title,
    required this.subtitle,
    required this.footerText,
    required this.onComplete,
    this.hapticsEnabled = true,
    this.duration = const Duration(milliseconds: 1350),
  });

  final ConfirmationOverlayVariant variant;
  final String title;
  final String subtitle;
  final String footerText;
  final VoidCallback onComplete;
  final bool hapticsEnabled;
  final Duration duration;

  @override
  State<ActionConfirmationOverlay> createState() =>
      _ActionConfirmationOverlayState();
}

class _ActionConfirmationOverlayState extends State<ActionConfirmationOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  Timer? _autoDismissTimer;
  bool _finished = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: widget.duration,
    )..forward();

    unawaited(
      AppMotion.inkThud(
        enabled: widget.hapticsEnabled,
        heavy: widget.variant == ConfirmationOverlayVariant.confirmFraud,
      ),
    );
    _autoDismissTimer = Timer(widget.duration, _finish);
  }

  void _finish() {
    if (_finished || !mounted) return;
    _finished = true;
    _autoDismissTimer?.cancel();
    widget.onComplete();
  }

  @override
  void dispose() {
    _autoDismissTimer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bool isFraud =
        widget.variant == ConfirmationOverlayVariant.confirmFraud;
    final Color strokeColor =
        isFraud ? AppColors.riskHighAccent : AppColors.riskLowAccent;
    final Color textTint =
        isFraud ? AppColors.riskHighText : AppColors.riskLowText;

    return Material(
      key: Key('confirmation_overlay_${widget.variant.name}'),
      color: AppColors.canvas,
      child: InkWell(
        key: const Key('confirmation_overlay_tap_area'),
        onTap: _finish,
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 32),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Spacer(),
                SizedBox(
                  width: 68,
                  height: 68,
                  child: AnimatedBuilder(
                    animation: _controller,
                    builder: (context, _) {
                      return CustomPaint(
                        painter: _SingleStrokeVeilPainter(
                          strokeColor: strokeColor,
                          isFraud: isFraud,
                          progress: _controller.value,
                        ),
                      );
                    },
                  ),
                ),
                const SizedBox(height: 24),
                Text(
                  widget.variant.serifHeadline,
                  textAlign: TextAlign.center,
                  style: AppText.sans(
                    fontSize: 28,
                    fontWeight: FontWeight.w700,
                    color: AppColors.ink,
                    letterSpacing: -0.5,
                  ),
                ),
                if (widget.title.trim() !=
                    widget.variant.serifHeadline.trim()) ...[
                  const SizedBox(height: 8),
                  Text(
                    widget.title,
                    textAlign: TextAlign.center,
                    style: AppText.sans(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: textTint,
                    ),
                  ),
                ],
                const SizedBox(height: 6),
                Text(
                  widget.subtitle,
                  textAlign: TextAlign.center,
                  style: AppText.mono(
                    fontSize: 11.5,
                    color: AppColors.inkSecondary,
                  ),
                ),
                // Retained semantic key for existing action label compatibility.
                Opacity(
                  opacity: 0.0,
                  child: Text(
                    widget.variant.stampLabel,
                    key: Key('rubber_stamp_label_${widget.variant.name}'),
                  ),
                ),
                const Spacer(),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.only(top: 14),
                  decoration: const BoxDecoration(
                    border: Border(top: BorderSide(color: AppColors.rule)),
                  ),
                  child: Column(
                    children: [
                      Text(
                        widget.footerText,
                        style: AppText.mono(
                          fontSize: 11.5,
                          color: AppColors.inkSecondary,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'TAP ANYWHERE TO CONTINUE',
                        style: AppText.indexLabel(
                          fontSize: 9.5,
                          color: AppColors.inkMuted,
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

class _SingleStrokeVeilPainter extends CustomPainter {
  const _SingleStrokeVeilPainter({
    required this.strokeColor,
    required this.isFraud,
    required this.progress,
  });

  final Color strokeColor;
  final bool isFraud;
  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    final ringPaint = Paint()
      ..color = strokeColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4
      ..strokeCap = StrokeCap.round;

    final glyphPaint = Paint()
      ..color = strokeColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final center = Offset(size.width / 2, size.height / 2);
    final radius = (size.width / 2) - 4;

    final ringT = Curves.easeOutCubic.transform((progress / 0.35).clamp(0.0, 1.0));
    final glyphT = Curves.easeOutCubic.transform(
      ((progress - 0.18) / 0.30).clamp(0.0, 1.0),
    );

    // Outer thin 1.4px circle stroke
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius),
      -math.pi / 2,
      2 * math.pi * ringT,
      false,
      ringPaint,
    );

    if (glyphT <= 0) return;

    if (!isFraud) {
      // Single clean check stroke
      final checkPath = Path()
        ..moveTo(size.width * 0.30, size.height * 0.52)
        ..lineTo(size.width * 0.44, size.height * 0.65)
        ..lineTo(size.width * 0.70, size.height * 0.37);
      for (final metric in checkPath.computeMetrics()) {
        canvas.drawPath(
          metric.extractPath(0, metric.length * glyphT),
          glyphPaint,
        );
      }
    } else {
      // Crisp vertical exclamation stroke + dot
      final stemPath = Path()
        ..moveTo(center.dx, size.height * 0.30)
        ..lineTo(center.dx, size.height * 0.57);
      for (final metric in stemPath.computeMetrics()) {
        canvas.drawPath(
          metric.extractPath(0, metric.length * glyphT),
          glyphPaint,
        );
      }
      if (glyphT > 0.7) {
        canvas.drawCircle(
          Offset(center.dx, size.height * 0.69),
          1.6,
          Paint()..color = strokeColor,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _SingleStrokeVeilPainter oldDelegate) {
    return oldDelegate.strokeColor != strokeColor ||
        oldDelegate.isFraud != isFraud ||
        oldDelegate.progress != progress;
  }
}
