import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../../core/network/api_endpoints.dart';
import '../../core/network/dio_client.dart';
import '../mappers/api_mapper.dart';
import '../models/models.dart';
import 'fraud_repository.dart';

/// Live API repository backed by `https://scamscanner-kyv4.onrender.com`
/// (or `--dart-define=API_BASE_URL=...`).
///
/// Never silently falls back to fake mock scores on network/server errors.
/// Endpoints not yet exposed by the backend (forum comments, occupation tags,
/// and `markSafe` transaction feedback) are persisted locally in memory/device.
class RemoteFraudRepository implements FraudRepository {
  RemoteFraudRepository({required this._dio});

  final Dio _dio;

  final List<OccupationTag> _localTags = [];
  final Map<String, List<ForumComment>> _localCommentsByReport = {};
  final List<Map<String, Object?>> _localFeedbackHistory = [];

  @override
  Future<HealthCheckResult> checkHealth() async {
    final stopwatch = Stopwatch()..start();
    try {
      final response = await _dio.get<dynamic>(ApiEndpoints.health);
      stopwatch.stop();
      final body = response.data;
      final statusLabel =
          body is Map ? (body['status'] ?? 'healthy').toString() : 'ok';
      return HealthCheckResult(
        isHealthy: true,
        latencyMs: stopwatch.elapsedMilliseconds.toDouble(),
        message: 'Connected to ScamScanner API ($statusLabel).',
      );
    } on DioException catch (error) {
      final mapped = mapDioException(error);
      if (mapped.type == ApiErrorType.notFoundOrUnsupported) {
        try {
          await _dio.get<dynamic>(ApiEndpoints.apiHealth);
          stopwatch.stop();
          return HealthCheckResult(
            isHealthy: true,
            latencyMs: stopwatch.elapsedMilliseconds.toDouble(),
            message: 'Connected to ScamScanner API (/api/v1/health).',
          );
        } on DioException catch (fallbackError) {
          throw mapDioException(fallbackError);
        }
      }
      throw mapped;
    }
  }

  @override
  Future<RiskVerdict> analyzeTransaction(AnalyzeRequest request) async {
    if (request.context.stopSwitchActive) {
      return _buildLocalStopSwitchVerdict(request);
    }

    try {
      final response = await _dio.post<dynamic>(
        ApiEndpoints.analyze,
        data: request.toJson(),
      );
      final body = response.data;
      if (body is! Map) {
        throw const ApiException(
          type: ApiErrorType.invalidResponse,
          message: 'Risk engine returned an unexpected non-object payload.',
          isRetryable: true,
        );
      }
      return ApiMapper.verdictFromJson(
        Map<String, dynamic>.from(body),
        request: request,
        isFromMock: false,
      );
    } on DioException catch (error) {
      throw mapDioException(error);
    }
  }

  RiskVerdict _buildLocalStopSwitchVerdict(AnalyzeRequest request) {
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
      actionReason: 'Local UPI Stop Switch overrides scoring and blocks payment.',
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

  @override
  Future<void> submitFeedback({
    required String txId,
    required FeedbackDecision decision,
    String? payeeVpa,
    String? note,
  }) async {
    _localFeedbackHistory.add({
      'tx_id': txId,
      'decision': decision.wireValue,
      'payee_vpa': payeeVpa,
      'note': note,
      'timestamp': DateTime.now().toIso8601String(),
    });

    final vpa = (payeeVpa ?? '').trim().toLowerCase();
    if (decision == FeedbackDecision.confirmFraud && vpa.contains('@')) {
      try {
        await _dio.post<dynamic>(
          ApiEndpoints.vpaReputationReport,
          data: {
            'vpa': vpa,
            'category': 'SUSPICIOUS',
            'description': (note != null && note.trim().isNotEmpty)
                ? note.trim()
                : 'User confirmed fraud from verdict screen ($txId).',
            'confirm_threat': false,
          },
        );
      } on DioException catch (error) {
        final mapped = mapDioException(error);
        // Duplicate report (409) means this VPA was already reported.
        if (mapped.type == ApiErrorType.conflict) {
          return;
        }
        throw mapped;
      }
    }
  }

  @override
  Future<void> submitOccupationTag(OccupationTag tag) async {
    // Backend does not expose an occupation tag endpoint yet; store locally.
    _localTags.insert(0, tag);
  }

  void _logForumDiagnostic({
    required String method,
    required String path,
    int? statusCode,
    Object? detail,
  }) {
    if (!kDebugMode) return;
    final url = '${_dio.options.baseUrl}$path';
    final raw = (detail ?? '').toString().replaceAll(RegExp(r'\s+'), ' ').trim();
    final snippet = raw.length > 180 ? '${raw.substring(0, 180)}…' : raw;
    debugPrint(
      '[ForumDiag] $method $url -> status=${statusCode ?? "ERR"} detail=$snippet',
    );
  }

  @override
  Future<List<ForumReport>> fetchForumReports({
    String? query,
    String? category,
  }) async {
    try {
      final trimmedQuery = (query ?? '').trim();
      final looksLikeVpa = trimmedQuery.contains('@') && !trimmedQuery.contains(' ');
      final response = await _dio.get<dynamic>(
        ApiEndpoints.forumReports,
        queryParameters: {
          if (looksLikeVpa) 'vpa': trimmedQuery.toLowerCase(),
          if (category != null &&
              category.trim().isNotEmpty &&
              category.toLowerCase() != 'all')
            'category': category.trim(),
          'limit': 50,
        },
      );
      final List<ForumReport> parsed;
      try {
        parsed = ApiMapper.forumReportListFromJson(response.data);
      } catch (parseError) {
        _logForumDiagnostic(
          method: 'GET',
          path: ApiEndpoints.forumReports,
          statusCode: response.statusCode,
          detail: 'Parse error: $parseError | body=${response.data}',
        );
        throw ApiException(
          type: ApiErrorType.invalidResponse,
          statusCode: response.statusCode,
          message: 'Could not parse forum response: $parseError',
          isRetryable: true,
          cause: parseError,
        );
      }
      if (parsed.isEmpty) {
        _logForumDiagnostic(
          method: 'GET',
          path: ApiEndpoints.forumReports,
          statusCode: response.statusCode,
          detail: 'Returned [] | body=${response.data}',
        );
      }
      var reports = parsed;
      if (trimmedQuery.isNotEmpty && !looksLikeVpa) {
        final q = trimmedQuery.toLowerCase();
        reports = reports
            .where(
              (r) =>
                  r.payeeVpa.toLowerCase().contains(q) ||
                  r.payeeName.toLowerCase().contains(q) ||
                  r.category.toLowerCase().contains(q) ||
                  r.description.toLowerCase().contains(q),
            )
            .toList(growable: false);
      }
      return reports.map(_attachLocalCommentCount).toList(growable: false);
    } on DioException catch (error) {
      _logForumDiagnostic(
        method: 'GET',
        path: ApiEndpoints.forumReports,
        statusCode: error.response?.statusCode,
        detail: error.response?.data ?? error.message,
      );
      throw mapDioException(error);
    }
  }

  @override
  Future<ForumReport?> fetchForumReportById(String reportId) async {
    final path = ApiEndpoints.forumReportById(reportId);
    try {
      final response = await _dio.get<dynamic>(path);
      final body = response.data;
      if (body is Map) {
        final report = ApiMapper.forumReportFromJson(
          Map<String, dynamic>.from(body),
        );
        return _attachLocalCommentCount(report);
      }
      return null;
    } on DioException catch (error) {
      _logForumDiagnostic(
        method: 'GET',
        path: path,
        statusCode: error.response?.statusCode,
        detail: error.response?.data ?? error.message,
      );
      final mapped = mapDioException(error);
      if (mapped.type == ApiErrorType.notFoundOrUnsupported) {
        return null;
      }
      throw mapped;
    }
  }

  @override
  Future<ForumReport> submitForumReport(ForumReportDraft draft) async {
    try {
      final response = await _dio.post<dynamic>(
        ApiEndpoints.forumReports,
        data: draft.toJson(),
      );
      final body = response.data;
      if (body is! Map) {
        _logForumDiagnostic(
          method: 'POST',
          path: ApiEndpoints.forumReports,
          statusCode: response.statusCode,
          detail: 'Unexpected non-map body=$body',
        );
        throw const ApiException(
          type: ApiErrorType.invalidResponse,
          message: 'Forum endpoint returned an unexpected response.',
        );
      }
      return ApiMapper.forumReportFromJson(Map<String, dynamic>.from(body));
    } on DioException catch (error) {
      _logForumDiagnostic(
        method: 'POST',
        path: ApiEndpoints.forumReports,
        statusCode: error.response?.statusCode,
        detail: error.response?.data ?? error.message,
      );
      throw mapDioException(error);
    }
  }

  @override
  Future<ForumReport> voteForumReport({
    required String reportId,
    required VoteType vote,
    String accountId = UserAccount.guestVoterId,
  }) async {
    try {
      final voterId = accountId.trim().isNotEmpty
          ? accountId.trim()
          : UserAccount.guestVoterId;
      final response = await _dio.post<dynamic>(
        ApiEndpoints.forumReportVote(reportId),
        data: {'voter_id': voterId},
        options: Options(headers: {'X-Voter-Id': voterId}),
      );
      final refreshed = await fetchForumReportById(reportId);
      if (refreshed != null) {
        return refreshed.copyWith(
          userVote: vote,
          votesByAccount: {
            ...refreshed.votesByAccount,
            voterId: vote,
          },
        );
      }
      final body = response.data;
      if (body is Map) {
        final map = Map<String, dynamic>.from(body);
        return ForumReport(
          id: (map['report_id'] ?? reportId).toString(),
          maskedReporter: 'Community',
          payeeVpa: (map['vpa'] ?? '').toString(),
          payeeName: '',
          amountInr: 0,
          category: 'Scam Report',
          description: '',
          utrMasked: '',
          communityStatus: map['verified'] == true
              ? CommunityStatus.evidenceWeightedBlock
              : CommunityStatus.unverifiedCaution,
          upvotes: (map['upvotes'] as num?)?.toInt() ?? 0,
          corroborations: 0,
          disputes: 0,
          userVote: vote,
          votesByAccount: {voterId: vote},
          createdAt: DateTime.now(),
        );
      }
      throw const ApiException(
        type: ApiErrorType.invalidResponse,
        message: 'Unexpected response from vote endpoint.',
      );
    } on DioException catch (error) {
      throw mapDioException(error);
    }
  }

  @override
  Future<List<ForumComment>> fetchForumComments(String reportId) async {
    // Backend does not expose comment endpoints yet; return locally saved comments.
    return List<ForumComment>.unmodifiable(
      _localCommentsByReport[reportId] ?? const [],
    );
  }

  @override
  Future<ForumComment> submitForumComment(ForumCommentDraft draft) async {
    final comment = ForumComment(
      id: 'cmt_local_${DateTime.now().microsecondsSinceEpoch}',
      reportId: draft.reportId,
      parentCommentId: draft.parentCommentId,
      accountId: draft.accountId,
      authorDisplayName: draft.authorDisplayName,
      authorTrustTier: draft.authorTrustTier,
      isAnonymous: draft.isAnonymous,
      body: draft.body,
      happenedToMeToo: draft.happenedToMeToo,
      attachments: draft.attachments,
      createdAt: DateTime.now(),
    );
    _localCommentsByReport
        .putIfAbsent(draft.reportId, () => <ForumComment>[])
        .add(comment);
    return comment;
  }

  ForumReport _attachLocalCommentCount(ForumReport report) {
    final localCount = _localCommentsByReport[report.id]?.length ?? 0;
    if (localCount == 0) return report;
    return report.copyWith(commentCount: report.commentCount + localCount);
  }
}
