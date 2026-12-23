import 'package:flutter/foundation.dart';

import 'forum_report.dart';
import 'user_account.dart';

/// Community comment or 1-level nested reply inside a forum thread.
@immutable
class ForumComment {
  const ForumComment({
    required this.id,
    required this.reportId,
    this.parentCommentId,
    required this.accountId,
    required this.authorDisplayName,
    this.authorTrustTier = AccountTrustTier.newMember,
    this.isAnonymous = false,
    required this.body,
    this.happenedToMeToo = false,
    this.attachments = const [],
    required this.createdAt,
  });

  final String id;
  final String reportId;
  final String? parentCommentId;
  final String accountId;
  final String authorDisplayName;
  final AccountTrustTier authorTrustTier;
  final bool isAnonymous;
  final String body;
  final bool happenedToMeToo;
  final List<ForumAttachment> attachments;
  final DateTime createdAt;

  String get visibleAuthorName {
    if (isAnonymous) {
      var hash = 0;
      for (final code in accountId.codeUnits) {
        hash = ((hash * 31) + code) & 0x7FFFFFFF;
      }
      final suffix = ((hash % 9000) + 1000).toString();
      return 'Community Member #$suffix';
    }
    return authorDisplayName.trim().isNotEmpty
        ? authorDisplayName.trim()
        : 'Community Member';
  }

  String get authorInitials {
    if (isAnonymous) return 'CM';
    final words = visibleAuthorName
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .toList();
    if (words.isEmpty) return 'US';
    if (words.length == 1) {
      return words.first.substring(0, words.first.length >= 2 ? 2 : 1).toUpperCase();
    }
    return '${words.first[0]}${words[1][0]}'.toUpperCase();
  }

  ForumComment copyWith({
    String? id,
    String? reportId,
    String? parentCommentId,
    String? accountId,
    String? authorDisplayName,
    AccountTrustTier? authorTrustTier,
    bool? isAnonymous,
    String? body,
    bool? happenedToMeToo,
    List<ForumAttachment>? attachments,
    DateTime? createdAt,
  }) {
    return ForumComment(
      id: id ?? this.id,
      reportId: reportId ?? this.reportId,
      parentCommentId: parentCommentId ?? this.parentCommentId,
      accountId: accountId ?? this.accountId,
      authorDisplayName: authorDisplayName ?? this.authorDisplayName,
      authorTrustTier: authorTrustTier ?? this.authorTrustTier,
      isAnonymous: isAnonymous ?? this.isAnonymous,
      body: body ?? this.body,
      happenedToMeToo: happenedToMeToo ?? this.happenedToMeToo,
      attachments: attachments ?? this.attachments,
      createdAt: createdAt ?? this.createdAt,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'report_id': reportId,
      if (parentCommentId != null && parentCommentId!.isNotEmpty)
        'parent_comment_id': parentCommentId,
      'account_id': accountId,
      'author_display_name': authorDisplayName,
      'author_trust_tier': authorTrustTier.wireValue,
      'is_anonymous': isAnonymous,
      'body': body,
      'happened_to_me_too': happenedToMeToo,
      'attachments': attachments.map((a) => a.toJson()).toList(),
      'created_at': createdAt.toIso8601String(),
    };
  }
}

/// Draft payload submitted when posting a comment or 1-level reply.
@immutable
class ForumCommentDraft {
  const ForumCommentDraft({
    required this.reportId,
    this.parentCommentId,
    required this.accountId,
    required this.authorDisplayName,
    this.authorTrustTier = AccountTrustTier.newMember,
    this.isAnonymous = false,
    required this.body,
    this.happenedToMeToo = false,
    this.attachments = const [],
  });

  final String reportId;
  final String? parentCommentId;
  final String accountId;
  final String authorDisplayName;
  final AccountTrustTier authorTrustTier;
  final bool isAnonymous;
  final String body;
  final bool happenedToMeToo;
  final List<ForumAttachment> attachments;

  Map<String, dynamic> toJson() {
    return {
      'report_id': reportId,
      if (parentCommentId != null && parentCommentId!.isNotEmpty)
        'parent_comment_id': parentCommentId,
      'account_id': accountId,
      'author_display_name': authorDisplayName,
      'author_trust_tier': authorTrustTier.wireValue,
      'is_anonymous': isAnonymous,
      'body': body,
      'happened_to_me_too': happenedToMeToo,
      'attachments': attachments.map((a) => a.toJson()).toList(),
    };
  }
}
