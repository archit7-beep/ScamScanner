import 'package:flutter/foundation.dart';

import '../../data/models/models.dart';
import '../parsers/sms_parser.dart';
import 'bank_helpline_registry.dart';
import 'recovery_models.dart';

enum SmsSenderSource {
  dltHeader('DLT_HEADER', 'DLT Header'),
  tenDigitNumber('TEN_DIGIT_NUMBER', '10-Digit No.'),
  whatsappEmail('WHATSAPP_EMAIL', 'WhatsApp/Email'),
  unknown('UNKNOWN', 'Not Sure');

  const SmsSenderSource(this.wireValue, this.label);
  final String wireValue;
  final String label;
}

enum SmsAuthenticityStatus {
  consistentFormat(
    'CONSISTENT_FORMAT',
    'Consistent Bank Format — Not Proof of Delivery',
  ),
  verifyManually('VERIFY_MANUALLY', 'Verify Manually'),
  likelySpoofed('LIKELY_SPOOFED', 'Likely Spoofed');

  const SmsAuthenticityStatus(this.wireValue, this.headline);
  final String wireValue;
  final String headline;
}

enum SmsHighlightKind {
  normal,
  verifiedHelpline,
  suspiciousCallback,
  suspiciousLink,
  matchedUtr,
}

@immutable
class SmsHighlightSpan {
  const SmsHighlightSpan({
    required this.text,
    required this.kind,
  });

  final String text;
  final SmsHighlightKind kind;
}

@immutable
class SmsAuthenticityResult {
  const SmsAuthenticityResult({
    required this.status,
    required this.headline,
    required this.disclaimer,
    required this.registryStatus,
    required this.senderSource,
    required this.scoreBreakdown,
    required this.highlightSpans,
    this.matchedBankEntry,
    this.extractedCallbackNumbers = const [],
    this.verifiedCallbacks = const [],
    this.suspiciousCallbacks = const [],
    this.suspiciousUrls = const [],
    this.accountMismatch = false,
    this.expectedYddd,
    this.ydddMatched,
  });

  final SmsAuthenticityStatus status;
  final String headline;
  final String disclaimer;
  final String registryStatus;
  final SmsSenderSource senderSource;
  final ScoreBreakdown scoreBreakdown;
  final List<SmsHighlightSpan> highlightSpans;
  final BankHelplineEntry? matchedBankEntry;
  final List<String> extractedCallbackNumbers;
  final List<String> verifiedCallbacks;
  final List<String> suspiciousCallbacks;
  final List<String> suspiciousUrls;
  final bool accountMismatch;
  final String? expectedYddd;
  final bool? ydddMatched;
}

@immutable
class SmsSenderHint {
  const SmsSenderHint({
    required this.source,
    required this.headerLabel,
  });

  final SmsSenderSource source;
  final String headerLabel;
}

/// Pure-Dart post-debit SMS authenticity analyzer.
///
/// Outputs transparent `ScoreBreakdown` factors and semantic inline highlight spans
/// without inventing bank helplines or claiming carrier delivery proof.
class SmsAuthenticityChecker {
  const SmsAuthenticityChecker._();

  static const int _baseScore = 15;

  static final RegExp _dltHeaderRegex = RegExp(
    r'^(?:[A-Za-z]{2}-)?([A-Za-z0-9]{4,10})(?:-[SPGT])?$',
  );
  static final RegExp _callbackExtractRegex = RegExp(
    r'(?:call|contact|help(?:line)?|services?|support|report\s+to|sms\s+(?:\w+\s+){0,3}to)\s*[-:]*\s*(\+?\d[\d\s-]{2,15}\d)',
    caseSensitive: false,
  );
  static final RegExp _urlOrApkRegex = RegExp(
    r'''((?:https?://|www\.|(?:bit\.ly|tinyurl\.com|is\.gd|rb\.gy|t\.co|cutt\.ly|shorturl\.at|rebrand\.ly)/)[^\s<>()]+|\b[A-Za-z0-9._-]+\.apk\b)''',
    caseSensitive: false,
  );
  static final RegExp _panicSocialRegex = RegExp(
    r'\b(?:anydesk|teamviewer|quicksupport|rustdesk|share\s+otp|enter\s+otp|send\s+otp|click\s+(?:here\s+)?to\s+cancel|reverse\s+now|refund\s+link|account\s+suspended)\b',
    caseSensitive: false,
  );

  /// Attempts to infer sender source from the top 1-2 lines of screenshot OCR.
  static SmsSenderHint? inferSenderHeaderHint(List<String> ocrLines) {
    if (ocrLines.isEmpty) return null;
    for (final rawLine in ocrLines.take(2)) {
      final line = rawLine.trim();
      if (line.isEmpty || line.length > 36) continue;
      final lower = line.toLowerCase();
      if (lower.contains('whatsapp') || line.contains('@')) {
        return SmsSenderHint(
          source: SmsSenderSource.whatsappEmail,
          headerLabel: line,
        );
      }
      final digitsOnly = line.replaceAll(RegExp(r'[\s\-+()]'), '');
      if (RegExp(r'^(?:91)?[6-9]\d{9}$').hasMatch(digitsOnly)) {
        return SmsSenderHint(
          source: SmsSenderSource.tenDigitNumber,
          headerLabel: line,
        );
      }
      if (RegExp(r'^[A-Za-z]{2}-[A-Za-z0-9]{4,9}(?:-[SPGT])?$').hasMatch(line) ||
          (line == line.toUpperCase() &&
              _dltHeaderRegex.hasMatch(line) &&
              RegExp(r'(?:SBI|CAN|HDFC|ICICI|AXIS|BNK|UPI|PAY)', caseSensitive: false)
                  .hasMatch(line))) {
        return SmsSenderHint(
          source: SmsSenderSource.dltHeader,
          headerLabel: line,
        );
      }
    }
    return null;
  }

  static SmsAuthenticityResult evaluate({
    required String rawSmsText,
    required ParsedSmsDebit parsedDebit,
    required BankHelplineRegistry registry,
    SmsSenderSource senderSource = SmsSenderSource.unknown,
    List<SavedAccountSuffix> savedSuffixes = const [],
    List<ForumReport> forumReports = const [],
  }) {
    final factors = <ScoreFactor>[];
    final bankEntry = registry.lookupBank(parsedDebit.bankName);
    final claimedBank = parsedDebit.bankName?.trim() ?? '';
    final registryStatus = bankEntry != null
        ? bankEntry.verificationStatus
        : (claimedBank.isNotEmpty
            ? BankHelplineRegistry.statusNotInRegistry
            : BankHelplineRegistry.statusUnknownBank);

    // 1. Source context factor.
    switch (senderSource) {
      case SmsSenderSource.dltHeader:
        factors.add(
          const ScoreFactor(
            id: 'SENDER_DLT_HEADER',
            category: ScoreFactorCategory.context,
            label: 'Sender reported as DLT bank header (still verify inside app)',
            rawSignal: 'source = DLT_HEADER',
            weightOrPoints: 10,
            direction: ScoreFactorDirection.decrease,
            source: ScoreFactorSource.localHeuristic,
          ),
        );
      case SmsSenderSource.tenDigitNumber:
        factors.add(
          const ScoreFactor(
            id: 'SENDER_TEN_DIGIT_NUMBER',
            category: ScoreFactorCategory.context,
            label: 'Personal 10-digit mobile number claiming to be a bank alert',
            rawSignal: 'source = TEN_DIGIT_NUMBER',
            weightOrPoints: 65,
            direction: ScoreFactorDirection.increase,
            source: ScoreFactorSource.localHeuristic,
          ),
        );
      case SmsSenderSource.whatsappEmail:
        factors.add(
          const ScoreFactor(
            id: 'SENDER_WHATSAPP_OR_EMAIL',
            category: ScoreFactorCategory.context,
            label: 'WhatsApp/Email alert posing as a bank debit SMS',
            rawSignal: 'source = WHATSAPP_EMAIL',
            weightOrPoints: 70,
            direction: ScoreFactorDirection.increase,
            source: ScoreFactorSource.localHeuristic,
          ),
        );
      case SmsSenderSource.unknown:
        factors.add(
          const ScoreFactor(
            id: 'SENDER_SOURCE_UNKNOWN',
            category: ScoreFactorCategory.context,
            label: 'Sender header unverified — confirm in official bank/UPI app',
            rawSignal: 'source = UNKNOWN',
            weightOrPoints: 10,
            direction: ScoreFactorDirection.increase,
            source: ScoreFactorSource.localHeuristic,
          ),
        );
    }

    // 2. Callback / BLOCKUPI helpline extraction & registry comparison.
    final extractedCallbacks = <({String raw, String normalized})>[];
    final seenCallbacks = <String>{};
    for (final match in _callbackExtractRegex.allMatches(rawSmsText)) {
      final rawMatch = match.group(1)?.trim() ?? '';
      final normalized = BankHelplineRegistry.normalizeNumber(rawMatch);
      if (normalized.length < 4) continue;
      // Ignore 12-digit UTR mistakenly captured by regex.
      if (normalized.length == 12 && normalized == parsedDebit.utr12) continue;
      if (seenCallbacks.add(normalized)) {
        extractedCallbacks.add((raw: rawMatch, normalized: normalized));
      }
    }

    final verifiedCallbacks = <String>[];
    final suspiciousCallbacks = <String>[];
    final highlightTargets = <({int start, int end, SmsHighlightKind kind})>[];

    for (final cb in extractedCallbacks) {
      final is1930 = cb.normalized == registry.national.cybercrimeHelpline;
      if (bankEntry != null) {
        if (is1930 || bankEntry.containsPhoneNumber(cb.normalized)) {
          verifiedCallbacks.add(cb.normalized);
          _recordTokenMatches(
            rawSmsText,
            cb.raw,
            SmsHighlightKind.verifiedHelpline,
            highlightTargets,
          );
        } else {
          suspiciousCallbacks.add(cb.normalized);
          _recordTokenMatches(
            rawSmsText,
            cb.raw,
            SmsHighlightKind.suspiciousCallback,
            highlightTargets,
          );
        }
      } else {
        // Bank not in offline registry: NEVER mark fake on helpline alone unless
        // it asks the victim to call a personal 10-digit mobile number.
        final isTenDigitMobile = RegExp(r'^[6-9]\d{9}$').hasMatch(cb.normalized);
        if (isTenDigitMobile) {
          suspiciousCallbacks.add(cb.normalized);
          _recordTokenMatches(
            rawSmsText,
            cb.raw,
            SmsHighlightKind.suspiciousCallback,
            highlightTargets,
          );
        } else if (is1930) {
          verifiedCallbacks.add(cb.normalized);
          _recordTokenMatches(
            rawSmsText,
            cb.raw,
            SmsHighlightKind.verifiedHelpline,
            highlightTargets,
          );
        }
      }
    }

    if (bankEntry != null) {
      if (suspiciousCallbacks.isNotEmpty) {
        factors.add(
          ScoreFactor(
            id: 'SWAPPED_HELPLINE',
            category: ScoreFactorCategory.rule,
            label:
                'Callback/BLOCKUPI number does not match ${bankEntry.bankName} registry',
            rawSignal:
                'found ${suspiciousCallbacks.join(', ')} vs official ${bankEntry.allVerifiedNumbers.join(', ')}',
            weightOrPoints: 70,
            direction: ScoreFactorDirection.increase,
            source: ScoreFactorSource.localHeuristic,
          ),
        );
      } else if (verifiedCallbacks.isNotEmpty) {
        factors.add(
          ScoreFactor(
            id: 'VERIFIED_BANK_HELPLINE',
            category: ScoreFactorCategory.rule,
            label:
                'Helpline / BLOCKUPI matches ${bankEntry.bankName} offline seed (${bankEntry.verificationStatus})',
            rawSignal: verifiedCallbacks.join(', '),
            weightOrPoints: 5,
            direction: ScoreFactorDirection.decrease,
            source: ScoreFactorSource.localHeuristic,
          ),
        );
      }
    } else if (registryStatus == BankHelplineRegistry.statusNotInRegistry) {
      if (suspiciousCallbacks.isNotEmpty) {
        factors.add(
          ScoreFactor(
            id: 'SUSPICIOUS_MOBILE_CALLBACK',
            category: ScoreFactorCategory.rule,
            label:
                'Unlisted bank SMS asks to call a personal 10-digit mobile number',
            rawSignal: suspiciousCallbacks.join(', '),
            weightOrPoints: 55,
            direction: ScoreFactorDirection.increase,
            source: ScoreFactorSource.localHeuristic,
          ),
        );
      } else {
        factors.add(
          ScoreFactor(
            id: BankHelplineRegistry.statusNotInRegistry,
            category: ScoreFactorCategory.context,
            label:
                '$claimedBank is not in local helpline registry — verify on official app or card back',
            rawSignal: 'bank = $claimedBank (not in registry)',
            weightOrPoints: 20,
            direction: ScoreFactorDirection.increase,
            source: ScoreFactorSource.localHeuristic,
          ),
        );
      }
    }

    // 3. Saved (bank, last4) mismatch check.
    var accountMismatch = false;
    final smsAccountDigits =
        (parsedDebit.maskedAccount ?? '').replaceAll(RegExp(r'\D'), '');
    if (smsAccountDigits.length >= 3 && savedSuffixes.isNotEmpty) {
      final matchingBankSuffixes = savedSuffixes.where((suffix) {
        if (claimedBank.isEmpty) return true;
        if (suffix.normalizedBank ==
            BankHelplineRegistry.normalizeBankToken(claimedBank)) {
          return true;
        }
        return bankEntry?.matchesBankName(suffix.bankName) ?? false;
      }).toList();

      if (matchingBankSuffixes.isNotEmpty) {
        final matched = matchingBankSuffixes.any((suffix) {
          if (smsAccountDigits.length >= 4) {
            final smsLast4 =
                smsAccountDigits.substring(smsAccountDigits.length - 4);
            return smsLast4 == suffix.last4Digits;
          }
          return suffix.last4Digits.endsWith(smsAccountDigits);
        });
        if (matched) {
          factors.add(
            ScoreFactor(
              id: 'ACCOUNT_SUFFIX_MATCH',
              category: ScoreFactorCategory.behavior,
              label: 'Account suffix matches your saved bank last-4 digits',
              rawSignal: parsedDebit.maskedAccount ?? smsAccountDigits,
              weightOrPoints: 5,
              direction: ScoreFactorDirection.decrease,
              source: ScoreFactorSource.localHeuristic,
            ),
          );
        } else {
          accountMismatch = true;
          factors.add(
            ScoreFactor(
              id: 'ACCOUNT_SUFFIX_MISMATCH',
              category: ScoreFactorCategory.rule,
              label: 'Claimed bank account suffix does not match your saved last-4',
              rawSignal:
                  'SMS=${parsedDebit.maskedAccount} vs saved=${matchingBankSuffixes.map((e) => e.last4Digits).join('/')}',
              weightOrPoints: 40,
              direction: ScoreFactorDirection.increase,
              source: ScoreFactorSource.localHeuristic,
            ),
          );
        }
      }
    }

    // 4. Soft YDDD UTR/RRN structure check.
    String? expectedYddd;
    bool? ydddMatched;
    final utr = (parsedDebit.utr12 ?? '').trim();
    if (utr.length == 12) {
      _recordTokenMatches(
        rawSmsText,
        utr,
        SmsHighlightKind.matchedUtr,
        highlightTargets,
      );

      final isFabricatedPattern = _isFabricatedUtr(utr);
      final dayPart = int.tryParse(utr.substring(1, 4));
      final hasInvalidDayRange = dayPart != null && (dayPart == 0 || dayPart > 366);
      expectedYddd = computeYddd(parsedDebit.dateRaw);

      if (isFabricatedPattern) {
        ydddMatched = false;
        factors.add(
          ScoreFactor(
            id: 'FABRICATED_UTR_PATTERN',
            category: ScoreFactorCategory.rule,
            label: '12-digit reference matches a dummy/repeated digit pattern',
            rawSignal: utr,
            weightOrPoints: 60,
            direction: ScoreFactorDirection.increase,
            source: ScoreFactorSource.localHeuristic,
          ),
        );
      } else if (hasInvalidDayRange) {
        ydddMatched = false;
        factors.add(
          ScoreFactor(
            id: 'INVALID_UTR_DAY_CODE',
            category: ScoreFactorCategory.rule,
            label: '12-digit RRN contains invalid day-of-year segment ($dayPart)',
            rawSignal: utr,
            weightOrPoints: 40,
            direction: ScoreFactorDirection.increase,
            source: ScoreFactorSource.localHeuristic,
          ),
        );
      } else if (expectedYddd != null) {
        if (utr.startsWith(expectedYddd)) {
          ydddMatched = true;
          factors.add(
            ScoreFactor(
              id: 'UTR_YDDD_MATCH',
              category: ScoreFactorCategory.rule,
              label:
                  '12-digit ref prefix matches NPCI YDDD date pattern ($expectedYddd)',
              rawSignal: '$utr (${parsedDebit.dateRaw})',
              weightOrPoints: 5,
              direction: ScoreFactorDirection.decrease,
              source: ScoreFactorSource.localHeuristic,
            ),
          );
        } else {
          ydddMatched = false;
          factors.add(
            ScoreFactor(
              id: 'UTR_YDDD_SOFT_MISMATCH',
              category: ScoreFactorCategory.behavior,
              label:
                  'Ref prefix differs from YDDD ($expectedYddd) — advisory only (some IMPS/bank refs vary)',
              rawSignal: '$utr vs $expectedYddd',
              weightOrPoints: 12,
              direction: ScoreFactorDirection.increase,
              source: ScoreFactorSource.localHeuristic,
            ),
          );
        }
      }
    }

    // 5. Injected links, .apk downloads, OTP / remote access / panic reversal phrasing.
    final suspiciousUrls = <String>[];
    for (final match in _urlOrApkRegex.allMatches(rawSmsText)) {
      final token = (match.group(1) ?? '').trim();
      if (token.isNotEmpty) {
        suspiciousUrls.add(token);
        highlightTargets.add((
          start: match.start,
          end: match.end,
          kind: SmsHighlightKind.suspiciousLink,
        ));
      }
    }
    if (suspiciousUrls.isNotEmpty) {
      factors.add(
        ScoreFactor(
          id: 'INJECTED_LINK_OR_APK',
          category: ScoreFactorCategory.rule,
          label: 'Bank debit alerts do not include web shorteners or .apk links',
          rawSignal: suspiciousUrls.join(', '),
          weightOrPoints: 70,
          direction: ScoreFactorDirection.increase,
          source: ScoreFactorSource.localHeuristic,
        ),
      );
    }

    final panicMatches = _panicSocialRegex.allMatches(rawSmsText).toList();
    if (panicMatches.isNotEmpty) {
      for (final m in panicMatches) {
        highlightTargets.add((
          start: m.start,
          end: m.end,
          kind: SmsHighlightKind.suspiciousLink,
        ));
      }
      factors.add(
        ScoreFactor(
          id: 'PANIC_SOCIAL_ENGINEERING',
          category: ScoreFactorCategory.rule,
          label: 'Contains OTP theft, remote-access app, or panic-reversal wording',
          rawSignal: panicMatches.map((m) => m.group(0)).join(', '),
          weightOrPoints: 65,
          direction: ScoreFactorDirection.increase,
          source: ScoreFactorSource.localHeuristic,
        ),
      );
    }

    // 6. Recycled / duplicate UTR cross-check against Forum reports.
    if (utr.length == 12 && forumReports.isNotEmpty) {
      final matchedReport = _findRecycledForumUtr(utr, forumReports);
      if (matchedReport != null) {
        factors.add(
          ScoreFactor(
            id: 'RECYCLED_UTR_REPORTED',
            category: ScoreFactorCategory.community,
            label:
                'UTR matches an already reported scam report (${matchedReport.payeeVpa})',
            rawSignal: '${matchedReport.id}: ${matchedReport.utrMasked}',
            weightOrPoints: 60,
            direction: ScoreFactorDirection.increase,
            source: ScoreFactorSource.localHeuristic,
          ),
        );
      }
    }

    final unclamped = _baseScore +
        factors.fold<int>(0, (sum, factor) => sum + factor.signedPoints);
    final clampedTotal = unclamped.clamp(0, 100);
    final riskTier = RiskTier.fromScore(clampedTotal);

    final status = switch (riskTier) {
      RiskTier.low => SmsAuthenticityStatus.consistentFormat,
      RiskTier.medium => SmsAuthenticityStatus.verifyManually,
      RiskTier.high => SmsAuthenticityStatus.likelySpoofed,
    };

    final actionReason = switch (status) {
      SmsAuthenticityStatus.consistentFormat =>
        'Structure aligns with expected format, which does NOT prove real bank delivery or settlement.',
      SmsAuthenticityStatus.verifyManually =>
        'Verify inside your real banking or UPI app before dialing any number or acting.',
      SmsAuthenticityStatus.likelySpoofed =>
        'High-confidence spoof indicators detected — do NOT call numbers or tap links inside this message.',
    };

    final breakdown = ScoreBreakdown(
      baseScore: _baseScore,
      factors: List<ScoreFactor>.unmodifiable(factors),
      clampedTotal: clampedTotal,
      riskTier: riskTier,
      actionReason: actionReason,
      scoringSourceLabel: 'Local SMS Authenticity Check',
      isExactApiBreakdown: false,
      rawSignals: {
        'sender_source': senderSource.wireValue,
        'claimed_bank': claimedBank,
        'registry_status': registryStatus,
        'masked_account': parsedDebit.maskedAccount,
        'utr12': utr,
        'expected_yddd': expectedYddd,
        'yddd_matched': ydddMatched,
        'verified_callbacks': verifiedCallbacks,
        'suspicious_callbacks': suspiciousCallbacks,
        'suspicious_urls': suspiciousUrls,
      },
    );

    final disclaimer = bankEntry == null && claimedBank.isNotEmpty
        ? '$claimedBank is not in the local helpline registry. Verify numbers on the official $claimedBank app or the back of your debit card. ${registry.lastUpdatedNote}'
        : 'Confirm any debit inside your real bank/UPI app before calling or paying. ${registry.lastUpdatedNote}';

    return SmsAuthenticityResult(
      status: status,
      headline: status.headline,
      disclaimer: disclaimer,
      registryStatus: registryStatus,
      senderSource: senderSource,
      scoreBreakdown: breakdown,
      highlightSpans: _buildHighlightSpans(rawSmsText, highlightTargets),
      matchedBankEntry: bankEntry,
      extractedCallbackNumbers:
          extractedCallbacks.map((e) => e.normalized).toList(growable: false),
      verifiedCallbacks: List<String>.unmodifiable(verifiedCallbacks),
      suspiciousCallbacks: List<String>.unmodifiable(suspiciousCallbacks),
      suspiciousUrls: List<String>.unmodifiable(suspiciousUrls),
      accountMismatch: accountMismatch,
      expectedYddd: expectedYddd,
      ydddMatched: ydddMatched,
    );
  }

  /// Computes NPCI 4-digit `YDDD` prefix from SMS date strings (`14Dec26`, `21/10/2026`).
  static String? computeYddd(String? dateRaw) {
    if (dateRaw == null || dateRaw.trim().isEmpty) return null;
    final raw = dateRaw.trim();
    DateTime? parsed;

    final alphaMatch = RegExp(
      r'^(\d{1,2})([A-Za-z]{3})(\d{2,4})$',
    ).firstMatch(raw);
    if (alphaMatch != null) {
      final day = int.tryParse(alphaMatch.group(1)!);
      final mon = _monthMap[alphaMatch.group(2)!.toLowerCase()];
      var year = int.tryParse(alphaMatch.group(3)!);
      if (day != null && mon != null && year != null) {
        if (year < 100) year += 2000;
        parsed = DateTime(year, mon, day);
      }
    } else {
      final numericMatch = RegExp(
        r'^(\d{1,2})[/-](\d{1,2})[/-](\d{2,4})$',
      ).firstMatch(raw);
      if (numericMatch != null) {
        final day = int.tryParse(numericMatch.group(1)!);
        final mon = int.tryParse(numericMatch.group(2)!);
        var year = int.tryParse(numericMatch.group(3)!);
        if (day != null && mon != null && year != null) {
          if (year < 100) year += 2000;
          if (mon >= 1 && mon <= 12 && day >= 1 && day <= 31) {
            parsed = DateTime(year, mon, day);
          }
        }
      }
    }

    if (parsed == null) return null;
    final startOfYear = DateTime(parsed.year, 1, 1);
    final dayOfYear = parsed.difference(startOfYear).inDays + 1;
    final yearDigit = parsed.year % 10;
    return '$yearDigit${dayOfYear.toString().padLeft(3, '0')}';
  }

  static const Map<String, int> _monthMap = {
    'jan': 1,
    'feb': 2,
    'mar': 3,
    'apr': 4,
    'may': 5,
    'jun': 6,
    'jul': 7,
    'aug': 8,
    'sep': 9,
    'oct': 10,
    'nov': 11,
    'dec': 12,
  };

  static bool _isFabricatedUtr(String utr) {
    if (RegExp(r'^(\d)\1{11}$').hasMatch(utr)) return true;
    const fabricatedSequences = {
      '123456789012',
      '012345678901',
      '987654321098',
      '112233445566',
    };
    return fabricatedSequences.contains(utr);
  }

  static ForumReport? _findRecycledForumUtr(
    String utr12,
    List<ForumReport> reports,
  ) {
    final prefix = utr12.substring(0, 4);
    final suffix = utr12.substring(8, 12);
    for (final report in reports) {
      final masked = report.utrMasked.trim();
      if (masked.isEmpty) continue;
      final digits = masked.replaceAll(RegExp(r'\D'), '');
      if (digits.length == 12 && digits == utr12) {
        return report;
      }
      final maskMatch = RegExp(r'^(\d{4})\*+(\d{4})$').firstMatch(masked);
      if (maskMatch != null &&
          maskMatch.group(1) == prefix &&
          maskMatch.group(2) == suffix) {
        return report;
      }
    }
    return null;
  }

  static void _recordTokenMatches(
    String haystack,
    String token,
    SmsHighlightKind kind,
    List<({int start, int end, SmsHighlightKind kind})> targets,
  ) {
    if (token.isEmpty) return;
    final idx = haystack.indexOf(token);
    if (idx != -1) {
      targets.add((start: idx, end: idx + token.length, kind: kind));
    }
  }

  static List<SmsHighlightSpan> _buildHighlightSpans(
    String text,
    List<({int start, int end, SmsHighlightKind kind})> targets,
  ) {
    if (text.isEmpty || targets.isEmpty) {
      return [SmsHighlightSpan(text: text, kind: SmsHighlightKind.normal)];
    }

    final sorted = List.of(targets)..sort((a, b) => a.start.compareTo(b.start));
    final spans = <SmsHighlightSpan>[];
    var cursor = 0;

    for (final t in sorted) {
      if (t.start < cursor || t.end > text.length || t.end <= t.start) {
        continue;
      }
      if (t.start > cursor) {
        spans.add(
          SmsHighlightSpan(
            text: text.substring(cursor, t.start),
            kind: SmsHighlightKind.normal,
          ),
        );
      }
      spans.add(
        SmsHighlightSpan(
          text: text.substring(t.start, t.end),
          kind: t.kind,
        ),
      );
      cursor = t.end;
    }

    if (cursor < text.length) {
      spans.add(
        SmsHighlightSpan(
          text: text.substring(cursor),
          kind: SmsHighlightKind.normal,
        ),
      );
    }
    return spans;
  }
}
