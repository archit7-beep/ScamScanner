import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import '../config/api_config_provider.dart';

/// Persisted protection & tactile preferences managed in Settings.
@immutable
class AppPreferences {
  const AppPreferences({
    this.alertsEnabled = true,
    this.hapticsEnabled = true,
  });

  final bool alertsEnabled;
  final bool hapticsEnabled;

  AppPreferences copyWith({
    bool? alertsEnabled,
    bool? hapticsEnabled,
  }) {
    return AppPreferences(
      alertsEnabled: alertsEnabled ?? this.alertsEnabled,
      hapticsEnabled: hapticsEnabled ?? this.hapticsEnabled,
    );
  }
}

final appPreferencesProvider =
    AsyncNotifierProvider<AppPreferencesController, AppPreferences>(
  AppPreferencesController.new,
);

final activeAppPreferencesProvider = Provider<AppPreferences>((ref) {
  return ref.watch(appPreferencesProvider).value ?? const AppPreferences();
});

class AppPreferencesController extends AsyncNotifier<AppPreferences> {
  @override
  Future<AppPreferences> build() async {
    final loaded = await ref.read(secureStoreProvider).loadAppPreferences();
    return AppPreferences(
      alertsEnabled: loaded.alertsEnabled,
      hapticsEnabled: loaded.hapticsEnabled,
    );
  }

  Future<void> setAlertsEnabled(bool enabled) async {
    final current = state.value ?? const AppPreferences();
    await ref.read(secureStoreProvider).saveAlertsEnabled(enabled);
    state = AsyncData(current.copyWith(alertsEnabled: enabled));
  }

  Future<void> setHapticsEnabled(bool enabled) async {
    final current = state.value ?? const AppPreferences();
    await ref.read(secureStoreProvider).saveHapticsEnabled(enabled);
    state = AsyncData(current.copyWith(hapticsEnabled: enabled));
  }
}

/// Summary returned after clearing cached intake/image pipeline temp files.
@immutable
class CacheClearSummary {
  const CacheClearSummary({
    required this.filesDeleted,
    required this.bytesFreed,
  });

  final int filesDeleted;
  final int bytesFreed;
}

/// Injectable cache cleaner so Settings can clear intake & OCR temp files safely.
final cachedShareCleanerProvider =
    Provider<Future<CacheClearSummary> Function()>((ref) {
  return () async {
    var deleted = 0;
    var freed = 0;
    final tmp = await getTemporaryDirectory();
    for (final folderName in const ['shared_intake', 'shared_qr_inbox']) {
      final dir = Directory('${tmp.path}${Platform.pathSeparator}$folderName');
      if (!await dir.exists()) continue;
      await for (final entity in dir.list(followLinks: false)) {
        if (entity is File) {
          final size = await entity.length();
          await entity.delete();
          deleted++;
          freed += size;
        }
      }
    }
    return CacheClearSummary(filesDeleted: deleted, bytesFreed: freed);
  };
});
