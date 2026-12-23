import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';

import 'image_intelligence_pipeline.dart';
import 'sms_parser.dart';
import 'text_intelligence_extractor.dart';

/// Abstraction around on-device OCR so regex parsing can be tested without an emulator.
abstract class OcrTextRecognizer {
  Future<String> recognizeTextFromPath(String imagePath);
  Future<void> close();
}

/// On-device implementation powered by `google_mlkit_text_recognition`.
class MlKitOcrTextRecognizer implements OcrTextRecognizer {
  MlKitOcrTextRecognizer({TextRecognizer? recognizer})
      : _recognizer = recognizer ??
            TextRecognizer(script: TextRecognitionScript.latin);

  final TextRecognizer _recognizer;

  @override
  Future<String> recognizeTextFromPath(String imagePath) async {
    final inputImage = InputImage.fromFilePath(imagePath);
    final recognized = await _recognizer.processImage(inputImage);
    return recognized.text;
  }

  @override
  Future<void> close() => _recognizer.close();
}

/// Editable candidate fields extracted from a UPI payment receipt screenshot.
class ReceiptOcrResult {
  const ReceiptOcrResult({
    required this.rawText,
    this.vpa,
    this.amount,
    this.utr12,
    this.payeeName,
    this.suggestedCategory = 'QR Phish',
    this.needsUserConfirm = false,
    this.extractionNotes = const [],
  });

  final String rawText;
  final String? vpa;
  final double? amount;
  final String? utr12;
  final String? payeeName;
  final String suggestedCategory;
  final bool needsUserConfirm;
  final List<String> extractionNotes;
}

/// Extracts candidate VPA, INR amount, 12-digit UTR, payee name, and scam
/// category entirely on-device from receipt OCR text.
class ReceiptOcrParser {
  ReceiptOcrParser({
    this._recognizer,
    this._pipeline,
  });

  final OcrTextRecognizer? _recognizer;
  final ImageIntelligencePipeline? _pipeline;

  static final RegExp _vpaRegex = RegExp(
    r'\b([a-zA-Z0-9._-]{2,64}@[a-zA-Z0-9-]{2,32}(?:\.[a-zA-Z0-9-]{2,32})?)\b',
  );

  static final RegExp _spacedVpaRegex = RegExp(
    r'\b([a-zA-Z0-9._-]{2,64})\s*@\s*(okaxis|okicici|oksbi|okhdfcbank|ybl|ibl|axl|paytm|ptyes|ptsbi|pthdfc|ptaxis|upi|icici|sbi|hdfcbank|kotak|apl|airtel|postbank|federal|barodampay|cnrb|pnb|yesbank|cred|slice|jio|idfcbank|indus|waaxis|wahdfcbank|waicici|wasbi)\b',
    caseSensitive: false,
  );

  static final RegExp _receiptUtrRegex = RegExp(
    r'(?:UPI\s*(?:transaction\s*ID|Ref(?:\s*No\.?)?)|UTR|RRN|Transaction\s*ID|Txn\s*ID|Ref(?:\s*No\.?)?)\s*[:#\-\n\r ]*\s*(\d{12})(?!\d)',
    caseSensitive: false,
  );

  static final RegExp _standalone12DigitLineRegex = RegExp(
    r'^\s*(\d{12})\s*$',
    multiLine: true,
  );

  static final RegExp _receiptAmountRegex = RegExp(
    r'(?:₹|Rs\.?|INR)\s*([0-9]+(?:,[0-9]+)*(?:\.[0-9]{1,2})?)',
    caseSensitive: false,
  );

  static final RegExp _labeledAmountRegex = RegExp(
    r'(?:Amount|Paid(?:\s+to)?|Total)\s*[:\-]?\s*(?:₹|Rs\.?|INR)?\s*([0-9]{1,3}(?:,[0-9]{2,3})*(?:\.[0-9]{1,2})?|[0-9]{1,7}(?:\.[0-9]{1,2})?)\b',
    caseSensitive: false,
  );

  static final RegExp _labeledPayeeRegex = RegExp(
    r'(?:Paid\s+to|Banking\s+name|Recipient|Payee|To)\s*[:\-]?\s*([A-Za-z][A-Za-z0-9 &._-]{1,48})',
    caseSensitive: false,
  );

  Future<ReceiptOcrResult> parseImageFile(String imagePath) async {
    final injectedRecognizer = _recognizer;
    if (injectedRecognizer != null) {
      try {
        final rawText = await injectedRecognizer.recognizeTextFromPath(imagePath);
        return parseText(rawText);
      } finally {
        await injectedRecognizer.close();
      }
    }

    final pipeline = _pipeline ?? ImageIntelligencePipeline();
    final extracted = await pipeline.extractFromFile(
      imagePath,
      preferOcr: true,
    );
    if (extracted.receiptFields != null) {
      return extracted.receiptFields!;
    }
    if (extracted.qrRaw != null && extracted.qrRaw!.isNotEmpty) {
      return parseText(
        extracted.qrRaw!,
        needsUserConfirm: extracted.needsUserConfirm,
      );
    }
    return ReceiptOcrResult(
      rawText: extracted.ocrLines.join('\n'),
      needsUserConfirm: extracted.needsUserConfirm,
      extractionNotes: extracted.failureReason != null
          ? [extracted.failureReason!]
          : const [],
    );
  }

  static ReceiptOcrResult parseText(
    String rawText, {
    bool needsUserConfirm = false,
  }) {
    final normalized = TextIntelligenceExtractor.normalizeText(rawText);
    if (normalized.isEmpty) {
      return ReceiptOcrResult(
        rawText: rawText,
        needsUserConfirm: needsUserConfirm,
      );
    }

    final vpa = _extractVpa(normalized);
    final utr12 = _extractUtr12(normalized);
    final amount = _extractAmount(normalized);
    final payeeName = _extractPayeeName(normalized, vpa: vpa);
    final category = _suggestCategory(normalized);
    final intelligence = TextIntelligenceExtractor.extract(normalized);

    return ReceiptOcrResult(
      rawText: rawText,
      vpa: vpa ??
          (intelligence.primaryCandidate?.isPayableUpiCandidate == true
              ? intelligence.primaryCandidate?.payeeVpa
              : null),
      amount: amount ?? intelligence.primaryAmountInr,
      utr12: utr12 ?? intelligence.utr12,
      payeeName: payeeName ?? intelligence.payeeName,
      suggestedCategory: category,
      needsUserConfirm: needsUserConfirm,
      extractionNotes: intelligence.extractionNotes,
    );
  }

  static String? _extractVpa(String text) {
    for (final match in _vpaRegex.allMatches(text)) {
      final candidate = match.group(1)!;
      if (candidate.contains('*')) continue;
      if (!TextIntelligenceExtractor.isValidNonEmailVpa(candidate)) continue;
      return candidate.toLowerCase();
    }
    final spaced = _spacedVpaRegex.firstMatch(text);
    if (spaced != null) {
      return '${spaced.group(1)!.trim()}@${spaced.group(2)!.trim()}'
          .toLowerCase();
    }
    return null;
  }

  static String? _extractUtr12(String text) {
    final labeled = _receiptUtrRegex.firstMatch(text);
    if (labeled != null) {
      return labeled.group(1);
    }
    final smsAnchored = SmsParser.extractAnchoredUtr12(text);
    if (smsAnchored != null) {
      return smsAnchored;
    }
    final standalone = _standalone12DigitLineRegex.firstMatch(text);
    if (standalone != null) {
      return standalone.group(1);
    }
    return null;
  }

  static double? _extractAmount(String text) {
    final currencyMatch = _receiptAmountRegex.firstMatch(text);
    if (currencyMatch != null) {
      final parsed = double.tryParse(currencyMatch.group(1)!.replaceAll(',', ''));
      if (parsed != null && parsed > 0) {
        return parsed;
      }
    }
    final labeledMatch = _labeledAmountRegex.firstMatch(text);
    if (labeledMatch != null) {
      final parsed = double.tryParse(labeledMatch.group(1)!.replaceAll(',', ''));
      if (parsed != null && parsed > 0 && parsed < 10000000) {
        return parsed;
      }
    }
    return null;
  }

  static String? _extractPayeeName(String text, {String? vpa}) {
    for (final line in text.split('\n')) {
      final trimmedLine = line.trim();
      if (trimmedLine.isEmpty) continue;
      final match = _labeledPayeeRegex.firstMatch(trimmedLine);
      if (match != null) {
        var name = match.group(1)!.trim();
        name = name.replaceAll(RegExp(r'\s+'), ' ');
        if (name.isNotEmpty &&
            !name.contains('@') &&
            name.toLowerCase() != vpa &&
            !_isGenericReceiptLabel(name)) {
          return name;
        }
      }
    }

    // Fallback: line immediately preceding the VPA line in GPay/PhonePe cards.
    if (vpa != null) {
      final lines = text
          .split('\n')
          .map((l) => l.trim())
          .where((l) => l.isNotEmpty)
          .toList();
      for (var i = 1; i < lines.length; i++) {
        if (lines[i].toLowerCase().contains(vpa)) {
          final prev = lines[i - 1];
          if (RegExp(r'^[A-Za-z][A-Za-z0-9 &._-]{1,48}$').hasMatch(prev) &&
              !_isGenericReceiptLabel(prev)) {
            return prev;
          }
        }
      }
    }
    return null;
  }

  static bool _isGenericReceiptLabel(String text) {
    final lower = text.toLowerCase();
    return lower == 'upi id' ||
        lower == 'transaction id' ||
        lower == 'completed' ||
        lower == 'payment successful';
  }

  static String _suggestCategory(String text) {
    final lower = text.toLowerCase();
    if (lower.contains('arrest') ||
        lower.contains('police') ||
        lower.contains('cbi') ||
        lower.contains('customs') ||
        lower.contains('cyber') ||
        lower.contains('trai')) {
      return 'Digital Arrest';
    }
    if (lower.contains('autopay') ||
        lower.contains('mandate') ||
        lower.contains('recurring')) {
      return 'AutoPay Trap';
    }
    if (lower.contains('bescom') ||
        lower.contains('electric') ||
        lower.contains('kyc') ||
        lower.contains('bill') ||
        lower.contains('disconnection') ||
        lower.contains('fastag')) {
      return 'Fake Bill / KYC';
    }
    if (lower.contains('task') ||
        lower.contains('bonus') ||
        lower.contains('commission') ||
        lower.contains('telegram')) {
      return 'Task Scam';
    }
    return 'QR Phish';
  }
}
