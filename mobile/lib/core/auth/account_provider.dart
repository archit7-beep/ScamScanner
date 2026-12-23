import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models/user_account.dart';
import '../config/api_config_provider.dart';
import '../storage/secure_store.dart';

/// State holding the active signed-in local profile (if any) and known saved/demo profiles.
@immutable
class AccountState {
  const AccountState({
    this.activeAccount,
    this.savedProfiles = const [],
  });

  final UserAccount? activeAccount;
  final List<UserAccount> savedProfiles;

  bool get isSignedIn => activeAccount != null && activeAccount!.isSignedIn;

  /// Effective voter/author ID used for 1-vote-per-account tracking even in guest browsing.
  String get effectiveAccountId =>
      isSignedIn ? activeAccount!.id : UserAccount.guestVoterId;

  String get effectiveAuthorName => isSignedIn
      ? activeAccount!.publicDisplayName
      : 'Local Guest Member';

  AccountTrustTier get effectiveTrustTier => isSignedIn
      ? activeAccount!.effectiveTrustTier
      : AccountTrustTier.newMember;

  bool get isAnonymousPublic => isSignedIn && activeAccount!.isAnonymousPublic;

  /// All selectable accounts for instant switching (saved custom accounts + demo presets).
  List<UserAccount> get availableProfiles {
    final byId = <String, UserAccount>{};
    for (final profile in savedProfiles) {
      byId[profile.id] = profile;
    }
    for (final demo in UserAccount.demoProfiles) {
      byId.putIfAbsent(demo.id, () => demo);
    }
    return byId.values.toList(growable: false);
  }
}

/// Manages local community profile state persisted in [SecureStore].
final accountControllerProvider =
    AsyncNotifierProvider<AccountController, AccountState>(
  AccountController.new,
);

/// Synchronous helper exposing the current [AccountState].
final currentAccountStateProvider = Provider<AccountState>((ref) {
  final asyncState = ref.watch(accountControllerProvider);
  return asyncState.value ?? const AccountState();
});

/// Active signed-in [UserAccount] or `null` when signed out.
final activeAccountProvider = Provider<UserAccount?>((ref) {
  final accountState = ref.watch(currentAccountStateProvider);
  return accountState.isSignedIn ? accountState.activeAccount : null;
});

/// Active account ID used across Forum reports, votes, and comments.
final activeAccountIdProvider = Provider<String>((ref) {
  return ref.watch(currentAccountStateProvider).effectiveAccountId;
});

class AccountController extends AsyncNotifier<AccountState> {
  int _localIdSeq = 100;

  @override
  Future<AccountState> build() async {
    final store = ref.read(secureStoreProvider);
    final snapshot = await store.loadAccountSnapshot();
    UserAccount? active;
    if (snapshot.activeAccountId != null) {
      for (final item in snapshot.savedAccounts) {
        if (item.id == snapshot.activeAccountId) {
          active = item.copyWith(isSignedIn: true);
          break;
        }
      }
      if (active == null) {
        for (final demo in UserAccount.demoProfiles) {
          if (demo.id == snapshot.activeAccountId) {
            active = demo.copyWith(isSignedIn: true);
            break;
          }
        }
      }
    }
    return AccountState(
      activeAccount: active,
      savedProfiles: snapshot.savedAccounts,
    );
  }

  Future<void> _persist(AccountState nextState) async {
    final store = ref.read(secureStoreProvider);
    await store.saveAccountSnapshot(
      AccountStorageSnapshot(
        activeAccountId: nextState.activeAccount?.id,
        savedAccounts: nextState.savedProfiles,
      ),
    );
    state = AsyncData(nextState);
  }

  List<UserAccount> _upsertProfile(
    List<UserAccount> existing,
    UserAccount account,
  ) {
    final next = List<UserAccount>.from(existing);
    final idx = next.indexWhere((a) => a.id == account.id);
    if (idx >= 0) {
      next[idx] = account;
    } else {
      next.insert(0, account);
    }
    return next;
  }

  Future<UserAccount> createOrSignInLocalProfile({
    required String displayName,
    String contactInput = '',
    bool isAnonymousPublic = false,
    String? avatarColorHex,
  }) async {
    final current = state.value ?? const AccountState();
    final trimmedName = displayName.trim();
    if (trimmedName.isEmpty) {
      throw ArgumentError('Display name is required.');
    }

    final handle = handleFromDisplayName(trimmedName);
    final maskedContact = maskContactInput(contactInput);
    final palette = UserAccount.avatarPaletteHex;
    final chosenColor = avatarColorHex ??
        palette[trimmedName.codeUnits.fold<int>(0, (a, b) => a + b) % palette.length];

    // Re-use matching local profile if same handle exists so votes/stats stay consistent.
    final existingIdx = current.savedProfiles.indexWhere(
      (a) => a.handle.toLowerCase() == handle.toLowerCase(),
    );

    final account = existingIdx >= 0
        ? current.savedProfiles[existingIdx].copyWith(
            displayName: trimmedName,
            emailOrPhoneMasked: maskedContact.isNotEmpty
                ? maskedContact
                : current.savedProfiles[existingIdx].emailOrPhoneMasked,
            avatarColorHex: avatarColorHex ??
                current.savedProfiles[existingIdx].avatarColorHex,
            isAnonymousPublic: isAnonymousPublic,
            isSignedIn: true,
          )
        : UserAccount(
            id: 'acc_local_${_localIdSeq++}_${DateTime.now().millisecondsSinceEpoch % 10000}',
            displayName: trimmedName,
            handle: handle,
            emailOrPhoneMasked: maskedContact,
            avatarColorHex: chosenColor,
            isAnonymousPublic: isAnonymousPublic,
            joinedDate: DateTime.now(),
            isVerifiedReporter: false,
            reportsSubmitted: 0,
            commentsPosted: 0,
            occupationTagsAdded: 0,
            helpfulVotesReceived: 0,
            trustTier: AccountTrustTier.newMember,
            isSignedIn: true,
          );

    final nextSaved = _upsertProfile(current.savedProfiles, account);
    await _persist(
      AccountState(
        activeAccount: account,
        savedProfiles: nextSaved,
      ),
    );
    return account;
  }

  Future<UserAccount> signInWithProfile(UserAccount profile) async {
    final current = state.value ?? const AccountState();
    final savedMatch = current.savedProfiles.where((a) => a.id == profile.id);
    final resolved = (savedMatch.isNotEmpty ? savedMatch.first : profile)
        .copyWith(isSignedIn: true);
    final nextSaved = _upsertProfile(current.savedProfiles, resolved);
    await _persist(
      AccountState(
        activeAccount: resolved,
        savedProfiles: nextSaved,
      ),
    );
    return resolved;
  }

  Future<UserAccount?> switchAccount(String accountId) async {
    final current = state.value ?? const AccountState();
    for (final candidate in current.availableProfiles) {
      if (candidate.id == accountId) {
        return signInWithProfile(candidate);
      }
    }
    return null;
  }

  Future<void> updateProfile({
    String? displayName,
    String? contactInput,
    bool? isAnonymousPublic,
    String? avatarColorHex,
  }) async {
    final current = state.value ?? const AccountState();
    final active = current.activeAccount;
    if (active == null) return;

    final nextName = (displayName != null && displayName.trim().isNotEmpty)
        ? displayName.trim()
        : active.displayName;
    final nextMasked = contactInput != null
        ? maskContactInput(contactInput)
        : active.emailOrPhoneMasked;
    final updated = active.copyWith(
      displayName: nextName,
      handle: handleFromDisplayName(nextName),
      emailOrPhoneMasked: nextMasked,
      isAnonymousPublic: isAnonymousPublic ?? active.isAnonymousPublic,
      avatarColorHex: avatarColorHex ?? active.avatarColorHex,
      isSignedIn: true,
    );
    final nextSaved = _upsertProfile(current.savedProfiles, updated);
    await _persist(
      AccountState(
        activeAccount: updated,
        savedProfiles: nextSaved,
      ),
    );
  }

  Future<void> toggleAnonymity(bool isAnonymousPublic) {
    return updateProfile(isAnonymousPublic: isAnonymousPublic);
  }

  Future<void> recordReportSubmitted() async {
    final current = state.value ?? const AccountState();
    final active = current.activeAccount;
    if (active == null) return;
    final incremented = active.copyWith(
      reportsSubmitted: active.reportsSubmitted + 1,
    );
    final promoted = incremented.copyWith(
      trustTier: incremented.effectiveTrustTier,
    );
    await _persist(
      AccountState(
        activeAccount: promoted,
        savedProfiles: _upsertProfile(current.savedProfiles, promoted),
      ),
    );
  }

  Future<void> recordCommentPosted() async {
    final current = state.value ?? const AccountState();
    final active = current.activeAccount;
    if (active == null) return;
    final incremented = active.copyWith(
      commentsPosted: active.commentsPosted + 1,
    );
    final promoted = incremented.copyWith(
      trustTier: incremented.effectiveTrustTier,
    );
    await _persist(
      AccountState(
        activeAccount: promoted,
        savedProfiles: _upsertProfile(current.savedProfiles, promoted),
      ),
    );
  }

  Future<void> recordOccupationTagAdded() async {
    final current = state.value ?? const AccountState();
    final active = current.activeAccount;
    if (active == null) return;
    final incremented = active.copyWith(
      occupationTagsAdded: active.occupationTagsAdded + 1,
    );
    final promoted = incremented.copyWith(
      trustTier: incremented.effectiveTrustTier,
    );
    await _persist(
      AccountState(
        activeAccount: promoted,
        savedProfiles: _upsertProfile(current.savedProfiles, promoted),
      ),
    );
  }

  Future<void> signOutAndReset({bool forgetSavedProfiles = false}) async {
    final current = state.value ?? const AccountState();
    final store = ref.read(secureStoreProvider);
    await store.clearAccountSnapshot(clearSavedProfiles: forgetSavedProfiles);
    state = AsyncData(
      AccountState(
        activeAccount: null,
        savedProfiles: forgetSavedProfiles ? const [] : current.savedProfiles,
      ),
    );
  }
}
