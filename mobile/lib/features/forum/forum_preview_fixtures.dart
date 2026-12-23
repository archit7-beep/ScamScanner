import '../../data/models/models.dart';

/// Single switch controlling local Forum preview fallback when the live DB is
/// unavailable or returns an empty list (`--dart-define=FORUM_PREVIEW=false` to disable).
const bool kEnableForumPreviewFallback = bool.fromEnvironment(
  'FORUM_PREVIEW',
  defaultValue: true,
);

/// In-memory store holding the 5 synthetic PII-masked preview posts and their
/// seeded comments so Forum interactions work cleanly while DB access is offline.
class ForumPreviewStore {
  ForumPreviewStore._();

  static final ForumPreviewStore instance = ForumPreviewStore._();

  List<ForumReport>? _reports;
  final Map<String, List<ForumComment>> _commentsByReport = {};

  void _ensureSeeded() {
    if (_reports != null) return;
    final now = DateTime.now();

    _reports = [
      ForumReport(
        id: 'seed-001',
        maskedReporter: 'AnanyaM_Pune',
        reporterAccountId: 'seed_acc_ananya',
        reporterDisplayName: 'AnanyaM_Pune',
        reporterTrustTier: AccountTrustTier.trustedReporter,
        isAnonymous: false,
        payeeVpa: 'besc0m-bill••••@okaxis',
        payeeName: 'Fake BESCOM disconnection SMS + AutoPay QR',
        amountInr: 4850,
        category: 'FAKE_BILL_KYC',
        description:
            'Got a message saying power would be cut at 9:30 PM tonight unless I paid ₹12 verification via a link. Scanning the QR actually opened a recurring mandate request instead of a one-time bill.',
        utrMasked: '6348 •••• 8704',
        utrVerified: true,
        communityStatus: CommunityStatus.evidenceWeightedBlock,
        upvotes: 142,
        corroborations: 2,
        disputes: 0,
        reportCount: 4,
        commentCount: 3,
        createdAt: now.subtract(const Duration(minutes: 28)),
        attachments: const [
          ForumAttachment(
            id: 'att_seed_001_1',
            pathOrUrl: 'preview://sms_bescom',
            caption: 'Disconnection threat SMS',
            sourceType: ForumAttachmentSourceType.asset,
          ),
          ForumAttachment(
            id: 'att_seed_001_2',
            pathOrUrl: 'preview://qr_mandate',
            caption: 'AutoPay mandate QR trap',
            sourceType: ForumAttachmentSourceType.asset,
          ),
        ],
      ),
      ForumReport(
        id: 'seed-002',
        maskedReporter: 'Community Member #4821',
        reporterAccountId: 'seed_acc_4821',
        reporterDisplayName: 'Community Member #4821',
        reporterTrustTier: AccountTrustTier.contributor,
        isAnonymous: true,
        payeeVpa: '+91 ••••••4910',
        payeeName: "Fake Customs / CBI video call 'verification' threat",
        amountInr: 25000,
        category: 'DIGITAL_ARREST',
        description:
            "Caller claimed a parcel in my name had illegal items and forced me onto a video call pretending to be police. They pushed me to transfer money to a 'safe RBI clearing account' to clear my name — hung up and called 1930.",
        utrMasked: '6351 •••• 1192',
        utrVerified: true,
        communityStatus: CommunityStatus.evidenceWeightedBlock,
        upvotes: 318,
        corroborations: 2,
        disputes: 0,
        reportCount: 9,
        commentCount: 2,
        createdAt: now.subtract(const Duration(hours: 2)),
        attachments: const [
          ForumAttachment(
            id: 'att_seed_002_1',
            pathOrUrl: 'preview://call_cbi',
            caption: 'Fake CBI video call screen',
            isSensitive: true,
            sourceType: ForumAttachmentSourceType.asset,
          ),
          ForumAttachment(
            id: 'att_seed_002_2',
            pathOrUrl: 'preview://receipt_cbi',
            caption: '1930 complaint packet',
            isSensitive: true,
            sourceType: ForumAttachmentSourceType.asset,
          ),
          ForumAttachment(
            id: 'att_seed_002_3',
            pathOrUrl: 'preview://chat_cbi',
            caption: 'Coercion WhatsApp message',
            isSensitive: true,
            sourceType: ForumAttachmentSourceType.asset,
          ),
        ],
      ),
      ForumReport(
        id: 'seed-003',
        maskedReporter: 'RohanK_09',
        reporterAccountId: 'seed_acc_rohan',
        reporterDisplayName: 'RohanK_09',
        reporterTrustTier: AccountTrustTier.contributor,
        isAnonymous: false,
        payeeVpa: 'army-pay••••@ybl',
        payeeName: "OLX sofa buyer sent QR 'to receive advance'",
        amountInr: 8000,
        category: 'QR_PHISH',
        description:
            'Buyer agreed to full price without bargaining and sent a QR claiming I needed to enter my UPI PIN to credit ₹8,000 into my account. Receiving money never requires a PIN — blocked immediately.',
        utrMasked: '',
        utrVerified: false,
        communityStatus: CommunityStatus.unverifiedCaution,
        upvotes: 89,
        corroborations: 1,
        disputes: 0,
        reportCount: 2,
        commentCount: 1,
        createdAt: now.subtract(const Duration(hours: 5)),
        attachments: const [
          ForumAttachment(
            id: 'att_seed_003_1',
            pathOrUrl: 'preview://qr_olx',
            caption: 'Pin-to-receive QR',
            sourceType: ForumAttachmentSourceType.asset,
          ),
        ],
      ),
      ForumReport(
        id: 'seed-004',
        maskedReporter: 'Meera_D',
        reporterAccountId: 'seed_acc_meera',
        reporterDisplayName: 'Meera_D',
        reporterTrustTier: AccountTrustTier.trustedReporter,
        isAnonymous: false,
        payeeVpa: '+91 ••••••7302',
        payeeName: 'Copied SBI debit alert with swapped helpline number',
        amountInr: 120,
        category: 'SPOOFED_SMS',
        description:
            "Text looked identical to a real SBI UPI debit alert for ₹120, even matching account layout, except the 'call if not you' number at the end was a 10-digit mobile number instead of 1800111109.",
        utrMasked: '6348 •••• 9910',
        utrVerified: true,
        communityStatus: CommunityStatus.evidenceWeightedBlock,
        upvotes: 204,
        corroborations: 4,
        disputes: 0,
        reportCount: 6,
        commentCount: 2,
        createdAt: now.subtract(const Duration(hours: 11)),
        attachments: const [
          ForumAttachment(
            id: 'att_seed_004_1',
            pathOrUrl: 'preview://sms_sbi_swap',
            caption: 'Spoofed SBI helpline SMS',
            sourceType: ForumAttachmentSourceType.asset,
          ),
          ForumAttachment(
            id: 'att_seed_004_2',
            pathOrUrl: 'preview://receipt_sbi',
            caption: 'Verified SBI helpline comparison',
            sourceType: ForumAttachmentSourceType.asset,
          ),
        ],
      ),
      ForumReport(
        id: 'seed-005',
        maskedReporter: 'Community Member #7714',
        reporterAccountId: 'seed_acc_7714',
        reporterDisplayName: 'Community Member #7714',
        reporterTrustTier: AccountTrustTier.newMember,
        isAnonymous: true,
        payeeVpa: 'task-refund••••@ibl',
        payeeName: 'Telegram part-time rating task asks for ₹199 APK install',
        amountInr: 199,
        category: 'AUTOPAY_TRAP',
        description:
            "Promised ₹150 per review, then sent a tiny Android APK link and a UPI ID for a 'refundable deposit'. Do not install APKs shared in chats — reported the handle to Sanchar Saathi.",
        utrMasked: '',
        utrVerified: false,
        communityStatus: CommunityStatus.unverifiedCaution,
        upvotes: 63,
        corroborations: 0,
        disputes: 0,
        reportCount: 1,
        commentCount: 0,
        createdAt: now.subtract(const Duration(days: 1)),
        attachments: const [],
      ),
    ];

    _commentsByReport['seed-001'] = [
      ForumComment(
        id: 'seed_cmt_1',
        reportId: 'seed-001',
        accountId: 'seed_acc_v',
        authorDisplayName: 'Vikram_BLR',
        authorTrustTier: AccountTrustTier.contributor,
        isAnonymous: false,
        body: 'Same SMS hit my dad’s phone in Pune yesterday night.',
        happenedToMeToo: true,
        createdAt: now.subtract(const Duration(minutes: 18)),
      ),
      ForumComment(
        id: 'seed_cmt_2',
        reportId: 'seed-001',
        parentCommentId: 'seed_cmt_1',
        accountId: 'seed_acc_ananya',
        authorDisplayName: 'AnanyaM_Pune',
        authorTrustTier: AccountTrustTier.trustedReporter,
        isAnonymous: false,
        body: 'Glad you caught it—official BESCOM never sends 10-digit callbacks.',
        createdAt: now.subtract(const Duration(minutes: 12)),
      ),
      ForumComment(
        id: 'seed_cmt_3',
        reportId: 'seed-001',
        accountId: 'seed_acc_90',
        authorDisplayName: 'Community Member #2091',
        isAnonymous: true,
        body: 'Noticed the zero in besc0m right away in ScamScanner.',
        createdAt: now.subtract(const Duration(minutes: 6)),
      ),
    ];

    _commentsByReport['seed-002'] = [
      ForumComment(
        id: 'seed_cmt_4',
        reportId: 'seed-002',
        accountId: 'seed_acc_k',
        authorDisplayName: 'Kavya_N',
        authorTrustTier: AccountTrustTier.trustedReporter,
        isAnonymous: false,
        body: 'CBI/Customs never conduct arrests on WhatsApp video calls.',
        happenedToMeToo: true,
        createdAt: now.subtract(const Duration(hours: 1, minutes: 20)),
      ),
      ForumComment(
        id: 'seed_cmt_5',
        reportId: 'seed-002',
        parentCommentId: 'seed_cmt_4',
        accountId: 'seed_acc_4821',
        authorDisplayName: 'Community Member #4821',
        isAnonymous: true,
        body: 'Reported the number to 1930 and Chakshu portal as well.',
        createdAt: now.subtract(const Duration(minutes: 45)),
      ),
    ];

    _commentsByReport['seed-003'] = [
      ForumComment(
        id: 'seed_cmt_6',
        reportId: 'seed-003',
        accountId: 'seed_acc_s',
        authorDisplayName: 'Siddharth_G',
        isAnonymous: false,
        body: 'Classic OLX army-impersonation QR scam.',
        createdAt: now.subtract(const Duration(hours: 3)),
      ),
    ];

    _commentsByReport['seed-004'] = [
      ForumComment(
        id: 'seed_cmt_7',
        reportId: 'seed-004',
        accountId: 'seed_acc_p',
        authorDisplayName: 'Priya_M',
        isAnonymous: false,
        body: 'SBI’s real toll-free helpline is 1800111109 / 18001234.',
        createdAt: now.subtract(const Duration(hours: 8)),
      ),
      ForumComment(
        id: 'seed_cmt_8',
        reportId: 'seed-004',
        accountId: 'seed_acc_m2',
        authorDisplayName: 'Community Member #5108',
        isAnonymous: true,
        body: 'Confirmed—Recovery SMS Spoof Check flagged that exact number.',
        happenedToMeToo: true,
        createdAt: now.subtract(const Duration(hours: 6)),
      ),
    ];
  }

  List<ForumReport> listReports({String? query}) {
    _ensureSeeded();
    var items = List<ForumReport>.from(_reports!);
    final q = (query ?? '').trim().toLowerCase();
    if (q.isNotEmpty) {
      items = items
          .where(
            (r) =>
                r.payeeVpa.toLowerCase().contains(q) ||
                r.payeeName.toLowerCase().contains(q) ||
                r.category.toLowerCase().contains(q) ||
                r.description.toLowerCase().contains(q),
          )
          .toList(growable: false);
    }
    return items;
  }

  ForumReport? getById(String id) {
    _ensureSeeded();
    for (final r in _reports!) {
      if (r.id == id) return r;
    }
    return null;
  }

  bool containsId(String id) => getById(id) != null;

  ForumReport vote(String reportId, VoteType vote, String accountId) {
    _ensureSeeded();
    final idx = _reports!.indexWhere((r) => r.id == reportId);
    if (idx == -1) {
      throw StateError('Preview report $reportId not found');
    }
    final report = _reports![idx];
    final prev = report.voteForAccount(accountId);
    final togglingOff = prev == vote;

    var upvotes = report.upvotes;
    var corroborations = report.corroborations;
    var disputes = report.disputes;

    if (prev == VoteType.upvote) upvotes = (upvotes - 1).clamp(0, 999999);
    if (prev == VoteType.corroborate) {
      corroborations = (corroborations - 1).clamp(0, 999999);
    }
    if (prev == VoteType.dispute) disputes = (disputes - 1).clamp(0, 999999);

    final updatedVotes = Map<String, VoteType>.from(report.votesByAccount);
    if (togglingOff) {
      updatedVotes.remove(accountId);
    } else {
      if (vote == VoteType.upvote) upvotes += 1;
      if (vote == VoteType.corroborate) corroborations += 1;
      if (vote == VoteType.dispute) disputes += 1;
      updatedVotes[accountId] = vote;
    }

    final updated = report.copyWith(
      upvotes: upvotes,
      corroborations: corroborations,
      disputes: disputes,
      userVote: togglingOff ? null : vote,
      clearUserVote: togglingOff,
      votesByAccount: Map<String, VoteType>.unmodifiable(updatedVotes),
    );
    _reports![idx] = updated;
    return updated;
  }

  ForumReport addReport(ForumReportDraft draft) {
    _ensureSeeded();
    final created = ForumReport(
      id: 'seed-local-${DateTime.now().millisecondsSinceEpoch}',
      maskedReporter: draft.reporterDisplayName,
      reporterAccountId: draft.reporterAccountId,
      reporterDisplayName: draft.reporterDisplayName,
      reporterTrustTier: draft.reporterTrustTier,
      isAnonymous: draft.isAnonymous,
      payeeVpa: draft.payeeVpa,
      payeeName: draft.payeeName,
      amountInr: draft.amountInr,
      category: draft.category,
      description: draft.description,
      utrMasked: draft.utrMasked,
      communityStatus: draft.utrMasked.length >= 8
          ? CommunityStatus.evidenceWeightedBlock
          : CommunityStatus.unverifiedCaution,
      upvotes: 1,
      corroborations: 0,
      disputes: 0,
      reportCount: 1,
      commentCount: 0,
      attachments: draft.attachments,
      votesByAccount: {draft.reporterAccountId: VoteType.upvote},
      createdAt: DateTime.now(),
    );
    _reports!.insert(0, created);
    return created;
  }

  List<ForumComment> commentsFor(String reportId) {
    _ensureSeeded();
    return List<ForumComment>.unmodifiable(
      _commentsByReport[reportId] ?? const [],
    );
  }

  ForumComment addComment(ForumCommentDraft draft) {
    _ensureSeeded();
    final comment = ForumComment(
      id: 'seed_cmt_${DateTime.now().microsecondsSinceEpoch}',
      reportId: draft.reportId,
      parentCommentId: draft.parentCommentId,
      accountId: draft.accountId,
      authorDisplayName: draft.authorDisplayName,
      authorTrustTier: draft.authorTrustTier,
      isAnonymous: draft.isAnonymous,
      body: draft.body,
      happenedToMeToo: draft.happenedToMeToo,
      attachments: draft.attachments,
      createdAt: DateTime.now(),
    );
    _commentsByReport
        .putIfAbsent(draft.reportId, () => <ForumComment>[])
        .add(comment);
    final idx = _reports!.indexWhere((r) => r.id == draft.reportId);
    if (idx != -1) {
      _reports![idx] = _reports![idx].copyWith(
        commentCount: _reports![idx].commentCount + 1,
      );
    }
    return comment;
  }
}
