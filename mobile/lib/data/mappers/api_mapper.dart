import '../models/models.dart';

/// Isolates external backend JSON field variations from internal UI/domain models.
class ApiMapper {
  const ApiMapper._();

  static RiskVerdict verdictFromJson(
    Map<String, dynamic> json, {
    AnalyzeRequest? request,
    bool isFromMock = false,
  }) {
    final txId = _readString(
          json,
          const ['tx_id', 'txId', 'transaction_id'],
        ) ??
        request?.txId ??
        '';

    final score = normalizeRiskScore(
      _readFirst(json, const ['risk_score', 'riskScore', 'score']),
    );
    final rawScoreObj =
        _readFirst(json, const ['risk_score', 'riskScore', 'score']);
    final floatScaleUsed = _isProbabilityFloat(rawScoreObj);

    final rawTier = _readString(
      json,
      const ['risk_tier', 'riskTier', 'tier', 'risk_level'],
    );
    final tier = _parseRiskTier(rawTier, fallbackScore: score);

    final rawAction = _readString(
      json,
      const [
        'recommended_action',
        'recommendedAction',
        'firewall_decision',
        'decision',
        'action',
      ],
    );
    final action = _parseRecommendedAction(rawAction, fallbackTier: tier);

    final parsedUpi = json['parsed_upi'] is Map
        ? Map<String, dynamic>.from(json['parsed_upi'] as Map)
        : null;
    final parsedFields = parsedUpi != null && parsedUpi['fields'] is Map
        ? Map<String, dynamic>.from(parsedUpi['fields'] as Map)
        : null;
    final brandAnalysis = json['brand_analysis'] is Map
        ? Map<String, dynamic>.from(json['brand_analysis'] as Map)
        : null;
    final reputation = json['reputation'] is Map
        ? Map<String, dynamic>.from(json['reputation'] as Map)
        : null;

    final verifiedLegalName = _readString(
          json,
          const [
            'verified_legal_name',
            'verifiedLegalName',
            'legal_name',
            'legalName',
          ],
        ) ??
        (brandAnalysis?['merchant_identity_verified'] == true &&
                brandAnalysis?['matched_brand'] != null
            ? '${brandAnalysis!['matched_brand']} (Verified Merchant)'
            : null) ??
        (reputation?['classification']?.toString() == 'VERIFIED_SOURCE_RECORD'
            ? (reputation?['source']?.toString() ?? 'Verified Merchant')
            : null) ??
        'Unverified Account';

    final rawCommunity = _readString(
          json,
          const ['community_status', 'communityStatus', 'status'],
        ) ??
        reputation?['classification']?.toString();
    final communityStatus = _parseCommunityStatus(rawCommunity);

    final rawReasons = _readFirst(
      json,
      const ['reason_codes', 'reasonCodes', 'reasons'],
    );
    final reasonCodes = rawReasons != null
        ? _parseReasonCodes(rawReasons)
        : _parseFirewallReasons(json);

    final latencyMs = _parseDouble(
      _readFirst(json, const ['latency_ms', 'latencyMs', 'latency']),
    );

    final muleGraph = _parseMuleGraph(json);
    final breakdown = _buildScoreBreakdown(
      json: json,
      normalizedScore: score,
      floatScaleUsed: floatScaleUsed,
      tier: tier,
      action: action,
      reasonCodes: reasonCodes,
      request: request,
      txId: txId,
      latencyMs: latencyMs,
    );

    return RiskVerdict(
      txId: txId,
      riskScore: score,
      riskTier: tier,
      recommendedAction: action,
      verifiedLegalName: verifiedLegalName,
      communityStatus: communityStatus,
      reasonCodes: reasonCodes,
      latencyMs: latencyMs,
      muleGraph: muleGraph,
      isFromMock: isFromMock,
      payeeVpa: _readString(json, const ['payee_vpa', 'payeeVpa']) ??
          parsedFields?['pa']?.toString() ??
          request?.payeeVpa ??
          '',
      untrustedPayeeName:
          _readString(json, const ['untrusted_pn', 'untrustedPn']) ??
              parsedFields?['pn']?.toString() ??
              request?.untrustedPn ??
              '',
      amountInr: _parseDouble(
        _readFirst(json, const ['amount_inr', 'amountInr']) ??
            parsedFields?['am'],
        fallback: request?.amountInr ?? 0,
      ),
      scoreBreakdown: breakdown,
    );
  }

  /// Normalizes either a `0.0–1.0` float probability or a `0–100` integer score.
  static int normalizeRiskScore(Object? raw) {
    if (raw == null) {
      return 0;
    }
    if (raw is int) {
      return raw.clamp(0, 100);
    }
    if (raw is double) {
      if (raw.isNaN || raw.isInfinite) {
        return 0;
      }
      if (raw >= 0.0 && raw <= 1.0) {
        return (raw * 100).round().clamp(0, 100);
      }
      return raw.round().clamp(0, 100);
    }
    if (raw is String) {
      final trimmed = raw.trim();
      final parsed = num.tryParse(trimmed);
      if (parsed == null) {
        return 0;
      }
      if (trimmed.contains('.') && parsed >= 0 && parsed <= 1.0) {
        return (parsed * 100).round().clamp(0, 100);
      }
      return parsed.round().clamp(0, 100);
    }
    return 0;
  }

  static ForumReport forumReportFromJson(Map<String, dynamic> json) {
    final createdRaw = _readString(json, const ['created_at', 'createdAt']);
    final parsedDate =
        createdRaw != null ? DateTime.tryParse(createdRaw) : null;
    final utrMasked =
        _readString(json, const ['utr_masked', 'utrMasked', 'utr']) ?? '';
    final attachments = _parseAttachments(
      _readFirst(json, const ['attachments', 'evidence_images', 'images']),
    );
    final rawComments = _readFirst(json, const ['comments']);
    final parsedCommentCount = _parseInt(
      _readFirst(json, const ['comment_count', 'commentCount']),
      fallback: rawComments is List ? rawComments.length : 0,
    );

    final rawVotesByAccount = _readFirst(
      json,
      const ['votes_by_account', 'votesByAccount'],
    );
    final votesByAccount = <String, VoteType>{};
    if (rawVotesByAccount is Map) {
      for (final entry in rawVotesByAccount.entries) {
        final vote = VoteType.fromWire(entry.value?.toString());
        if (vote != null) {
          votesByAccount[entry.key.toString()] = vote;
        }
      }
    }

    final rawCommunity = _readString(
      json,
      const ['community_status', 'communityStatus'],
    );
    final isVerified =
        json['verified'] == true ||
        json['status']?.toString().toUpperCase() == 'APPROVED';

    return ForumReport(
      id: _readString(json, const ['id', 'report_id', 'reportId']) ?? '',
      maskedReporter: _readString(
            json,
            const [
              'masked_reporter',
              'maskedReporter',
              'reporter_handle',
              'reporter',
            ],
          ) ??
          'Anon',
      reporterAccountId: _readString(
            json,
            const ['reporter_account_id', 'reporterAccountId', 'account_id'],
          ) ??
          '',
      reporterDisplayName: _readString(
            json,
            const ['reporter_display_name', 'reporterDisplayName', 'reporter_handle'],
          ) ??
          '',
      reporterTrustTier: AccountTrustTier.fromWire(
        _readString(json, const ['reporter_trust_tier', 'reporterTrustTier']),
      ),
      isAnonymous: json['is_anonymous'] == true ||
          json['isAnonymous'] == true ||
          _readString(json, const ['reporter_handle'])?.toLowerCase() ==
              'anonymous',
      payeeVpa: _readString(json, const ['payee_vpa', 'payeeVpa', 'vpa']) ?? '',
      payeeName:
          _readString(json, const ['payee_name', 'payeeName', 'name']) ?? '',
      amountInr: _parseDouble(
        _readFirst(json, const ['amount_inr', 'amountInr', 'amount']),
      ),
      category:
          _readString(json, const ['category', 'scam_category']) ?? 'Other',
      description: _readString(
            json,
            const ['description', 'summary', 'notes'],
          ) ??
          '',
      utrMasked: utrMasked,
      utrVerified: json['utr_verified'] == true ||
          json['utrVerified'] == true ||
          utrMasked.trim().length >= 8,
      communityStatus: rawCommunity != null
          ? _parseCommunityStatus(rawCommunity)
          : (isVerified
              ? CommunityStatus.evidenceWeightedBlock
              : CommunityStatus.unverifiedCaution),
      reportCount: _parseInt(
        _readFirst(json, const ['report_count', 'reportCount']),
        fallback: 1,
      ),
      upvotes: _parseInt(_readFirst(json, const ['upvotes', 'upvote_count'])),
      corroborations: _parseInt(
        _readFirst(json, const ['corroborations', 'corroborate_count']),
      ),
      disputes: _parseInt(_readFirst(json, const ['disputes', 'dispute_count'])),
      userVote: VoteType.fromWire(
        _readString(json, const ['user_vote', 'userVote']),
      ),
      attachments: attachments,
      votesByAccount: Map<String, VoteType>.unmodifiable(votesByAccount),
      commentCount: parsedCommentCount,
      createdAt: parsedDate ?? DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
    );
  }

  static ForumAttachment forumAttachmentFromJson(Map<String, dynamic> json) {
    final pathOrUrl = _readString(
          json,
          const ['path_or_url', 'pathOrUrl', 'url', 'path'],
        ) ??
        '';
    return ForumAttachment.fromPathOrUrl(
      id: _readString(json, const ['id', 'attachment_id']) ??
          'att_${pathOrUrl.hashCode.abs()}',
      pathOrUrl: pathOrUrl,
      caption: _readString(json, const ['caption', 'label']) ?? '',
      isSensitive: json['is_sensitive'] == true || json['isSensitive'] == true,
      sourceType: _readString(json, const ['source_type', 'sourceType']),
    );
  }

  static List<ForumAttachment> _parseAttachments(Object? raw) {
    if (raw is! List) return const [];
    final results = <ForumAttachment>[];
    for (final item in raw) {
      if (item is Map) {
        final att = forumAttachmentFromJson(Map<String, dynamic>.from(item));
        if (att.pathOrUrl.isNotEmpty) {
          results.add(att);
        }
      } else if (item is String && item.trim().isNotEmpty) {
        results.add(
          ForumAttachment.fromPathOrUrl(
            id: 'att_${item.hashCode.abs()}',
            pathOrUrl: item.trim(),
          ),
        );
      }
    }
    return List<ForumAttachment>.unmodifiable(results);
  }

  static ForumComment forumCommentFromJson(
    Map<String, dynamic> json, {
    String fallbackReportId = '',
  }) {
    final createdRaw = _readString(json, const ['created_at', 'createdAt']);
    return ForumComment(
      id: _readString(json, const ['id', 'comment_id', 'commentId']) ?? '',
      reportId: _readString(json, const ['report_id', 'reportId']) ??
          fallbackReportId,
      parentCommentId: _readString(
        json,
        const ['parent_comment_id', 'parentCommentId'],
      ),
      accountId: _readString(json, const ['account_id', 'accountId']) ?? '',
      authorDisplayName: _readString(
            json,
            const ['author_display_name', 'authorDisplayName', 'author'],
          ) ??
          'Community Member',
      authorTrustTier: AccountTrustTier.fromWire(
        _readString(json, const ['author_trust_tier', 'authorTrustTier']),
      ),
      isAnonymous:
          json['is_anonymous'] == true || json['isAnonymous'] == true,
      body: _readString(json, const ['body', 'text', 'comment']) ?? '',
      happenedToMeToo: json['happened_to_me_too'] == true ||
          json['happenedToMeToo'] == true,
      attachments: _parseAttachments(
        _readFirst(json, const ['attachments', 'images']),
      ),
      createdAt: (createdRaw != null ? DateTime.tryParse(createdRaw) : null) ??
          DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
    );
  }

  static List<ForumComment> forumCommentListFromJson(
    Object? raw, {
    String fallbackReportId = '',
  }) {
    final list = _extractList(raw, const ['comments', 'items', 'data']);
    return list
        .whereType<Map>()
        .map(
          (item) => forumCommentFromJson(
            Map<String, dynamic>.from(item),
            fallbackReportId: fallbackReportId,
          ),
        )
        .toList(growable: false);
  }

  static List<ForumReport> forumReportListFromJson(Object? raw) {
    final list = _extractList(raw, const ['reports', 'items', 'data']);
    return list
        .whereType<Map>()
        .map((item) => forumReportFromJson(Map<String, dynamic>.from(item)))
        .toList(growable: false);
  }

  static MuleGraph muleGraphFromJson(Map<String, dynamic> json) =>
      _parseMuleGraph(json);

  static RiskTier _parseRiskTier(String? raw, {required int fallbackScore}) {
    if (raw == null) {
      return RiskTier.fromScore(fallbackScore);
    }
    switch (raw.trim().toUpperCase()) {
      case 'LOW':
      case 'SAFE':
        return RiskTier.low;
      case 'MEDIUM':
      case 'MED':
      case 'MODERATE':
        return RiskTier.medium;
      case 'HIGH':
      case 'CRITICAL':
      case 'BLOCK':
        return RiskTier.high;
      default:
        return RiskTier.fromScore(fallbackScore);
    }
  }

  static RecommendedAction _parseRecommendedAction(
    String? raw, {
    required RiskTier fallbackTier,
  }) {
    if (raw != null) {
      switch (raw.trim().toUpperCase()) {
        case 'ALLOW':
        case 'PASS':
        case 'PROCEED':
          return RecommendedAction.allow;
        case 'WARN':
        case 'RECOMMEND_30S_PAUSE':
        case 'PAUSE_30S':
        case 'COOLDOWN_30S':
          return RecommendedAction.countdown30s;
        case 'RECOMMEND_1HR_HOLD':
        case 'HOLD_1HR':
        case 'COOLING_HOLD':
          return RecommendedAction.hold1Hr;
        case 'BLOCK':
        case 'HARD_BLOCK':
        case 'REJECT':
          return RecommendedAction.block;
      }
    }
    return switch (fallbackTier) {
      RiskTier.low => RecommendedAction.allow,
      RiskTier.medium => RecommendedAction.countdown30s,
      RiskTier.high => RecommendedAction.hold1Hr,
    };
  }

  static CommunityStatus _parseCommunityStatus(String? raw) {
    if (raw == null) {
      return CommunityStatus.unverifiedCaution;
    }
    switch (raw.trim().toUpperCase()) {
      case 'VERIFIED_MERCHANT':
      case 'VERIFIED_SOURCE_RECORD':
      case 'VERIFIED':
        return CommunityStatus.verifiedMerchant;
      case 'EVIDENCE_WEIGHTED_BLOCK':
      case 'REPORTED_SCAM':
      case 'CONFIRMED_SCAM':
      case 'BLOCKED':
        return CommunityStatus.evidenceWeightedBlock;
      case 'UNVERIFIED_CAUTION':
      case 'SUSPICIOUS':
      case 'CAUTION':
      case 'UNVERIFIED':
        return CommunityStatus.unverifiedCaution;
      default:
        return CommunityStatus.unknown;
    }
  }

  static List<ReasonCode> _parseFirewallReasons(Map<String, dynamic> json) {
    final rules = (json['triggered_rules'] as List? ?? const [])
        .map((e) => e.toString().trim())
        .where((s) => s.isNotEmpty)
        .toList();
    final explanations = (json['explanations'] as List? ?? const [])
        .map((e) => e.toString().trim())
        .where((s) => s.isNotEmpty)
        .toList();
    final count = rules.length > explanations.length
        ? rules.length
        : explanations.length;
    if (count == 0) return const [];
    final results = <ReasonCode>[];
    for (var i = 0; i < count; i++) {
      final code = i < rules.length ? rules[i] : 'FIREWALL_SIGNAL';
      final label = i < explanations.length ? explanations[i] : code;
      results.add(ReasonCode(code: code, label: label, points: 0));
    }
    return List<ReasonCode>.unmodifiable(results);
  }

  static List<ReasonCode> _parseReasonCodes(Object? raw) {
    if (raw is! List) {
      return const [];
    }
    final results = <ReasonCode>[];
    for (final entry in raw) {
      if (entry is Map) {
        final map = Map<String, dynamic>.from(entry);
        final code = _readString(map, const ['code', 'id']) ?? 'SIGNAL';
        final label = _readString(
              map,
              const ['label', 'message', 'description', 'title'],
            ) ??
            code;
        final points = _parseInt(
          _readFirst(map, const ['points', 'weight', 'score_delta', 'delta']),
        );
        results.add(ReasonCode(code: code, label: label, points: points));
      } else if (entry is String && entry.trim().isNotEmpty) {
        results.add(ReasonCode(code: 'SIGNAL', label: entry.trim(), points: 0));
      }
    }
    return List<ReasonCode>.unmodifiable(results);
  }

  static MuleGraph _parseMuleGraph(Map<String, dynamic> json) {
    final nested = _readFirst(json, const ['mule_graph', 'muleGraph']);
    final container = nested is Map ? Map<String, dynamic>.from(nested) : json;

    final rawNodes = _readFirst(
      container,
      const ['cluster_nodes', 'clusterNodes', 'nodes'],
    );
    final rawEdges = _readFirst(
      container,
      const ['cluster_edges', 'clusterEdges', 'edges'],
    );

    final nodes = <MuleClusterNode>[];
    if (rawNodes is List) {
      for (final item in rawNodes.whereType<Map>()) {
        final map = Map<String, dynamic>.from(item);
        nodes.add(
          MuleClusterNode(
            id: _readString(map, const ['id']) ?? '',
            label: _readString(map, const ['label', 'vpa']) ?? '',
            role: _readString(map, const ['role']) ?? 'NODE',
          ),
        );
      }
    }

    final edges = <MuleClusterEdge>[];
    if (rawEdges is List) {
      for (final item in rawEdges.whereType<Map>()) {
        final map = Map<String, dynamic>.from(item);
        edges.add(
          MuleClusterEdge(
            from: _readString(map, const ['from', 'source']) ?? '',
            to: _readString(map, const ['to', 'target']) ?? '',
            amountInr: _parseDouble(
              _readFirst(map, const ['amount_inr', 'amountInr', 'amount']),
            ),
            deltaSec: _parseInt(
              _readFirst(map, const ['delta_sec', 'deltaSec', 'delay_sec']),
            ),
          ),
        );
      }
    }

    return MuleGraph(
      nodes: List<MuleClusterNode>.unmodifiable(nodes),
      edges: List<MuleClusterEdge>.unmodifiable(edges),
    );
  }

  static List<dynamic> _extractList(Object? raw, List<String> wrapperKeys) {
    if (raw is List) {
      return raw;
    }
    if (raw is Map) {
      final map = Map<String, dynamic>.from(raw);
      for (final key in wrapperKeys) {
        final inner = map[key];
        if (inner is List) {
          return inner;
        }
      }
    }
    return const [];
  }

  static Object? _readFirst(Map<String, dynamic> map, List<String> keys) {
    for (final key in keys) {
      if (map.containsKey(key) && map[key] != null) {
        return map[key];
      }
    }
    return null;
  }

  static String? _readString(Map<String, dynamic> map, List<String> keys) {
    final value = _readFirst(map, keys);
    if (value == null) {
      return null;
    }
    final str = value.toString().trim();
    return str.isEmpty ? null : str;
  }

  static int _parseInt(Object? raw, {int fallback = 0}) {
    if (raw is int) return raw;
    if (raw is num) return raw.round();
    if (raw is String) return int.tryParse(raw.trim()) ?? fallback;
    return fallback;
  }

  static double _parseDouble(Object? raw, {double fallback = 0.0}) {
    if (raw is double) return raw;
    if (raw is int) return raw.toDouble();
    if (raw is String) return double.tryParse(raw.trim()) ?? fallback;
    return fallback;
  }

  static bool _isProbabilityFloat(Object? raw) {
    if (raw is double) {
      return !raw.isNaN && !raw.isInfinite && raw >= 0.0 && raw <= 1.0;
    }
    if (raw is String) {
      final trimmed = raw.trim();
      final parsed = num.tryParse(trimmed);
      return parsed != null &&
          trimmed.contains('.') &&
          parsed >= 0 &&
          parsed <= 1.0;
    }
    return false;
  }

  static int _normalizeFactorDelta(
    Object? raw, {
    required bool preferFloatScale,
  }) {
    if (raw == null) return 0;
    if (raw is int) return raw;
    if (raw is double) {
      if (raw.isNaN || raw.isInfinite) return 0;
      if (preferFloatScale && raw.abs() <= 1.0) {
        return (raw * 100).round();
      }
      return raw.round();
    }
    if (raw is String) {
      final trimmed = raw.trim();
      final parsed = num.tryParse(trimmed);
      if (parsed == null) return 0;
      if ((preferFloatScale || trimmed.contains('.')) && parsed.abs() <= 1.0) {
        return (parsed * 100).round();
      }
      return parsed.round();
    }
    return 0;
  }

  static ScoreBreakdown _buildScoreBreakdown({
    required Map<String, dynamic> json,
    required int normalizedScore,
    required bool floatScaleUsed,
    required RiskTier tier,
    required RecommendedAction action,
    required List<ReasonCode> reasonCodes,
    required AnalyzeRequest? request,
    required String txId,
    required double latencyMs,
  }) {
    final rawSignals = <String, dynamic>{
      'tx_id': txId,
      'risk_score': normalizedScore,
      'risk_tier': tier.wireValue,
      'recommended_action': action.wireValue,
      'latency_ms': latencyMs,
      if (request != null) ...{
        'payee_vpa': request.payeeVpa,
        'untrusted_pn': request.untrustedPn,
        'amount_inr': request.amountInr,
        'txn_type': request.txnType,
        'mcc': request.mcc,
        'signature_present': request.signaturePresent,
        'caller_source': request.callerSource,
        'context': request.context.toJson(),
      },
      if (reasonCodes.isNotEmpty)
        'reason_codes': reasonCodes.map((r) => r.toJson()).toList(),
    };

    final actionReason = _defaultActionReason(tier, action);
    final rawBreakdownObj = _readFirst(
      json,
      const ['score_breakdown', 'scoreBreakdown', 'breakdown'],
    );

    if (rawBreakdownObj is Map) {
      final map = Map<String, dynamic>.from(rawBreakdownObj);
      final baseScore = _normalizeFactorDelta(
        _readFirst(map, const ['base_score', 'baseScore']),
        preferFloatScale: floatScaleUsed,
      );
      final rawFactors = _readFirst(map, const ['factors', 'items']);
      final parsedFactors = <ScoreFactor>[];
      if (rawFactors is List) {
        for (final entry in rawFactors.whereType<Map>()) {
          final item = Map<String, dynamic>.from(entry);
          final rawDelta = _readFirst(
            item,
            const ['weight_or_points', 'weightOrPoints', 'points', 'weight', 'delta'],
          );
          final signedDelta = _normalizeFactorDelta(
            rawDelta,
            preferFloatScale: floatScaleUsed,
          );
          final direction = ScoreFactorDirection.fromWire(
            _readString(item, const ['direction']),
            numericValue: signedDelta,
          );
          final id = _readString(item, const ['id', 'code']) ?? 'FACTOR';
          parsedFactors.add(
            ScoreFactor(
              id: id,
              category: ScoreFactorCategory.fromWire(
                _readString(item, const ['category']),
              ),
              label: _readString(item, const ['label', 'message']) ?? id,
              rawSignal: _readString(item, const ['raw_signal', 'rawSignal']) ??
                  _inferRawSignal(id, request),
              weightOrPoints: signedDelta.abs(),
              direction: direction,
              source: ScoreFactorSource.fromWire(
                _readString(item, const ['source']) ?? 'API_VERIFIED',
              ),
            ),
          );
        }
      }

      if (parsedFactors.isNotEmpty) {
        return ScoreBreakdown(
          baseScore: baseScore,
          factors: List<ScoreFactor>.unmodifiable(parsedFactors),
          clampedTotal: normalizedScore,
          riskTier: tier,
          actionReason:
              _readString(map, const ['action_reason', 'actionReason']) ??
                  actionReason,
          scoringSourceLabel: _readString(
                map,
                const ['scoring_source_label', 'scoringSourceLabel'],
              ) ??
              'Exact API Breakdown',
          isExactApiBreakdown: true,
          rawSignals: rawSignals,
        );
      }
    }

    // Check if reason_codes already form an exact weighted sum matching score.
    final reasonSum = reasonCodes.fold<int>(0, (sum, r) => sum + r.points);
    final explicitBase = _normalizeFactorDelta(
      _readFirst(json, const ['base_score', 'baseScore']),
      preferFloatScale: floatScaleUsed,
    );
    final hasReasonWeights = reasonCodes.any((r) => r.points != 0);
    final sumsMatch = hasReasonWeights &&
        (explicitBase + reasonSum).clamp(0, 100) == normalizedScore;

    if (sumsMatch) {
      final apiFactors = reasonCodes
          .map(
            (r) => ScoreFactor(
              id: r.code,
              category: _inferCategoryFromCode(r.code),
              label: r.label,
              rawSignal: _inferRawSignal(r.code, request),
              weightOrPoints: r.points.abs(),
              direction: r.points < 0
                  ? ScoreFactorDirection.decrease
                  : ScoreFactorDirection.increase,
              source: ScoreFactorSource.apiVerified,
            ),
          )
          .toList(growable: false);

      return ScoreBreakdown(
        baseScore: explicitBase,
        factors: apiFactors,
        clampedTotal: normalizedScore,
        riskTier: tier,
        actionReason: actionReason,
        scoringSourceLabel: 'Exact API Breakdown',
        isExactApiBreakdown: true,
        rawSignals: rawSignals,
      );
    }

    // Live API omitted complete factor weights: never fabricate fake API weights.
    // Record returned API score/reasons honestly + separate Local Pre-Check Signals.
    final factors = <ScoreFactor>[];
    if (hasReasonWeights) {
      for (final r in reasonCodes) {
        factors.add(
          ScoreFactor(
            id: r.code,
            category: _inferCategoryFromCode(r.code),
            label: r.label,
            rawSignal: _inferRawSignal(r.code, request),
            weightOrPoints: r.points.abs(),
            direction: r.points < 0
                ? ScoreFactorDirection.decrease
                : ScoreFactorDirection.increase,
            source: ScoreFactorSource.apiVerified,
          ),
        );
      }
      final residual = normalizedScore - reasonSum;
      if (residual != 0) {
        factors.add(
          ScoreFactor(
            id: 'API_MODEL_SCORE_RESIDUAL',
            category: ScoreFactorCategory.ml,
            label: 'Remaining remote API risk score (weights not itemized)',
            rawSignal: 'api_risk_score = $normalizedScore / 100',
            weightOrPoints: residual.abs(),
            direction: residual < 0
                ? ScoreFactorDirection.decrease
                : ScoreFactorDirection.increase,
            source: ScoreFactorSource.apiVerified,
          ),
        );
      }
    } else {
      factors.add(
        ScoreFactor(
          id: 'REMOTE_API_RISK_SCORE',
          category: ScoreFactorCategory.ml,
          label: reasonCodes.isNotEmpty
              ? 'Remote API score (${reasonCodes.map((r) => r.label).join('; ')})'
              : 'Remote API risk_score (factor breakdown not returned)',
          rawSignal: 'risk_score = $normalizedScore / 100',
          weightOrPoints: normalizedScore,
          direction: ScoreFactorDirection.increase,
          source: ScoreFactorSource.apiVerified,
        ),
      );
    }

    if (request != null) {
      factors.addAll(extractLocalPreCheckSignals(request));
    }

    return ScoreBreakdown(
      baseScore: 0,
      factors: List<ScoreFactor>.unmodifiable(factors),
      clampedTotal: normalizedScore,
      riskTier: tier,
      actionReason: actionReason,
      scoringSourceLabel: 'Estimated Local Factors',
      isExactApiBreakdown: false,
      rawSignals: rawSignals,
    );
  }

  /// Extracts non-fabricated local advisory signals from [AnalyzeRequest] when
  /// a live backend omits factor-level explanations.
  static List<ScoreFactor> extractLocalPreCheckSignals(AnalyzeRequest request) {
    final signals = <ScoreFactor>[];
    if (request.txnType.toUpperCase() == 'MANDATE') {
      signals.add(
        const ScoreFactor(
          id: 'LOCAL_PRECHECK_MANDATE',
          category: ScoreFactorCategory.rule,
          label: 'Local Pre-Check Signal: AutoPay mandate payload detected',
          rawSignal: 'txn_type = MANDATE',
          weightOrPoints: 0,
          direction: ScoreFactorDirection.increase,
          source: ScoreFactorSource.localHeuristic,
        ),
      );
    }
    if (!request.signaturePresent) {
      signals.add(
        const ScoreFactor(
          id: 'LOCAL_PRECHECK_UNSIGNED',
          category: ScoreFactorCategory.rule,
          label: 'Local Pre-Check Signal: Unverified/unsigned UPI link or QR',
          rawSignal: 'signature_present = false',
          weightOrPoints: 0,
          direction: ScoreFactorDirection.increase,
          source: ScoreFactorSource.localHeuristic,
        ),
      );
    } else {
      signals.add(
        const ScoreFactor(
          id: 'LOCAL_PRECHECK_SIGNED',
          category: ScoreFactorCategory.rule,
          label: 'Local Pre-Check Signal: Merchant signature parameter present',
          rawSignal: 'signature_present = true',
          weightOrPoints: 0,
          direction: ScoreFactorDirection.decrease,
          source: ScoreFactorSource.localHeuristic,
        ),
      );
    }
    if (request.context.isActiveCall) {
      signals.add(
        const ScoreFactor(
          id: 'LOCAL_PRECHECK_CALL',
          category: ScoreFactorCategory.context,
          label: 'Local Pre-Check Signal: Active voice call context toggled',
          rawSignal: 'is_active_call = true',
          weightOrPoints: 0,
          direction: ScoreFactorDirection.increase,
          source: ScoreFactorSource.localHeuristic,
        ),
      );
    }
    if (request.context.simChanged24h) {
      signals.add(
        const ScoreFactor(
          id: 'LOCAL_PRECHECK_SIM_SWAP',
          category: ScoreFactorCategory.context,
          label: 'Local Pre-Check Signal: Recent SIM swap (<24h) toggled',
          rawSignal: 'sim_changed_24h = true',
          weightOrPoints: 0,
          direction: ScoreFactorDirection.increase,
          source: ScoreFactorSource.localHeuristic,
        ),
      );
    }
    if (request.context.isNewDevice) {
      signals.add(
        const ScoreFactor(
          id: 'LOCAL_PRECHECK_NEW_DEVICE',
          category: ScoreFactorCategory.context,
          label: 'Local Pre-Check Signal: Unfamiliar device context toggled',
          rawSignal: 'is_new_device = true',
          weightOrPoints: 0,
          direction: ScoreFactorDirection.increase,
          source: ScoreFactorSource.localHeuristic,
        ),
      );
    }
    if (isLateNightWindow(request.timestamp)) {
      final formatted = formatLocal12HourTime(request.timestamp);
      signals.add(
        ScoreFactor(
          id: 'LOCAL_PRECHECK_LATE_NIGHT',
          category: ScoreFactorCategory.context,
          label: 'Late-night transaction window ($formatted)',
          rawSignal: 'check_time = $formatted (01:00–04:59)',
          weightOrPoints: 0,
          direction: ScoreFactorDirection.increase,
          source: ScoreFactorSource.localHeuristic,
        ),
      );
    }
    return signals;
  }

  /// Standard local 12-hour formatter (e.g., `12:58 AM`, `2:15 PM`).
  static String formatLocal12HourTime(DateTime dt) {
    final hour12 = dt.hour % 12 == 0 ? 12 : dt.hour % 12;
    final minute = dt.minute.toString().padLeft(2, '0');
    final period = dt.hour >= 12 ? 'PM' : 'AM';
    return '$hour12:$minute $period';
  }

  /// Local late-night risk window: `01:00–04:59`.
  static bool isLateNightWindow(DateTime dt) => dt.hour >= 1 && dt.hour <= 4;

  static ScoreFactorCategory _inferCategoryFromCode(String code) {
    final upper = code.toUpperCase();
    if (upper.contains('STOP_SWITCH')) return ScoreFactorCategory.override;
    if (upper.contains('CALL') ||
        upper.contains('SIM') ||
        upper.contains('DEVICE') ||
        upper.contains('3AM') ||
        upper.contains('ODD_HOUR') ||
        upper.contains('LATE_NIGHT')) {
      return ScoreFactorCategory.context;
    }
    if (upper.contains('VELOCITY') || upper.contains('GALLERY')) {
      return ScoreFactorCategory.behavior;
    }
    if (upper.contains('COMMUNITY') ||
        upper.contains('FORUM') ||
        upper.contains('VERIFIED_MERCHANT')) {
      return ScoreFactorCategory.community;
    }
    return ScoreFactorCategory.rule;
  }

  static String _inferRawSignal(String code, AnalyzeRequest? request) {
    if (request == null) return code;
    final upper = code.toUpperCase();
    if (upper.contains('HOMOGLYPH') || upper.contains('DECOY')) {
      return request.payeeVpa.isNotEmpty ? request.payeeVpa : code;
    }
    if (upper.contains('MANDATE')) return 'txn_type = ${request.txnType}';
    if (upper.contains('MCC')) {
      return 'mcc = ${request.mcc}, sign = ${request.signaturePresent}';
    }
    if (upper.contains('CALL')) {
      return 'is_active_call = ${request.context.isActiveCall}';
    }
    if (upper.contains('SIM')) {
      return 'sim_changed_24h = ${request.context.simChanged24h}';
    }
    if (upper.contains('DEVICE')) {
      return 'is_new_device = ${request.context.isNewDevice}';
    }
    if (upper.contains('3AM') ||
        upper.contains('ODD_HOUR') ||
        upper.contains('LATE_NIGHT')) {
      return 'check_time = ${formatLocal12HourTime(request.timestamp)} '
          '(is_odd_hour = ${isLateNightWindow(request.timestamp)})';
    }
    if (upper.contains('SIGN')) {
      return 'signature_present = ${request.signaturePresent}';
    }
    if (upper.contains('AMOUNT') || upper.contains('VALUE')) {
      return 'amount_inr = ${request.amountInr.toStringAsFixed(0)}';
    }
    if (request.payeeVpa.isNotEmpty) return request.payeeVpa;
    return code;
  }

  static String _defaultActionReason(RiskTier tier, RecommendedAction action) {
    return switch (action) {
      RecommendedAction.allow =>
        'Score within 0–34 low-risk band; routine caution applies.',
      RecommendedAction.countdown30s =>
        'Score in 35–69 medium-risk band; 30-second pause protects against social engineering.',
      RecommendedAction.hold1Hr =>
        'Score in 70–100 high-risk band; cooling hold and independent verification recommended.',
      RecommendedAction.block =>
        'Critical risk signals detected (${tier.wireValue}); payment blocked.',
    };
  }
}
