import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

@immutable
class NationalHelplineInfo {
  const NationalHelplineInfo({
    this.cybercrimeHelpline = '1930',
    this.portal = 'cybercrime.gov.in',
  });

  factory NationalHelplineInfo.fromJson(Map<String, dynamic> json) {
    return NationalHelplineInfo(
      cybercrimeHelpline:
          (json['cybercrimeHelpline'] ?? '1930').toString().trim(),
      portal: (json['portal'] ?? 'cybercrime.gov.in').toString().trim(),
    );
  }

  final String cybercrimeHelpline;
  final String portal;
}

@immutable
class BankHelplineEntry {
  const BankHelplineEntry({
    required this.bankName,
    required this.aliases,
    required this.callHelplines,
    required this.smsBlockNumbers,
    required this.dltTags,
    required this.verificationStatus,
  });

  factory BankHelplineEntry.fromJson(Map<String, dynamic> json) {
    List<String> strList(Object? raw) {
      if (raw is! List) return const [];
      return raw
          .map((e) => e.toString().trim())
          .where((e) => e.isNotEmpty)
          .toList(growable: false);
    }

    return BankHelplineEntry(
      bankName: (json['bankName'] ?? '').toString().trim(),
      aliases: strList(json['aliases']),
      callHelplines: strList(json['callHelplines']),
      smsBlockNumbers: strList(json['smsBlockNumbers']),
      dltTags: strList(json['dltTags']),
      verificationStatus:
          (json['verificationStatus'] ?? 'USER_CONFIRMED_SAMPLE')
              .toString()
              .trim(),
    );
  }

  final String bankName;
  final List<String> aliases;
  final List<String> callHelplines;
  final List<String> smsBlockNumbers;
  final List<String> dltTags;
  final String verificationStatus;

  List<String> get allVerifiedNumbers => [
        ...callHelplines,
        ...smsBlockNumbers,
      ];

  bool matchesBankName(String? claimedBank) {
    final norm = BankHelplineRegistry.normalizeBankToken(claimedBank);
    if (norm.isEmpty) return false;
    if (BankHelplineRegistry.normalizeBankToken(bankName) == norm) {
      return true;
    }
    for (final alias in aliases) {
      if (BankHelplineRegistry.normalizeBankToken(alias) == norm) {
        return true;
      }
    }
    return false;
  }

  bool containsPhoneNumber(String candidateDigits) {
    final normCandidate = BankHelplineRegistry.normalizeNumber(candidateDigits);
    if (normCandidate.isEmpty) return false;
    for (final numStr in allVerifiedNumbers) {
      if (BankHelplineRegistry.normalizeNumber(numStr) == normCandidate) {
        return true;
      }
    }
    return false;
  }
}

/// Offline helpline registry loaded strictly from bundled `assets/data/bank_helplines.json`.
///
/// Never invents or guesses numbers for unlisted banks.
class BankHelplineRegistry {
  const BankHelplineRegistry({
    required this.lastUpdatedNote,
    required this.national,
    required this.banks,
  });

  static const String assetPath = 'assets/data/bank_helplines.json';
  static const String statusNotInRegistry = 'BANK_NOT_IN_REGISTRY';
  static const String statusUnknownBank = 'UNKNOWN_BANK';

  final String lastUpdatedNote;
  final NationalHelplineInfo national;
  final List<BankHelplineEntry> banks;

  factory BankHelplineRegistry.fromJson(Map<String, dynamic> json) {
    final nationalRaw = json['national'] is Map
        ? Map<String, dynamic>.from(json['national'] as Map)
        : const <String, dynamic>{};
    final rawBanks = json['banks'];
    final banks = <BankHelplineEntry>[];
    if (rawBanks is List) {
      for (final item in rawBanks.whereType<Map>()) {
        final entry = BankHelplineEntry.fromJson(
          Map<String, dynamic>.from(item),
        );
        if (entry.bankName.isNotEmpty) {
          banks.add(entry);
        }
      }
    }
    return BankHelplineRegistry(
      lastUpdatedNote: (json['lastUpdatedNote'] ??
              'Re-verify bank helpline numbers periodically against official bank websites or the back of your debit card.')
          .toString()
          .trim(),
      national: NationalHelplineInfo.fromJson(nationalRaw),
      banks: List.unmodifiable(banks),
    );
  }

  /// Synchronous offline seed matching `assets/data/bank_helplines.json` for pure unit tests.
  factory BankHelplineRegistry.defaultSeed() {
    return const BankHelplineRegistry(
      lastUpdatedNote:
          'Verified against user-confirmed samples. Re-verify numbers periodically against official bank websites or the back of your debit card.',
      national: NationalHelplineInfo(
        cybercrimeHelpline: '1930',
        portal: 'cybercrime.gov.in',
      ),
      banks: [
        BankHelplineEntry(
          bankName: 'SBI',
          aliases: ['SBI', 'STATE BANK OF INDIA', 'SBIUPI', 'CBSSBI'],
          callHelplines: ['1800111109', '18001234'],
          smsBlockNumbers: [],
          dltTags: ['SBIUPI', 'CBSSBI', 'SBIINB', 'SBIPSG'],
          verificationStatus: 'USER_CONFIRMED_SAMPLE',
        ),
        BankHelplineEntry(
          bankName: 'CanaraBank',
          aliases: ['CANARABANK', 'CANARA BANK', 'CANARA', 'CANBNK'],
          callHelplines: [],
          smsBlockNumbers: ['9901771222'],
          dltTags: ['CANBNK', 'CANARA'],
          verificationStatus: 'USER_CONFIRMED_SAMPLE',
        ),
      ],
    );
  }

  static Future<BankHelplineRegistry> load({AssetBundle? bundle}) async {
    try {
      final raw = await (bundle ?? rootBundle).loadString(assetPath);
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        return BankHelplineRegistry.fromJson(
          Map<String, dynamic>.from(decoded),
        );
      }
    } catch (_) {
      // Safe deterministic fallback if called in an isolated environment without assets.
    }
    return BankHelplineRegistry.defaultSeed();
  }

  BankHelplineEntry? lookupBank(String? bankName) {
    if (bankName == null || bankName.trim().isEmpty) return null;
    for (final bank in banks) {
      if (bank.matchesBankName(bankName)) {
        return bank;
      }
    }
    return null;
  }

  static String normalizeBankToken(String? raw) {
    if (raw == null) return '';
    return raw.replaceAll(RegExp(r'[^A-Za-z0-9]'), '').toUpperCase();
  }

  /// Normalizes phone/toll-free numbers cleanly while preserving `1800...` / `1930`.
  static String normalizeNumber(String raw) {
    var digits = raw.replaceAll(RegExp(r'\D'), '');
    if (digits.isEmpty) return '';
    if (digits.length == 12 && digits.startsWith('91')) {
      digits = digits.substring(2);
    } else if (digits.length == 11 && digits.startsWith('0')) {
      digits = digits.substring(1);
    }
    return digits;
  }
}
