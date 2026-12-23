import 'package:flutter/foundation.dart';

/// Reputation tier displayed beside community authors and reporters.
enum AccountTrustTier {
  newMember('NEW_MEMBER', 'New Member'),
  contributor('CONTRIBUTOR', 'Contributor'),
  trustedReporter('TRUSTED_REPORTER', 'Trusted Reporter');

  const AccountTrustTier(this.wireValue, this.label);

  final String wireValue;
  final String label;

  static AccountTrustTier fromWire(String? raw) {
    final normalized = (raw ?? '').trim().toUpperCase();
    for (final tier in AccountTrustTier.values) {
      if (tier.wireValue == normalized || tier.name.toUpperCase() == normalized) {
        return tier;
      }
    }
    return AccountTrustTier.newMember;
  }
}

/// Masks raw email addresses or phone numbers so unmasked PII is never stored or displayed.
String maskContactInput(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return '';
  if (trimmed.contains('*')) return trimmed;

  final atIdx = trimmed.indexOf('@');
  if (atIdx > 0) {
    final local = trimmed.substring(0, atIdx);
    final domain = trimmed.substring(atIdx);
    if (local.length <= 2) {
      return '${local[0]}***$domain';
    }
    return '${local[0]}***${local[local.length - 1]}$domain';
  }

  final digits = trimmed.replaceAll(RegExp(r'\D'), '');
  if (digits.length >= 6) {
    final tail = digits.substring(digits.length - 2);
    final lead = digits.length > 10
        ? digits.substring(digits.length - 10, digits.length - 8)
        : digits.substring(0, 2);
    return '$lead******$tail';
  }
  if (trimmed.length <= 2) return '***';
  return '${trimmed[0]}***${trimmed[trimmed.length - 1]}';
}

/// Normalizes a display name into a compact `@handle`.
String handleFromDisplayName(String displayName) {
  final slug = displayName
      .trim()
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9]+'), '.')
      .replaceAll(RegExp(r'^\.+|\.+$'), '');
  if (slug.isEmpty) return '@member';
  final capped = slug.length > 18 ? slug.substring(0, 18) : slug;
  return '@$capped';
}

/// Community profile persisted encrypted on device.
@immutable
class UserAccount {
  const UserAccount({
    required this.id,
    required this.displayName,
    required this.handle,
    required this.emailOrPhoneMasked,
    required this.avatarColorHex,
    required this.isAnonymousPublic,
    required this.joinedDate,
    required this.isVerifiedReporter,
    required this.reportsSubmitted,
    required this.commentsPosted,
    required this.occupationTagsAdded,
    required this.helpfulVotesReceived,
    required this.trustTier,
    required this.isSignedIn,
  });

  /// Sentinel ID used for local guest votes when no profile is signed in.
  static const String guestVoterId = 'guest_local';

  final String id;
  final String displayName;
  final String handle;
  final String emailOrPhoneMasked;
  final String avatarColorHex;
  final bool isAnonymousPublic;
  final DateTime joinedDate;
  final bool isVerifiedReporter;
  final int reportsSubmitted;
  final int commentsPosted;
  final int occupationTagsAdded;
  final int helpfulVotesReceived;
  final AccountTrustTier trustTier;
  final bool isSignedIn;

  /// Preset avatar accent palette (high-contrast teal/indigo/amber/slate tones).
  static const List<String> avatarPaletteHex = [
    '#0F766E',
    '#1D4ED8',
    '#B45309',
    '#0369A1',
    '#4338CA',
    '#BE123C',
  ];

  /// Built-in local demo profiles enabling 1-tap switching to test 1-vote-per-account.
  static final List<UserAccount> demoProfiles = [
    UserAccount(
      id: 'acc_demo_ananya',
      displayName: 'Ananya Kulkarni',
      handle: '@ananya.k',
      emailOrPhoneMasked: '98******20',
      avatarColorHex: '#0F766E',
      isAnonymousPublic: false,
      joinedDate: DateTime(2026, 9, 14),
      isVerifiedReporter: true,
      reportsSubmitted: 3,
      commentsPosted: 5,
      occupationTagsAdded: 4,
      helpfulVotesReceived: 29,
      trustTier: AccountTrustTier.trustedReporter,
      isSignedIn: true,
    ),
    UserAccount(
      id: 'acc_demo_rohan',
      displayName: 'Rohan Mehta',
      handle: '@rohan.m',
      emailOrPhoneMasked: 'r***n@inbox.in',
      avatarColorHex: '#1D4ED8',
      isAnonymousPublic: false,
      joinedDate: DateTime(2026, 11, 2),
      isVerifiedReporter: false,
      reportsSubmitted: 1,
      commentsPosted: 2,
      occupationTagsAdded: 1,
      helpfulVotesReceived: 7,
      trustTier: AccountTrustTier.contributor,
      isSignedIn: true,
    ),
  ];

  /// Deterministic 4-digit member suffix derived from [id].
  String get anonymousNumberSuffix {
    var hash = 0;
    for (final code in id.codeUnits) {
      hash = ((hash * 31) + code) & 0x7FFFFFFF;
    }
    final fourDigit = (hash % 9000) + 1000;
    return fourDigit.toString();
  }

  String get anonymousPublicName => 'Community Member #$anonymousNumberSuffix';

  String get publicDisplayName {
    if (isAnonymousPublic) return anonymousPublicName;
    if (displayName.trim().isNotEmpty) return displayName.trim();
    return handle.isNotEmpty ? handle : anonymousPublicName;
  }

  String get initials {
    if (isAnonymousPublic) return 'CM';
    final words = displayName
        .trim()
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .toList();
    if (words.isEmpty) return 'US';
    if (words.length == 1) {
      return words.first.substring(0, words.first.length >= 2 ? 2 : 1).toUpperCase();
    }
    return '${words.first[0]}${words[1][0]}'.toUpperCase();
  }

  /// Derives reputation progress cleanly without downgrading verified demo profiles.
  AccountTrustTier get effectiveTrustTier {
    final activityScore =
        reportsSubmitted * 2 + commentsPosted + occupationTagsAdded;
    final earned = (isVerifiedReporter || activityScore >= 10 || helpfulVotesReceived >= 20)
        ? AccountTrustTier.trustedReporter
        : (activityScore >= 3 || helpfulVotesReceived >= 5)
            ? AccountTrustTier.contributor
            : AccountTrustTier.newMember;
    return earned.index > trustTier.index ? earned : trustTier;
  }

  UserAccount copyWith({
    String? id,
    String? displayName,
    String? handle,
    String? emailOrPhoneMasked,
    String? avatarColorHex,
    bool? isAnonymousPublic,
    DateTime? joinedDate,
    bool? isVerifiedReporter,
    int? reportsSubmitted,
    int? commentsPosted,
    int? occupationTagsAdded,
    int? helpfulVotesReceived,
    AccountTrustTier? trustTier,
    bool? isSignedIn,
  }) {
    return UserAccount(
      id: id ?? this.id,
      displayName: displayName ?? this.displayName,
      handle: handle ?? this.handle,
      emailOrPhoneMasked: emailOrPhoneMasked ?? this.emailOrPhoneMasked,
      avatarColorHex: avatarColorHex ?? this.avatarColorHex,
      isAnonymousPublic: isAnonymousPublic ?? this.isAnonymousPublic,
      joinedDate: joinedDate ?? this.joinedDate,
      isVerifiedReporter: isVerifiedReporter ?? this.isVerifiedReporter,
      reportsSubmitted: reportsSubmitted ?? this.reportsSubmitted,
      commentsPosted: commentsPosted ?? this.commentsPosted,
      occupationTagsAdded: occupationTagsAdded ?? this.occupationTagsAdded,
      helpfulVotesReceived: helpfulVotesReceived ?? this.helpfulVotesReceived,
      trustTier: trustTier ?? this.trustTier,
      isSignedIn: isSignedIn ?? this.isSignedIn,
    );
  }

  factory UserAccount.fromJson(Map<String, dynamic> json) {
    final rawName = (json['display_name'] ?? json['displayName'] ?? '').toString();
    final rawHandle = (json['handle'] ?? '').toString();
    return UserAccount(
      id: (json['id'] ?? '').toString(),
      displayName: rawName,
      handle: rawHandle.isNotEmpty ? rawHandle : handleFromDisplayName(rawName),
      emailOrPhoneMasked: maskContactInput(
        (json['email_or_phone_masked'] ?? json['emailOrPhoneMasked'] ?? '').toString(),
      ),
      avatarColorHex: (json['avatar_color_hex'] ?? json['avatarColorHex'] ?? '#0F766E')
          .toString(),
      isAnonymousPublic:
          json['is_anonymous_public'] == true || json['isAnonymousPublic'] == true,
      joinedDate: DateTime.tryParse(
            (json['joined_date'] ?? json['joinedDate'] ?? '').toString(),
          ) ??
          DateTime(2026, 12, 1),
      isVerifiedReporter:
          json['is_verified_reporter'] == true || json['isVerifiedReporter'] == true,
      reportsSubmitted:
          (json['reports_submitted'] ?? json['reportsSubmitted'] as num? ?? 0) is num
              ? ((json['reports_submitted'] ?? json['reportsSubmitted']) as num).toInt()
              : int.tryParse(
                      (json['reports_submitted'] ?? json['reportsSubmitted'] ?? '0')
                          .toString()) ??
                  0,
      commentsPosted:
          (json['comments_posted'] ?? json['commentsPosted'] as num? ?? 0) is num
              ? ((json['comments_posted'] ?? json['commentsPosted']) as num).toInt()
              : int.tryParse(
                      (json['comments_posted'] ?? json['commentsPosted'] ?? '0')
                          .toString()) ??
                  0,
      occupationTagsAdded:
          (json['occupation_tags_added'] ?? json['occupationTagsAdded'] as num? ?? 0) is num
              ? ((json['occupation_tags_added'] ?? json['occupationTagsAdded']) as num)
                  .toInt()
              : int.tryParse(
                      (json['occupation_tags_added'] ??
                              json['occupationTagsAdded'] ??
                              '0')
                          .toString()) ??
                  0,
      helpfulVotesReceived:
          (json['helpful_votes_received'] ?? json['helpfulVotesReceived'] as num? ?? 0)
                  is num
              ? ((json['helpful_votes_received'] ?? json['helpfulVotesReceived']) as num)
                  .toInt()
              : int.tryParse(
                      (json['helpful_votes_received'] ??
                              json['helpfulVotesReceived'] ??
                              '0')
                          .toString()) ??
                  0,
      trustTier: AccountTrustTier.fromWire(
        (json['trust_tier'] ?? json['trustTier'] ?? '').toString(),
      ),
      isSignedIn: json['is_signed_in'] != false && json['isSignedIn'] != false,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'display_name': displayName,
      'handle': handle,
      'email_or_phone_masked': emailOrPhoneMasked,
      'avatar_color_hex': avatarColorHex,
      'is_anonymous_public': isAnonymousPublic,
      'joined_date': joinedDate.toIso8601String(),
      'is_verified_reporter': isVerifiedReporter,
      'reports_submitted': reportsSubmitted,
      'comments_posted': commentsPosted,
      'occupation_tags_added': occupationTagsAdded,
      'helpful_votes_received': helpfulVotesReceived,
      'trust_tier': trustTier.wireValue,
      'is_signed_in': isSignedIn,
    };
  }
}
