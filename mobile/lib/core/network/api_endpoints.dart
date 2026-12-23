/// Exact REST endpoint paths exposed by the ScamScanner FastAPI backend.
abstract final class ApiEndpoints {
  static const String health = '/health';
  static const String apiHealth = '/api/v1/health';
  static const String analyze = '/api/v1/analyze';
  static const String parseUpi = '/api/v1/parse-upi';
  static const String validateVpa = '/api/v1/validate-vpa';
  static const String analyzeBrand = '/api/v1/analyze-brand';
  static const String forumReports = '/api/v1/forum/reports';
  static const String vpaReputationReport = '/api/v1/vpa-reputation/report';
  static const String intelligenceMuleGraph = '/api/v1/intelligence/mule-graph';

  static String forumReportById(String reportId) =>
      '/api/v1/forum/reports/${Uri.encodeComponent(reportId)}';

  static String forumReportVote(String reportId) =>
      '/api/v1/forum/reports/${Uri.encodeComponent(reportId)}/vote';

  static String forumReputation(String vpa) =>
      '/api/v1/forum/reputation/${Uri.encodeComponent(vpa)}';
}
