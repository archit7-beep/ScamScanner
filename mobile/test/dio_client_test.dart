import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:scam_scanner/core/config/api_config.dart';
import 'package:scam_scanner/core/network/api_endpoints.dart';
import 'package:scam_scanner/core/network/dio_client.dart';
import 'package:scam_scanner/data/models/models.dart';
import 'package:scam_scanner/data/repositories/remote_fraud_repository.dart';

typedef _AdapterHandler = Future<ResponseBody> Function(RequestOptions options);

class _FakeHttpClientAdapter implements HttpClientAdapter {
  _FakeHttpClientAdapter(this._handler);

  final _AdapterHandler _handler;
  final List<RequestOptions> capturedRequests = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    capturedRequests.add(options);
    return _handler(options);
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  AnalyzeRequest sampleRequest({bool stopSwitchActive = false}) {
    return AnalyzeRequest(
      txId: 'TXN_TEST_01',
      rawUri: 'upi://pay?pa=besc0m@okaxis&am=4850',
      payeeVpa: 'besc0m@okaxis',
      untrustedPn: 'BESCOM Electric',
      amountInr: 4850,
      txnType: 'MANDATE',
      context: AnalyzeContext(stopSwitchActive: stopSwitchActive),
      timestamp: DateTime.utc(2026, 12, 21),
    );
  }

  group('AuthQueuedInterceptor', () {
    test('injects X-API-Key header when apiKey is non-empty and omits when empty', () async {
      final adapter = _FakeHttpClientAdapter(
        (_) async => ResponseBody.fromString(
          jsonEncode({'status': 'ok'}),
          200,
          headers: {
            Headers.contentTypeHeader: [Headers.jsonContentType],
          },
        ),
      );
      var config = const ApiConfig(
        baseUrl: 'https://scamscanner-kyv4.onrender.com/',
        apiKey: 'secret-x-key',
      );

      final dio = createDio(
        readConfig: () => config,
        httpClientAdapter: adapter,
      );

      await dio.get<dynamic>(ApiEndpoints.health);

      final req = adapter.capturedRequests.single;
      expect(req.baseUrl, 'https://scamscanner-kyv4.onrender.com');
      expect(req.headers['X-API-Key'], 'secret-x-key');
      expect(req.headers.containsKey('Authorization'), isFalse);

      // Clearing apiKey removes X-API-Key header on subsequent requests.
      config = const ApiConfig(
        baseUrl: 'https://scamscanner-kyv4.onrender.com',
        apiKey: '',
      );
      await dio.get<dynamic>(ApiEndpoints.health);

      final secondReq = adapter.capturedRequests.last;
      expect(secondReq.headers.containsKey('X-API-Key'), isFalse);
    });
  });

  group('mapDioException and RemoteFraudRepository error handling', () {
    test('maps 401 and 403 to unauthorized ApiException without crashing', () async {
      for (final code in [401, 403]) {
        final adapter = _FakeHttpClientAdapter(
          (_) async => ResponseBody.fromString(
            jsonEncode({'detail': 'Invalid or missing API key'}),
            code,
            headers: {
              Headers.contentTypeHeader: [Headers.jsonContentType],
            },
          ),
        );
        final dio = createDio(
          readConfig: () => const ApiConfig(
            baseUrl: 'https://api.example.com',
            apiKey: 'bad-key',
          ),
          httpClientAdapter: adapter,
        );
        final repo = RemoteFraudRepository(dio: dio);

        await expectLater(
          () => repo.analyzeTransaction(sampleRequest()),
          throwsA(
            isA<ApiException>()
                .having((e) => e.type, 'type', ApiErrorType.unauthorized)
                .having((e) => e.statusCode, 'statusCode', code)
                .having((e) => e.isRetryable, 'isRetryable', isFalse)
                .having((e) => e.message, 'message', 'Invalid or missing API key'),
          ),
        );
      }
    });

    test('maps 429 with Retry-After and timeout with isRetryable=true', () async {
      final rateLimitAdapter = _FakeHttpClientAdapter(
        (_) async => ResponseBody.fromString(
          'rate limited',
          429,
          headers: {
            'retry-after': ['15'],
          },
        ),
      );
      final rateLimitDio = createDio(
        readConfig: () => const ApiConfig(
          baseUrl: 'https://api.example.com',
          apiKey: 'key',
        ),
        httpClientAdapter: rateLimitAdapter,
      );
      final rateRepo = RemoteFraudRepository(dio: rateLimitDio);

      await expectLater(
        () => rateRepo.analyzeTransaction(sampleRequest()),
        throwsA(
          isA<ApiException>()
              .having((e) => e.type, 'type', ApiErrorType.rateLimited)
              .having((e) => e.retryAfterSeconds, 'retryAfterSeconds', 15)
              .having((e) => e.isRetryable, 'isRetryable', isTrue),
        ),
      );

      final timeoutAdapter = _FakeHttpClientAdapter((options) async {
        throw DioException.receiveTimeout(
          timeout: const Duration(seconds: 15),
          requestOptions: options,
        );
      });
      final timeoutDio = createDio(
        readConfig: () => const ApiConfig(
          baseUrl: 'https://api.example.com',
          apiKey: 'key',
        ),
        httpClientAdapter: timeoutAdapter,
      );
      final timeoutRepo = RemoteFraudRepository(dio: timeoutDio);

      await expectLater(
        () => timeoutRepo.analyzeTransaction(sampleRequest()),
        throwsA(
          isA<ApiException>()
              .having((e) => e.type, 'type', ApiErrorType.timeout)
              .having((e) => e.isRetryable, 'isRetryable', isTrue),
        ),
      );
    });

    test('treats 409 duplicate report on confirmFraud as success and stores local tags', () async {
      final adapter = _FakeHttpClientAdapter(
        (_) async => ResponseBody.fromString(
          jsonEncode({'detail': 'Already reported'}),
          409,
          headers: {
            Headers.contentTypeHeader: [Headers.jsonContentType],
          },
        ),
      );
      final dio = createDio(
        readConfig: () => const ApiConfig(baseUrl: 'https://api.example.com'),
        httpClientAdapter: adapter,
      );
      final repo = RemoteFraudRepository(dio: dio);

      await repo.submitFeedback(
        txId: 'TXN_01',
        decision: FeedbackDecision.confirmFraud,
        payeeVpa: 'besc0m@okaxis',
      );
      expect(adapter.capturedRequests, hasLength(1));
      expect(
        adapter.capturedRequests.single.path,
        ApiEndpoints.vpaReputationReport,
      );

      await repo.submitOccupationTag(
        OccupationTag(
          txId: 'TXN_01',
          utr: '123456789012',
          payeeVpa: 'besc0m@okaxis',
          amountInr: 4850,
          category: OccupationCategory.suspicious,
          timestamp: DateTime.utc(2026, 12, 21),
        ),
      );
    });

    test('Stop Switch blocks locally before calling network', () async {
      final adapter = _FakeHttpClientAdapter((_) async {
        fail('Network should not be called when Stop Switch is active.');
      });
      final dio = createDio(
        readConfig: () => const ApiConfig(baseUrl: 'https://api.example.com'),
        httpClientAdapter: adapter,
      );
      final repo = RemoteFraudRepository(dio: dio);

      final verdict = await repo.analyzeTransaction(
        sampleRequest(stopSwitchActive: true),
      );

      expect(adapter.capturedRequests, isEmpty);
      expect(verdict.riskTier, RiskTier.high);
      expect(verdict.isLocalStopBlock, isTrue);
      expect(verdict.recommendedAction, RecommendedAction.block);
    });
  });
}
