import 'dart:ui';

import 'package:material_ui/material_ui.dart';

import '../../core/theme/daylight_stone_theme.dart';
import '../../data/models/forum_report.dart';
import 'evidence_lightbox.dart';

/// Clean horizontal evidence strip used inside Thread Detail and Report Composer.
/// Sensitive attachments blur cleanly with `"Sensitive · Tap to view"` until tapped.
class AttachmentStrip extends StatefulWidget {
  const AttachmentStrip({
    super.key,
    required this.attachments,
    this.thumbWidth = 122,
    this.thumbHeight = 88,
    this.onRemoveAt,
  });

  final List<ForumAttachment> attachments;
  final double thumbWidth;
  final double thumbHeight;
  final void Function(int index)? onRemoveAt;

  @override
  State<AttachmentStrip> createState() => _AttachmentStripState();
}

class _AttachmentStripState extends State<AttachmentStrip> {
  final Set<String> _revealedIds = <String>{};

  @override
  Widget build(BuildContext context) {
    if (widget.attachments.isEmpty) return const SizedBox.shrink();

    return SizedBox(
      height: widget.thumbHeight,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: widget.attachments.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (context, index) {
          final attachment = widget.attachments[index];
          final needsReveal =
              attachment.isSensitive && !_revealedIds.contains(attachment.id);

          return Stack(
            clipBehavior: Clip.none,
            children: [
              InkWell(
                key: Key('forum_attachment_thumb_${attachment.id}'),
                borderRadius: BorderRadius.circular(12),
                onTap: () {
                  if (needsReveal) {
                    setState(() => _revealedIds.add(attachment.id));
                    return;
                  }
                  showEvidenceLightbox(
                    context,
                    attachments: widget.attachments,
                    initialIndex: index,
                  );
                },
                child: Container(
                  width: widget.thumbWidth,
                  height: widget.thumbHeight,
                  decoration: BoxDecoration(
                    color: AppColors.cardSubtle,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: AppColors.hairline, width: 1),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      if (needsReveal)
                        ImageFiltered(
                          imageFilter: ImageFilter.blur(
                            sigmaX: 10,
                            sigmaY: 10,
                          ),
                          child: ForumAttachmentImage(attachment: attachment),
                        )
                      else
                        ForumAttachmentImage(attachment: attachment),
                      if (needsReveal)
                        ColoredBox(
                          color: AppColors.card.withValues(alpha: 0.72),
                          child: Center(
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 6),
                              child: Text(
                                'Sensitive · Tap to view',
                                textAlign: TextAlign.center,
                                style: AppText.sans(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.ink,
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              if (widget.onRemoveAt != null)
                Positioned(
                  top: 4,
                  right: 4,
                  child: InkWell(
                    key: Key('forum_attachment_remove_$index'),
                    onTap: () => widget.onRemoveAt!(index),
                    borderRadius: BorderRadius.circular(999),
                    child: Container(
                      padding: const EdgeInsets.all(4),
                      decoration: BoxDecoration(
                        color: AppColors.card.withValues(alpha: 0.92),
                        shape: BoxShape.circle,
                        border: Border.all(color: AppColors.hairlineStrong),
                      ),
                      child: const Icon(
                        Icons.close_rounded,
                        size: 12,
                        color: AppColors.ink,
                      ),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}
