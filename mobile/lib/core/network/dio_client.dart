import 'package:dio/dio.dart';

import '../config/api_config.dart';

/// Semantic network error categories surfaced cleanly to UI banners.
enum ApiErrorType {
  unauthorized,
  rateLimited,
  conflict,
  validationError,
  timeout,
  networkOffline,
  notFoundOrUnsupported,
  serverError,
  cancelled,
  invalidResponse,
  unknown,
}

/// Structured, UI-safe error returned for any failed remote API request.
class ApiException implements Exception {
  const ApiException({
    required this.type,
    required this.message,
    this.statusCode,
    this.retryAfterSeconds,
    this.isRetryable = false,
    this.cause,
  });

  final ApiErrorType type;
  final String message;
  final int? statusCode;
  final int? retryAfterSeconds;
  final bool isRetryable;
  final Object? cause;

  @override
  String toString() =>
      'ApiException(type: $type, statusCode: $statusCode, message: $message)';
}

/// Injects configured `X-API-Key` (when present) and ensures base URL is set.
class AuthQueuedInterceptor extends QueuedInterceptor {
  AuthQueuedInterceptor(this._readConfig);

  final ApiConfig Function() _readConfig;

  @override
  void onRequest(RequestOptions options, RequestInterceptorHandler handler) {
    final config = _readConfig();

    if (options.baseUrl.isEmpty && config.normalizedBaseUrl.isNotEmpty) {
      options.baseUrl = config.normalizedBaseUrl;
    }

    options.headers.remove('X-API-Key');
    options.headers.remove('Authorization');

    final authHeaders = config.buildAuthHeaders();
    if (authHeaders.isNotEmpty) {
      options.headers.addAll(authHeaders);
    }

    handler.next(options);
  }
}

/// Factory for configuring the application's [Dio] instance with 15s timeouts
/// to handle cold starts cleanly without hanging UI flows.
Dio createDio({
  required ApiConfig Function() readConfig,
  HttpClientAdapter? httpClientAdapter,
  Duration timeout = const Duration(seconds: 15),
}) {
  final initialConfig = readConfig();
  final dio = Dio(
    BaseOptions(
      baseUrl: initialConfig.normalizedBaseUrl,
      connectTimeout: timeout,
      receiveTimeout: timeout,
      sendTimeout: timeout,
      contentType: Headers.jsonContentType,
      responseType: ResponseType.json,
    ),
  );

  if (httpClientAdapter != null) {
    dio.httpClientAdapter = httpClientAdapter;
  }

  dio.interceptors.add(AuthQueuedInterceptor(readConfig));
  return dio;
}

/// Converts low-level [DioException] failures into structured [ApiException]s.
ApiException mapDioException(DioException error) {
  final statusCode = error.response?.statusCode;

  switch (error.type) {
    case DioExceptionType.connectionTimeout:
    case DioExceptionType.sendTimeout:
    case DioExceptionType.receiveTimeout:
    case DioExceptionType.transformTimeout:
      return ApiException(
        type: ApiErrorType.timeout,
        statusCode: statusCode,
        message:
            'Request timed out — the server may be waking up. Tap Retry in a moment.',
        isRetryable: true,
        cause: error,
      );

    case DioExceptionType.connectionError:
      return ApiException(
        type: ApiErrorType.networkOffline,
        statusCode: statusCode,
        message:
            'Unable to reach ScamScanner server. Check your internet connection and retry.',
        isRetryable: true,
        cause: error,
      );

    case DioExceptionType.badCertificate:
      return ApiException(
        type: ApiErrorType.networkOffline,
        statusCode: statusCode,
        message: 'TLS certificate validation failed for the backend URL.',
        isRetryable: false,
        cause: error,
      );

    case DioExceptionType.cancel:
      return ApiException(
        type: ApiErrorType.cancelled,
        statusCode: statusCode,
        message: 'Request cancelled.',
        cause: error,
      );

    case DioExceptionType.badResponse:
      return _mapHttpStatus(statusCode, error);

    case DioExceptionType.unknown:
      return ApiException(
        type: ApiErrorType.unknown,
        statusCode: statusCode,
        message: 'Unexpected network error occurred. Please retry.',
        isRetryable: true,
        cause: error,
      );
  }
}

ApiException _mapHttpStatus(int? statusCode, DioException error) {
  final detail = _extractServerDetail(error.response?.data);

  if (statusCode == 401 || statusCode == 403) {
    return ApiException(
      type: ApiErrorType.unauthorized,
      statusCode: statusCode,
      message: detail ?? 'Backend rejected API authorization (HTTP $statusCode).',
      isRetryable: false,
      cause: error,
    );
  }

  if (statusCode == 409) {
    return ApiException(
      type: ApiErrorType.conflict,
      statusCode: statusCode,
      message: detail ?? 'Duplicate submission: this action was already recorded.',
      isRetryable: false,
      cause: error,
    );
  }

  if (statusCode == 422) {
    return ApiException(
      type: ApiErrorType.validationError,
      statusCode: statusCode,
      message: detail ?? 'Invalid request payload (HTTP 422).',
      isRetryable: false,
      cause: error,
    );
  }

  if (statusCode == 429) {
    final retryRaw = error.response?.headers.value('retry-after');
    final retrySeconds =
        retryRaw != null ? int.tryParse(retryRaw.trim()) : null;
    final suffix = retrySeconds != null ? ' Retry after ${retrySeconds}s.' : '';
    return ApiException(
      type: ApiErrorType.rateLimited,
      statusCode: statusCode,
      retryAfterSeconds: retrySeconds,
      message: 'Rate limit exceeded.$suffix',
      isRetryable: true,
      cause: error,
    );
  }

  if (statusCode == 404 || statusCode == 501) {
    return ApiException(
      type: ApiErrorType.notFoundOrUnsupported,
      statusCode: statusCode,
      message: detail ?? 'Endpoint not found (HTTP $statusCode).',
      isRetryable: false,
      cause: error,
    );
  }

  return ApiException(
    type: ApiErrorType.serverError,
    statusCode: statusCode,
    message: statusCode != null
        ? 'Backend server error (HTTP $statusCode). Tap Retry shortly.'
        : 'Backend server error. Tap Retry shortly.',
    isRetryable: true,
    cause: error,
  );
}

String? _extractServerDetail(dynamic data) {
  if (data is! Map) return null;
  final rawDetail = data['detail'];
  if (rawDetail is String && rawDetail.trim().isNotEmpty) {
    return rawDetail.trim();
  }
  if (rawDetail is List && rawDetail.isNotEmpty) {
    final first = rawDetail.first;
    if (first is Map && first['msg'] != null) {
      return first['msg'].toString();
    }
    return first.toString();
  }
  return null;
}
