import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../../core/theme/daylight_stone_theme.dart';
import '../../data/models/forum_report.dart';
import 'preview_evidence_frame.dart';

/// Opens a fullscreen zoomable lightbox using Flutter's built-in
/// [InteractiveViewer] (1x-4x pinch + double-tap) and [PageView] swipe.
Future<void> showEvidenceLightbox(
  BuildContext context, {
  required List<ForumAttachment> attachments,
  int initialIndex = 0,
}) {
  if (attachments.isEmpty) return Future.value();
  final safeIndex = initialIndex.clamp(0, attachments.length - 1);
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Close evidence preview',
    barrierColor: Colors.black.withValues(alpha: 0.92),
    transitionDuration: const Duration(milliseconds: 180),
    pageBuilder: (dialogContext, _, _) {
      return EvidenceLightboxScreen(
        attachments: attachments,
        initialIndex: safeIndex,
      );
    },
  );
}

/// Renders a single [ForumAttachment] cleanly across bundled asset, local file,
/// and remote HTTP(S) URL sources with loading and error fallbacks.
class ForumAttachmentImage extends StatelessWidget {
  const ForumAttachmentImage({
    super.key,
    required this.attachment,
    this.fit = BoxFit.cover,
  });

  final ForumAttachment attachment;
  final BoxFit fit;

  @override
  Widget build(BuildContext context) {
    Widget errorFallback(String reason) {
      return ColoredBox(
        color: AppColors.cardSubtle,
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.broken_image_outlined,
                  size: 22,
                  color: AppColors.inkMuted,
                ),
                const SizedBox(height: 4),
                Text(
                  reason,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: AppText.sans(
                    fontSize: 10.5,
                    color: AppColors.inkMuted,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    if (attachment.pathOrUrl.startsWith('preview://')) {
      return PreviewEvidenceFrame(
        uri: attachment.pathOrUrl,
        caption: attachment.caption,
        fit: fit,
      );
    }

    switch (attachment.sourceType) {
      case ForumAttachmentSourceType.asset:
        return Image.asset(
          attachment.pathOrUrl,
          fit: fit,
          errorBuilder: (_, _, _) => errorFallback('Demo asset missing'),
        );
      case ForumAttachmentSourceType.network:
        return Image.network(
          attachment.pathOrUrl,
          fit: fit,
          loadingBuilder: (context, child, loadingProgress) {
            if (loadingProgress == null) return child;
            return const ColoredBox(
              color: AppColors.cardSubtle,
              child: Center(
                child: SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ),
            );
          },
          errorBuilder: (_, _, _) => errorFallback('Image unavailable offline'),
        );
      case ForumAttachmentSourceType.file:
        final file = File(attachment.pathOrUrl);
        if (!file.existsSync()) {
          return errorFallback('Local file removed');
        }
        return Image.file(
          file,
          fit: fit,
          errorBuilder: (_, _, _) => errorFallback('Unreadable photo'),
        );
    }
  }
}

class EvidenceLightboxScreen extends StatefulWidget {
  const EvidenceLightboxScreen({
    super.key,
    required this.attachments,
    this.initialIndex = 0,
  });

  final List<ForumAttachment> attachments;
  final int initialIndex;

  @override
  State<EvidenceLightboxScreen> createState() => _EvidenceLightboxScreenState();
}

class _EvidenceLightboxScreenState extends State<EvidenceLightboxScreen> {
  late final PageController _pageController;
  late int _currentIndex;
  final Map<int, TransformationController> _zoomControllers = {};
  Offset? _doubleTapLocalPosition;
  bool _isZoomed = false;

  @override
  void initState() {
    super.initState();
    _currentIndex = widget.initialIndex.clamp(0, widget.attachments.length - 1);
    _pageController = PageController(initialPage: _currentIndex);
  }

  @override
  void dispose() {
    _pageController.dispose();
    for (final c in _zoomControllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  TransformationController _controllerForPage(int index) {
    return _zoomControllers.putIfAbsent(index, TransformationController.new);
  }

  void _syncZoomFlag(int index) {
    final scale = _controllerForPage(index).value.getMaxScaleOnAxis();
    final zoomed = scale > 1.05;
    if (zoomed != _isZoomed && mounted) {
      setState(() => _isZoomed = zoomed);
    }
  }

  void _handleDoubleTap(int index) {
    final controller = _controllerForPage(index);
    final currentScale = controller.value.getMaxScaleOnAxis();
    if (currentScale > 1.1) {
      controller.value = Matrix4.identity();
      _syncZoomFlag(index);
      return;
    }

    const targetScale = 2.5;
    final tap = _doubleTapLocalPosition ?? Offset.zero;
    final next = Matrix4.identity()
      ..translateByDouble(
        -tap.dx * (targetScale - 1),
        -tap.dy * (targetScale - 1),
        0,
        1,
      )
      ..scaleByDouble(targetScale, targetScale, 1.0, 1.0);
    controller.value = next;
    _syncZoomFlag(index);
  }

  @override
  Widget build(BuildContext context) {
    final active = widget.attachments[_currentIndex];
    final sourceBadge = switch (active.sourceType) {
      ForumAttachmentSourceType.asset => 'Demo Asset',
      ForumAttachmentSourceType.file => 'Local Photo',
      ForumAttachmentSourceType.network => 'Remote URL',
    };

    return Material(
      key: const Key('evidence_lightbox_screen'),
      color: Colors.black.withValues(alpha: 0.94),
      child: SafeArea(
        child: Stack(
          children: [
            PageView.builder(
              key: const Key('evidence_lightbox_pageview'),
              controller: _pageController,
              physics: _isZoomed
                  ? const NeverScrollableScrollPhysics()
                  : const PageScrollPhysics(),
              itemCount: widget.attachments.length,
              onPageChanged: (index) {
                setState(() {
                  _currentIndex = index;
                  _isZoomed =
                      _controllerForPage(index).value.getMaxScaleOnAxis() > 1.05;
                });
              },
              itemBuilder: (context, index) {
                final attachment = widget.attachments[index];
                final zoomController = _controllerForPage(index);
                return GestureDetector(
                  onDoubleTapDown: (details) {
                    _doubleTapLocalPosition = details.localPosition;
                  },
                  onDoubleTap: () => _handleDoubleTap(index),
                  child: Center(
                    child: InteractiveViewer(
                      key: Key('evidence_lightbox_interactive_$index'),
                      transformationController: zoomController,
                      minScale: 1.0,
                      maxScale: 4.0,
                      onInteractionEnd: (_) => _syncZoomFlag(index),
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: ForumAttachmentImage(
                          attachment: attachment,
                          fit: BoxFit.contain,
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
            Positioned(
              top: 12,
              left: 16,
              right: 12,
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.card.withValues(alpha: 0.92),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      '${_currentIndex + 1} / ${widget.attachments.length} · $sourceBadge',
                      style: AppText.mono(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: AppColors.ink,
                      ),
                    ),
                  ),
                  const Spacer(),
                  IconButton(
                    key: const Key('evidence_lightbox_close_button'),
                    tooltip: 'Close preview',
                    style: IconButton.styleFrom(
                      backgroundColor: Colors.black.withValues(alpha: 0.65),
                      foregroundColor: Colors.white,
                    ),
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
            ),
            Positioned(
              left: 16,
              right: 16,
              bottom: 16,
              child: Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: AppColors.card.withValues(alpha: 0.95),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (active.isSensitive)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 4),
                        child: Text(
                          'Sensitive Evidence · Redacted for Review',
                          style: AppText.sans(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: AppColors.cautionText,
                          ),
                        ),
                      ),
                    Text(
                      active.caption.trim().isNotEmpty
                          ? active.caption.trim()
                          : 'Submitted community evidence screenshot (pinch or double-tap to zoom)',
                      style: AppText.sans(
                        color: AppColors.ink,
                        fontSize: 13,
                        height: 1.35,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
