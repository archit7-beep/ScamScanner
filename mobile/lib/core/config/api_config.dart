import 'package:flutter/foundation.dart';

/// Build-time backend configuration for ScamScanner API.
///
/// Defaults to the live Render deployment and can be overridden for local
/// testing via `--dart-define=API_BASE_URL=http://10.0.2.2:8000` (and optional
/// `--dart-define=API_KEY=...`).
@immutable
class ApiConfig {
  const ApiConfig({
    this.baseUrl = defaultBaseUrl,
    this.apiKey = '',
  });

  static const String defaultBaseUrl = 'https://scamscanner-kyv4.onrender.com';

  /// Build-time injection via `--dart-define=API_BASE_URL=...` and
  /// `--dart-define=API_KEY=...`.
  factory ApiConfig.fromEnvironment() {
    const envBaseUrl = String.fromEnvironment(
      'API_BASE_URL',
      defaultValue: defaultBaseUrl,
    );
    const envApiKey = String.fromEnvironment('API_KEY');

    final normalized = normalizeBaseUrl(envBaseUrl);
    return ApiConfig(
      baseUrl: normalized.isNotEmpty ? normalized : defaultBaseUrl,
      apiKey: envApiKey.trim(),
    );
  }

  final String baseUrl;
  final String apiKey;

  /// Returns the normalized base URL without trailing slashes.
  String get normalizedBaseUrl => normalizeBaseUrl(baseUrl);

  /// Returns `X-API-Key` header only when a non-empty key is configured.
  Map<String, String> buildAuthHeaders() {
    final trimmedKey = apiKey.trim();
    if (trimmedKey.isEmpty) {
      return const {};
    }
    return {'X-API-Key': trimmedKey};
  }

  ApiConfig copyWith({
    String? baseUrl,
    String? apiKey,
  }) {
    return ApiConfig(
      baseUrl: baseUrl != null ? normalizeBaseUrl(baseUrl) : this.baseUrl,
      apiKey: apiKey != null ? apiKey.trim() : this.apiKey,
    );
  }

  static String normalizeBaseUrl(String raw) {
    var trimmed = raw.trim();
    while (trimmed.endsWith('/')) {
      trimmed = trimmed.substring(0, trimmed.length - 1);
    }
    return trimmed;
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        other is ApiConfig &&
            other.normalizedBaseUrl == normalizedBaseUrl &&
            other.apiKey.trim() == apiKey.trim();
  }

  @override
  int get hashCode => Object.hash(normalizedBaseUrl, apiKey.trim());
}
