import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:scam_scanner/core/config/api_config.dart';
import 'package:scam_scanner/core/config/api_config_provider.dart';
import 'package:scam_scanner/data/repositories/remote_fraud_repository.dart';
import 'package:scam_scanner/data/repositories/repository_providers.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
  });

  test('defaults to live ScamScanner Render backend URL and RemoteFraudRepository', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);

    final config = container.read(activeApiConfigProvider);
    expect(config.normalizedBaseUrl, 'https://scamscanner-kyv4.onrender.com');
    expect(container.read(fraudRepositoryProvider), isA<RemoteFraudRepository>());
  });

  test('ApiConfig normalizes trailing slashes and builds optional X-API-Key header', () {
    const withSlash = ApiConfig(
      baseUrl: 'https://scamscanner-kyv4.onrender.com///',
      apiKey: 'secret-key-123',
    );
    expect(withSlash.normalizedBaseUrl, 'https://scamscanner-kyv4.onrender.com');
    expect(withSlash.buildAuthHeaders(), {'X-API-Key': 'secret-key-123'});

    const noKey = ApiConfig(baseUrl: 'http://10.0.2.2:8000/');
    expect(noKey.normalizedBaseUrl, 'http://10.0.2.2:8000');
    expect(noKey.buildAuthHeaders(), isEmpty);
  });
}
