import 'package:flutter/foundation.dart';

import 'risk_verdict.dart';
import 'user_account.dart';

/// User vote action for crowdsourced scam moderation (1 vote per accountId per report).
enum VoteType {
  upvote('UPVOTE'),
  corroborate('CORROBORATE'),
  dispute('DISPUTE');

  const VoteType(this.wireValue);

  final String wireValue;

  static VoteType? fromWire(String? raw) {
    final normalized = (raw ?? '').trim().toUpperCase();
    for (final value in VoteType.values) {
      if (value.wireValue == normalized || value.name.toUpperCase() == normalized) {
        return value;
      }
    }
    return null;
  }
}

/// Source kind of an evidence picture attached to a forum report or comment.
enum ForumAttachmentSourceType {
  asset,
  file,
  network;

  static ForumAttachmentSourceType infer(String pathOrUrl, [String? explicitType]) {
    final raw = (explicitType ?? '').trim().toLowerCase();
    if (raw == 'asset') return ForumAttachmentSourceType.asset;
    if (raw == 'file') return ForumAttachmentSourceType.file;
    if (raw == 'network' || raw == 'url' || raw == 'remote') {
      return ForumAttachmentSourceType.network;
    }
    final normalized = pathOrUrl.trim().toLowerCase();
    if (normalized.startsWith('http://') || normalized.startsWith('https://')) {
      return ForumAttachmentSourceType.network;
    }
    if (normalized.startsWith('assets/')) {
      return ForumAttachmentSourceType.asset;
    }
    return ForumAttachmentSourceType.file;
  }
}

/// Image evidence attachment supporting local files, remote URLs, and bundled demo assets.
@immutable
class ForumAttachment {
  const ForumAttachment({
    required this.id,
    required this.pathOrUrl,
    this.caption = '',
    this.isSensitive = false,
    ForumAttachmentSourceType? sourceType,
  }) : sourceType = sourceType ?? ForumAttachmentSourceType.file;

  factory ForumAttachment.fromPathOrUrl({
    required String id,
    required String pathOrUrl,
    String caption = '',
    bool isSensitive = false,
    String? sourceType,
  }) {
    return ForumAttachment(
      id: id,
      pathOrUrl: pathOrUrl,
      caption: caption,
      isSensitive: isSensitive,
      sourceType: ForumAttachmentSourceType.infer(pathOrUrl, sourceType),
    );
  }

  final String id;
  final ForumAttachmentSourceType sourceType;
  final String pathOrUrl;
  final String caption;
  final bool isSensitive;

  ForumAttachment copyWith({
    String? id,
    ForumAttachmentSourceType? sourceType,
    String? pathOrUrl,
    String? caption,
    bool? isSensitive,
  }) {
    return ForumAttachment(
      id: id ?? this.id,
      sourceType: sourceType ?? this.sourceType,
      pathOrUrl: pathOrUrl ?? this.pathOrUrl,
      caption: caption ?? this.caption,
      isSensitive: isSensitive ?? this.isSensitive,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'source_type': sourceType.name,
      'path_or_url': pathOrUrl,
      'caption': caption,
      'is_sensitive': isSensitive,
    };
  }
}

/// Masked scam report entry in the Truecaller-style Community Forum.
@immutable
class ForumReport {
  const ForumReport({
    required this.id,
    required this.maskedReporter,
    required this.payeeVpa,
    required this.payeeName,
    required this.amountInr,
    required this.category,
    required this.description,
    required this.utrMasked,
    required this.communityStatus,
    required this.upvotes,
    required this.corroborations,
    required this.disputes,
    this.userVote,
    required this.createdAt,
    this.reporterAccountId = '',
    this.reporterDisplayName = '',
    this.reporterTrustTier = AccountTrustTier.newMember,
    this.isAnonymous = false,
    this.reportCount = 1,
    bool? utrVerified,
    this.attachments = const [],
    this.votesByAccount = const {},
    this.commentCount = 0,
  }) : utrVerified = utrVerified ?? (utrMasked.length >= 8);

  final String id;
  final String maskedReporter;
  final String payeeVpa;
  final String payeeName;
  final double amountInr;
  final String category;
  final String description;
  final String utrMasked;
  final CommunityStatus communityStatus;
  final int upvotes;
  final int corroborations;
  final int disputes;
  final VoteType? userVote;
  final DateTime createdAt;

  final String reporterAccountId;
  final String reporterDisplayName;
  final AccountTrustTier reporterTrustTier;
  final bool isAnonymous;
  final int reportCount;
  final bool utrVerified;
  final List<ForumAttachment> attachments;
  final Map<String, VoteType> votesByAccount;
  final int commentCount;

  /// Resolves visible reporter label respecting [isAnonymous].
  String get visibleReporterName {
    if (isAnonymous) {
      if (reporterAccountId.isNotEmpty) {
        var hash = 0;
        for (final code in reporterAccountId.codeUnits) {
          hash = ((hash * 31) + code) & 0x7FFFFFFF;
        }
        final suffix = ((hash % 9000) + 1000).toString();
        return 'Community Member #$suffix';
      }
      return 'Community Member';
    }
    if (reporterDisplayName.trim().isNotEmpty) {
      return reporterDisplayName.trim();
    }
    return maskedReporter;
  }

  /// Resolves the single vote cast by [accountId] (falls back to [userVote] only when
  /// [votesByAccount] has not recorded per-account votes yet).
  VoteType? voteForAccount(String accountId) {
    final normalized = accountId.trim().isEmpty
        ? UserAccount.guestVoterId
        : accountId.trim();
    if (votesByAccount.containsKey(normalized)) {
      return votesByAccount[normalized];
    }
    if (votesByAccount.isEmpty) {
      return userVote;
    }
    return null;
  }

  ForumReport copyWith({
    String? id,
    String? maskedReporter,
    String? payeeVpa,
    String? payeeName,
    double? amountInr,
    String? category,
    String? description,
    String? utrMasked,
    CommunityStatus? communityStatus,
    int? upvotes,
    int? corroborations,
    int? disputes,
    VoteType? userVote,
    bool clearUserVote = false,
    DateTime? createdAt,
    String? reporterAccountId,
    String? reporterDisplayName,
    AccountTrustTier? reporterTrustTier,
    bool? isAnonymous,
    int? reportCount,
    bool? utrVerified,
    List<ForumAttachment>? attachments,
    Map<String, VoteType>? votesByAccount,
    int? commentCount,
  }) {
    return ForumReport(
      id: id ?? this.id,
      maskedReporter: maskedReporter ?? this.maskedReporter,
      payeeVpa: payeeVpa ?? this.payeeVpa,
      payeeName: payeeName ?? this.payeeName,
      amountInr: amountInr ?? this.amountInr,
      category: category ?? this.category,
      description: description ?? this.description,
      utrMasked: utrMasked ?? this.utrMasked,
      communityStatus: communityStatus ?? this.communityStatus,
      upvotes: upvotes ?? this.upvotes,
      corroborations: corroborations ?? this.corroborations,
      disputes: disputes ?? this.disputes,
      userVote: clearUserVote ? null : (userVote ?? this.userVote),
      createdAt: createdAt ?? this.createdAt,
      reporterAccountId: reporterAccountId ?? this.reporterAccountId,
      reporterDisplayName: reporterDisplayName ?? this.reporterDisplayName,
      reporterTrustTier: reporterTrustTier ?? this.reporterTrustTier,
      isAnonymous: isAnonymous ?? this.isAnonymous,
      reportCount: reportCount ?? this.reportCount,
      utrVerified: utrVerified ?? this.utrVerified,
      attachments: attachments ?? this.attachments,
      votesByAccount: votesByAccount ?? this.votesByAccount,
      commentCount: commentCount ?? this.commentCount,
    );
  }
}

/// New community scam report submitted via the Forum composer.
@immutable
class ForumReportDraft {
  const ForumReportDraft({
    required this.payeeVpa,
    required this.payeeName,
    required this.amountInr,
    required this.category,
    required this.description,
    required this.utrMasked,
    this.attachments = const [],
    this.reporterAccountId = '',
    this.reporterDisplayName = '',
    this.reporterTrustTier = AccountTrustTier.newMember,
    this.isAnonymous = false,
  });

  final String payeeVpa;
  final String payeeName;
  final double amountInr;
  final String category;
  final String description;
  final String utrMasked;
  final List<ForumAttachment> attachments;
  final String reporterAccountId;
  final String reporterDisplayName;
  final AccountTrustTier reporterTrustTier;
  final bool isAnonymous;

  /// Serializes to the ScamScanner backend `ScamReportCreate` JSON shape.
  Map<String, dynamic> toJson() {
    final handle = isAnonymous
        ? 'anonymous'
        : (reporterDisplayName.trim().isNotEmpty
            ? reporterDisplayName.trim()
            : 'anonymous');
    final cleanUtr = utrMasked.replaceAll('*', '').trim();
    return {
      'vpa': payeeVpa.trim().toLowerCase(),
      'category': category.trim(),
      'description': description.trim(),
      'reporter_handle': handle,
      if (cleanUtr.isNotEmpty) 'utr': cleanUtr,
      if (amountInr > 0)
        'amount': amountInr % 1 == 0 ? amountInr.toInt() : amountInr,
    };
  }
}
