import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scam_scanner/core/notifications/alert_service.dart';
import 'package:scam_scanner/core/notifications/alert_service_provider.dart';
import 'package:scam_scanner/core/theme/app_theme.dart';
import 'package:scam_scanner/data/mappers/api_mapper.dart';
import 'package:scam_scanner/data/models/models.dart';
import 'helpers/fake_fraud_repository.dart';
import 'package:scam_scanner/features/verdict/verdict_screen.dart';

class _StubNotificationGateway implements NotificationGateway {
  @override
  Future<bool?> areAndroidNotificationsEnabled() async => true;

  @override
  Future<void> createAndroidChannel(AndroidNotificationChannel channel) async {}

  @override
  Future<bool?> initialize({
    required InitializationSettings settings,
    DidReceiveNotificationResponseCallback? onDidReceiveNotificationResponse,
  }) async =>
      true;

  @override
  Future<bool?> requestAndroidNotificationsPermission() async => true;

  @override
  Future<void> show({
    required int id,
    String? title,
    String? body,
    NotificationDetails? notificationDetails,
    String? payload,
  }) async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
  });

  AnalyzeRequest makeRequest({
    String payeeVpa = 'test@okaxis',
    String untrustedPn = 'Test Payee',
    double amountInr = 100,
    String txnType = 'PAY',
    String mcc = '',
    bool signaturePresent = false,
    AnalyzeContext context = const AnalyzeContext(),
    DateTime? timestamp,
  }) {
    return AnalyzeRequest(
      txId: 'TX_BREAKDOWN_1',
      rawUri: 'upi://pay?pa=$payeeVpa&am=$amountInr',
      payeeVpa: payeeVpa,
      untrustedPn: untrustedPn,
      amountInr: amountInr,
      txnType: txnType,
      mcc: mcc,
      signaturePresent: signaturePresent,
      context: context,
      timestamp: timestamp ?? DateTime.utc(2026, 12, 22, 14, 0),
    );
  }

  group('ScoreBreakdown & ApiMapper math', () {
    test('FakeFraudRepository additive & subtractive factors sum cleanly before 0-100 clamp', () async {
      final repo = FakeFraudRepository();

      // Signed clean low-value transaction includes subtractive DECREASE factor (-6).
      final lowSigned = await repo.analyzeTransaction(
        makeRequest(
          payeeVpa: 'fresh.bakery@okicici',
          amountInr: 120,
          signaturePresent: true,
        ),
      );
      final lowBd = lowSigned.scoreBreakdown!;
      expect(
        lowBd.factors.any((f) => f.direction == ScoreFactorDirection.decrease),
        isTrue,
      );
      expect(lowBd.rawUnclampedTotal.clamp(0, 100), lowBd.clampedTotal);
      expect(lowBd.clampedTotal, lowSigned.riskScore);
      expect(lowBd.wasClamped, isFalse);

      // Heavily stacked risk signals exceed 100 before clamping.
      final extreme = await repo.analyzeTransaction(
        makeRequest(
          payeeVpa: 'kyc.refund99@okaxis',
          untrustedPn: 'KYC Refund',
          amountInr: 25000,
          txnType: 'MANDATE',
          mcc: '4900',
          signaturePresent: false,
          context: const AnalyzeContext(
            isActiveCall: true,
            simChanged24h: true,
            isNewDevice: true,
          ),
          timestamp: DateTime.utc(2026, 12, 22, 3, 0),
        ),
      );
      final extremeBd = extreme.scoreBreakdown!;
      expect(extremeBd.rawUnclampedTotal, greaterThan(100));
      expect(extremeBd.clampedTotal, 100);
      expect(extreme.riskScore, 100);
      expect(extremeBd.wasClamped, isTrue);
      expect(extremeBd.formatEquationStrip(), contains('clamped to 100 / 100'));

      // Scenario preset + extra context toggle preserves exact arithmetic sum.
      final modifiedPreset = await repo.analyzeTransaction(
        makeRequest(
          payeeVpa: 'flash.deals24@oksbi',
          amountInr: 2400,
          context: const AnalyzeContext(isActiveCall: true),
        ),
      );
      final presetBd = modifiedPreset.scoreBreakdown!;
      expect(presetBd.rawUnclampedTotal.clamp(0, 100), modifiedPreset.riskScore);
      expect(presetBd.clampedTotal, modifiedPreset.riskScore);
    });

    test('ApiMapper scales 0.0-1.0 float score_breakdown accurately', () {
      final request = makeRequest(
        payeeVpa: 'besc0m@okaxis',
        amountInr: 4850,
        txnType: 'MANDATE',
      );
      final verdict = ApiMapper.verdictFromJson(
        {
          'tx_id': 'TX_FLOAT_BD',
          'risk_score': 0.88,
          'risk_tier': 'HIGH',
          'score_breakdown': {
            'base_score': 0.10,
            'factors': [
              {
                'id': 'BRAND_HOMOGLYPH',
                'category': 'RULE',
                'label': 'Lookalike VPA',
                'raw_signal': 'besc0m vs bescom',
                'weight_or_points': 0.42,
                'direction': 'INCREASE',
              },
              {
                'id': 'MANDATE_TRAP',
                'category': 'CONTEXT',
                'label': 'AutoPay mandate',
                'raw_signal': 'txn_type = MANDATE',
                'weight_or_points': 0.36,
                'direction': 'INCREASE',
              },
            ],
          },
        },
        request: request,
      );

      final bd = verdict.scoreBreakdown!;
      expect(verdict.riskScore, 88);
      expect(bd.isExactApiBreakdown, isTrue);
      expect(bd.scoringSourceLabel, 'Exact API Breakdown');
      expect(bd.baseScore, 10);
      expect(bd.clampedTotal, 88);
      expect(bd.rawUnclampedTotal, 88);
      expect(bd.factors[0].rawSignal, 'besc0m vs bescom');
      expect(bd.factors[0].weightOrPoints, 42);
      expect(bd.factors[1].weightOrPoints, 36);
    });

    test('ApiMapper does not fabricate fake weights when live API omits breakdown and labels Local Pre-Check Signals separately', () {
      final request = makeRequest(
        payeeVpa: 'unknown.desk@ybl',
        txnType: 'MANDATE',
        signaturePresent: false,
        context: const AnalyzeContext(isActiveCall: true),
      );
      final verdict = ApiMapper.verdictFromJson(
        const {'risk_score': 0.61},
        request: request,
      );

      final bd = verdict.scoreBreakdown!;
      expect(verdict.riskScore, 61);
      expect(bd.isExactApiBreakdown, isFalse);
      expect(bd.scoringSourceLabel, 'Estimated Local Factors');
      expect(bd.clampedTotal, 61);
      expect(bd.rawUnclampedTotal, 61);
      expect(
        bd.scoredFactors.single.source,
        ScoreFactorSource.apiVerified,
      );
      expect(bd.scoredFactors.single.weightOrPoints, 61);
      expect(bd.localPreCheckSignals, isNotEmpty);
      expect(
        bd.localPreCheckSignals.every(
          (f) =>
              f.weightOrPoints == 0 &&
              f.label.contains('Local Pre-Check Signal') &&
              f.source == ScoreFactorSource.localHeuristic,
        ),
        isTrue,
      );
    });
  });

  group('VerdictScreen ScoreBreakdown widget tests', () {
    testWidgets('expands "How this score was calculated" and shows +/- points, raw signal, badge, legend, and JSON inspector', (
      WidgetTester tester,
    ) async {
      final request = makeRequest(
        payeeVpa: 'besc0m@okaxis',
        untrustedPn: 'BESCOM',
        amountInr: 4850,
        txnType: 'MANDATE',
      );
      const breakdown = ScoreBreakdown(
        baseScore: 16,
        factors: [
          ScoreFactor(
            id: 'BRAND_HOMOGLYPH',
            category: ScoreFactorCategory.rule,
            label: 'Brand homoglyph VPA detected',
            rawSignal: 'besc0m vs bescom',
            weightOrPoints: 50,
            direction: ScoreFactorDirection.increase,
            source: ScoreFactorSource.apiVerified,
          ),
          ScoreFactor(
            id: 'TRUSTED_BANK_HANDLE',
            category: ScoreFactorCategory.community,
            label: 'Recognized bank PSP handle adjustment',
            rawSignal: '@okaxis',
            weightOrPoints: 4,
            direction: ScoreFactorDirection.decrease,
            source: ScoreFactorSource.apiVerified,
          ),
        ],
        clampedTotal: 62,
        riskTier: RiskTier.medium,
        actionReason: 'Score in 35–69 medium-risk band.',
        scoringSourceLabel: 'Exact API Breakdown',
        isExactApiBreakdown: true,
        rawSignals: {'payee_vpa': 'besc0m@okaxis', 'txn_type': 'MANDATE'},
      );
      const verdict = RiskVerdict(
        txId: 'TX_WIDGET_BD',
        riskScore: 62,
        riskTier: RiskTier.medium,
        recommendedAction: RecommendedAction.countdown30s,
        verifiedLegalName: 'Unverified Personal Account',
        communityStatus: CommunityStatus.unverifiedCaution,
        reasonCodes: [
          ReasonCode(
            code: 'BRAND_HOMOGLYPH',
            label: 'Brand homoglyph VPA detected',
            points: 50,
          ),
        ],
        latencyMs: 3.1,
        payeeVpa: 'besc0m@okaxis',
        untrustedPayeeName: 'BESCOM',
        amountInr: 4850,
        scoreBreakdown: breakdown,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            alertServiceProvider.overrideWithValue(
              AlertService(
                gateway: _StubNotificationGateway(),
                onTriggerHaptics: (_) async {},
              ),
            ),
          ],
          child: MaterialApp(
            theme: AppTheme.light(),
            home: VerdictScreen(
              args: VerdictRouteArgs(request: request, verdict: verdict),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final scoreMathCard = find.byKey(const Key('verdict_score_breakdown_card'));
      await tester.scrollUntilVisible(
        scoreMathCard,
        150,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(scoreMathCard);
      await tester.tap(scoreMathCard);
      await tester.pumpAndSettle();

      expect(find.text('Live API Breakdown'), findsOneWidget);

      expect(find.byKey(const Key('verdict_equation_strip')), findsOneWidget);
      expect(find.textContaining('Base 16'), findsOneWidget);
      expect(find.text('+50'), findsOneWidget);
      expect(find.text('-4'), findsOneWidget);
      expect(find.text('0–34 Low'), findsOneWidget);
      expect(find.text('35–69 Caution'), findsOneWidget);
      expect(find.text('70–100 High'), findsOneWidget);

      final toggle = find.byKey(const Key('verdict_raw_signals_toggle'));
      await tester.scrollUntilVisible(
        toggle,
        120,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(toggle);
      await tester.pumpAndSettle();
      await tester.tap(toggle);
      await tester.pumpAndSettle();

      expect(find.textContaining('besc0m vs bescom'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.byKey(const Key('verdict_raw_signals_inspector')),
        120,
        scrollable: find.byType(Scrollable).first,
      );
      expect(
        find.byKey(const Key('verdict_raw_signals_inspector')),
        findsOneWidget,
      );
    });
  });
}
