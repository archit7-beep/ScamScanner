import '../../data/models/analyze_request.dart';
import 'sms_parser.dart';
import 'upi_uri_parser.dart';

enum ExtractedMessageType {
  upiUri('UPI_URI'),
  debitSms('DEBIT_SMS'),
  creditOrReminderIgnored('CREDIT_OR_REMINDER_IGNORED'),
  scamChatWithIdOrLink('SCAM_CHAT_WITH_ID_OR_LINK'),
  plainVpaOrPhone('PLAIN_VPA_OR_PHONE'),
  noSignalFound('NO_SIGNAL_FOUND');

  const ExtractedMessageType(this.wireValue);
  final String wireValue;
}

enum ExtractedCandidateKind {
  upiUri('UPI_URI', 'UPI Link'),
  vpa('VPA', 'UPI ID / VPA'),
  phone('PHONE', 'Phone Number'),
  url('URL', 'Web Link');

  const ExtractedCandidateKind(this.wireValue, this.label);
  final String wireValue;
  final String label;
}

/// Actionable payment identifier or web link extracted from noisy text.
class ExtractedCandidate {
  const ExtractedCandidate({
    required this.id,
    required this.kind,
    required this.displayLabel,
    required this.rawMatch,
    required this.normalizedUri,
    this.payeeVpa = '',
    this.payeeName = '',
    this.amountInr,
    this.mcc = '',
    this.signaturePresent = false,
    this.txnType = 'PAY',
    this.phoneNumber,
    this.isShortenerUrl = false,
  });

  final String id;
  final ExtractedCandidateKind kind;
  final String displayLabel;
  final String rawMatch;
  final String normalizedUri;
  final String payeeVpa;
  final String payeeName;
  final double? amountInr;
  final String mcc;
  final bool signaturePresent;
  final String txnType;
  final String? phoneNumber;
  final bool isShortenerUrl;

  bool get isPayableUpiCandidate => kind != ExtractedCandidateKind.url;

  AnalyzeRequest toAnalyzeRequest({
    required String txId,
    String callerSource = 'MANUAL_PASTE',
    AnalyzeContext context = const AnalyzeContext(),
    DateTime? timestamp,
  }) {
    return AnalyzeRequest(
      txId: txId,
      rawUri: normalizedUri,
      payeeVpa: payeeVpa,
      untrustedPn: payeeName,
      amountInr: amountInr ?? 0,
      txnType: txnType,
      mcc: mcc,
      signaturePresent: signaturePresent,
      callerSource: callerSource,
      context: context,
      timestamp: timestamp ?? DateTime.now(),
    );
  }
}

/// Full extraction payload produced by [TextIntelligenceExtractor].
class TextIntelligenceResult {
  const TextIntelligenceResult({
    required this.rawInput,
    required this.normalizedText,
    required this.classification,
    this.primaryCandidate,
    this.allCandidates = const [],
    this.amountsInr = const [],
    this.primaryAmountInr,
    this.balanceInr,
    this.utr12,
    this.payeeName,
    this.dateRaw,
    this.maskedAccount,
    this.bankName,
    this.vpaMaskedOrMissing = true,
    this.ignoredReason,
    this.extractionNotes = const [],
  });

  final String rawInput;
  final String normalizedText;
  final ExtractedMessageType classification;
  final ExtractedCandidate? primaryCandidate;
  final List<ExtractedCandidate> allCandidates;
  final List<double> amountsInr;
  final double? primaryAmountInr;
  final double? balanceInr;
  final String? utr12;
  final String? payeeName;
  final String? dateRaw;
  final String? maskedAccount;
  final String? bankName;
  final bool vpaMaskedOrMissing;
  final String? ignoredReason;
  final List<String> extractionNotes;

  bool get hasActionableCandidate => primaryCandidate != null;
  bool get hasMultipleCandidates => allCandidates.length > 1;
}

/// Unified message, link, SMS, and scam-chat extractor with NFKC/zero-width
/// normalization, negative filters, Indian currency parsing, and multi-candidate support.
class TextIntelligenceExtractor {
  const TextIntelligenceExtractor._();

  static const Set<String> _excludedEmailDomains = {
    'gmail.com',
    'yahoo.com',
    'yahoo.co.in',
    'outlook.com',
    'hotmail.com',
    'live.com',
    'icloud.com',
    'proton.me',
    'protonmail.com',
    'rediffmail.com',
    'aol.com',
    'zoho.com',
  };

  static const Set<String> _excludedWebTlds = {
    'com',
    'in',
    'org',
    'net',
    'co',
    'edu',
    'gov',
    'io',
    'info',
    'biz',
    'uk',
    'us',
    'me',
    'app',
    'dev',
    'ai',
  };

  static const Set<String> _shortenerHosts = {
    'bit.ly',
    'tinyurl.com',
    'is.gd',
    'rb.gy',
    't.co',
    'cutt.ly',
    'shorturl.at',
    'rebrand.ly',
    'goo.gl',
    'ow.ly',
    'tiny.cc',
  };

  static final List<({RegExp pattern, String reason})> _negativeFilters = [
    (
      pattern: RegExp(r'\bwill\s+be\s+debited\b', caseSensitive: false),
      reason: 'Pre-debit / upcoming debit reminder ("will be debited").',
    ),
    (
      pattern: RegExp(r'\bscheduled\b', caseSensitive: false),
      reason: 'Scheduled future debit or AutoPay reminder.',
    ),
    (
      pattern: RegExp(r'\bpre[\s\-]?debit\b', caseSensitive: false),
      reason: 'Pre-debit mandate notification.',
    ),
    (
      pattern: RegExp(r'\bmandate\s+created\b', caseSensitive: false),
      reason: 'Mandate creation notice rather than completed debit.',
    ),
    (
      pattern: RegExp(r'\bcredited\b', caseSensitive: false),
      reason: 'Credit alert ("credited"), not an outgoing debit.',
    ),
    (
      pattern: RegExp(
        r'\b(?:has\s+been\s+received|received\s+(?:in|to|from)\s+(?:your\s+)?a/?c|received\s+(?:INR|Rs\.?|₹)|(?:INR|Rs\.?|₹)\s*[0-9,.]+\s*received|amount\s+received|payment\s+received)\b',
        caseSensitive: false,
      ),
      reason: 'Incoming receipt notice ("received"), not an outgoing debit.',
    ),
    (
      pattern: RegExp(r'\botp\b', caseSensitive: false),
      reason: 'One-Time Password (OTP) message.',
    ),
    (
      pattern: RegExp(r'\bverification\s+code\b', caseSensitive: false),
      reason: 'Security verification code / OTP message.',
    ),
  ];

  // Supports normal spacing, missing spaces ("Rs.4500debited"), "debited by/for/of/with",
  // "Dr.", "txn of", and common UPI/IMPS transfer markers.
  static final RegExp _debitVerbRegex = RegExp(
    r'(?:(?<![A-Za-z])(?:debited(?:\s+(?:by|for|of|with))?|dr\.?(?=\s|$)|txn\s+of|sent(?:\s+to)?|paid(?:\s+to)?|transferred(?:\s+to)?|trf\s+to|spent|withdrawn|towards)(?![A-Za-z])|upi/dr/|imps/p2a/)',
    caseSensitive: false,
  );

  // Matches transaction amount directly following a debit keyword (optional currency prefix).
  static final RegExp _debitKeywordAmountRegex = RegExp(
    r'(?<![A-Za-z])(?:debited(?:\s+(?:by|for|of|with))?|dr\.?(?=\s)|paid(?:\s+to)?|sent(?:\s+to)?|transferred(?:\s+to)?|txn\s+of)\s*(?:INR|Rs\.?|₹)?\s*([0-9]+(?:,[0-9]+)*(?:\.[0-9]{1,2})?)(?![/-]\d)',
    caseSensitive: false,
  );

  static final RegExp _upiUriRegex = RegExp(
    r'upi://(?:pay|mandate|collect)[^\s<>"\x27]*',
    caseSensitive: false,
  );

  static final RegExp _httpUrlRegex = RegExp(
    r'https?://[^\s<>"\x27]+',
    caseSensitive: false,
  );

  static final RegExp _vpaCandidateRegex = RegExp(
    r'([a-zA-Z0-9._*-]{2,64}@[a-zA-Z0-9-]{2,32}(?:\.[a-zA-Z0-9-]{2,16})?)',
  );

  static final RegExp _phoneCandidateRegex = RegExp(
    r'(?<![0-9A-Za-z@.+/])(?:\+?91[\s\-]*|0[\s\-]*)?([6-9](?:[\s\-]?\d){9})(?![0-9])',
  );

  static final RegExp _amountPrefixRegex = RegExp(
    r'(?:INR|Rs\.?|₹)\s*([0-9]+(?:,[0-9]+)*(?:\.[0-9]{1,2})?)(?:\s*/-)?',
    caseSensitive: false,
  );

  static final RegExp _amountSuffixSlashDashRegex = RegExp(
    r'\b([0-9]+(?:,[0-9]+)*(?:\.[0-9]{1,2})?)\s*/-',
  );

  static final RegExp _balanceContextPrefixRegex = RegExp(
    r'(?:a/?c\s*bal(?:ance)?|avl\.?\s*bal(?:ance)?|available\s*bal(?:ance)?|closing\s*bal(?:ance)?|bal(?:ance)?)\s*(?:is|:|\-)?\s*$',
    caseSensitive: false,
  );

  static final RegExp _balanceValueRegex = RegExp(
    r'(?:a/?c\s*bal(?:ance)?|avl\.?\s*bal(?:ance)?|available\s*bal(?:ance)?|closing\s*bal(?:ance)?|bal(?:ance)?)\s*(?:is|:|\-)?\s*(?:INR|Rs\.?|₹)?\s*([0-9]+(?:,[0-9]+)*(?:\.[0-9]{1,2})?)',
    caseSensitive: false,
  );

  static final RegExp _anchoredUtrRegex = RegExp(
    r'(?:UTR|RRN|UPI\s*Ref(?:\s*No\.?)?|Ref\.?\s*No\.?|Refno|Ref\s*#|Txn\.?\s*ID|Transaction\s*ID)\s*[:#\-]?\s*(\d{12})(?!\d)',
    caseSensitive: false,
  );

  static final RegExp _bareUpiColonUtrRegex = RegExp(
    r'\bUPI\s*[:#-]\s*(\d{12})\b',
    caseSensitive: false,
  );

  static final RegExp _slashUtrRegex = RegExp(
    r'(?:UPI/DR/|IMPS/P2A/)\s*(\d{12})(?!\d)',
    caseSensitive: false,
  );

  static final RegExp _dateRawRegex = RegExp(
    r'\b(\d{1,2}[A-Za-z]{3}\d{2,4}|\d{1,2}[/-]\d{1,2}[/-]\d{2,4})\b',
  );

  static final RegExp _maskedAccountRegex = RegExp(
    r'(?:A/C|A/c|Acct|Account)\s*[:.]?\s*([X*]*\d{3,6})\b',
    caseSensitive: false,
  );

  static final RegExp _bankNameTrailingRegex = RegExp(
    r'[-–]\s*(SBI|HDFC(?:\s*Bank)?|CanaraBank|Canara\s*Bank|ICICI|Axis(?:\s*Bank)?|PNB|BOB|KOTAK|YESBANK|Yes\s*Bank|IndusInd|Federal|IDFC|BOI|UnionBank|IOB|[A-Za-z][A-Za-z0-9]{1,18}Bank)\s*[.]?$',
    caseSensitive: false,
  );

  static final List<RegExp> _helplineStripPatterns = [
    RegExp(r'\bcall[-:\s]*\d[\d\-]{3,}', caseSensitive: false),
    RegExp(r'\b(?:other\s+)?services[-:\s]*\d[\d\-]{3,}', caseSensitive: false),
    RegExp(r'\bSMS\s+[A-Za-z0-9_]+\s+to\s+\d{4,12}', caseSensitive: false),
    RegExp(r'\breport(?:\s+(?:it|fraud))?\s+(?:to|on|at)\s+\d{4,12}', caseSensitive: false),
    RegExp(r'(?<![0-9])(?:1800|1860)\d{4,10}(?![0-9])'),
    RegExp(r'(?<![0-9])1930(?![0-9])'),
  ];

  /// Strips zero-width obfuscation chars, standardizes NBSP & smart quotes,
  /// applies compatibility NFKC folding, and repairs wrapped URLs/VPAs.
  static String normalizeText(String raw) {
    if (raw.isEmpty) return '';

    final buffer = StringBuffer();
    for (final rune in raw.runes) {
      // Strip zero-width & soft hyphen obfuscation characters.
      if ((rune >= 0x200B && rune <= 0x200F) ||
          rune == 0x2060 ||
          rune == 0xFEFF ||
          rune == 0x00AD) {
        continue;
      }

      // Standardize non-breaking and typographic spaces to ASCII space.
      if (rune == 0x00A0 ||
          (rune >= 0x2000 && rune <= 0x200A) ||
          rune == 0x202F ||
          rune == 0x205F ||
          rune == 0x3000) {
        buffer.writeCharCode(0x20);
        continue;
      }

      // Smart quotes and dashes.
      if (rune == 0x2018 || rune == 0x2019 || rune == 0x201A) {
        buffer.write("'");
        continue;
      }
      if (rune == 0x201C || rune == 0x201D || rune == 0x201E) {
        buffer.write('"');
        continue;
      }
      if (rune == 0x2013 || rune == 0x2014 || rune == 0x2212) {
        buffer.write('-');
        continue;
      }

      // Fullwidth ASCII compatibility block (NFKC).
      if (rune >= 0xFF01 && rune <= 0xFF5E) {
        buffer.writeCharCode(rune - 0xFEE0);
        continue;
      }

      // Common Latin compatibility ligatures (NFKC).
      switch (rune) {
        case 0xFB00:
          buffer.write('ff');
          continue;
        case 0xFB01:
          buffer.write('fi');
          continue;
        case 0xFB02:
          buffer.write('fl');
          continue;
        case 0xFB03:
          buffer.write('ffi');
          continue;
        case 0xFB04:
          buffer.write('ffl');
          continue;
      }

      // Mathematical Alphanumeric Symbols (U+1D400..U+1D7FF) NFKC folding.
      final folded = _foldMathAlphanumeric(rune);
      if (folded != null) {
        buffer.writeCharCode(folded);
        continue;
      }

      buffer.writeCharCode(rune);
    }

    var text = buffer.toString().replaceAll('\r\n', '\n').replaceAll('\r', '\n');

    // Collapse awkward multi-line wraps inside UPI/HTTP URLs and around VPA '@'.
    var previous = '';
    final wrappedUrlPattern = RegExp(
      r'((?:upi://|https?://)[^\s\n]+)\n+[ \t]*([A-Za-z0-9._~:/?#\[\]@!$&()*+,;=%-]+)',
      caseSensitive: false,
    );
    while (text != previous) {
      previous = text;
      text = text.replaceAllMapped(
        wrappedUrlPattern,
        (m) => '${m.group(1)}${m.group(2)}',
      );
      text = text.replaceAllMapped(
        RegExp(r'([A-Za-z0-9._-]{2,64})[ \t]*\n[ \t]*(@[A-Za-z0-9.-]{2,32})'),
        (m) => '${m.group(1)}${m.group(2)}',
      );
      text = text.replaceAllMapped(
        RegExp(r'([A-Za-z0-9._-]{2,64}@)[ \t]*\n[ \t]*([A-Za-z0-9.-]{2,32})'),
        (m) => '${m.group(1)}${m.group(2)}',
      );
    }

    return text.trim();
  }

  static int? _foldMathAlphanumeric(int rune) {
    // Bold/Italic/Script/Fraktur/Monospace/Sans uppercase & lowercase blocks.
    const upperStarts = [
      0x1D400, 0x1D434, 0x1D468, 0x1D49C, 0x1D4D0, 0x1D504,
      0x1D538, 0x1D56C, 0x1D5A0, 0x1D5D4, 0x1D608, 0x1D63C, 0x1D670,
    ];
    const lowerStarts = [
      0x1D41A, 0x1D44E, 0x1D482, 0x1D4B6, 0x1D4EA, 0x1D51E,
      0x1D552, 0x1D586, 0x1D5BA, 0x1D5EE, 0x1D622, 0x1D656, 0x1D68A,
    ];
    const digitStarts = [
      0x1D7CE, 0x1D7D8, 0x1D7E2, 0x1D7EC, 0x1D7F6,
    ];

    for (final start in upperStarts) {
      if (rune >= start && rune < start + 26) {
        return 0x41 + (rune - start);
      }
    }
    for (final start in lowerStarts) {
      if (rune >= start && rune < start + 26) {
        return 0x61 + (rune - start);
      }
    }
    for (final start in digitStarts) {
      if (rune >= start && rune < start + 10) {
        return 0x30 + (rune - start);
      }
    }
    return null;
  }

  /// Extracts all actionable payment/link/SMS intelligence cleanly without throwing.
  static TextIntelligenceResult extract(String rawInput) {
    final normalized = normalizeText(rawInput);
    if (normalized.isEmpty) {
      return TextIntelligenceResult(
        rawInput: rawInput,
        normalizedText: normalized,
        classification: ExtractedMessageType.noSignalFound,
        ignoredReason: 'Input text is empty.',
      );
    }

    final notes = <String>[];
    if (normalized != rawInput.trim()) {
      notes.add('Normalized hidden characters / formatting before parsing.');
    }

    final amounts = extractAllAmounts(normalized);
    final primaryAmount = amounts.isNotEmpty ? amounts.first : null;
    final balanceInr = _extractBalanceInr(normalized);
    final utr12 = extractAnchoredUtr12(normalized);
    final dateRaw = _extractDateRaw(normalized);
    final maskedAccount = _extractMaskedAccount(normalized);
    final bankName = _extractBankName(normalized);
    final scrubbedForPhonesAndPayee = _stripHelplineClauses(normalized);

    // Check negative filters for non-debit SMS reminders / credits / OTPs.
    String? ignoredReason;
    for (final filter in _negativeFilters) {
      if (filter.pattern.hasMatch(normalized)) {
        ignoredReason = filter.reason;
        break;
      }
    }

    // Also treat standalone incoming "received" alerts (without any debit verb) cleanly.
    if (ignoredReason == null &&
        RegExp(r'\breceived\b', caseSensitive: false).hasMatch(normalized) &&
        !_debitVerbRegex.hasMatch(normalized)) {
      ignoredReason =
          'Incoming receipt message ("received"), not an outgoing debit.';
    }

    final hasDebitVerb = _debitVerbRegex.hasMatch(normalized);
    final isConfirmedDebitSms =
        ignoredReason == null &&
        hasDebitVerb &&
        (primaryAmount != null || utr12 != null);

    // Collect all candidates cleanly.
    final candidates = <ExtractedCandidate>[];
    final seenKeys = <String>{};
    var candidateSeq = 1;
    final upiSpans = <({int start, int end})>[];

    // 1. All upi://pay, upi://mandate, upi://collect URIs.
    for (final match in _upiUriRegex.allMatches(normalized)) {
      final rawUriToken = _stripTrailingPunctuation(match.group(0)!);
      final parsed = UpiUriParser.parse(rawUriToken);
      if (!parsed.isValid) continue;

      upiSpans.add((start: match.start, end: match.end));
      final dedupeKey = 'upi:${parsed.rawUri.toLowerCase()}';
      if (!seenKeys.add(dedupeKey)) continue;
      seenKeys.add('vpa:${parsed.payeeVpa.toLowerCase()}');

      final effectiveAmount = parsed.amountInr ?? primaryAmount;
      candidates.add(
        ExtractedCandidate(
          id: 'cand_${candidateSeq++}',
          kind: ExtractedCandidateKind.upiUri,
          displayLabel: parsed.txnType == 'MANDATE'
              ? 'MANDATE: ${parsed.payeeVpa}'
              : parsed.payeeVpa,
          rawMatch: rawUriToken,
          normalizedUri: parsed.rawUri,
          payeeVpa: parsed.payeeVpa,
          payeeName: parsed.untrustedPn,
          amountInr: effectiveAmount,
          mcc: parsed.mcc,
          signaturePresent: parsed.signaturePresent,
          txnType: parsed.txnType,
        ),
      );
    }

    // 2. All embedded VPAs (detecting masked VPAs and excluding email domains).
    var maskedVpaDetected = false;
    var validVpaFound = false;
    for (final match in _vpaCandidateRegex.allMatches(normalized)) {
      final inUpiSpan =
          upiSpans.any((s) => match.start >= s.start && match.end <= s.end);
      if (inUpiSpan) continue;

      final rawToken = _stripTrailingPunctuation(match.group(1)!).toLowerCase();
      final atIndex = rawToken.indexOf('@');
      if (atIndex <= 0) continue;
      final userPart = rawToken.substring(0, atIndex);
      final domainPart = rawToken.substring(atIndex + 1);

      if (_isEmailDomain(domainPart)) {
        continue;
      }

      final isMasked = userPart.contains('*') ||
          RegExp(r'^x{2,}', caseSensitive: false).hasMatch(userPart);
      if (isMasked) {
        maskedVpaDetected = true;
        continue;
      }

      validVpaFound = true;
      final dedupeKey = 'vpa:$rawToken';
      if (!seenKeys.add(dedupeKey)) continue;

      final amountParam = primaryAmount != null
          ? '&am=${_formatAmountParam(primaryAmount)}'
          : '';
      candidates.add(
        ExtractedCandidate(
          id: 'cand_${candidateSeq++}',
          kind: ExtractedCandidateKind.vpa,
          displayLabel: rawToken,
          rawMatch: match.group(1)!,
          normalizedUri: 'upi://pay?pa=$rawToken$amountParam',
          payeeVpa: rawToken,
          amountInr: primaryAmount,
          txnType: 'PAY',
        ),
      );
    }

    // 3. Indian 10-digit phone numbers (strictly excluding 12-digit UTRs & bank helplines).
    final longDigitSpans = RegExp(r'\d{11,}')
        .allMatches(scrubbedForPhonesAndPayee)
        .map((m) => (start: m.start, end: m.end))
        .toList();

    for (final match in _phoneCandidateRegex.allMatches(scrubbedForPhonesAndPayee)) {
      final overlapsLongDigits = longDigitSpans.any(
        (s) => match.start < s.end && match.end > s.start,
      );
      if (overlapsLongDigits) continue;

      final inUpiSpan =
          upiSpans.any((s) => match.start >= s.start && match.end <= s.end);
      if (inUpiSpan) continue;

      final digits10 = match.group(1)!.replaceAll(RegExp(r'[\s\-]'), '');
      if (digits10.length != 10) continue;

      final syntheticVpa = '$digits10@upi';
      final dedupeKey = 'phone:$digits10';
      if (!seenKeys.add(dedupeKey)) continue;

      final amountParam = primaryAmount != null
          ? '&am=${_formatAmountParam(primaryAmount)}'
          : '';
      candidates.add(
        ExtractedCandidate(
          id: 'cand_${candidateSeq++}',
          kind: ExtractedCandidateKind.phone,
          displayLabel: '+91 $digits10',
          rawMatch: match.group(0)!,
          normalizedUri: 'upi://pay?pa=$syntheticVpa$amountParam',
          payeeVpa: syntheticVpa,
          amountInr: primaryAmount,
          phoneNumber: digits10,
          txnType: 'PAY',
        ),
      );
    }

    // 4. All HTTP / HTTPS URLs (including URL shorteners), trailing punctuation stripped.
    for (final match in _httpUrlRegex.allMatches(normalized)) {
      final url = _stripTrailingPunctuation(match.group(0)!);
      final uri = Uri.tryParse(url);
      if (uri == null || uri.host.isEmpty) continue;
      final dedupeKey = 'url:${url.toLowerCase()}';
      if (!seenKeys.add(dedupeKey)) continue;

      final hostLower = uri.host.toLowerCase();
      final isShortener = _shortenerHosts.any(
        (s) => hostLower == s || hostLower.endsWith('.$s'),
      );
      if (isShortener) {
        notes.add('Shortened URL ($hostLower) detected — common phishing obfuscation.');
      }

      candidates.add(
        ExtractedCandidate(
          id: 'cand_${candidateSeq++}',
          kind: ExtractedCandidateKind.url,
          displayLabel: isShortener ? '$hostLower (shortener)' : url,
          rawMatch: match.group(0)!,
          normalizedUri: url,
          isShortenerUrl: isShortener,
        ),
      );
    }

    final vpaMaskedOrMissing = maskedVpaDetected || (!validVpaFound && upiSpans.isEmpty);
    final payeeName = _extractPayeeName(
      scrubbedForPhonesAndPayee,
      detectedVpa: candidates.isNotEmpty ? candidates.first.payeeVpa : null,
    );

    if (maskedVpaDetected) {
      notes.add('Bank SMS masked the payee VPA; using payee name fallback if present.');
    }
    if (candidates.length > 1) {
      notes.add('${candidates.length} candidates extracted; review or tap chip to choose.');
    }

    // Final classification.
    final ExtractedMessageType classification;
    if (ignoredReason != null) {
      classification = ExtractedMessageType.creditOrReminderIgnored;
    } else if (isConfirmedDebitSms) {
      classification = ExtractedMessageType.debitSms;
    } else if (candidates.length == 1 &&
        candidates.first.kind == ExtractedCandidateKind.upiUri &&
        normalized == candidates.first.rawMatch) {
      classification = ExtractedMessageType.upiUri;
    } else if (candidates.length == 1 &&
        (candidates.first.kind == ExtractedCandidateKind.vpa ||
            candidates.first.kind == ExtractedCandidateKind.phone) &&
        !normalized.contains(' ')) {
      classification = ExtractedMessageType.plainVpaOrPhone;
    } else if (candidates.isNotEmpty) {
      classification = ExtractedMessageType.scamChatWithIdOrLink;
    } else {
      classification = ExtractedMessageType.noSignalFound;
      if (hasDebitVerb && primaryAmount == null && utr12 == null) {
        ignoredReason = 'Could not extract debit amount or anchored 12-digit UTR/RRN.';
      } else if (!hasDebitVerb && normalized.isNotEmpty) {
        ignoredReason = 'No recognized upi:// link, VPA, phone number, or debit SMS pattern found.';
      }
    }

    return TextIntelligenceResult(
      rawInput: rawInput,
      normalizedText: normalized,
      classification: classification,
      primaryCandidate: candidates.isNotEmpty ? candidates.first : null,
      allCandidates: List<ExtractedCandidate>.unmodifiable(candidates),
      amountsInr: List<double>.unmodifiable(amounts),
      primaryAmountInr: primaryAmount,
      balanceInr: balanceInr,
      utr12: utr12,
      payeeName: payeeName,
      dateRaw: dateRaw,
      maskedAccount: maskedAccount,
      bankName: bankName,
      vpaMaskedOrMissing: vpaMaskedOrMissing,
      ignoredReason: ignoredReason,
      extractionNotes: List<String>.unmodifiable(notes),
    );
  }

  /// Extracts all valid INR amounts with Priority 1 (direct debit keyword amount)
  /// before Priority 2 (currency-prefixed non-balance amounts).
  static List<double> extractAllAmounts(String normalizedText) {
    final results = <double>[];
    final capturedStarts = <int>{};

    // Priority 1: Amount immediately following a debit keyword (optional currency prefix).
    for (final match in _debitKeywordAmountRegex.allMatches(normalizedText)) {
      final groupStr = match.group(1)!;
      final amountOffset = match.start + match.group(0)!.indexOf(groupStr);
      final parsed = double.tryParse(groupStr.replaceAll(',', ''));
      if (parsed != null && parsed > 0) {
        results.add(parsed);
        capturedStarts.add(amountOffset);
      }
    }

    // Priority 2: Currency-prefixed amounts NOT preceded by balance labels.
    for (final match in _amountPrefixRegex.allMatches(normalizedText)) {
      final groupStr = match.group(1)!;
      final amountOffset = match.start + match.group(0)!.indexOf(groupStr);
      if (capturedStarts.any((s) => (s - amountOffset).abs() <= 4)) {
        continue;
      }
      final beforeStart = (match.start - 36).clamp(0, match.start);
      final prefix = normalizedText.substring(beforeStart, match.start);
      if (_balanceContextPrefixRegex.hasMatch(prefix)) {
        continue;
      }
      final parsed = double.tryParse(groupStr.replaceAll(',', ''));
      if (parsed != null && parsed > 0) {
        results.add(parsed);
        capturedStarts.add(amountOffset);
      }
    }

    for (final match in _amountSuffixSlashDashRegex.allMatches(normalizedText)) {
      final groupStr = match.group(1)!;
      final amountOffset = match.start + match.group(0)!.indexOf(groupStr);
      if (capturedStarts.any((s) => (s - amountOffset).abs() <= 6)) continue;
      final beforeStart = (match.start - 36).clamp(0, match.start);
      final prefix = normalizedText.substring(beforeStart, match.start);
      if (_balanceContextPrefixRegex.hasMatch(prefix)) {
        continue;
      }
      final parsed = double.tryParse(groupStr.replaceAll(',', ''));
      if (parsed != null && parsed > 0) {
        results.add(parsed);
      }
    }

    return results;
  }

  static double? _extractBalanceInr(String normalizedText) {
    final match = _balanceValueRegex.firstMatch(normalizedText);
    if (match == null) return null;
    final parsed = double.tryParse(match.group(1)!.replaceAll(',', ''));
    return parsed;
  }

  static String? extractAnchoredUtr12(String normalizedText) {
    final anchored = _anchoredUtrRegex.firstMatch(normalizedText);
    if (anchored != null) {
      return anchored.group(1);
    }
    final upiColon = _bareUpiColonUtrRegex.firstMatch(normalizedText);
    if (upiColon != null) {
      return upiColon.group(1);
    }
    final slash = _slashUtrRegex.firstMatch(normalizedText);
    if (slash != null) {
      return slash.group(1);
    }
    return null;
  }

  static String? _extractDateRaw(String normalizedText) {
    final match = _dateRawRegex.firstMatch(normalizedText);
    return match?.group(1);
  }

  static String? _extractMaskedAccount(String normalizedText) {
    final match = _maskedAccountRegex.firstMatch(normalizedText);
    return match?.group(1);
  }

  static String? _extractBankName(String normalizedText) {
    final match = _bankNameTrailingRegex.firstMatch(normalizedText.trim());
    return match?.group(1)?.replaceAll(RegExp(r'\s+'), '');
  }

  static String _stripHelplineClauses(String normalizedText) {
    var out = normalizedText;
    for (final pattern in _helplineStripPatterns) {
      out = out.replaceAllMapped(pattern, (m) => ' ' * m.group(0)!.length);
    }
    return out;
  }

  static bool isValidNonEmailVpa(String candidate) {
    final trimmed = candidate.trim().toLowerCase();
    final atIdx = trimmed.indexOf('@');
    if (atIdx < 2 || atIdx >= trimmed.length - 2) return false;
    final user = trimmed.substring(0, atIdx);
    final domain = trimmed.substring(atIdx + 1);
    if (user.contains('*') || RegExp(r'^x{2,}', caseSensitive: false).hasMatch(user)) {
      return false;
    }
    return !_isEmailDomain(domain);
  }

  static bool _isEmailDomain(String domainLower) {
    if (_excludedEmailDomains.contains(domainLower)) {
      return true;
    }
    if (domainLower.contains('.')) {
      final tld = domainLower.split('.').last;
      if (_excludedWebTlds.contains(tld)) {
        return true;
      }
    }
    return false;
  }

  static String _stripTrailingPunctuation(String token) {
    return token.replaceAll(RegExp(r'[.,;:!?)\]}"\x27]+$'), '');
  }

  static String _formatAmountParam(double amount) =>
      amount % 1 == 0 ? amount.toInt().toString() : amount.toStringAsFixed(2);

  static String? _extractPayeeName(String text, {String? detectedVpa}) {
    final slashName = RegExp(
      r'(?:UPI/DR|IMPS/P2A)/\d{12}/([^/\r\n]+)',
      caseSensitive: false,
    ).firstMatch(text);
    if (slashName != null) {
      var name = slashName.group(1)!.trim();
      name = name
          .replaceAll(
            RegExp(
              r'\s+(?:on|via|Ref|UTR|RRN|Avl|Bal|Not)\b.*$',
              caseSensitive: false,
            ),
            '',
          )
          .replaceAll(RegExp(r'[.,;]+$'), '')
          .trim();
      if (name.isNotEmpty) {
        return name;
      }
    }

    final vpaWithParens = RegExp(
      r'to\s+VPA\s+[a-zA-Z0-9._*-]+@[a-zA-Z0-9.-]+\s*\(([^)]+)\)',
      caseSensitive: false,
    ).firstMatch(text);
    if (vpaWithParens != null) {
      final name = vpaWithParens.group(1)!.trim();
      if (name.isNotEmpty) return name;
    }

    final destName = RegExp(
      r'(?:transferred\s+to|trf\s+to|paid\s+to|sent\s+to|towards|\bto)\s+([A-Za-z][A-Za-z0-9 &._\-\x27]{1,50}?)(?=\s+(?:on\s+date|on|via|Refno|Ref|UTR|RRN|UPI:|UPI\s|Avl|Bal|If\s+not|Not\s+you|\(|A/c)\b|[\r\n.;,]|$)',
      caseSensitive: false,
    ).firstMatch(text);
    if (destName != null) {
      final candidate =
          destName.group(1)!.replaceAll(RegExp(r'[\s.,;:-]+$'), '').trim();
      if (candidate.isNotEmpty &&
          candidate.toLowerCase() != detectedVpa?.toLowerCase() &&
          !candidate.contains('@') &&
          !candidate.toLowerCase().startsWith('vpa') &&
          !candidate.toLowerCase().startsWith('a/c')) {
        return candidate;
      }
    }
    return null;
  }

  /// Compatibility helper exposing SMS summary directly to [SmsParser].
  static ParsedSmsDebit parseBankDebitSms(String rawSms) {
    final extraction = extract(rawSms);
    if (extraction.classification == ExtractedMessageType.creditOrReminderIgnored) {
      return ParsedSmsDebit(
        isValidDebit: false,
        rawSms: rawSms,
        rejectionReason: extraction.ignoredReason,
      );
    }

    final norm = extraction.normalizedText;
    if (norm.isEmpty) {
      return ParsedSmsDebit(
        isValidDebit: false,
        rawSms: rawSms,
        rejectionReason: 'SMS text is empty.',
      );
    }

    if (!_debitVerbRegex.hasMatch(norm)) {
      return ParsedSmsDebit(
        isValidDebit: false,
        rawSms: rawSms,
        rejectionReason: 'No confirmed debit verb detected in SMS.',
      );
    }

    if (extraction.utr12 == null && extraction.primaryAmountInr == null) {
      return ParsedSmsDebit(
        isValidDebit: false,
        rawSms: rawSms,
        rejectionReason: 'Could not extract debit amount or 12-digit UTR/RRN.',
      );
    }

    final vpaCandidate = extraction.allCandidates
        .where((c) =>
            c.kind == ExtractedCandidateKind.vpa ||
            c.kind == ExtractedCandidateKind.upiUri)
        .cast<ExtractedCandidate?>()
        .firstWhere((_) => true, orElse: () => null);

    return ParsedSmsDebit(
      isValidDebit: true,
      rawSms: rawSms,
      amountInr: extraction.primaryAmountInr,
      balanceInr: extraction.balanceInr,
      utr12: extraction.utr12,
      payeeVpa: vpaCandidate?.payeeVpa,
      vpaMissing: vpaCandidate == null || extraction.vpaMaskedOrMissing,
      payeeName: extraction.payeeName,
      dateRaw: extraction.dateRaw,
      maskedAccount: extraction.maskedAccount,
      bankName: extraction.bankName,
    );
  }
}
