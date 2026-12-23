import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../../data/models/user_account.dart';
import '../recovery/recovery_models.dart';

/// Snapshot of locally persisted community accounts (never contains passwords).
class AccountStorageSnapshot {
  const AccountStorageSnapshot({
    this.activeAccountId,
    this.savedAccounts = const [],
  });

  final String? activeAccountId;
  final List<UserAccount> savedAccounts;
}

/// Exception thrown when secure storage read/write operations fail.
class SecureStoreException implements Exception {
  const SecureStoreException(this.message, [this.cause]);

  final String message;
  final Object? cause;

  @override
  String toString() => 'SecureStoreException($message)';
}

/// Persists local user profiles, alert preferences, account suffixes,
/// recovery cases, and scan history in encrypted Android KeyStore storage.
///
/// Paired with `android:allowBackup="false"` in `AndroidManifest.xml` so
/// sensitive local records are never synced to cloud backups.
class SecureStore {
  SecureStore({FlutterSecureStorage? storage})
      : _storage = storage ??
            const FlutterSecureStorage(
              aOptions: AndroidOptions(),
            );

  static const _activeAccountIdKey = 'upi_shield_active_account_id';
  static const _savedAccountsKey = 'upi_shield_saved_accounts_json';
  static const _alertsEnabledKey = 'upi_shield_alerts_enabled';
  static const _hapticsEnabledKey = 'upi_shield_haptics_enabled';
  static const _savedSuffixesKey = 'upi_shield_saved_account_suffixes_json';
  static const _recoveryCasesKey = 'upi_shield_recovery_cases_json';
  static const _scanHistoryKey = 'upi_shield_scan_history_json';

  final FlutterSecureStorage _storage;

  /// Loads locally saved community profiles and active signed-in account ID.
  Future<AccountStorageSnapshot> loadAccountSnapshot() async {
    try {
      final activeId = await _storage.read(key: _activeAccountIdKey);
      final rawList = await _storage.read(key: _savedAccountsKey);
      final accounts = <UserAccount>[];
      if (rawList != null && rawList.trim().isNotEmpty) {
        final decoded = jsonDecode(rawList);
        if (decoded is List) {
          for (final item in decoded) {
            if (item is Map) {
              accounts.add(
                UserAccount.fromJson(Map<String, dynamic>.from(item)),
              );
            }
          }
        }
      }
      return AccountStorageSnapshot(
        activeAccountId: (activeId != null && activeId.trim().isNotEmpty)
            ? activeId.trim()
            : null,
        savedAccounts: accounts,
      );
    } catch (error, stackTrace) {
      Error.throwWithStackTrace(
        SecureStoreException(
          'Failed to load account profile from secure storage.',
          error,
        ),
        stackTrace,
      );
    }
  }

  /// Persists the local community profiles and active signed-in account ID.
  Future<void> saveAccountSnapshot(AccountStorageSnapshot snapshot) async {
    try {
      if (snapshot.activeAccountId == null ||
          snapshot.activeAccountId!.trim().isEmpty) {
        await _storage.delete(key: _activeAccountIdKey);
      } else {
        await _storage.write(
          key: _activeAccountIdKey,
          value: snapshot.activeAccountId!.trim(),
        );
      }
      final encoded = jsonEncode(
        snapshot.savedAccounts.map((a) => a.toJson()).toList(),
      );
      await _storage.write(key: _savedAccountsKey, value: encoded);
    } catch (error, stackTrace) {
      Error.throwWithStackTrace(
        SecureStoreException(
          'Failed to save account profile to secure storage.',
          error,
        ),
        stackTrace,
      );
    }
  }

  /// Clears active account session and optionally wipes saved local profiles.
  Future<void> clearAccountSnapshot({bool clearSavedProfiles = true}) async {
    try {
      await _storage.delete(key: _activeAccountIdKey);
      if (clearSavedProfiles) {
        await _storage.delete(key: _savedAccountsKey);
      }
    } catch (error, stackTrace) {
      Error.throwWithStackTrace(
        SecureStoreException(
          'Failed to clear account profile from secure storage.',
          error,
        ),
        stackTrace,
      );
    }
  }

  /// Loads persisted user notification and haptic preferences cleanly.
  Future<({bool alertsEnabled, bool hapticsEnabled})> loadAppPreferences() async {
    try {
      final alertsRaw = await _storage.read(key: _alertsEnabledKey);
      final hapticsRaw = await _storage.read(key: _hapticsEnabledKey);
      return (
        alertsEnabled: alertsRaw == null ? true : alertsRaw == 'true',
        hapticsEnabled: hapticsRaw == null ? true : hapticsRaw == 'true',
      );
    } catch (error, stackTrace) {
      Error.throwWithStackTrace(
        SecureStoreException(
          'Failed to load app preferences from secure storage.',
          error,
        ),
        stackTrace,
      );
    }
  }

  Future<void> saveAlertsEnabled(bool enabled) async {
    await _storage.write(
      key: _alertsEnabledKey,
      value: enabled ? 'true' : 'false',
    );
  }

  Future<void> saveHapticsEnabled(bool enabled) async {
    await _storage.write(
      key: _hapticsEnabledKey,
      value: enabled ? 'true' : 'false',
    );
  }

  /// Loads locally stored (bank, last-4) suffixes only — never full account
  /// numbers, balances, or PINs.
  Future<List<SavedAccountSuffix>> loadSavedAccountSuffixes() async {
    try {
      final raw = await _storage.read(key: _savedSuffixesKey);
      if (raw == null || raw.trim().isEmpty) return const [];
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      return decoded
          .whereType<Map>()
          .map(
            (m) => SavedAccountSuffix.fromJson(Map<String, dynamic>.from(m)),
          )
          .where((s) => s.bankName.isNotEmpty && s.last4Digits.isNotEmpty)
          .toList(growable: false);
    } catch (error, stackTrace) {
      Error.throwWithStackTrace(
        SecureStoreException(
          'Failed to load saved account suffixes from secure storage.',
          error,
        ),
        stackTrace,
      );
    }
  }

  Future<void> saveAccountSuffixes(List<SavedAccountSuffix> suffixes) async {
    try {
      final encoded = jsonEncode(suffixes.map((s) => s.toJson()).toList());
      await _storage.write(key: _savedSuffixesKey, value: encoded);
    } catch (error, stackTrace) {
      Error.throwWithStackTrace(
        SecureStoreException(
          'Failed to save account suffixes to secure storage.',
          error,
        ),
        stackTrace,
      );
    }
  }

  /// Loads locally persisted post-debit incident recovery cases.
  Future<List<RecoveryCase>> loadRecoveryCases() async {
    try {
      final raw = await _storage.read(key: _recoveryCasesKey);
      if (raw == null || raw.trim().isEmpty) return const [];
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      return decoded
          .whereType<Map>()
          .map((m) => RecoveryCase.fromJson(Map<String, dynamic>.from(m)))
          .where((c) => c.id.isNotEmpty)
          .toList(growable: false);
    } catch (error, stackTrace) {
      Error.throwWithStackTrace(
        SecureStoreException(
          'Failed to load recovery cases from secure storage.',
          error,
        ),
        stackTrace,
      );
    }
  }

  Future<void> saveRecoveryCases(List<RecoveryCase> cases) async {
    try {
      final encoded = jsonEncode(cases.map((c) => c.toJson()).toList());
      await _storage.write(key: _recoveryCasesKey, value: encoded);
    } catch (error, stackTrace) {
      Error.throwWithStackTrace(
        SecureStoreException(
          'Failed to save recovery cases to secure storage.',
          error,
        ),
        stackTrace,
      );
    }
  }

  /// Loads recent scanned/analyzed items for the Recovery History feed.
  Future<List<ScanHistoryEntry>> loadScanHistory() async {
    try {
      final raw = await _storage.read(key: _scanHistoryKey);
      if (raw == null || raw.trim().isEmpty) return const [];
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      return decoded
          .whereType<Map>()
          .map((m) => ScanHistoryEntry.fromJson(Map<String, dynamic>.from(m)))
          .where((e) => e.id.isNotEmpty)
          .toList(growable: false);
    } catch (error, stackTrace) {
      Error.throwWithStackTrace(
        SecureStoreException(
          'Failed to load scan history from secure storage.',
          error,
        ),
        stackTrace,
      );
    }
  }

  Future<void> saveScanHistory(List<ScanHistoryEntry> entries) async {
    try {
      final trimmed = entries.take(60).toList(growable: false);
      final encoded = jsonEncode(trimmed.map((e) => e.toJson()).toList());
      await _storage.write(key: _scanHistoryKey, value: encoded);
    } catch (error, stackTrace) {
      Error.throwWithStackTrace(
        SecureStoreException(
          'Failed to save scan history to secure storage.',
          error,
        ),
        stackTrace,
      );
    }
  }
}
