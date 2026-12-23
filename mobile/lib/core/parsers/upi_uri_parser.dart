import '../../data/models/analyze_request.dart';
import 'text_intelligence_extractor.dart';

enum UpiInputKind {
  upiPay,
  upiMandate,
  upiCollect,
  rawVpa,
  phoneNumber,
  invalid,
}

/// Result of parsing a UPI QR payload, deep link, raw VPA, or phone number.
class ParsedUpiInput {
  const ParsedUpiInput({
    required this.isValid,
    required this.inputKind,
    required this.rawInput,
    required this.rawUri,
    this.payeeVpa = '',
    this.untrustedPn = '',
    this.amountInr,
    this.mcc = '',
    this.signaturePresent = false,
    this.txnType = 'PAY',
    this.phoneNumber,
    this.transactionNote = '',
    this.errorReason,
  });

  final bool isValid;
  final UpiInputKind inputKind;
  final String rawInput;
  final String rawUri;
  final String payeeVpa;
  final String untrustedPn;
  final double? amountInr;
  final String mcc;
  final bool signaturePresent;
  final String txnType;
  final String? phoneNumber;
  final String transactionNote;
  final String? errorReason;

  AnalyzeRequest toAnalyzeRequest({
    required String txId,
    String callerSource = 'MANUAL_PASTE',
    AnalyzeContext context = const AnalyzeContext(),
    DateTime? timestamp,
  }) {
    return AnalyzeRequest(
      txId: txId,
      rawUri: rawUri,
      payeeVpa: payeeVpa,
      untrustedPn: untrustedPn,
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

/// Safe parser for `upi://pay`, `upi://mandate`, `upi://collect`, raw VPAs,
/// and Indian mobile numbers. Never throws on malformed input.
class UpiUriParser {
  const UpiUriParser._();

  static final RegExp _embeddedUpiUriRegex = RegExp(
    r'upi://(?:pay|mandate|collect)[^\s]*',
    caseSensitive: false,
  );

  static final RegExp _vpaRegex = RegExp(
    r'^[a-zA-Z0-9._-]{2,256}@[a-zA-Z0-9-]{2,64}(?:\.[a-zA-Z0-9-]{2,64})?$',
  );

  static final RegExp _phoneRegex = RegExp(r'^(?:\+?91|0)?([6-9]\d{9})$');

  /// Parses direct input OR multi-word shared prose (WhatsApp/SMS alerts)
  /// containing an embedded `upi://` link, beneficiary VPA, or phone number.
  static ParsedUpiInput parseSharedText(String input) {
    final strict = parse(input);
    if (strict.isValid) {
      return strict;
    }

    final extracted = TextIntelligenceExtractor.extract(input);
    final candidate = extracted.allCandidates
        .where((c) => c.isPayableUpiCandidate)
        .cast<ExtractedCandidate?>()
        .firstWhere((_) => true, orElse: () => null);
    if (candidate == null) {
      return strict;
    }

    return ParsedUpiInput(
      isValid: true,
      inputKind: switch (candidate.kind) {
        ExtractedCandidateKind.upiUri =>
          candidate.txnType == 'MANDATE'
              ? UpiInputKind.upiMandate
              : (candidate.txnType == 'COLLECT'
                  ? UpiInputKind.upiCollect
                  : UpiInputKind.upiPay),
        ExtractedCandidateKind.vpa => UpiInputKind.rawVpa,
        ExtractedCandidateKind.phone => UpiInputKind.phoneNumber,
        ExtractedCandidateKind.url => UpiInputKind.invalid,
      },
      rawInput: input,
      rawUri: candidate.normalizedUri,
      payeeVpa: candidate.payeeVpa,
      untrustedPn: candidate.payeeName,
      amountInr: candidate.amountInr,
      mcc: candidate.mcc,
      signaturePresent: candidate.signaturePresent,
      txnType: candidate.txnType,
      phoneNumber: candidate.phoneNumber,
    );
  }

  static ParsedUpiInput parse(String input) {
    final trimmed = input.trim();
    if (trimmed.isEmpty) {
      return ParsedUpiInput(
        isValid: false,
        inputKind: UpiInputKind.invalid,
        rawInput: input,
        rawUri: '',
        errorReason: 'Input is empty.',
      );
    }

    if (trimmed.toLowerCase().startsWith('upi://')) {
      return _parseUpiUri(trimmed, originalInput: input);
    }

    final embeddedMatch = _embeddedUpiUriRegex.firstMatch(trimmed);
    if (embeddedMatch != null) {
      return _parseUpiUri(embeddedMatch.group(0)!, originalInput: input);
    }

    if (_vpaRegex.hasMatch(trimmed)) {
      final normalizedVpa = trimmed.toLowerCase();
      return ParsedUpiInput(
        isValid: true,
        inputKind: UpiInputKind.rawVpa,
        rawInput: input,
        rawUri: 'upi://pay?pa=$normalizedVpa',
        payeeVpa: normalizedVpa,
        txnType: 'PAY',
      );
    }

    final compactPhone = trimmed.replaceAll(RegExp(r'[\s\-()]'), '');
    final phoneMatch = _phoneRegex.firstMatch(compactPhone);
    if (phoneMatch != null) {
      final digits10 = phoneMatch.group(1)!;
      final syntheticVpa = '$digits10@upi';
      return ParsedUpiInput(
        isValid: true,
        inputKind: UpiInputKind.phoneNumber,
        rawInput: input,
        rawUri: 'upi://pay?pa=$syntheticVpa',
        payeeVpa: syntheticVpa,
        phoneNumber: digits10,
        txnType: 'PAY',
      );
    }

    return ParsedUpiInput(
      isValid: false,
      inputKind: UpiInputKind.invalid,
      rawInput: input,
      rawUri: trimmed,
      errorReason: 'Unrecognized UPI link, VPA, or 10-digit mobile number.',
    );
  }

  static ParsedUpiInput _parseUpiUri(
    String candidateUri, {
    required String originalInput,
  }) {
    final schemeAndRest = _splitSchemeAndHost(candidateUri);
    if (schemeAndRest == null) {
      return ParsedUpiInput(
        isValid: false,
        inputKind: UpiInputKind.invalid,
        rawInput: originalInput,
        rawUri: candidateUri,
        errorReason: 'Unsupported or malformed UPI URI.',
      );
    }

    final host = schemeAndRest.host.toLowerCase();
    final (inputKind, defaultTxnType) = switch (host) {
      'pay' => (UpiInputKind.upiPay, 'PAY'),
      'mandate' => (UpiInputKind.upiMandate, 'MANDATE'),
      'collect' => (UpiInputKind.upiCollect, 'COLLECT'),
      _ => (UpiInputKind.invalid, ''),
    };

    if (inputKind == UpiInputKind.invalid) {
      return ParsedUpiInput(
        isValid: false,
        inputKind: UpiInputKind.invalid,
        rawInput: originalInput,
        rawUri: candidateUri,
        errorReason: 'Unsupported UPI action: $host',
      );
    }

    final params = _safeParseQueryParams(schemeAndRest.rawQuery);
    final rawPa = (params['pa'] ?? '').trim();
    final validVpa = _vpaRegex.hasMatch(rawPa);
    if (!validVpa) {
      return ParsedUpiInput(
        isValid: false,
        inputKind: UpiInputKind.invalid,
        rawInput: originalInput,
        rawUri: candidateUri,
        errorReason: rawPa.isEmpty
            ? 'Missing payee VPA (pa) parameter.'
            : 'Invalid payee VPA format: $rawPa',
      );
    }

    final pn = (params['pn'] ?? '').trim();
    final mc = (params['mc'] ?? '').trim();
    final tn = (params['tn'] ?? '').trim();
    final sign = (params['sign'] ?? '').trim();
    final amount = _parseAmount(params['am']);

    final hasMandateParams = params.containsKey('recur') ||
        params.containsKey('validitystart') ||
        params.containsKey('mandatename');
    final txnType =
        (inputKind == UpiInputKind.upiMandate || hasMandateParams)
            ? 'MANDATE'
            : defaultTxnType;

    return ParsedUpiInput(
      isValid: true,
      inputKind:
          txnType == 'MANDATE' ? UpiInputKind.upiMandate : inputKind,
      rawInput: originalInput,
      rawUri: candidateUri,
      payeeVpa: rawPa.toLowerCase(),
      untrustedPn: pn,
      amountInr: amount,
      mcc: mc,
      signaturePresent: sign.isNotEmpty,
      txnType: txnType,
      transactionNote: tn,
    );
  }

  static ({String host, String rawQuery})? _splitSchemeAndHost(String raw) {
    final uri = Uri.tryParse(raw);
    if (uri != null && uri.scheme.toLowerCase() == 'upi' && uri.host.isNotEmpty) {
      return (host: uri.host, rawQuery: uri.query);
    }

    // Fallback parser when unencoded spaces/characters prevent Uri.tryParse.
    const prefix = 'upi://';
    if (!raw.toLowerCase().startsWith(prefix)) {
      return null;
    }
    final withoutScheme = raw.substring(prefix.length);
    final queryIdx = withoutScheme.indexOf('?');
    final hostPart = (queryIdx == -1
            ? withoutScheme
            : withoutScheme.substring(0, queryIdx))
        .split('/')
        .first
        .trim();
    if (hostPart.isEmpty) {
      return null;
    }
    final queryPart =
        queryIdx == -1 ? '' : withoutScheme.substring(queryIdx + 1);
    return (host: hostPart, rawQuery: queryPart);
  }

  static Map<String, String> _safeParseQueryParams(String rawQuery) {
    final result = <String, String>{};
    if (rawQuery.isEmpty) {
      return result;
    }

    for (final pair in rawQuery.split('&')) {
      if (pair.isEmpty) continue;
      final eqIdx = pair.indexOf('=');
      if (eqIdx <= 0) continue;

      final rawKey = pair.substring(0, eqIdx);
      final rawVal = pair.substring(eqIdx + 1);
      final key = _decodeComponentSafe(rawKey).trim().toLowerCase();
      final val = _decodeComponentSafe(rawVal);
      if (key.isNotEmpty) {
        result[key] = val;
      }
    }
    return result;
  }

  static String _decodeComponentSafe(String value) {
    try {
      return Uri.decodeQueryComponent(value);
    } on FormatException {
      return value.replaceAll('+', ' ');
    } on ArgumentError {
      return value.replaceAll('+', ' ');
    }
  }

  static double? _parseAmount(String? raw) {
    if (raw == null || raw.trim().isEmpty) {
      return null;
    }
    final cleaned = raw.trim().replaceAll(',', '');
    final parsed = double.tryParse(cleaned);
    if (parsed == null || parsed.isNaN || parsed.isInfinite || parsed <= 0) {
      return null;
    }
    return parsed;
  }
}
