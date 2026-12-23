import 'package:flutter/foundation.dart';

import '../parsers/sms_parser.dart';
import '../parsers/text_intelligence_extractor.dart';
import 'bank_helpline_registry.dart';

/// Optional local-only (bank, last 4 digits) pair — never stores full account
/// numbers, balances, or PINs.
@immutable
class SavedAccountSuffix {
  const SavedAccountSuffix({
    required this.id,
    required this.bankName,
    required this.last4Digits,
    required this.createdAt,
  });

  final String id;
  final String bankName;
  final String last4Digits;
  final DateTime createdAt;

  String get normalizedBank => BankHelplineRegistry.normalizeBankToken(bankName);

  Map<String, dynamic> toJson() => {
        'id': id,
        'bank_name': bankName,
        'last4_digits': last4Digits,
        'created_at': createdAt.toIso8601String(),
      };

  factory SavedAccountSuffix.fromJson(Map<String, dynamic> json) {
    final digitsOnly =
        (json['last4_digits'] ?? '').toString().replaceAll(RegExp(r'\D'), '');
    final trimmed4 = digitsOnly.length > 4
        ? digitsOnly.substring(digitsOnly.length - 4)
        : digitsOnly;
    return SavedAccountSuffix(
      id: (json['id'] ?? '').toString(),
      bankName: (json['bank_name'] ?? '').toString().trim(),
      last4Digits: trimmed4,
      createdAt: DateTime.tryParse((json['created_at'] ?? '').toString()) ??
          DateTime.fromMillisecondsSinceEpoch(0),
    );
  }
}

/// Locally persisted post-debit incident packet & checklist tracker.
@immutable
class RecoveryCase {
  const RecoveryCase({
    required this.id,
    required this.createdAt,
    required this.updatedAt,
    required this.rawSmsText,
    this.amountInr,
    this.utr12 = '',
    this.payeeName = '',
    this.payeeVpa = '',
    this.bankName,
    this.maskedAccount,
    this.dateRaw,
    this.screenshotPath,
    this.authenticityStatus = 'VERIFY_MANUALLY',
    this.dialed1930 = false,
    this.filedCybercrimePortal = false,
    this.contactedBank = false,
    this.postedForumWarning = false,
    this.ack1930Number = '',
    this.bankSrNumber = '',
    this.notes = '',
  });

  final String id;
  final DateTime createdAt;
  final DateTime updatedAt;
  final String rawSmsText;
  final double? amountInr;
  final String utr12;
  final String payeeName;
  final String payeeVpa;
  final String? bankName;
  final String? maskedAccount;
  final String? dateRaw;
  final String? screenshotPath;
  final String authenticityStatus;
  final bool dialed1930;
  final bool filedCybercrimePortal;
  final bool contactedBank;
  final bool postedForumWarning;
  final String ack1930Number;
  final String bankSrNumber;
  final String notes;

  int get completedChecklistCount =>
      (dialed1930 ? 1 : 0) +
      (filedCybercrimePortal ? 1 : 0) +
      (contactedBank ? 1 : 0) +
      (postedForumWarning ? 1 : 0);

  RecoveryCase copyWith({
    DateTime? updatedAt,
    String? rawSmsText,
    double? amountInr,
    String? utr12,
    String? payeeName,
    String? payeeVpa,
    String? bankName,
    String? maskedAccount,
    String? dateRaw,
    String? screenshotPath,
    String? authenticityStatus,
    bool? dialed1930,
    bool? filedCybercrimePortal,
    bool? contactedBank,
    bool? postedForumWarning,
    String? ack1930Number,
    String? bankSrNumber,
    String? notes,
  }) {
    return RecoveryCase(
      id: id,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      rawSmsText: rawSmsText ?? this.rawSmsText,
      amountInr: amountInr ?? this.amountInr,
      utr12: utr12 ?? this.utr12,
      payeeName: payeeName ?? this.payeeName,
      payeeVpa: payeeVpa ?? this.payeeVpa,
      bankName: bankName ?? this.bankName,
      maskedAccount: maskedAccount ?? this.maskedAccount,
      dateRaw: dateRaw ?? this.dateRaw,
      screenshotPath: screenshotPath ?? this.screenshotPath,
      authenticityStatus: authenticityStatus ?? this.authenticityStatus,
      dialed1930: dialed1930 ?? this.dialed1930,
      filedCybercrimePortal:
          filedCybercrimePortal ?? this.filedCybercrimePortal,
      contactedBank: contactedBank ?? this.contactedBank,
      postedForumWarning: postedForumWarning ?? this.postedForumWarning,
      ack1930Number: ack1930Number ?? this.ack1930Number,
      bankSrNumber: bankSrNumber ?? this.bankSrNumber,
      notes: notes ?? this.notes,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'created_at': createdAt.toIso8601String(),
        'updated_at': updatedAt.toIso8601String(),
        'raw_sms_text': rawSmsText,
        'amount_inr': amountInr,
        'utr12': utr12,
        'payee_name': payeeName,
        'payee_vpa': payeeVpa,
        'bank_name': bankName,
        'masked_account': maskedAccount,
        'date_raw': dateRaw,
        'screenshot_path': screenshotPath,
        'authenticity_status': authenticityStatus,
        'dialed_1930': dialed1930,
        'filed_cybercrime_portal': filedCybercrimePortal,
        'contacted_bank': contactedBank,
        'posted_forum_warning': postedForumWarning,
        'ack_1930_number': ack1930Number,
        'bank_sr_number': bankSrNumber,
        'notes': notes,
      };

  factory RecoveryCase.fromJson(Map<String, dynamic> json) {
    return RecoveryCase(
      id: (json['id'] ?? '').toString(),
      createdAt: DateTime.tryParse((json['created_at'] ?? '').toString()) ??
          DateTime.fromMillisecondsSinceEpoch(0),
      updatedAt: DateTime.tryParse((json['updated_at'] ?? '').toString()) ??
          DateTime.fromMillisecondsSinceEpoch(0),
      rawSmsText: (json['raw_sms_text'] ?? '').toString(),
      amountInr: (json['amount_inr'] as num?)?.toDouble(),
      utr12: (json['utr12'] ?? '').toString(),
      payeeName: (json['payee_name'] ?? '').toString(),
      payeeVpa: (json['payee_vpa'] ?? '').toString(),
      bankName: json['bank_name']?.toString(),
      maskedAccount: json['masked_account']?.toString(),
      dateRaw: json['date_raw']?.toString(),
      screenshotPath: json['screenshot_path']?.toString(),
      authenticityStatus:
          (json['authenticity_status'] ?? 'VERIFY_MANUALLY').toString(),
      dialed1930: json['dialed_1930'] == true,
      filedCybercrimePortal: json['filed_cybercrime_portal'] == true,
      contactedBank: json['contacted_bank'] == true,
      postedForumWarning: json['posted_forum_warning'] == true,
      ack1930Number: (json['ack_1930_number'] ?? '').toString(),
      bankSrNumber: (json['bank_sr_number'] ?? '').toString(),
      notes: (json['notes'] ?? '').toString(),
    );
  }
}

/// Lightweight local log of recent analyzed items for `/recovery` History tab.
@immutable
class ScanHistoryEntry {
  const ScanHistoryEntry({
    required this.id,
    required this.kind,
    required this.title,
    required this.subtitle,
    required this.riskScore,
    required this.createdAt,
    this.isSmsAlert = false,
  });

  final String id;
  /// One of `QR`, `SMS`, `URL`, `PDF`.
  final String kind;
  final String title;
  final String subtitle;
  final int riskScore;
  final DateTime createdAt;
  final bool isSmsAlert;

  Map<String, dynamic> toJson() => {
        'id': id,
        'kind': kind,
        'title': title,
        'subtitle': subtitle,
        'risk_score': riskScore,
        'created_at': createdAt.toIso8601String(),
        'is_sms_alert': isSmsAlert,
      };

  factory ScanHistoryEntry.fromJson(Map<String, dynamic> json) {
    return ScanHistoryEntry(
      id: (json['id'] ?? '').toString(),
      kind: (json['kind'] ?? 'QR').toString(),
      title: (json['title'] ?? '').toString(),
      subtitle: (json['subtitle'] ?? '').toString(),
      riskScore: (json['risk_score'] as num?)?.toInt() ?? 0,
      createdAt: DateTime.tryParse((json['created_at'] ?? '').toString()) ??
          DateTime.fromMillisecondsSinceEpoch(0),
      isSmsAlert: json['is_sms_alert'] == true,
    );
  }
}

/// Optional route payload passed when opening `/recovery`.
@immutable
class RecoveryRouteArgs {
  const RecoveryRouteArgs({
    this.rawText,
    this.parsedDebit,
    this.intelligence,
    this.screenshotPath,
    this.senderHeaderHint,
    this.fromShare = false,
    this.openSavedCases = false,
    this.initialTabIndex,
  });

  final String? rawText;
  final ParsedSmsDebit? parsedDebit;
  final TextIntelligenceResult? intelligence;
  final String? screenshotPath;
  final String? senderHeaderHint;
  final bool fromShare;
  final bool openSavedCases;
  final int? initialTabIndex;
}
