import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:scam_scanner/data/mappers/api_mapper.dart';
import 'package:scam_scanner/data/models/models.dart';

void main() {
  group('ApiMapper.normalizeRiskScore', () {
    test('scales 0-1 float probabilities to 0-100 ints', () {
      expect(ApiMapper.normalizeRiskScore(0.0), 0);
      expect(ApiMapper.normalizeRiskScore(0.35), 35);
      expect(ApiMapper.normalizeRiskScore(0.884), 88);
      expect(ApiMapper.normalizeRiskScore(1.0), 100);
      expect(ApiMapper.normalizeRiskScore('0.64'), 64);
    });

    test('preserves and clamps 0-100 integer scores', () {
      expect(ApiMapper.normalizeRiskScore(0), 0);
      expect(ApiMapper.normalizeRiskScore(1), 1);
      expect(ApiMapper.normalizeRiskScore(58), 58);
      expect(ApiMapper.normalizeRiskScore(100), 100);
      expect(ApiMapper.normalizeRiskScore(135), 100);
      expect(ApiMapper.normalizeRiskScore(-12), 0);
      expect(ApiMapper.normalizeRiskScore('88'), 88);
    });

    test('handles null, NaN, and non-numeric values safely', () {
      expect(ApiMapper.normalizeRiskScore(null), 0);
      expect(ApiMapper.normalizeRiskScore(double.nan), 0);
      expect(ApiMapper.normalizeRiskScore(double.infinity), 0);
      expect(ApiMapper.normalizeRiskScore('invalid'), 0);
    });
  });

  group('ApiMapper.verdictFromJson', () {
    test('maps canonical /v1/analyze response completely', () {
      final decoded = jsonDecode('''
      {
        "tx_id": "TXN_CLIENT_001",
        "risk_score": 88,
        "risk_tier": "HIGH",
        "recommended_action": "RECOMMEND_1HR_HOLD",
        "verified_legal_name": "Unregistered Personal Account",
        "community_status": "UNVERIFIED_CAUTION",
        "reason_codes": [
          { "code": "BRAND_HOMOGLYPH", "label": "Lookalike VPA", "points": 32 }
        ],
        "latency_ms": 4.2,
        "cluster_nodes": [
          { "id": "n1", "label": "besc0m@okaxis", "role": "PAYEE" }
        ],
        "cluster_edges": [
          { "from": "n1", "to": "n2", "amount_inr": 4500, "delta_sec": 18 }
        ]
      }
      ''') as Map<String, dynamic>;

      final verdict = ApiMapper.verdictFromJson(decoded);

      expect(verdict.txId, 'TXN_CLIENT_001');
      expect(verdict.riskScore, 88);
      expect(verdict.riskTier, RiskTier.high);
      expect(verdict.recommendedAction, RecommendedAction.hold1Hr);
      expect(verdict.verifiedLegalName, 'Unregistered Personal Account');
      expect(verdict.communityStatus, CommunityStatus.unverifiedCaution);
      expect(verdict.reasonCodes.single.code, 'BRAND_HOMOGLYPH');
      expect(verdict.reasonCodes.single.points, 32);
      expect(verdict.latencyMs, 4.2);
      expect(verdict.muleGraph.nodes.single.label, 'besc0m@okaxis');
      expect(verdict.muleGraph.edges.single.deltaSec, 18);
    });

    test('derives missing optional fields from normalized float score', () {
      final request = AnalyzeRequest(
        txId: 'TXN_REQ_99',
        rawUri: 'upi://pay?pa=test@ybl&am=500',
        payeeVpa: 'test@ybl',
        untrustedPn: 'Test Payee',
        amountInr: 500,
        txnType: 'PAY',
        timestamp: DateTime.utc(2026, 12, 21),
      );

      final verdict = ApiMapper.verdictFromJson(
        const {'risk_score': 0.52},
        request: request,
      );

      expect(verdict.txId, 'TXN_REQ_99');
      expect(verdict.riskScore, 52);
      expect(verdict.riskTier, RiskTier.medium);
      expect(verdict.recommendedAction, RecommendedAction.countdown30s);
      expect(verdict.verifiedLegalName, 'Unverified Account');
      expect(verdict.communityStatus, CommunityStatus.unverifiedCaution);
      expect(verdict.reasonCodes, isEmpty);
      expect(verdict.muleGraph.isEmpty, isTrue);
      expect(verdict.payeeVpa, 'test@ybl');
      expect(verdict.amountInr, 500);
    });

    test('maps camelCase and alternate backend field aliases', () {
      final verdict = ApiMapper.verdictFromJson(const {
        'txId': 'TX_ALT_1',
        'score': 0.14,
        'legalName': 'Verified Coffee House',
        'status': 'VERIFIED_MERCHANT',
        'reasons': [
          {'id': 'CLEAN_MERCHANT', 'message': 'Verified KYC', 'weight': 4},
        ],
        'muleGraph': {
          'nodes': [
            {'id': 'a', 'vpa': 'shop@icici', 'role': 'PAYEE'},
          ],
          'edges': <Map<String, Object?>>[],
        },
      });

      expect(verdict.txId, 'TX_ALT_1');
      expect(verdict.riskScore, 14);
      expect(verdict.riskTier, RiskTier.low);
      expect(verdict.recommendedAction, RecommendedAction.allow);
      expect(verdict.verifiedLegalName, 'Verified Coffee House');
      expect(verdict.communityStatus, CommunityStatus.verifiedMerchant);
      expect(verdict.reasonCodes.single.label, 'Verified KYC');
      expect(verdict.muleGraph.nodes.single.label, 'shop@icici');
    });

    test('handles forum report with missing optional fields', () {
      final report = ApiMapper.forumReportFromJson(const {
        'id': 'r1',
        'payee_vpa': 'scam@ybl',
        'amount_inr': 1200,
        'category': 'QR Phish',
      });

      expect(report.id, 'r1');
      expect(report.maskedReporter, 'Anon');
      expect(report.utrMasked, '');
      expect(report.upvotes, 0);
      expect(report.communityStatus, CommunityStatus.unverifiedCaution);
    });
  });
}
