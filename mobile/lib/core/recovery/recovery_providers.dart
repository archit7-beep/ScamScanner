import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models/forum_report.dart';
import '../../data/repositories/repository_providers.dart';
import '../config/api_config_provider.dart';
import 'bank_helpline_registry.dart';
import 'recovery_models.dart';

/// Offline bank helpline registry loaded once from bundled JSON.
final bankHelplineRegistryProvider = FutureProvider<BankHelplineRegistry>((ref) {
  return BankHelplineRegistry.load();
});

/// Cached forum reports used for cross-checking recycled UTRs in recovery mode.
final recoveryForumReportsProvider = FutureProvider<List<ForumReport>>((ref) async {
  try {
    return await ref.read(fraudRepositoryProvider).fetchForumReports();
  } catch (_) {
    return const [];
  }
});

/// Locally stored `(bankName, last4Digits)` pairs for account suffix checks.
final savedAccountSuffixesProvider =
    AsyncNotifierProvider<SavedAccountSuffixesNotifier, List<SavedAccountSuffix>>(
  SavedAccountSuffixesNotifier.new,
);

class SavedAccountSuffixesNotifier extends AsyncNotifier<List<SavedAccountSuffix>> {
  @override
  Future<List<SavedAccountSuffix>> build() {
    return ref.read(secureStoreProvider).loadSavedAccountSuffixes();
  }

  Future<void> addSuffix({
    required String bankName,
    required String last4Digits,
  }) async {
    final cleanedBank = bankName.trim();
    final digits = last4Digits.replaceAll(RegExp(r'\D'), '');
    if (cleanedBank.isEmpty || digits.length != 4) {
      return;
    }

    final current = List<SavedAccountSuffix>.from(
      state.value ?? await ref.read(secureStoreProvider).loadSavedAccountSuffixes(),
    );
    final normalizedBank = BankHelplineRegistry.normalizeBankToken(cleanedBank);
    final existingIdx = current.indexWhere(
      (item) =>
          item.normalizedBank == normalizedBank && item.last4Digits == digits,
    );
    if (existingIdx != -1) {
      return;
    }

    current.insert(
      0,
      SavedAccountSuffix(
        id: 'suffix_${DateTime.now().microsecondsSinceEpoch}',
        bankName: cleanedBank,
        last4Digits: digits,
        createdAt: DateTime.now(),
      ),
    );
    await ref.read(secureStoreProvider).saveAccountSuffixes(current);
    state = AsyncData(List.unmodifiable(current));
  }

  Future<void> removeSuffix(String id) async {
    final current = List<SavedAccountSuffix>.from(
      state.value ?? await ref.read(secureStoreProvider).loadSavedAccountSuffixes(),
    )..removeWhere((s) => s.id == id);
    await ref.read(secureStoreProvider).saveAccountSuffixes(current);
    state = AsyncData(List.unmodifiable(current));
  }
}

/// Locally persisted post-debit incident recovery cases (Golden-Hour tracker).
final recoveryCasesProvider =
    AsyncNotifierProvider<RecoveryCasesNotifier, List<RecoveryCase>>(
  RecoveryCasesNotifier.new,
);

class RecoveryCasesNotifier extends AsyncNotifier<List<RecoveryCase>> {
  @override
  Future<List<RecoveryCase>> build() {
    return ref.read(secureStoreProvider).loadRecoveryCases();
  }

  Future<RecoveryCase> saveOrUpdateCase(RecoveryCase recoveryCase) async {
    final current = List<RecoveryCase>.from(
      state.value ?? await ref.read(secureStoreProvider).loadRecoveryCases(),
    );
    final existingIndex = current.indexWhere((c) => c.id == recoveryCase.id);
    if (existingIndex >= 0) {
      current[existingIndex] = recoveryCase;
    } else {
      current.insert(0, recoveryCase);
    }
    await ref.read(secureStoreProvider).saveRecoveryCases(current);
    state = AsyncData(List.unmodifiable(current));
    return recoveryCase;
  }

  Future<void> toggleChecklist(
    String caseId, {
    bool? dialed1930,
    bool? filedCybercrimePortal,
    bool? contactedBank,
    bool? postedForumWarning,
  }) async {
    final current = List<RecoveryCase>.from(
      state.value ?? await ref.read(secureStoreProvider).loadRecoveryCases(),
    );
    final idx = current.indexWhere((c) => c.id == caseId);
    if (idx < 0) return;
    current[idx] = current[idx].copyWith(
      updatedAt: DateTime.now(),
      dialed1930: dialed1930,
      filedCybercrimePortal: filedCybercrimePortal,
      contactedBank: contactedBank,
      postedForumWarning: postedForumWarning,
    );
    await ref.read(secureStoreProvider).saveRecoveryCases(current);
    state = AsyncData(List.unmodifiable(current));
  }

  Future<void> updateAckNumbers(
    String caseId, {
    String? ack1930Number,
    String? bankSrNumber,
  }) async {
    final current = List<RecoveryCase>.from(
      state.value ?? await ref.read(secureStoreProvider).loadRecoveryCases(),
    );
    final idx = current.indexWhere((c) => c.id == caseId);
    if (idx < 0) return;
    current[idx] = current[idx].copyWith(
      updatedAt: DateTime.now(),
      ack1930Number: ack1930Number,
      bankSrNumber: bankSrNumber,
    );
    await ref.read(secureStoreProvider).saveRecoveryCases(current);
    state = AsyncData(List.unmodifiable(current));
  }

  Future<void> deleteCase(String caseId) async {
    final current = List<RecoveryCase>.from(
      state.value ?? await ref.read(secureStoreProvider).loadRecoveryCases(),
    )..removeWhere((c) => c.id == caseId);
    await ref.read(secureStoreProvider).saveRecoveryCases(current);
    state = AsyncData(List.unmodifiable(current));
  }
}

/// Locally persisted log of recent analyzed scans (QR, SMS, URL, PDF).
final scanHistoryProvider =
    AsyncNotifierProvider<ScanHistoryNotifier, List<ScanHistoryEntry>>(
  ScanHistoryNotifier.new,
);

class ScanHistoryNotifier extends AsyncNotifier<List<ScanHistoryEntry>> {
  @override
  Future<List<ScanHistoryEntry>> build() {
    return ref.read(secureStoreProvider).loadScanHistory();
  }

  Future<void> recordEntry({
    required String kind,
    required String title,
    required String subtitle,
    int riskScore = 0,
    bool isSmsAlert = false,
  }) async {
    final cleanedTitle = title.trim();
    if (cleanedTitle.isEmpty) return;
    final current = List<ScanHistoryEntry>.from(
      state.value ?? await ref.read(secureStoreProvider).loadScanHistory(),
    );
    current.removeWhere(
      (e) =>
          e.kind == kind &&
          e.title == cleanedTitle &&
          e.subtitle == subtitle.trim(),
    );
    current.insert(
      0,
      ScanHistoryEntry(
        id: 'hist_${DateTime.now().microsecondsSinceEpoch}',
        kind: kind,
        title: cleanedTitle,
        subtitle: subtitle.trim(),
        riskScore: riskScore,
        createdAt: DateTime.now(),
        isSmsAlert: isSmsAlert,
      ),
    );
    final capped = current.take(60).toList(growable: false);
    await ref.read(secureStoreProvider).saveScanHistory(capped);
    state = AsyncData(List.unmodifiable(capped));
  }

  Future<void> removeEntry(String id) async {
    final current = List<ScanHistoryEntry>.from(
      state.value ?? await ref.read(secureStoreProvider).loadScanHistory(),
    )..removeWhere((e) => e.id == id);
    await ref.read(secureStoreProvider).saveScanHistory(current);
    state = AsyncData(List.unmodifiable(current));
  }
}
