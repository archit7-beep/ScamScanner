import 'package:flutter/foundation.dart';

/// Account vertex in a linked mule-cluster graph.
@immutable
class MuleClusterNode {
  const MuleClusterNode({
    required this.id,
    required this.label,
    required this.role,
  });

  final String id;
  final String label;
  final String role;

  Map<String, dynamic> toJson() => {
        'id': id,
        'label': label,
        'role': role,
      };
}

/// Directed money-flow hop between two mule cluster vertices.
@immutable
class MuleClusterEdge {
  const MuleClusterEdge({
    required this.from,
    required this.to,
    required this.amountInr,
    required this.deltaSec,
  });

  final String from;
  final String to;
  final double amountInr;
  final int deltaSec;

  Map<String, dynamic> toJson() => {
        'from': from,
        'to': to,
        'amount_inr': amountInr % 1 == 0 ? amountInr.toInt() : amountInr,
        'delta_sec': deltaSec,
      };
}

/// Linked mule account mini-graph attached to medium/high-risk verdicts.
@immutable
class MuleGraph {
  const MuleGraph({
    this.nodes = const [],
    this.edges = const [],
  });

  static const empty = MuleGraph();

  final List<MuleClusterNode> nodes;
  final List<MuleClusterEdge> edges;

  bool get isEmpty => nodes.isEmpty && edges.isEmpty;
  bool get isNotEmpty => !isEmpty;
}
