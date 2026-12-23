import 'package:flutter/foundation.dart';

enum OccupationCategory {
  shopFood('SHOP_FOOD', 'Shop / Food'),
  friendFamily('FRIEND_FAMILY', 'Friend / Family'),
  deliveryService('DELIVERY_SERVICE', 'Delivery / Service'),
  suspicious('SUSPICIOUS', 'Suspicious');

  const OccupationCategory(this.wireValue, this.label);
  final String wireValue;
  final String label;
}

/// Post-debit transaction classification tag sent to `POST /v1/tags`.
@immutable
class OccupationTag {
  const OccupationTag({
    required this.txId,
    required this.utr,
    required this.payeeVpa,
    required this.amountInr,
    required this.category,
    this.note = '',
    required this.timestamp,
  });

  final String txId;
  final String utr;
  final String payeeVpa;
  final double amountInr;
  final OccupationCategory category;
  final String note;
  final DateTime timestamp;

  Map<String, dynamic> toJson() => {
        'tx_id': txId,
        'utr': utr,
        'payee_vpa': payeeVpa,
        'amount_inr': amountInr % 1 == 0 ? amountInr.toInt() : amountInr,
        'category': category.wireValue,
        'note': note,
        'timestamp': timestamp.toIso8601String(),
      };
}

/// Result from `Test Connection` against `GET /v1/health` (or ping fallback).
@immutable
class HealthCheckResult {
  const HealthCheckResult({
    required this.isHealthy,
    required this.latencyMs,
    required this.message,
    this.usedFallbackPing = false,
  });

  final bool isHealthy;
  final double latencyMs;
  final String message;
  final bool usedFallbackPing;
}
