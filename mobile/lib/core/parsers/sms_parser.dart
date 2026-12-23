import 'text_intelligence_extractor.dart';

/// Structured result from parsing an Indian bank debit SMS.
class ParsedSmsDebit {
  const ParsedSmsDebit({
    required this.isValidDebit,
    required this.rawSms,
    this.amountInr,
    this.balanceInr,
    this.utr12,
    this.payeeVpa,
    this.vpaMissing = true,
    this.payeeName,
    this.dateRaw,
    this.maskedAccount,
    this.bankName,
    this.rejectionReason,
  });

  final bool isValidDebit;
  final String rawSms;
  final double? amountInr;
  final double? balanceInr;
  final String? utr12;
  final String? payeeVpa;
  final bool vpaMissing;
  final String? payeeName;
  final String? dateRaw;
  final String? maskedAccount;
  final String? bankName;
  final String? rejectionReason;
}

/// Anchored regex parser for Indian bank debit SMS messages backed by
/// [TextIntelligenceExtractor] with strict negative filters.
class SmsParser {
  const SmsParser._();

  static ParsedSmsDebit parse(String rawSms) =>
      TextIntelligenceExtractor.parseBankDebitSms(rawSms);

  static ({ParsedSmsDebit debit, TextIntelligenceResult intelligence})
      parseWithIntelligence(String rawSms) {
    final intelligence = TextIntelligenceExtractor.extract(rawSms);
    final debit = TextIntelligenceExtractor.parseBankDebitSms(rawSms);
    return (debit: debit, intelligence: intelligence);
  }

  /// Extracts a 12-digit UTR/RRN ONLY when anchored to known reference labels.
  static String? extractAnchoredUtr12(String text) =>
      TextIntelligenceExtractor.extractAnchoredUtr12(
        TextIntelligenceExtractor.normalizeText(text),
      );

  /// Extracts the transaction amount in INR while skipping balance figures.
  static double? extractAmountInr(String text) {
    final list = TextIntelligenceExtractor.extractAllAmounts(
      TextIntelligenceExtractor.normalizeText(text),
    );
    return list.isNotEmpty ? list.first : null;
  }
}
