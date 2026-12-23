import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../storage/secure_store.dart';
import 'api_config.dart';

/// Provides encrypted local storage access for user profiles, preferences,
/// recovery cases, saved suffixes, and scan history.
final secureStoreProvider = Provider<SecureStore>((ref) {
  return SecureStore();
});

/// Exposes the active live backend [ApiConfig] (defaulting to
/// `https://scamscanner-kyv4.onrender.com`, overridable via `--dart-define`).
final activeApiConfigProvider = Provider<ApiConfig>((ref) {
  return ApiConfig.fromEnvironment();
});
