import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:scam_scanner/data/mappers/api_mapper.dart';
import 'package:scam_scanner/data/models/models.dart';
import 'package:scam_scanner/data/repositories/fraud_repository.dart';

/// Test-only offline [FraudRepository] backed by bundled JSON fixtures so unit
/// and widget tests remain fast and independent of live network calls.
class FakeFraudRepository implements FraudRepository {
  FakeFraudRepository({AssetBundle? assetBundle})
      : _assetBundle = assetBundle ?? rootBundle;

  static const _scenariosPath = 'assets/mock/scenarios.json';
  static const _forumSeedPath = 'assets/mock/forum_seed.json';
  static const _muleGraphSeedPath = 'assets/mock/mule_graph_seed.json';

  final AssetBundle _assetBundle;

  List<_FakeScenario>? _scenarios;
  List<ForumReport>? _forumReports;
  final Map<String, List<ForumComment>> _forumCommentsByReport = {};
  Map<String, MuleGraph>? _muleGraphs;

  final List<Map<String, Object?>> feedbackHistory = [];
  final List<OccupationTag> occupationTagHistory = [];

  Future<List<_FakeScenario>> _loadScenarios() async {
    if (_scenarios != null) return _scenarios!;
    final raw = await _assetBundle.loadString(_scenariosPath);
    final decoded = jsonDecode(raw) as List<dynamic>;
    _scenarios = decoded
        .whereType<Map>()
        .map((item) => _FakeScenario.fromJson(Map<String, dynamic>.from(item)))
        .toList(growable: false);
    return _scenarios!;
  }

  Future<Map<String, MuleGraph>> _loadMuleGraphs() async {
    if (_muleGraphs != null) return _muleGraphs!;
    final raw = await _assetBundle.loadString(_muleGraphSeedPath);
    final decoded = jsonDecode(raw) as Map<String, dynamic>;
    final mapped = <String, MuleGraph>{};
    for (final entry in decoded.entries) {
      if (entry.value is Map) {
        mapped[entry.key.toLowerCase()] = ApiMapper.muleGraphFromJson(
          Map<String, dynamic>.from(entry.value as Map),
        );
      }
    }
    _muleGraphs = mapped;
    return mapped;
  }

  Future<List<ForumReport>> _ensureForumLoaded() async {
    if (_forumReports != null) return _forumReports!;
    final raw = await _assetBundle.loadString(_forumSeedPath);
    final decoded = jsonDecode(raw);
    _forumReports = List<ForumReport>.from(
      ApiMapper.forumReportListFromJson(decoded),
    );
    if (decoded is List) {
      for (final item in decoded.whereType<Map>()) {
        final map = Map<String, dynamic>.from(item);
        final reportId = (map['id'] ?? '').toString();
        final rawComments = map['comments'];
        if (reportId.isNotEmpty && rawComments is List) {
          _forumCommentsByReport[reportId] = List<ForumComment>.from(
            ApiMapper.forumCommentListFromJson(
              rawComments,
              fallbackReportId: reportId,
            ),
          );
        }
      }
    }
    return _forumReports!;
  }

  @override
  Future<HealthCheckResult> checkHealth() async {
    await _loadScenarios();
    return const HealthCheckResult(
      isHealthy: true,
      latencyMs: 1.5,
      message: 'Connected to ScamScanner test fixture.',
    );
  }

  @override
  Future<RiskVerdict> analyzeTransaction(AnalyzeRequest request) async {
    if (request.context.stopSwitchActive) {
      const reason = ReasonCode(
        code: 'UPI_STOP_SWITCH_ACTIVE',
        label: 'UPI Stop Switch is ON — outgoing checks blocked locally',
        points: 100,
      );
      const breakdown = ScoreBreakdown(
        baseScore: 0,
        factors: [
          ScoreFactor(
            id: 'UPI_STOP_SWITCH_ACTIVE',
            category: ScoreFactorCategory.override,
            label: 'UPI Stop Switch engaged locally before network call',
            rawSignal: 'stop_switch_active = true',
            weightOrPoints: 100,
            direction: ScoreFactorDirection.increase,
            source: ScoreFactorSource.localHeuristic,
          ),
        ],
        clampedTotal: 100,
        riskTier: RiskTier.high,
        actionReason:
            'Local UPI Stop Switch overrides scoring and blocks payment.',
        scoringSourceLabel: 'Local Pre-Check',
        isExactApiBreakdown: true,
        rawSignals: {'stop_switch_active': true},
      );
      return RiskVerdict(
        txId: request.txId,
        riskScore: 100,
        riskTier: RiskTier.high,
        recommendedAction: RecommendedAction.block,
        verifiedLegalName: 'Local UPI Stop Switch Engaged',
        communityStatus: CommunityStatus.evidenceWeightedBlock,
        reasonCodes: const [reason],
        latencyMs: 0.4,
        isFromMock: false,
        isLocalStopBlock: true,
        payeeVpa: request.payeeVpa,
        untrustedPayeeName: request.untrustedPn,
        amountInr: request.amountInr,
        scoreBreakdown: breakdown,
      );
    }

    final scenarios = await _loadScenarios();
    final graphs = await _loadMuleGraphs();
    final normalizedVpa = request.payeeVpa.trim().toLowerCase();
    final normalizedUri = request.rawUri.trim().toLowerCase();

    final matched = _findMatchingScenario(
      scenarios,
      normalizedVpa: normalizedVpa,
      normalizedUri: normalizedUri,
    );

    if (matched != null) {
      return _applyContextModifiers(
        baseVerdict: matched.verdict,
        presetContext: matched.defaultContext,
        request: request,
        seededGraph: graphs[normalizedVpa],
      );
    }

    return _evaluateDeterministicFallback(
      request: request,
      seededGraph: graphs[normalizedVpa],
    );
  }

  _FakeScenario? _findMatchingScenario(
    List<_FakeScenario> scenarios, {
    required String normalizedVpa,
    required String normalizedUri,
  }) {
    for (final scenario in scenarios) {
      if (normalizedVpa.isNotEmpty &&
          scenario.payeeVpa.toLowerCase() == normalizedVpa) {
        return scenario;
      }
      if (normalizedUri.isNotEmpty &&
          scenario.rawUri.toLowerCase() == normalizedUri) {
        return scenario;
      }
    }
    return null;
  }

  RiskVerdict _applyContextModifiers({
    required RiskVerdict baseVerdict,
    required AnalyzeContext presetContext,
    required AnalyzeRequest request,
    required MuleGraph? seededGraph,
  }) {
    final reasons = List<ReasonCode>.from(baseVerdict.reasonCodes);
    final baseBreakdown = baseVerdict.scoreBreakdown;
    final baseScore = baseBreakdown?.baseScore ?? 0;
    final factors = <ScoreFactor>[
      if (baseBreakdown != null) ...baseBreakdown.scoredFactors,
    ];

    if (factors.isEmpty && baseScore == 0 && baseVerdict.riskScore > 0) {
      factors.add(
        ScoreFactor(
          id: 'SCENARIO_BASELINE',
          category: ScoreFactorCategory.rule,
          label: 'Fixture baseline score',
          rawSignal: request.payeeVpa,
          weightOrPoints: baseVerdict.riskScore,
          direction: ScoreFactorDirection.increase,
          source: ScoreFactorSource.apiVerified,
        ),
      );
    }

    if (request.context.isActiveCall && !presetContext.isActiveCall) {
      const reason = ReasonCode(
        code: 'ACTIVE_CALL_COERCION',
        label: 'Active voice call toggled during payment check',
        points: 20,
      );
      reasons.add(reason);
      factors.add(
        const ScoreFactor(
          id: 'ACTIVE_CALL_COERCION',
          category: ScoreFactorCategory.context,
          label: 'Active voice call toggled during payment check',
          rawSignal: 'is_active_call = true',
          weightOrPoints: 20,
          direction: ScoreFactorDirection.increase,
          source: ScoreFactorSource.localHeuristic,
        ),
      );
    }
    if (request.context.simChanged24h && !presetContext.simChanged24h) {
      const reason = ReasonCode(
        code: 'SIM_SWAP_RECENT_24H',
        label: 'Recent SIM swap (<24h) flagged in device context',
        points: 22,
      );
      reasons.add(reason);
      factors.add(
        const ScoreFactor(
          id: 'SIM_SWAP_RECENT_24H',
          category: ScoreFactorCategory.context,
          label: 'Recent SIM swap (<24h) flagged in device context',
          rawSignal: 'sim_changed_24h = true',
          weightOrPoints: 22,
          direction: ScoreFactorDirection.increase,
          source: ScoreFactorSource.localHeuristic,
        ),
      );
    }
    if (request.context.isNewDevice && !presetContext.isNewDevice) {
      const reason = ReasonCode(
        code: 'NEW_DEVICE_SIGNAL',
        label: 'Unfamiliar device session toggled',
        points: 12,
      );
      reasons.add(reason);
      factors.add(
        const ScoreFactor(
          id: 'NEW_DEVICE_SIGNAL',
          category: ScoreFactorCategory.context,
          label: 'Unfamiliar device session toggled',
          rawSignal: 'is_new_device = true',
          weightOrPoints: 12,
          direction: ScoreFactorDirection.increase,
          source: ScoreFactorSource.localHeuristic,
        ),
      );
    }
    if (request.timestamp.hour >= 1 &&
        request.timestamp.hour <= 4 &&
        !factors.any((f) => f.id.contains('3AM'))) {
      const reason = ReasonCode(
        code: 'LATE_NIGHT_3AM_ANOMALY',
        label: 'Late-night 01:00–04:59 risk window toggled',
        points: 16,
      );
      reasons.add(reason);
      factors.add(
        ScoreFactor(
          id: 'LATE_NIGHT_3AM_ANOMALY',
          category: ScoreFactorCategory.context,
          label: 'Late-night 01:00–04:59 risk window toggled',
          rawSignal:
              'timestamp_hour = ${request.timestamp.hour.toString().padLeft(2, '0')}:00',
          weightOrPoints: 16,
          direction: ScoreFactorDirection.increase,
          source: ScoreFactorSource.localHeuristic,
        ),
      );
    }

    final unclamped = baseScore +
        factors.fold<int>(0, (sum, factor) => sum + factor.signedPoints);
    final clampedScore = unclamped.clamp(0, 100);
    final tier = RiskTier.fromScore(clampedScore);
    final action = clampedScore == baseVerdict.riskScore
        ? baseVerdict.recommendedAction
        : switch (tier) {
            RiskTier.low => RecommendedAction.allow,
            RiskTier.medium => RecommendedAction.countdown30s,
            RiskTier.high => RecommendedAction.hold1Hr,
          };

    final graph = baseVerdict.muleGraph.isNotEmpty
        ? baseVerdict.muleGraph
        : (seededGraph ?? MuleGraph.empty);

    final breakdown = ScoreBreakdown(
      baseScore: baseScore,
      factors: List<ScoreFactor>.unmodifiable(factors),
      clampedTotal: clampedScore,
      riskTier: tier,
      actionReason: _actionReasonFor(tier, action),
      scoringSourceLabel: 'Exact API Breakdown',
      isExactApiBreakdown: true,
      rawSignals: {
        ...?baseBreakdown?.rawSignals,
        'tx_id': request.txId,
        'payee_vpa': request.payeeVpa,
        'amount_inr': request.amountInr,
        'txn_type': request.txnType,
        'context': request.context.toJson(),
      },
    );

    return baseVerdict.copyWith(
      txId: request.txId,
      riskScore: clampedScore,
      riskTier: tier,
      recommendedAction: action,
      reasonCodes: List<ReasonCode>.unmodifiable(reasons),
      muleGraph: graph,
      isFromMock: false,
      payeeVpa: request.payeeVpa.isNotEmpty
          ? request.payeeVpa
          : baseVerdict.payeeVpa,
      untrustedPayeeName: request.untrustedPn.isNotEmpty
          ? request.untrustedPn
          : baseVerdict.untrustedPayeeName,
      amountInr:
          request.amountInr > 0 ? request.amountInr : baseVerdict.amountInr,
      scoreBreakdown: breakdown,
    );
  }

  RiskVerdict _evaluateDeterministicFallback({
    required AnalyzeRequest request,
    required MuleGraph? seededGraph,
  }) {
    const baseScore = 14;
    final reasons = <ReasonCode>[];
    final factors = <ScoreFactor>[];
    final vpaLower = request.payeeVpa.toLowerCase();
    final pnLower = request.untrustedPn.toLowerCase();
    final uriLower = request.rawUri.toLowerCase();

    final isMandate = request.txnType.toUpperCase() == 'MANDATE' ||
        uriLower.startsWith('upi://mandate');
    if (isMandate) {
      const reason = ReasonCode(
        code: 'MANDATE_TRAP',
        label: 'Recurring AutoPay mandate intent detected',
        points: 36,
      );
      reasons.add(reason);
      factors.add(
        ScoreFactor(
          id: reason.code,
          category: ScoreFactorCategory.rule,
          label: reason.label,
          rawSignal: 'txn_type = ${request.txnType}',
          weightOrPoints: reason.points,
          direction: ScoreFactorDirection.increase,
          source: ScoreFactorSource.apiVerified,
        ),
      );
    }

    final looksLikeHomoglyph = vpaLower.contains('0') ||
        vpaLower.contains('kyc') ||
        vpaLower.contains('refund') ||
        vpaLower.contains('prize') ||
        vpaLower.contains('verify');
    if (looksLikeHomoglyph) {
      const reason = ReasonCode(
        code: 'BRAND_OR_DECOY_VPA',
        label: 'Lookalike or decoy handle pattern detected',
        points: 32,
      );
      reasons.add(reason);
      factors.add(
        ScoreFactor(
          id: reason.code,
          category: ScoreFactorCategory.rule,
          label: reason.label,
          rawSignal: request.payeeVpa,
          weightOrPoints: reason.points,
          direction: ScoreFactorDirection.increase,
          source: ScoreFactorSource.apiVerified,
        ),
      );
    }

    if (request.amountInr >= 1500) {
      const reason = ReasonCode(
        code: 'ELEVATED_AMOUNT_FIRST_PAYEE',
        label: 'Elevated amount to unverified payee',
        points: 18,
      );
      reasons.add(reason);
      factors.add(
        ScoreFactor(
          id: reason.code,
          category: ScoreFactorCategory.behavior,
          label: reason.label,
          rawSignal: 'amount_inr = ${request.amountInr.toInt()}',
          weightOrPoints: reason.points,
          direction: ScoreFactorDirection.increase,
          source: ScoreFactorSource.apiVerified,
        ),
      );
    }

    if (pnLower.contains('refund') || pnLower.contains('kyc')) {
      const reason = ReasonCode(
        code: 'DECOY_PAYEE_NAME',
        label: 'Untrusted pn field uses refund/KYC bait wording',
        points: 16,
      );
      reasons.add(reason);
      factors.add(
        ScoreFactor(
          id: reason.code,
          category: ScoreFactorCategory.rule,
          label: reason.label,
          rawSignal: 'pn = "${request.untrustedPn}"',
          weightOrPoints: reason.points,
          direction: ScoreFactorDirection.increase,
          source: ScoreFactorSource.apiVerified,
        ),
      );
    }

    if (request.signaturePresent) {
      const protective = ScoreFactor(
        id: 'SIGNED_QR_PROTECTIVE',
        category: ScoreFactorCategory.rule,
        label: 'Cryptographic merchant signature present',
        rawSignal: 'signature_present = true',
        weightOrPoints: 8,
        direction: ScoreFactorDirection.decrease,
        source: ScoreFactorSource.apiVerified,
      );
      factors.add(protective);
    }

    if (request.context.isActiveCall) {
      const reason = ReasonCode(
        code: 'ACTIVE_CALL_COERCION',
        label: 'Active voice call flagged during payment',
        points: 20,
      );
      reasons.add(reason);
      factors.add(
        ScoreFactor(
          id: reason.code,
          category: ScoreFactorCategory.context,
          label: reason.label,
          rawSignal: 'is_active_call = true',
          weightOrPoints: reason.points,
          direction: ScoreFactorDirection.increase,
          source: ScoreFactorSource.localHeuristic,
        ),
      );
    }

    if (request.context.simChanged24h) {
      const reason = ReasonCode(
        code: 'SIM_SWAP_RECENT_24H',
        label: 'Recent SIM swap (<24h)',
        points: 22,
      );
      reasons.add(reason);
      factors.add(
        ScoreFactor(
          id: reason.code,
          category: ScoreFactorCategory.context,
          label: reason.label,
          rawSignal: 'sim_changed_24h = true',
          weightOrPoints: reason.points,
          direction: ScoreFactorDirection.increase,
          source: ScoreFactorSource.localHeuristic,
        ),
      );
    }

    if (request.context.isNewDevice) {
      const reason = ReasonCode(
        code: 'NEW_DEVICE_SIGNAL',
        label: 'New or unrecognized device session',
        points: 12,
      );
      reasons.add(reason);
      factors.add(
        ScoreFactor(
          id: reason.code,
          category: ScoreFactorCategory.context,
          label: reason.label,
          rawSignal: 'is_new_device = true',
          weightOrPoints: reason.points,
          direction: ScoreFactorDirection.increase,
          source: ScoreFactorSource.localHeuristic,
        ),
      );
    }

    if (request.timestamp.hour >= 1 && request.timestamp.hour <= 4) {
      const reason = ReasonCode(
        code: 'LATE_NIGHT_3AM_ANOMALY',
        label: 'Late-night transaction window (01:00–04:59)',
        points: 16,
      );
      reasons.add(reason);
      factors.add(
        ScoreFactor(
          id: reason.code,
          category: ScoreFactorCategory.context,
          label: reason.label,
          rawSignal:
              'timestamp_hour = ${request.timestamp.hour.toString().padLeft(2, '0')}:00',
          weightOrPoints: reason.points,
          direction: ScoreFactorDirection.increase,
          source: ScoreFactorSource.localHeuristic,
        ),
      );
    }

    final unclamped = baseScore +
        factors.fold<int>(0, (sum, factor) => sum + factor.signedPoints);
    final score = unclamped.clamp(0, 100);
    final tier = RiskTier.fromScore(score);
    final action = switch (tier) {
      RiskTier.low => RecommendedAction.allow,
      RiskTier.medium => RecommendedAction.countdown30s,
      RiskTier.high => RecommendedAction.hold1Hr,
    };

    if (reasons.isEmpty) {
      reasons.add(
        const ReasonCode(
          code: 'STANDARD_CHECK_PASSED',
          label: 'No high-risk signals detected',
          points: 0,
        ),
      );
    }

    final breakdown = ScoreBreakdown(
      baseScore: baseScore,
      factors: List<ScoreFactor>.unmodifiable(factors),
      clampedTotal: score,
      riskTier: tier,
      actionReason: _actionReasonFor(tier, action),
      scoringSourceLabel: 'Exact API Breakdown',
      isExactApiBreakdown: true,
      rawSignals: {
        'tx_id': request.txId,
        'payee_vpa': request.payeeVpa,
        'amount_inr': request.amountInr,
        'txn_type': request.txnType,
        'signature_present': request.signaturePresent,
        'context': request.context.toJson(),
      },
    );

    return RiskVerdict(
      txId: request.txId,
      riskScore: score,
      riskTier: tier,
      recommendedAction: action,
      verifiedLegalName: request.signaturePresent
          ? (request.untrustedPn.isNotEmpty
              ? request.untrustedPn
              : 'Verified Merchant')
          : 'Unregistered Personal Account',
      communityStatus: tier == RiskTier.high
          ? CommunityStatus.evidenceWeightedBlock
          : (request.signaturePresent
              ? CommunityStatus.verifiedMerchant
              : CommunityStatus.unverifiedCaution),
      reasonCodes: List<ReasonCode>.unmodifiable(reasons),
      latencyMs: 3.2,
      muleGraph: seededGraph ?? MuleGraph.empty,
      isFromMock: false,
      payeeVpa: request.payeeVpa,
      untrustedPayeeName: request.untrustedPn,
      amountInr: request.amountInr,
      scoreBreakdown: breakdown,
    );
  }

  static String _actionReasonFor(RiskTier tier, RecommendedAction action) {
    return switch (tier) {
      RiskTier.low => 'Score 0–34 (LOW): safe to proceed (${action.wireValue}).',
      RiskTier.medium =>
        'Score 35–69 (MEDIUM): trigger 30s pause (${action.wireValue}).',
      RiskTier.high =>
        'Score 70–100 (HIGH): block / 1-hour cooling hold (${action.wireValue}).',
    };
  }

  @override
  Future<void> submitFeedback({
    required String txId,
    required FeedbackDecision decision,
    String? payeeVpa,
    String? note,
  }) async {
    feedbackHistory.add({
      'tx_id': txId,
      'decision': decision.wireValue,
      'payee_vpa': payeeVpa,
      'note': note,
      'timestamp': DateTime.now().toIso8601String(),
    });
  }

  @override
  Future<void> submitOccupationTag(OccupationTag tag) async {
    occupationTagHistory.add(tag);
  }

  @override
  Future<List<ForumReport>> fetchForumReports({
    String? query,
    String? category,
  }) async {
    final all = await _ensureForumLoaded();
    final q = (query ?? '').trim().toLowerCase();
    final cat = (category ?? '').trim().toLowerCase();

    return all.where((report) {
      if (cat.isNotEmpty && cat != 'all' && report.category.toLowerCase() != cat) {
        return false;
      }
      if (q.isEmpty) return true;
      return report.payeeVpa.toLowerCase().contains(q) ||
          report.payeeName.toLowerCase().contains(q) ||
          report.category.toLowerCase().contains(q) ||
          report.description.toLowerCase().contains(q);
    }).map((report) {
      final commentCount = _forumCommentsByReport[report.id]?.length;
      if (commentCount != null && commentCount > report.commentCount) {
        return report.copyWith(commentCount: commentCount);
      }
      return report;
    }).toList(growable: false);
  }

  @override
  Future<ForumReport?> fetchForumReportById(String reportId) async {
    final reports = await fetchForumReports();
    for (final r in reports) {
      if (r.id == reportId) return r;
    }
    return null;
  }

  @override
  Future<ForumReport> submitForumReport(ForumReportDraft draft) async {
    final list = await _ensureForumLoaded();
    final report = ForumReport(
      id: 'rep_local_${DateTime.now().microsecondsSinceEpoch}',
      maskedReporter: draft.isAnonymous
          ? 'Community Member'
          : (draft.reporterDisplayName.isNotEmpty
              ? draft.reporterDisplayName
              : 'Local Member'),
      payeeVpa: draft.payeeVpa,
      payeeName: draft.payeeName.isNotEmpty ? draft.payeeName : 'Reported Payee',
      amountInr: draft.amountInr,
      category: draft.category,
      description: draft.description,
      utrMasked: draft.utrMasked,
      communityStatus: CommunityStatus.unverifiedCaution,
      upvotes: 1,
      corroborations: 0,
      disputes: 0,
      userVote: VoteType.upvote,
      createdAt: DateTime.now(),
      reporterAccountId: draft.reporterAccountId,
      reporterDisplayName: draft.reporterDisplayName,
      reporterTrustTier: draft.reporterTrustTier,
      isAnonymous: draft.isAnonymous,
      reportCount: 1,
      utrVerified: draft.utrMasked.trim().length >= 8,
      attachments: draft.attachments,
      votesByAccount: draft.reporterAccountId.isNotEmpty
          ? {draft.reporterAccountId: VoteType.upvote}
          : const {},
    );
    list.insert(0, report);
    return report;
  }

  @override
  Future<ForumReport> voteForumReport({
    required String reportId,
    required VoteType vote,
    String accountId = UserAccount.guestVoterId,
  }) async {
    final list = await _ensureForumLoaded();
    final index = list.indexWhere((r) => r.id == reportId);
    if (index == -1) {
      throw StateError('Report $reportId not found');
    }

    final current = list[index];
    final voter =
        accountId.trim().isEmpty ? UserAccount.guestVoterId : accountId.trim();
    final prev = current.voteForAccount(voter);
    final togglingOff = prev == vote;

    var upvotes = current.upvotes;
    var corroborations = current.corroborations;
    var disputes = current.disputes;

    if (prev == VoteType.upvote) upvotes = (upvotes - 1).clamp(0, 999999);
    if (prev == VoteType.corroborate) {
      corroborations = (corroborations - 1).clamp(0, 999999);
    }
    if (prev == VoteType.dispute) disputes = (disputes - 1).clamp(0, 999999);

    final updatedVotes = Map<String, VoteType>.from(current.votesByAccount);
    if (togglingOff) {
      updatedVotes.remove(voter);
    } else {
      if (vote == VoteType.upvote) upvotes += 1;
      if (vote == VoteType.corroborate) corroborations += 1;
      if (vote == VoteType.dispute) disputes += 1;
      updatedVotes[voter] = vote;
    }

    final nextStatus = (current.utrVerified && corroborations >= 5)
        ? CommunityStatus.evidenceWeightedBlock
        : current.communityStatus;

    final updated = current.copyWith(
      upvotes: upvotes,
      corroborations: corroborations,
      disputes: disputes,
      userVote: togglingOff ? null : vote,
      clearUserVote: togglingOff,
      communityStatus: nextStatus,
      votesByAccount: Map<String, VoteType>.unmodifiable(updatedVotes),
    );
    list[index] = updated;
    return updated;
  }

  @override
  Future<List<ForumComment>> fetchForumComments(String reportId) async {
    await _ensureForumLoaded();
    return List<ForumComment>.unmodifiable(
      _forumCommentsByReport[reportId] ?? const [],
    );
  }

  @override
  Future<ForumComment> submitForumComment(ForumCommentDraft draft) async {
    await _ensureForumLoaded();
    final comments = _forumCommentsByReport.putIfAbsent(
      draft.reportId,
      () => <ForumComment>[],
    );

    String? normalizedParentId;
    final rawParent = draft.parentCommentId?.trim();
    if (rawParent != null && rawParent.isNotEmpty) {
      final target = comments.where((c) => c.id == rawParent).firstOrNull;
      normalizedParentId = (target?.parentCommentId != null &&
              target!.parentCommentId!.isNotEmpty)
          ? target.parentCommentId
          : rawParent;
    }

    final comment = ForumComment(
      id: 'cmt_${DateTime.now().microsecondsSinceEpoch}',
      reportId: draft.reportId,
      parentCommentId: normalizedParentId,
      accountId: draft.accountId,
      authorDisplayName: draft.authorDisplayName,
      authorTrustTier: draft.authorTrustTier,
      isAnonymous: draft.isAnonymous,
      body: draft.body,
      happenedToMeToo: draft.happenedToMeToo,
      attachments: draft.attachments,
      createdAt: DateTime.now(),
    );
    comments.add(comment);

    if (_forumReports != null) {
      final rIdx = _forumReports!.indexWhere((r) => r.id == draft.reportId);
      if (rIdx != -1) {
        final existing = _forumReports![rIdx];
        _forumReports![rIdx] = existing.copyWith(
          commentCount: comments.length,
        );
      }
    }

    return comment;
  }
}

class _FakeScenario {
  const _FakeScenario({
    required this.payeeVpa,
    required this.rawUri,
    required this.defaultContext,
    required this.verdict,
  });

  factory _FakeScenario.fromJson(Map<String, dynamic> json) {
    final req = Map<String, dynamic>.from(json['request'] as Map? ?? const {});
    final ctx = Map<String, dynamic>.from(req['context'] as Map? ?? const {});
    final verdictMap =
        Map<String, dynamic>.from(json['verdict'] as Map? ?? const {});
    return _FakeScenario(
      payeeVpa: (req['payee_vpa'] ?? '').toString(),
      rawUri: (req['raw_uri'] ?? '').toString(),
      defaultContext: AnalyzeContext.fromJson(ctx),
      verdict: ApiMapper.verdictFromJson(verdictMap, isFromMock: false),
    );
  }

  final String payeeVpa;
  final String rawUri;
  final AnalyzeContext defaultContext;
  final RiskVerdict verdict;
}
