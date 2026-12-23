import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/auth/account_provider.dart';
import '../../core/network/dio_client.dart';
import '../../core/theme/daylight_stone_theme.dart';
import '../../data/models/models.dart';
import '../../data/repositories/repository_providers.dart';
import '../../router/app_router.dart';
import '../settings/account_profile_card.dart';
import '../verdict/verdict_screen.dart';
import 'attachment_strip.dart';
import 'forum_preview_fixtures.dart';

/// Testable media picker gateway used for forum reports, thread replies, and receipts.
abstract class ForumMediaGateway {
  Future<String?> pickImagePath();
}

class ImagePickerForumMediaGateway implements ForumMediaGateway {
  ImagePickerForumMediaGateway({ImagePicker? picker})
      : _picker = picker ?? ImagePicker();

  final ImagePicker _picker;

  @override
  Future<String?> pickImagePath() async {
    final file = await _picker.pickImage(source: ImageSource.gallery);
    return file?.path;
  }
}

final forumMediaGatewayProvider = Provider<ForumMediaGateway>((ref) {
  return ImagePickerForumMediaGateway();
});

/// Daylight Stone thread detail screen `/forum/:id` displaying structured risk
/// banner, evidence gallery strip, anti-brigading note, and 1-level replies.
class ThreadDetailScreen extends ConsumerStatefulWidget {
  const ThreadDetailScreen({
    super.key,
    required this.reportId,
    this.initialReport,
  });

  final String reportId;
  final ForumReport? initialReport;

  @override
  ConsumerState<ThreadDetailScreen> createState() => _ThreadDetailScreenState();
}

class _ThreadDetailScreenState extends ConsumerState<ThreadDetailScreen> {
  final _commentController = TextEditingController();
  final _scrollController = ScrollController();

  ForumReport? _report;
  List<ForumComment> _comments = const [];
  bool _loading = true;
  bool _submitting = false;
  bool _checkingRisk = false;
  bool _happenedToMeToo = false;
  ForumComment? _replyTarget;
  ForumAttachment? _pendingAttachment;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _report = widget.initialReport;
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadThread());
  }

  @override
  void dispose() {
    _commentController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _loadThread() async {
    if (!mounted) return;
    setState(() {
      _loading = true;
      _errorMessage = null;
    });

    try {
      if (ForumPreviewStore.instance.containsId(widget.reportId)) {
        setState(() {
          _report =
              ForumPreviewStore.instance.getById(widget.reportId) ?? _report;
          _comments = ForumPreviewStore.instance.commentsFor(widget.reportId);
          _loading = false;
        });
        return;
      }
      final repo = ref.read(fraudRepositoryProvider);
      final report =
          await repo.fetchForumReportById(widget.reportId) ?? _report;
      final comments = await repo.fetchForumComments(widget.reportId);
      if (!mounted) return;
      setState(() {
        _report = report;
        _comments = comments;
        _loading = false;
      });
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() {
        _errorMessage = error.message;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _errorMessage = 'Failed to load thread: $error';
        _loading = false;
      });
    }
  }

  Future<void> _handleVote(VoteType vote) async {
    final report = _report;
    if (report == null) return;
    final accountId = ref.read(activeAccountIdProvider);

    try {
      if (ForumPreviewStore.instance.containsId(report.id)) {
        final updated =
            ForumPreviewStore.instance.vote(report.id, vote, accountId);
        if (!mounted) return;
        setState(() => _report = updated);
        return;
      }
      final updated = await ref.read(fraudRepositoryProvider).voteForumReport(
            reportId: report.id,
            vote: vote,
            accountId: accountId,
          );
      if (!mounted) return;
      setState(() => _report = updated);
    } on ApiException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(error.message)),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not submit vote: $error')),
      );
    }
  }

  Future<void> _handleCheckRisk() async {
    final report = _report;
    if (report == null || _checkingRisk) return;

    setState(() => _checkingRisk = true);
    try {
      final request = AnalyzeRequest(
        txId: 'FORUM_CHK_${DateTime.now().millisecondsSinceEpoch}',
        rawUri:
            'upi://pay?pa=${Uri.encodeComponent(report.payeeVpa)}&pn=${Uri.encodeComponent(report.payeeName)}&am=${report.amountInr}',
        payeeVpa: report.payeeVpa,
        untrustedPn: report.payeeName,
        amountInr: report.amountInr,
        txnType: 'PAY',
        callerSource: 'FORUM_THREAD',
        timestamp: DateTime.now(),
      );
      final verdict =
          await ref.read(fraudRepositoryProvider).analyzeTransaction(request);
      if (!mounted) return;
      await context.push(
        AppRoutes.verdict,
        extra: VerdictRouteArgs(request: request, verdict: verdict),
      );
    } on ApiException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(error.message)),
      );
    } finally {
      if (mounted) setState(() => _checkingRisk = false);
    }
  }

  Future<void> _attachCommentPhoto() async {
    final pickedPath =
        await ref.read(forumMediaGatewayProvider).pickImagePath();
    if (!mounted || pickedPath == null || pickedPath.trim().isEmpty) return;
    setState(() {
      _pendingAttachment = ForumAttachment.fromPathOrUrl(
        id: 'att_cmt_${DateTime.now().millisecondsSinceEpoch}',
        pathOrUrl: pickedPath.trim(),
        caption: 'Comment evidence screenshot',
      );
    });
  }

  Future<void> _submitComment() async {
    final report = _report;
    final body = _commentController.text.trim();
    if (report == null || body.isEmpty || _submitting) return;

    final accountState = ref.read(currentAccountStateProvider);
    final authorName = accountState.isSignedIn
        ? accountState.activeAccount!.displayName
        : 'Local Guest Member';

    final draft = ForumCommentDraft(
      reportId: report.id,
      parentCommentId: _replyTarget?.parentCommentId?.isNotEmpty == true
          ? _replyTarget!.parentCommentId
          : _replyTarget?.id,
      accountId: accountState.effectiveAccountId,
      authorDisplayName: authorName,
      authorTrustTier: accountState.effectiveTrustTier,
      isAnonymous: accountState.isAnonymousPublic,
      body: body,
      happenedToMeToo: _happenedToMeToo,
      attachments: _pendingAttachment != null ? [_pendingAttachment!] : const [],
    );

    setState(() => _submitting = true);
    try {
      if (ForumPreviewStore.instance.containsId(report.id)) {
        ForumPreviewStore.instance.addComment(draft);
        await ref.read(accountControllerProvider.notifier).recordCommentPosted();
        if (!mounted) return;
        _commentController.clear();
        final wasReply = _replyTarget != null;
        setState(() {
          _report = ForumPreviewStore.instance.getById(report.id) ?? report;
          _comments = ForumPreviewStore.instance.commentsFor(report.id);
          _replyTarget = null;
          _pendingAttachment = null;
          _happenedToMeToo = false;
        });
        if (!wasReply) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (_scrollController.hasClients) {
              _scrollController.jumpTo(
                _scrollController.position.maxScrollExtent,
              );
            }
          });
        }
        return;
      }
      final repo = ref.read(fraudRepositoryProvider);
      await repo.submitForumComment(draft);
      await ref.read(accountControllerProvider.notifier).recordCommentPosted();
      final refreshedReport = await repo.fetchForumReportById(report.id);
      final refreshedComments = await repo.fetchForumComments(report.id);
      if (!mounted) return;
      _commentController.clear();
      final wasReply = _replyTarget != null;
      setState(() {
        _report = refreshedReport ?? report;
        _comments = refreshedComments;
        _replyTarget = null;
        _pendingAttachment = null;
        _happenedToMeToo = false;
      });
      if (!wasReply) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (_scrollController.hasClients) {
            _scrollController.jumpTo(
              _scrollController.position.maxScrollExtent,
            );
          }
        });
      }
    } on ApiException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(error.message)),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Failed to post comment: $error')),
      );
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final activeAccountId = ref.watch(activeAccountIdProvider);
    final report = _report;

    return Scaffold(
      backgroundColor: AppColors.canvas,
      resizeToAvoidBottomInset: true,
      appBar: AppBar(
        backgroundColor: AppColors.card,
        title: Text(
          'Report Thread',
          style: AppText.sans(fontSize: 18, fontWeight: FontWeight.w700),
        ),
        actions: [
          if (report != null)
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: OutlinedButton.icon(
                key: const Key('thread_check_risk_button'),
                onPressed: _checkingRisk ? null : _handleCheckRisk,
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                ),
                icon: _checkingRisk
                    ? const SizedBox(
                        width: 13,
                        height: 13,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.shield_outlined, size: 15),
                label: const Text('Check Risk'),
              ),
            ),
        ],
      ),
      body: report == null
          ? (_loading
              ? const Center(child: CircularProgressIndicator())
              : Center(
                  child: Text(
                    _errorMessage ?? 'Report not found.',
                    style: AppText.sans(color: AppColors.inkSecondary),
                  ),
                ))
          : Column(
              children: [
                const Divider(height: 1),
                Expanded(
                  child: RefreshIndicator(
                    onRefresh: _loadThread,
                    child: ListView(
                      controller: _scrollController,
                      padding: const EdgeInsets.only(bottom: 16),
                      children: [
                        _buildHeaderAndLedger(report, activeAccountId),
                        const Divider(height: 1),
                        _buildAntiBrigadingNote(report),
                        const Divider(height: 1),
                        if (report.attachments.isNotEmpty) ...[
                          Padding(
                            padding: const EdgeInsets.all(16),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Evidence (${report.attachments.length})',
                                  style: AppText.sans(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.ink,
                                  ),
                                ),
                                const SizedBox(height: 10),
                                AttachmentStrip(
                                  attachments: report.attachments,
                                  thumbWidth: 140,
                                  thumbHeight: 96,
                                ),
                              ],
                            ),
                          ),
                          const Divider(height: 1),
                        ],
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
                          child: Row(
                            children: [
                              Text(
                                'Discussion (${_comments.length})',
                                style: AppText.sans(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.ink,
                                ),
                              ),
                              if (_loading) ...[
                                const SizedBox(width: 8),
                                const SizedBox(
                                  width: 12,
                                  height: 12,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                        if (_comments.isEmpty && !_loading)
                          Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 12,
                            ),
                            child: Text(
                              'No comments yet. Share pattern clues, number sightings, or corroborate if this targeted you.',
                              style: AppText.sans(
                                fontSize: 13.5,
                                color: AppColors.inkSecondary,
                              ),
                            ),
                          )
                        else
                          ..._buildCommentTree(),
                      ],
                    ),
                  ),
                ),
                _buildStickyComposer(context),
              ],
            ),
    );
  }

  Widget _buildHeaderAndLedger(ForumReport report, String activeAccountId) {
    final isBlocked =
        report.communityStatus == CommunityStatus.evidenceWeightedBlock;
    final statusBg = isBlocked ? AppColors.dangerBg : AppColors.cautionBg;
    final statusFg = isBlocked ? AppColors.dangerText : AppColors.cautionText;
    final amountText = report.amountInr % 1 == 0
        ? report.amountInr.toInt().toString()
        : report.amountInr.toStringAsFixed(2);
    final activeVote = report.voteForAccount(activeAccountId);

    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 6,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: statusBg,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  report.communityStatus.wireValue,
                  style: AppText.mono(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    color: statusFg,
                  ),
                ),
              ),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: AppColors.cardSubtle,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: AppColors.hairline),
                ),
                child: Text(
                  '${report.reportCount} report${report.reportCount == 1 ? '' : 's'}',
                  style: AppText.mono(
                    fontSize: 10.5,
                    color: AppColors.inkSecondary,
                  ),
                ),
              ),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: AppColors.cardSubtle,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: AppColors.hairline),
                ),
                child: Text(
                  report.category,
                  style: AppText.sans(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: AppColors.inkSecondary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            report.payeeName.isNotEmpty ? report.payeeName : report.payeeVpa,
            style: AppText.sans(
              fontSize: 19,
              fontWeight: FontWeight.w800,
              color: AppColors.ink,
            ),
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              TrustTierDot(tier: report.reporterTrustTier),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'Reported by ${report.visibleReporterName} · ${formatForumRelativeTime(report.createdAt)}',
                  style: AppText.sans(
                    fontSize: 12.5,
                    color: AppColors.inkMuted,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            report.description,
            style: AppText.sans(
              fontSize: 14,
              height: 1.45,
              color: AppColors.ink,
            ),
          ),
          const SizedBox(height: 14),
          Container(
            decoration: BoxDecoration(
              color: AppColors.cardSubtle,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AppColors.hairline),
            ),
            child: Column(
              children: [
                _LedgerRow(
                  label: 'VPA',
                  value: report.payeeVpa,
                ),
                const Divider(height: 1),
                _LedgerRow(
                  label: 'Amount',
                  value: '₹$amountText',
                  valueColor: AppColors.dangerText,
                ),
                const Divider(height: 1),
                _LedgerRow(
                  label: 'UTR',
                  value: report.utrMasked.isNotEmpty
                      ? report.utrMasked
                      : 'Not attached',
                  valueColor: report.utrVerified
                      ? AppColors.safeText
                      : AppColors.inkSecondary,
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              ForumVotePill(
                buttonKey: Key('thread_upvote_${report.id}'),
                icon: Icons.thumb_up_outlined,
                label: 'Upvote (${report.upvotes})',
                active: activeVote == VoteType.upvote,
                activeColor: AppColors.ink,
                onTap: () => _handleVote(VoteType.upvote),
              ),
              ForumVotePill(
                buttonKey: Key('thread_corroborate_${report.id}'),
                icon: Icons.verified_outlined,
                label: 'Corroborate (${report.corroborations})',
                active: activeVote == VoteType.corroborate,
                activeColor: AppColors.accent,
                onTap: () => _handleVote(VoteType.corroborate),
              ),
              ForumVotePill(
                buttonKey: Key('thread_dispute_${report.id}'),
                icon: Icons.gavel_outlined,
                label: 'Dispute (${report.disputes})',
                active: activeVote == VoteType.dispute,
                activeColor: AppColors.safeText,
                onTap: () => _handleVote(VoteType.dispute),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildAntiBrigadingNote(ForumReport report) {
    final isBlocked =
        report.communityStatus == CommunityStatus.evidenceWeightedBlock;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(
            Icons.balance_outlined,
            size: 16,
            color: AppColors.inkMuted,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              isBlocked
                  ? 'Anti-Brigading Check Passed: Backed by masked UTR/evidence and ${report.corroborations} independent corroborations (1 vote per account).'
                  : 'Anti-Brigading Guard: Single or uncorroborated text reports stay UNVERIFIED_CAUTION until 5+ independent accounts corroborate with verified masked UTR or screenshot evidence.',
              style: AppText.sans(
                fontSize: 12.5,
                color: AppColors.inkSecondary,
                height: 1.4,
              ),
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _buildCommentTree() {
    final topLevel = _comments
        .where((c) => c.parentCommentId == null || c.parentCommentId!.isEmpty)
        .toList();
    final repliesByParent = <String, List<ForumComment>>{};
    for (final comment in _comments) {
      final parentId = comment.parentCommentId;
      if (parentId != null && parentId.isNotEmpty) {
        repliesByParent.putIfAbsent(parentId, () => []).add(comment);
      }
    }

    final widgets = <Widget>[];
    for (var i = 0; i < topLevel.length; i++) {
      final parent = topLevel[i];
      widgets.add(
        _CommentTile(
          comment: parent,
          onReply: () => setState(() => _replyTarget = parent),
        ),
      );
      final replies = repliesByParent[parent.id] ?? const <ForumComment>[];
      for (final reply in replies) {
        widgets.add(
          Padding(
            padding: const EdgeInsets.only(left: 24),
            child: Container(
              key: Key('thread_margin_reply_${reply.id}'),
              decoration: const BoxDecoration(
                border: Border(
                  left: BorderSide(color: AppColors.hairlineStrong, width: 1.5),
                ),
              ),
              child: _CommentTile(
                comment: reply,
                isReply: true,
                onReply: () => setState(() => _replyTarget = parent),
              ),
            ),
          ),
        );
      }
      widgets.add(const Divider(height: 1));
    }
    return widgets;
  }

  void _applyStarterChip(String phrase) {
    final current = _commentController.text.trim();
    final updated = current.isEmpty ? phrase : '$current · $phrase';
    _commentController.text = updated;
    _commentController.selection = TextSelection.collapsed(
      offset: updated.length,
    );
  }

  Widget _buildStickyComposer(BuildContext context) {
    const starters = <({String keyId, String label, String text})>[
      (
        keyId: 'thread_starter_same_scam',
        label: 'Same scam',
        text: 'Same scam attempt targeted me.',
      ),
      (
        keyId: 'thread_starter_diff_number',
        label: 'Different number',
        text: 'They called from a different number:',
      ),
      (
        keyId: 'thread_starter_fake_receipt',
        label: 'Fake receipt',
        text: 'Shared a forged payment receipt screenshot.',
      ),
      (
        keyId: 'thread_starter_bank_reversed',
        label: 'Bank reversed',
        text: 'Reported via 1930 and bank reversed it.',
      ),
    ];

    final mq = MediaQuery.of(context);
    final availableHeight = mq.size.height - mq.viewInsets.bottom;
    final hideStarterRow = mq.viewInsets.bottom > 0 && availableHeight < 430;

    return Container(
      decoration: const BoxDecoration(
        color: AppColors.card,
        border: Border(top: BorderSide(color: AppColors.hairline, width: 1)),
      ),
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (_replyTarget != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.cardSubtle,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: AppColors.hairline),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Replying to ${_replyTarget!.visibleAuthorName}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppText.sans(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: AppColors.inkSecondary,
                          ),
                        ),
                      ),
                      InkWell(
                        onTap: () => setState(() => _replyTarget = null),
                        child: const Icon(
                          Icons.close_rounded,
                          size: 16,
                          color: AppColors.inkMuted,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            if (!hideStarterRow) ...[
              SizedBox(
                height: 32,
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.only(right: 16),
                  child: Row(
                    children: [
                      for (var index = 0; index < starters.length; index++) ...[
                        if (index > 0) const SizedBox(width: 6),
                        InkWell(
                          key: Key(starters[index].keyId),
                          borderRadius: BorderRadius.circular(999),
                          onTap: () => _applyStarterChip(starters[index].text),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 11,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.cardSubtle,
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(color: AppColors.hairline),
                            ),
                            child: Text(
                              starters[index].label,
                              style: AppText.sans(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                                color: AppColors.inkSecondary,
                              ),
                            ),
                          ),
                        ),
                      ],
                      const SizedBox(width: 6),
                      InkWell(
                        key: const Key('thread_happened_to_me_chip'),
                        borderRadius: BorderRadius.circular(999),
                        onTap: () => setState(
                          () => _happenedToMeToo = !_happenedToMeToo,
                        ),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 11,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: _happenedToMeToo
                                ? AppColors.accentSoft
                                : AppColors.cardSubtle,
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(
                              color: _happenedToMeToo
                                  ? AppColors.accent
                                  : AppColors.hairline,
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (_happenedToMeToo) ...[
                                const Icon(
                                  Icons.check_rounded,
                                  size: 13,
                                  color: AppColors.accent,
                                ),
                                const SizedBox(width: 4),
                              ],
                              Text(
                                'Happened to me too',
                                style: AppText.sans(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                  color: _happenedToMeToo
                                      ? AppColors.accent
                                      : AppColors.inkSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 6),
            ],
            if (_pendingAttachment != null) ...[
              SizedBox(
                height: 52,
                child: Row(
                  children: [
                    SizedBox(
                      width: 60,
                      height: 48,
                      child: AttachmentStrip(
                        attachments: [_pendingAttachment!],
                        thumbWidth: 52,
                        thumbHeight: 48,
                        onRemoveAt: (_) =>
                            setState(() => _pendingAttachment = null),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Evidence photo attached',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppText.sans(
                          fontSize: 12,
                          color: AppColors.inkSecondary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 6),
            ],
            Row(
              children: [
                IconButton(
                  key: const Key('thread_attach_photo_button'),
                  tooltip: 'Attach evidence photo',
                  onPressed: _submitting ? null : _attachCommentPhoto,
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(
                    Icons.add_photo_alternate_outlined,
                    color: AppColors.inkSecondary,
                  ),
                ),
                Expanded(
                  child: TextField(
                    key: const Key('thread_comment_input'),
                    controller: _commentController,
                    minLines: 1,
                    maxLines: 3,
                    style: AppText.sans(fontSize: 13.5),
                    decoration: InputDecoration(
                      hintText: _replyTarget != null
                          ? 'Write a 1-level reply…'
                          : 'Add comment or scam pattern clue…',
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 9,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Material(
                  color: AppColors.ink,
                  shape: const CircleBorder(),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    key: const Key('thread_send_comment_button'),
                    onTap: _submitting ? null : _submitComment,
                    child: SizedBox(
                      width: 40,
                      height: 40,
                      child: _submitting
                          ? const Padding(
                              padding: EdgeInsets.all(10),
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: AppColors.card,
                              ),
                            )
                          : const Icon(
                              Icons.send_rounded,
                              size: 18,
                              color: AppColors.card,
                            ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _LedgerRow extends StatelessWidget {
  const _LedgerRow({
    required this.label,
    required this.value,
    this.valueColor = AppColors.ink,
  });

  final String label;
  final String value;
  final Color valueColor;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Row(
        children: [
          SizedBox(
            width: 72,
            child: Text(
              label,
              style: AppText.sans(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: AppColors.inkSecondary,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              textAlign: TextAlign.right,
              style: AppText.mono(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: valueColor,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CommentTile extends StatelessWidget {
  const _CommentTile({
    required this.comment,
    required this.onReply,
    this.isReply = false,
  });

  final ForumComment comment;
  final VoidCallback onReply;
  final bool isReply;

  @override
  Widget build(BuildContext context) {
    return Padding(
      key: Key('thread_comment_${comment.id}'),
      padding: EdgeInsets.fromLTRB(isReply ? 12 : 16, 12, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 13,
                backgroundColor: AppColors.cardSubtle,
                child: Text(
                  comment.authorInitials,
                  style: AppText.mono(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    color: AppColors.ink,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      comment.visibleAuthorName,
                      style: AppText.sans(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: AppColors.ink,
                      ),
                    ),
                    TrustTierBadge(tier: comment.authorTrustTier),
                    Text(
                      formatForumRelativeTime(comment.createdAt),
                      style: AppText.mono(
                        fontSize: 10.5,
                        color: AppColors.inkMuted,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (comment.happenedToMeToo) ...[
            const SizedBox(height: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: AppColors.dangerBg,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                'Same scam happened to me',
                style: AppText.sans(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: AppColors.dangerText,
                ),
              ),
            ),
          ],
          const SizedBox(height: 6),
          Text(
            comment.body,
            style: AppText.sans(
              fontSize: 13.5,
              color: AppColors.ink,
              height: 1.4,
            ),
          ),
          if (comment.attachments.isNotEmpty) ...[
            const SizedBox(height: 8),
            AttachmentStrip(
              attachments: comment.attachments,
              thumbWidth: 96,
              thumbHeight: 72,
            ),
          ],
          const SizedBox(height: 6),
          InkWell(
            key: Key('thread_reply_button_${comment.id}'),
            borderRadius: BorderRadius.circular(8),
            onTap: onReply,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.reply_rounded,
                    size: 14,
                    color: AppColors.inkMuted,
                  ),
                  const SizedBox(width: 4),
                  Text(
                    'Reply',
                    style: AppText.sans(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: AppColors.inkSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Compact dot indicating reporter/author reputation tier.
class TrustTierDot extends StatelessWidget {
  const TrustTierDot({super.key, required this.tier});

  final AccountTrustTier tier;

  @override
  Widget build(BuildContext context) {
    final color = switch (tier) {
      AccountTrustTier.trustedReporter => AppColors.safeText,
      AccountTrustTier.contributor => AppColors.accent,
      AccountTrustTier.newMember => AppColors.inkMuted,
    };
    return Container(
      width: 6,
      height: 6,
      decoration: BoxDecoration(color: color, shape: BoxShape.circle),
    );
  }
}

/// Clean rounded vote pill used inside Thread Detail.
class ForumVotePill extends StatelessWidget {
  const ForumVotePill({
    super.key,
    required this.buttonKey,
    required this.icon,
    required this.label,
    required this.active,
    required this.activeColor,
    required this.onTap,
  });

  final Key buttonKey;
  final IconData icon;
  final String label;
  final bool active;
  final Color activeColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      key: buttonKey,
      borderRadius: BorderRadius.circular(999),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
        decoration: BoxDecoration(
          color: active
              ? activeColor.withValues(alpha: 0.12)
              : AppColors.cardSubtle,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: active ? activeColor : AppColors.hairline,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 14,
              color: active ? activeColor : AppColors.inkSecondary,
            ),
            const SizedBox(width: 5),
            Text(
              label,
              style: AppText.sans(
                fontSize: 12,
                fontWeight: active ? FontWeight.w700 : FontWeight.w600,
                color: active ? activeColor : AppColors.inkSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

String formatForumRelativeTime(DateTime createdAt) {
  final diff = DateTime.now().difference(createdAt);
  if (diff.inMinutes < 1) return 'just now';
  if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
  if (diff.inHours < 24) return '${diff.inHours}h ago';
  if (diff.inDays < 7) return '${diff.inDays}d ago';
  final dd = createdAt.day.toString().padLeft(2, '0');
  final mm = createdAt.month.toString().padLeft(2, '0');
  return '$dd/$mm/${createdAt.year}';
}

String formatCompactCount(int value) {
  if (value >= 1000000) {
    final m = value / 1000000;
    return m % 1 == 0 ? '${m.toInt()}M' : '${m.toStringAsFixed(1)}M';
  }
  if (value >= 1000) {
    final k = value / 1000;
    return k % 1 == 0 ? '${k.toInt()}K' : '${k.toStringAsFixed(1)}K';
  }
  return '$value';
}
