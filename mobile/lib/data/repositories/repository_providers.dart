import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/config/api_config_provider.dart';
import '../../core/network/dio_client.dart';
import 'fraud_repository.dart';
import 'remote_fraud_repository.dart';

/// Shared Dio instance reading the active live [ApiConfig] via [AuthQueuedInterceptor].
final dioProvider = Provider<Dio>((ref) {
  final dio = createDio(
    readConfig: () => ref.read(activeApiConfigProvider),
  );
  ref.onDispose(dio.close);
  return dio;
});

final remoteFraudRepositoryProvider = Provider<RemoteFraudRepository>((ref) {
  return RemoteFraudRepository(dio: ref.watch(dioProvider));
});

/// Active repository wired directly to the live ScamScanner backend.
final fraudRepositoryProvider = Provider<FraudRepository>((ref) {
  return ref.watch(remoteFraudRepositoryProvider);
});
