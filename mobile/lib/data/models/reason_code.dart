import 'package:flutter/foundation.dart';

/// Plain-English risk signal returned by the fraud scoring engine.
@immutable
class ReasonCode {
  const ReasonCode({
    required this.code,
    required this.label,
    required this.points,
  });

  final String code;
  final String label;
  final int points;

  Map<String, dynamic> toJson() => {
        'code': code,
        'label': label,
        'points': points,
      };
}
