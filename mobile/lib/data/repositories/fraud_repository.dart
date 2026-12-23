import '../models/models.dart';

/// Contract-first repository boundary separating UI from Mock vs Live sources.
abstract class FraudRepository {
  Future<HealthCheckResult> checkHealth();

  Future<RiskVerdict> analyzeTransaction(AnalyzeRequest request);

  Future<void> submitFeedback({
    required String txId,
    required FeedbackDecision decision,
    String? payeeVpa,
    String? note,
  });

  Future<void> submitOccupationTag(OccupationTag tag);

  Future<List<ForumReport>> fetchForumReports({
    String? query,
    String? category,
  });

  Future<ForumReport?> fetchForumReportById(String reportId);

  Future<ForumReport> submitForumReport(ForumReportDraft draft);

  Future<ForumReport> voteForumReport({
    required String reportId,
    required VoteType vote,
    String accountId = UserAccount.guestVoterId,
  });

  Future<List<ForumComment>> fetchForumComments(String reportId);

  Future<ForumComment> submitForumComment(ForumCommentDraft draft);
}
