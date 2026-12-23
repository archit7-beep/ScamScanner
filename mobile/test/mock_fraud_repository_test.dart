import 'package:flutter_test/flutter_test.dart';
import 'package:scam_scanner/data/models/models.dart';
import 'helpers/fake_fraud_repository.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late FakeFraudRepository repository;

  setUp(() {
    repository = FakeFraudRepository();
  });

  AnalyzeRequest buildRequest({
    required String payeeVpa,
    String rawUri = '',
    String untrustedPn = '',
    double amountInr = 100,
    String txnType = 'PAY',
    String mcc = '',
    bool signaturePresent = false,
    AnalyzeContext context = const AnalyzeContext(),
  }) {
    return AnalyzeRequest(
      txId: 'TXN_MOCK_TEST',
      rawUri: rawUri,
      payeeVpa: payeeVpa,
      untrustedPn: untrustedPn,
      amountInr: amountInr,
      txnType: txnType,
      mcc: mcc,
      signaturePresent: signaturePresent,
      context: context,
      timestamp: DateTime.utc(2026, 12, 21),
    );
  }

  group('MockFraudRepository scenarios and deterministic scoring', () {
    test('loads all 6 preset scenarios with LOW, MEDIUM, and HIGH tiers', () async {
      final chaiVerdict = await repository.analyzeTransaction(
        buildRequest(payeeVpa: 'chaispot.upi@okicici', amountInr: 40),
      );
      expect(chaiVerdict.riskTier, RiskTier.low);
      expect(chaiVerdict.riskScore, lessThan(35));
      expect(chaiVerdict.recommendedAction, RecommendedAction.allow);
      expect(chaiVerdict.isFromMock, isFalse);

      final velocityVerdict = await repository.analyzeTransaction(
        buildRequest(payeeVpa: 'flash.deals24@oksbi', amountInr: 2400),
      );
      expect(velocityVerdict.riskTier, RiskTier.medium);
      expect(velocityVerdict.riskScore, inInclusiveRange(35, 69));
      expect(velocityVerdict.recommendedAction, RecommendedAction.countdown30s);
      expect(velocityVerdict.muleGraph.isNotEmpty, isTrue);

      final bescomVerdict = await repository.analyzeTransaction(
        buildRequest(payeeVpa: 'besc0m@okaxis', amountInr: 4850),
      );
      expect(bescomVerdict.riskTier, RiskTier.high);
      expect(bescomVerdict.riskScore, greaterThanOrEqualTo(70));
      expect(bescomVerdict.recommendedAction, RecommendedAction.hold1Hr);
      expect(
        bescomVerdict.reasonCodes.map((r) => r.code),
        contains('BRAND_HOMOGLYPH'),
      );
      expect(bescomVerdict.muleGraph.nodes, hasLength(2));

      final mandateVerdict = await repository.analyzeTransaction(
        buildRequest(payeeVpa: 'kyc.refunddesk@ybl', amountInr: 1999),
      );
      expect(mandateVerdict.riskTier, RiskTier.high);

      final simSwapVerdict = await repository.analyzeTransaction(
        buildRequest(payeeVpa: 'cyber.verify99@axl', amountInr: 15000),
      );
      expect(simSwapVerdict.riskTier, RiskTier.high);
      expect(simSwapVerdict.recommendedAction, RecommendedAction.block);

      final verifiedMerchant = await repository.analyzeTransaction(
        buildRequest(payeeVpa: 'dmart.retail@icici', amountInr: 650),
      );
      expect(verifiedMerchant.riskTier, RiskTier.low);
      expect(
        verifiedMerchant.communityStatus,
        CommunityStatus.verifiedMerchant,
      );
    });

    test('produces LOW, MEDIUM, and HIGH for custom non-preset inputs', () async {
      final lowCustom = await repository.analyzeTransaction(
        buildRequest(
          payeeVpa: 'local.bakery@okicici',
          amountInr: 120,
          signaturePresent: true,
        ),
      );
      expect(lowCustom.riskTier, RiskTier.low);

      final mediumCustom = await repository.analyzeTransaction(
        buildRequest(
          payeeVpa: 'unknown.seller@ybl',
          amountInr: 3500,
          mcc: '5999',
          signaturePresent: false,
          context: const AnalyzeContext(isNewDevice: true),
        ),
      );
      expect(mediumCustom.riskTier, RiskTier.medium);

      final highCustom = await repository.analyzeTransaction(
        buildRequest(
          payeeVpa: 'fast.refund@oksbi',
          rawUri: 'upi://mandate?pa=fast.refund@oksbi&am=5000',
          txnType: 'MANDATE',
          amountInr: 5000,
          context: const AnalyzeContext(isActiveCall: true),
        ),
      );
      expect(highCustom.riskTier, RiskTier.high);
    });

    test('Stop Switch triggers immediate local HIGH block', () async {
      final verdict = await repository.analyzeTransaction(
        buildRequest(
          payeeVpa: 'chaispot.upi@okicici',
          amountInr: 40,
          context: const AnalyzeContext(stopSwitchActive: true),
        ),
      );
      expect(verdict.riskScore, 100);
      expect(verdict.riskTier, RiskTier.high);
      expect(verdict.isLocalStopBlock, isTrue);
      expect(verdict.recommendedAction, RecommendedAction.block);
    });

    test('forum seed includes both anti-brigading tiers and 1-vote-per-account logic', () async {
      final reports = await repository.fetchForumReports();
      final statuses = reports.map((r) => r.communityStatus).toSet();

      expect(statuses, contains(CommunityStatus.unverifiedCaution));
      expect(statuses, contains(CommunityStatus.evidenceWeightedBlock));

      final target = reports.firstWhere(
        (r) => r.communityStatus == CommunityStatus.unverifiedCaution,
      );
      final initialUpvotes = target.upvotes;

      final afterUpvote = await repository.voteForumReport(
        reportId: target.id,
        vote: VoteType.upvote,
      );
      expect(afterUpvote.upvotes, initialUpvotes + 1);
      expect(afterUpvote.userVote, VoteType.upvote);

      // Switching vote decrements upvote and increments corroborate.
      final afterSwitch = await repository.voteForumReport(
        reportId: target.id,
        vote: VoteType.corroborate,
      );
      expect(afterSwitch.upvotes, initialUpvotes);
      expect(afterSwitch.corroborations, target.corroborations + 1);
      expect(afterSwitch.userVote, VoteType.corroborate);
    });
  });
}
