import 'package:flutter/foundation.dart';

/// Device and situational context flags attached to a transaction check.
@immutable
class AnalyzeContext {
  const AnalyzeContext({
    this.isActiveCall = false,
    this.simChanged24h = false,
    this.isNewDevice = false,
    this.clientCity = 'Pune',
    this.stopSwitchActive = false,
  });

  final bool isActiveCall;
  final bool simChanged24h;
  final bool isNewDevice;
  final String clientCity;
  final bool stopSwitchActive;

  factory AnalyzeContext.fromJson(Map<String, dynamic> json) {
    return AnalyzeContext(
      isActiveCall: json['is_active_call'] == true || json['isActiveCall'] == true,
      simChanged24h:
          json['sim_changed_24h'] == true || json['simChanged24h'] == true,
      isNewDevice: json['is_new_device'] == true || json['isNewDevice'] == true,
      clientCity: (json['client_city'] ?? json['clientCity'] ?? 'Pune').toString(),
      stopSwitchActive:
          json['stop_switch_active'] == true || json['stopSwitchActive'] == true,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'is_active_call': isActiveCall,
      'sim_changed_24h': simChanged24h,
      'is_new_device': isNewDevice,
      'client_city': clientCity,
      'stop_switch_active': stopSwitchActive,
    };
  }

  AnalyzeContext copyWith({
    bool? isActiveCall,
    bool? simChanged24h,
    bool? isNewDevice,
    String? clientCity,
    bool? stopSwitchActive,
  }) {
    return AnalyzeContext(
      isActiveCall: isActiveCall ?? this.isActiveCall,
      simChanged24h: simChanged24h ?? this.simChanged24h,
      isNewDevice: isNewDevice ?? this.isNewDevice,
      clientCity: clientCity ?? this.clientCity,
      stopSwitchActive: stopSwitchActive ?? this.stopSwitchActive,
    );
  }
}

/// Client payload sent to `POST /v1/analyze` (or matched locally in Mock Mode).
@immutable
class AnalyzeRequest {
  const AnalyzeRequest({
    required this.txId,
    required this.rawUri,
    required this.payeeVpa,
    required this.untrustedPn,
    required this.amountInr,
    required this.txnType,
    this.mcc = '',
    this.signaturePresent = false,
    this.callerSource = 'MANUAL_PASTE',
    this.context = const AnalyzeContext(),
    required this.timestamp,
  });

  final String txId;
  final String rawUri;
  final String payeeVpa;
  final String untrustedPn;
  final double amountInr;
  final String txnType;
  final String mcc;
  final bool signaturePresent;
  final String callerSource;
  final AnalyzeContext context;
  final DateTime timestamp;

  /// Serializes to the ScamScanner backend `FraudFirewallRequest` JSON shape.
  Map<String, dynamic> toJson() {
    final normalizedUri = rawUri.trim().isNotEmpty
        ? rawUri.trim()
        : (payeeVpa.trim().isNotEmpty
            ? 'upi://pay?pa=${Uri.encodeComponent(payeeVpa.trim())}'
            : '');
    return {
      'upi_uri': normalizedUri,
      if (txId.trim().isNotEmpty) 'transaction_id': txId.trim(),
      if (amountInr > 0)
        'amount': amountInr % 1 == 0 ? amountInr.toInt() : amountInr,
      'intent_source':
          callerSource.trim().isNotEmpty ? callerSource.trim() : 'unknown',
      'sim_changed_24h': context.simChanged24h,
      'is_new_device': context.isNewDevice,
      'is_odd_hour': timestamp.hour >= 1 && timestamp.hour <= 4,
    };
  }

  AnalyzeRequest copyWith({
    String? txId,
    String? rawUri,
    String? payeeVpa,
    String? untrustedPn,
    double? amountInr,
    String? txnType,
    String? mcc,
    bool? signaturePresent,
    String? callerSource,
    AnalyzeContext? context,
    DateTime? timestamp,
  }) {
    return AnalyzeRequest(
      txId: txId ?? this.txId,
      rawUri: rawUri ?? this.rawUri,
      payeeVpa: payeeVpa ?? this.payeeVpa,
      untrustedPn: untrustedPn ?? this.untrustedPn,
      amountInr: amountInr ?? this.amountInr,
      txnType: txnType ?? this.txnType,
      mcc: mcc ?? this.mcc,
      signaturePresent: signaturePresent ?? this.signaturePresent,
      callerSource: callerSource ?? this.callerSource,
      context: context ?? this.context,
      timestamp: timestamp ?? this.timestamp,
    );
  }
}
