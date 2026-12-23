import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';
import 'package:scam_scanner/core/theme/app_theme.dart';
import 'package:scam_scanner/data/models/models.dart';
import 'package:scam_scanner/features/dossier_1930/dossier_models.dart';
import 'package:scam_scanner/features/dossier_1930/dossier_pdf_generator.dart';
import 'package:scam_scanner/features/dossier_1930/dossier_screen.dart';

class _FakeDossierShareGateway implements DossierShareGateway {
  Uint8List? lastBytes;
  String? lastFileName;
  String? lastSubject;
  String? lastText;
  int callCount = 0;

  @override
  Future<ShareResult> sharePdf({
    required Uint8List bytes,
    required String fileName,
    required String subject,
    required String text,
  }) async {
    callCount++;
    lastBytes = bytes;
    lastFileName = fileName;
    lastSubject = subject;
    lastText = text;
    return const ShareResult('upi_1930_dossier.pdf', ShareResultStatus.success);
  }
}

void main() {
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
  });

  group('DossierPdfGenerator', () {
    test('buildPdf produces non-empty valid PDF bytes starting with %PDF', () async {
      final input = DossierInput(
        txId: 'TX_TEST_1930',
        payeeVpa: 'besc0m@okaxis',
        payeeName: 'BESCOM Lookalike Desk',
        amountInr: 4850,
        utr12: '435698765432',
        riskScore: 88,
        riskTier: RiskTier.high,
        reasonCodes: const [
          ReasonCode(
            code: 'LOOKALIKE_VPA',
            label: 'Typosquatted VPA resembling utility provider',
            points: 45,
          ),
          ReasonCode(
            code: 'ACTIVE_CALL',
            label: 'Payment initiated during active call',
            points: 30,
          ),
        ],
        notes: 'Caller threatened power disconnection.',
        timestamp: DateTime.utc(2026, 12, 21, 9, 30),
      );

      final bytes = await DossierPdfGenerator.buildPdf(input);

      expect(bytes, isNotEmpty);
      expect(bytes.length, greaterThan(500));
      expect(String.fromCharCodes(bytes.take(4)), '%PDF');
    });

    test('DossierInput.fromVerdict pre-fills suspect details and reason codes', () {
      final request = AnalyzeRequest(
        txId: 'REQ_901',
        rawUri: 'upi://pay?pa=fraud.desk@ybl&pn=Fake%20Support&am=9999',
        payeeVpa: 'fraud.desk@ybl',
        untrustedPn: 'Fake Support',
        amountInr: 9999,
        txnType: 'PAY',
        timestamp: DateTime.utc(2026, 12, 21, 10, 0),
      );
      const verdict = RiskVerdict(
        txId: 'VER_901',
        riskScore: 91,
        riskTier: RiskTier.high,
        recommendedAction: RecommendedAction.block,
        verifiedLegalName: 'Unverified Individual Account',
        communityStatus: CommunityStatus.evidenceWeightedBlock,
        reasonCodes: [
          ReasonCode(
            code: 'COMMUNITY_BLOCK',
            label: 'Multiple corroborated scam reports',
            points: 50,
          ),
        ],
        latencyMs: 38,
      );

      final dossier = DossierInput.fromVerdict(
        request: request,
        verdict: verdict,
      );

      expect(dossier.txId, 'VER_901');
      expect(dossier.payeeVpa, 'fraud.desk@ybl');
      expect(dossier.payeeName, 'Fake Support');
      expect(dossier.amountInr, 9999);
      expect(dossier.riskScore, 91);
      expect(dossier.riskTier, RiskTier.high);
      expect(dossier.reasonCodes, hasLength(1));
      expect(dossier.notes, contains('BLOCK'));
    });
  });

  group('Dossier1930Screen widget tests', () {
    testWidgets('shows disclaimer, pre-fills fields, and exports %PDF via ShareGateway', (
      WidgetTester tester,
    ) async {
      final fakeShare = _FakeDossierShareGateway();
      final prefill = DossierInput(
        txId: 'TX_PREFILL_01',
        payeeVpa: 'cyber.verify99@axl',
        payeeName: 'Cyber Verification Desk',
        amountInr: 15000,
        utr12: '435512347741',
        riskScore: 94,
        riskTier: RiskTier.high,
        reasonCodes: const [
          ReasonCode(
            code: 'DIGITAL_ARREST',
            label: 'Matches reported coercion VPA pattern',
            points: 60,
          ),
        ],
        notes: 'Threatening video call scam.',
        timestamp: DateTime.utc(2026, 12, 21, 3, 15),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            dossierShareGatewayProvider.overrideWithValue(fakeShare),
          ],
          child: MaterialApp(
            theme: AppTheme.light(),
            home: Dossier1930Screen(initialInput: prefill),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text(DossierPdfGenerator.disclaimerText), findsOneWidget);
      expect(find.text('cyber.verify99@axl'), findsOneWidget);
      expect(find.text('15000'), findsOneWidget);
      expect(find.text('435512347741'), findsOneWidget);
      expect(find.textContaining('DIGITAL_ARREST'), findsOneWidget);

      final shareBtn = find.byKey(const Key('dossier_share_pdf_button'));
      await tester.scrollUntilVisible(
        shareBtn,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(shareBtn);
      await tester.pumpAndSettle();

      await tester.tap(shareBtn);
      await tester.pumpAndSettle();

      expect(fakeShare.callCount, 1);
      expect(fakeShare.lastFileName, 'upi_1930_dossier_435512347741.pdf');
      expect(fakeShare.lastText, DossierPdfGenerator.disclaimerText);
      expect(fakeShare.lastBytes, isNotNull);
      expect(String.fromCharCodes(fakeShare.lastBytes!.take(4)), '%PDF');
      await tester.ensureVisible(find.textContaining('ready to submit'));
      expect(find.textContaining('ready to submit'), findsOneWidget);
    });
  });
}
