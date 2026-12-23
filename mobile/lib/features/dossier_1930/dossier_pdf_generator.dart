import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import 'dossier_models.dart';

/// Pure-Dart on-device generator for the 1930 / NCRP cybercrime incident packet.
class DossierPdfGenerator {
  const DossierPdfGenerator._();

  static const String disclaimerText =
      "Pre-filled incident packet — submit via 1930, cybercrime.gov.in, or your bank's Nodal Officer; this app does not auto-file.";

  static const List<String> recoveryChecklist = [
    '1. Call National Cyber Crime Helpline 1930 or file on cybercrime.gov.in immediately (Golden Hour window).',
    '2. Share the 12-digit UTR/RRN, timestamp, and suspect Payee VPA with your bank Fraud / Nodal Officer to request transaction hold or beneficiary lien.',
    '3. Open your UPI app -> AutoPay / Mandates and revoke any unauthorized recurring mandate immediately.',
    '4. Preserve uncropped screenshots of the payment receipt, QR/link message, bank debit SMS, and caller phone number.',
    '5. Keep the 1930 acknowledgement number and escalate to RBI Ombudsman / NPCI UPI dispute if bank acknowledgement delays beyond 24 hours.',
  ];

  static Future<Uint8List> buildPdf(DossierInput input) async {
    final doc = pw.Document(
      title: '1930 UPI Incident Dossier',
      author: 'ScamScanner (On-Device)',
    );

    final amountStr = input.amountInr > 0
        ? 'INR ${input.amountInr % 1 == 0 ? input.amountInr.toInt() : input.amountInr.toStringAsFixed(2)}'
        : 'Not specified';

    // Built-in PDF fonts use Latin-1; normalize non-Latin-1 punctuation safely.
    final safeDisclaimer = _pdfSafe(disclaimerText);

    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(28),
        build: (context) => [
          pw.Text(
            'SCAMSCANNER - 1930 INCIDENT DOSSIER',
            style: pw.TextStyle(
              fontSize: 16,
              fontWeight: pw.FontWeight.bold,
              color: PdfColors.red900,
            ),
          ),
          pw.SizedBox(height: 4),
          pw.Text(
            'Generated on-device: ${_pdfSafe(input.timestamp.toIso8601String())}',
            style: const pw.TextStyle(fontSize: 10, color: PdfColors.grey700),
          ),
          pw.SizedBox(height: 12),
          pw.Container(
            padding: const pw.EdgeInsets.all(10),
            decoration: pw.BoxDecoration(
              color: PdfColors.amber50,
              border: pw.Border.all(color: PdfColors.amber700, width: 1),
              borderRadius: pw.BorderRadius.circular(4),
            ),
            child: pw.Text(
              safeDisclaimer,
              style: pw.TextStyle(
                fontSize: 10.5,
                fontWeight: pw.FontWeight.bold,
                color: PdfColors.grey900,
              ),
            ),
          ),
          pw.SizedBox(height: 16),
          pw.Text(
            '1. Transaction & Payee Details',
            style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold),
          ),
          pw.SizedBox(height: 6),
          pw.TableHelper.fromTextArray(
            headers: const ['Field', 'Recorded Value'],
            headerStyle: pw.TextStyle(
              fontWeight: pw.FontWeight.bold,
              fontSize: 10,
            ),
            cellStyle: pw.TextStyle(
              font: pw.Font.courier(),
              fontSize: 10,
            ),
            data: [
              [
                'Transaction Ref / ID',
                _pdfSafe(input.txId.isNotEmpty ? input.txId : 'N/A'),
              ],
              [
                'Suspect Payee VPA',
                _pdfSafe(
                  input.payeeVpa.isNotEmpty ? input.payeeVpa : 'Missing / Masked',
                ),
              ],
              [
                'Payee Name',
                _pdfSafe(
                  input.payeeName.isNotEmpty ? input.payeeName : 'Unverified',
                ),
              ],
              ['Amount', amountStr],
              [
                '12-Digit UTR / RRN',
                _pdfSafe(
                  input.utr12.isNotEmpty ? input.utr12 : 'Pending from bank SMS',
                ),
              ],
              ['Timestamp', _pdfSafe(input.timestamp.toIso8601String())],
            ],
          ),
          pw.SizedBox(height: 16),
          pw.Text(
            '2. Risk Evidence & Reason Codes',
            style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold),
          ),
          pw.SizedBox(height: 6),
          if (input.riskScore != null && input.riskTier != null)
            pw.Text(
              'Risk Score: ${input.riskScore}/100 (${input.riskTier!.wireValue})',
              style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold),
            ),
          if (input.reasonCodes.isEmpty)
            pw.Text(
              'No automated risk reason codes attached; see incident notes below.',
              style: const pw.TextStyle(fontSize: 10, color: PdfColors.grey700),
            )
          else
            ...input.reasonCodes.map(
              (r) => pw.Padding(
                padding: const pw.EdgeInsets.only(top: 3),
                child: pw.Text(
                  '- [${_pdfSafe(r.code)}] ${_pdfSafe(r.label)} (+${r.points} pts)',
                  style: const pw.TextStyle(fontSize: 10),
                ),
              ),
            ),
          if (input.notes.trim().isNotEmpty) ...[
            pw.SizedBox(height: 6),
            pw.Text(
              'Incident Notes: ${_pdfSafe(input.notes)}',
              style: const pw.TextStyle(fontSize: 10),
            ),
          ],
          pw.SizedBox(height: 16),
          pw.Text(
            '3. Immediate Recovery Checklist',
            style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold),
          ),
          pw.SizedBox(height: 6),
          ...recoveryChecklist.map(
            (step) => pw.Padding(
              padding: const pw.EdgeInsets.only(bottom: 4),
              child: pw.Text(
                _pdfSafe(step),
                style: const pw.TextStyle(fontSize: 10),
              ),
            ),
          ),
        ],
      ),
    );

    return doc.save();
  }

  static String _pdfSafe(String text) {
    return text
        .replaceAll('—', '-')
        .replaceAll('–', '-')
        .replaceAll('₹', 'INR ')
        .replaceAll('•', '*')
        .replaceAll('→', '->')
        .replaceAll(RegExp(r'[^\x20-\x7E\n\r]'), '');
  }
}
