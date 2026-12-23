import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../core/theme/daylight_stone_theme.dart';
import '../../data/models/mule_graph.dart';

/// Compact horizontal mule-hop strip rendering linked cluster nodes & transfers
/// in Daylight Stone styling when `clusterNodes` / `clusterEdges` are present.
class MuleGraphCard extends StatelessWidget {
  const MuleGraphCard({
    super.key,
    required this.graph,
  });

  final MuleGraph graph;

  @override
  Widget build(BuildContext context) {
    if (graph.isEmpty) {
      return const SizedBox.shrink();
    }

    final nodeCount = math.max(1, graph.nodes.length);
    final canvasWidth = math.max(320.0, nodeCount * 164.0);

    return Container(
      key: const Key('verdict_mule_tape_card'),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.cardSubtle,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.hairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                'Mule Hop Trail',
                style: AppText.sans(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                  color: AppColors.ink,
                ),
              ),
              const Spacer(),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: AppColors.dangerBg,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  '${graph.nodes.length} nodes · ${graph.edges.length} hops',
                  style: AppText.mono(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w600,
                    color: AppColors.dangerText,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          SingleChildScrollView(
            key: const Key('verdict_mule_tape_scroll'),
            scrollDirection: Axis.horizontal,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
              decoration: BoxDecoration(
                color: AppColors.card,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppColors.hairline),
              ),
              child: SizedBox(
                height: 92,
                width: canvasWidth,
                child: CustomPaint(
                  painter: _MuleFlowPainter(graph: graph),
                ),
              ),
            ),
          ),
          if (graph.edges.isNotEmpty) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: graph.edges.map((edge) {
                final amt = edge.amountInr % 1 == 0
                    ? edge.amountInr.toInt().toString()
                    : edge.amountInr.toStringAsFixed(0);
                return Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.card,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: AppColors.hairline),
                  ),
                  child: Text(
                    '₹$amt → ${edge.to} (+${edge.deltaSec}s)',
                    style: AppText.mono(
                      fontSize: 10.5,
                      color: AppColors.inkSecondary,
                    ),
                  ),
                );
              }).toList(),
            ),
          ],
        ],
      ),
    );
  }
}

class _MuleFlowPainter extends CustomPainter {
  const _MuleFlowPainter({required this.graph});

  final MuleGraph graph;

  @override
  void paint(Canvas canvas, Size size) {
    final nodes = graph.nodes;
    if (nodes.isEmpty) return;

    const noteW = 108.0;
    const noteH = 50.0;
    const startX = 10.0;
    final stepX = nodes.length == 1
        ? 0.0
        : math.max(
            148.0,
            (size.width - startX * 2 - noteW) / (nodes.length - 1),
          );
    const noteTop = 22.0;

    final rects = <String, Rect>{};
    for (var i = 0; i < nodes.length; i++) {
      final left = startX + i * stepX;
      rects[nodes[i].id] = Rect.fromLTWH(left, noteTop, noteW, noteH);
    }

    final connectorPaint = Paint()
      ..color = AppColors.hairlineStrong
      ..strokeWidth = 1.2
      ..style = PaintingStyle.stroke;

    final arrowFill = Paint()
      ..color = AppColors.dangerText
      ..style = PaintingStyle.fill;

    for (final edge in graph.edges) {
      final fromRect = rects[edge.from];
      final toRect = rects[edge.to];
      if (fromRect == null || toRect == null) continue;

      final y = noteTop + noteH / 2;
      final start = Offset(fromRect.right + 2, y);
      final end = Offset(toRect.left - 4, y);
      if (end.dx <= start.dx) continue;

      canvas.drawLine(start, Offset(end.dx - 4, y), connectorPaint);

      final tip = Offset(end.dx, y);
      final arrow = Path()
        ..moveTo(tip.dx, tip.dy)
        ..lineTo(tip.dx - 6, tip.dy - 3.5)
        ..lineTo(tip.dx - 6, tip.dy + 3.5)
        ..close();
      canvas.drawPath(arrow, arrowFill);

      final amtLabel = edge.amountInr >= 1000
          ? '₹${(edge.amountInr / 1000).toStringAsFixed(edge.amountInr % 1000 == 0 ? 0 : 1)}k'
          : '₹${edge.amountInr.toInt()}';
      _paintText(
        canvas,
        '+${edge.deltaSec}s',
        Offset((start.dx + end.dx) / 2, y - 12),
        AppText.mono(
          fontSize: 9.5,
          fontWeight: FontWeight.w600,
          color: AppColors.dangerText,
        ),
        maxWidth: 64,
      );
      _paintText(
        canvas,
        amtLabel,
        Offset((start.dx + end.dx) / 2, y + 12),
        AppText.mono(
          fontSize: 9.5,
          color: AppColors.inkSecondary,
        ),
        maxWidth: 74,
      );
    }

    for (final node in nodes) {
      final rect = rects[node.id]!;
      final roleUpper = node.role.toUpperCase();
      final isFlagged = roleUpper.contains('EXIT') ||
          roleUpper.contains('MULE') ||
          roleUpper.contains('HUB');

      canvas.drawRRect(
        RRect.fromRectAndRadius(rect, const Radius.circular(10)),
        Paint()..color = isFlagged ? AppColors.dangerBg : AppColors.cardSubtle,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect, const Radius.circular(10)),
        Paint()
          ..color = isFlagged
              ? AppColors.dangerText.withValues(alpha: 0.45)
              : AppColors.hairlineStrong
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.0,
      );

      if (isFlagged) {
        _paintText(
          canvas,
          'Flagged',
          Offset(rect.center.dx, rect.top - 9),
          AppText.sans(
            fontSize: 9,
            fontWeight: FontWeight.w700,
            color: AppColors.dangerText,
          ),
          maxWidth: 64,
        );
      }

      _paintText(
        canvas,
        node.id.toUpperCase(),
        Offset(rect.center.dx, rect.top + 15),
        AppText.mono(
          fontSize: 10.5,
          fontWeight: FontWeight.w600,
          color: isFlagged ? AppColors.dangerText : AppColors.ink,
        ),
        maxWidth: noteW - 10,
      );
      _paintText(
        canvas,
        node.label,
        Offset(rect.center.dx, rect.top + 32),
        AppText.mono(
          fontSize: 9.5,
          color: AppColors.inkSecondary,
        ),
        maxWidth: noteW - 10,
      );
    }
  }

  void _paintText(
    Canvas canvas,
    String text,
    Offset center,
    TextStyle style, {
    required double maxWidth,
  }) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
      maxLines: 1,
      ellipsis: '…',
    )..layout(maxWidth: maxWidth);

    painter.paint(
      canvas,
      Offset(center.dx - painter.width / 2, center.dy - painter.height / 2),
    );
  }

  @override
  bool shouldRepaint(covariant _MuleFlowPainter oldDelegate) {
    return oldDelegate.graph != graph;
  }
}
