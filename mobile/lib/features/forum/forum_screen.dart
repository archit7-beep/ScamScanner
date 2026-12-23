import 'dart:async';
import 'dart:ui';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/auth/account_provider.dart';
import '../../core/network/dio_client.dart';
import '../../core/parsers/receipt_ocr_parser.dart';
import '../../core/parsers/text_intelligence_extractor.dart';
import '../../core/theme/daylight_stone_theme.dart';
import '../../data/models/models.dart';
import '../../data/repositories/repository_providers.dart';
import '../../router/app_router.dart';
import '../verdict/verdict_screen.dart';
import 'attachment_strip.dart';
import 'evidence_lightbox.dart';
import 'forum_prefill_provider.dart';
import 'forum_preview_fixtures.dart';
import 'thread_detail_screen.dart';

export 'thread_detail_screen.dart'
    show ForumMediaGateway, ImagePickerForumMediaGateway, forumMediaGatewayProvider, formatCompactCount, formatForumRelativeTime;

/// Testable share helper for sharing PII-masked Forum alert summaries.
abstract class ForumShareGateway {
  Future<bool> shareText(String text, {String? subject});
}

class ClipboardForumShareGateway implements ForumShareGateway {
  const ClipboardForumShareGateway();

  @override
  Future<bool> shareText(String text, {String? subject}) async {
    try {
      await Clipboard.setData(ClipboardData(text: text));
      return true;
    } catch (_) {
      return false;
    }
  }
}

final forumShareGatewayProvider = Provider<ForumShareGateway>((ref) {
  return const ClipboardForumShareGateway();
});

/// Testable abstraction for picking a receipt screenshot and running ML Kit OCR.
abstract class ReceiptOcrGateway {
  Future<ReceiptOcrResult?> pickAndRecognizeReceipt();
}

class DeviceReceiptOcrGateway implements ReceiptOcrGateway {
  DeviceReceiptOcrGateway({
    ImagePicker? imagePicker,
    ReceiptOcrParser? parser,
  })  : _imagePicker = imagePicker ?? ImagePicker(),
        _parser = parser ?? ReceiptOcrParser();

  final ImagePicker _imagePicker;
  final ReceiptOcrParser _parser;
  String? lastPickedImagePath;

  @override
  Future<ReceiptOcrResult?> pickAndRecognizeReceipt() async {
    final picked = await _imagePicker.pickImage(source: ImageSource.gallery);
    if (picked == null) {
      lastPickedImagePath = null;
      return null;
    }
    lastPickedImagePath = picked.path;
    return _parser.parseImageFile(picked.path);
  }
}

final receiptOcrGatewayProvider = Provider<ReceiptOcrGateway>((ref) {
  return DeviceReceiptOcrGateway();
});

class ForumScreen extends ConsumerStatefulWidget {
  const ForumScreen({super.key});

  @override
  ConsumerState<ForumScreen> createState() => _ForumScreenState();
}

class _ForumScreenState extends ConsumerState<ForumScreen> {
  static const List<({String id, String label})> _filterChips = [
    (id: 'ALL', label: 'All'),
    (id: 'I GOT SCAMMED', label: 'I Got Scammed'),
    (id: 'ATTEMPTED', label: 'Attempted'),
    (id: 'AUTOPAY', label: 'AutoPay'),
    (id: 'QR PHISH', label: 'QR Phish'),
    (id: 'VERIFIED', label: 'Verified'),
  ];

  final _searchController = TextEditingController();
  final Set<String> _revealedPostMediaIds = <String>{};
  String _selectedFilter = 'ALL';
  List<ForumReport> _reports = const [];
  bool _isLoading = true;
  bool _isPreviewMode = false;
  String? _previewReason;
  bool _composerOpen = false;
  ApiException? _apiError;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadReports();
      _consumePendingPrefill();
    });
  }

  void _consumePendingPrefill() {
    if (!mounted || _composerOpen) return;
    final pending = ref.read(forumReportPrefillProvider.notifier).consume();
    if (pending != null && pending.openComposerOnOpen) {
      unawaited(_openComposerModal(initialPrefill: pending));
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadReports() async {
    if (!mounted) return;
    setState(() {
      _isLoading = true;
      _apiError = null;
    });
    final repoCategory = switch (_selectedFilter) {
      'AUTOPAY' => 'AutoPay Trap',
      'QR PHISH' => 'QR Phish',
      _ => 'All',
    };
    try {
      final fetched = await ref.read(fraudRepositoryProvider).fetchForumReports(
            query: _searchController.text,
            category: repoCategory,
          );
      if (!mounted) return;
      if (fetched.isNotEmpty) {
        final filtered = _applyClientFilter(fetched);
        setState(() {
          _isPreviewMode = false;
          _previewReason = null;
          _reports = filtered;
          _isLoading = false;
        });
        return;
      }
      if (kEnableForumPreviewFallback) {
        final previewItems = _applyClientFilter(
          ForumPreviewStore.instance.listReports(query: _searchController.text),
        );
        setState(() {
          _isPreviewMode = true;
          _previewReason = 'Sample preview · No live posts yet';
          _reports = previewItems;
          _isLoading = false;
        });
        return;
      }
      setState(() {
        _isPreviewMode = false;
        _previewReason = null;
        _reports = const [];
        _isLoading = false;
      });
    } on ApiException catch (error) {
      if (!mounted) return;
      if (kEnableForumPreviewFallback) {
        final previewItems = _applyClientFilter(
          ForumPreviewStore.instance.listReports(query: _searchController.text),
        );
        setState(() {
          _isPreviewMode = true;
          _previewReason = 'Sample preview · DB unavailable';
          _apiError = null;
          _reports = previewItems;
          _isLoading = false;
        });
        return;
      }
      setState(() {
        _isPreviewMode = false;
        _previewReason = null;
        _apiError = error;
        _isLoading = false;
      });
    } catch (error) {
      if (!mounted) return;
      if (kEnableForumPreviewFallback) {
        final previewItems = _applyClientFilter(
          ForumPreviewStore.instance.listReports(query: _searchController.text),
        );
        setState(() {
          _isPreviewMode = true;
          _previewReason = 'Sample preview · DB unavailable';
          _apiError = null;
          _reports = previewItems;
          _isLoading = false;
        });
        return;
      }
      setState(() {
        _isPreviewMode = false;
        _previewReason = null;
        _apiError = ApiException(
          type: ApiErrorType.unknown,
          message: 'Failed to load scam reports: $error',
          isRetryable: true,
        );
        _isLoading = false;
      });
    }
  }

  List<ForumReport> _applyClientFilter(List<ForumReport> items) {
    return switch (_selectedFilter) {
      'I GOT SCAMMED' => items
          .where(
            (r) =>
                r.communityStatus == CommunityStatus.evidenceWeightedBlock ||
                r.corroborations > 0 ||
                r.category == 'Digital Arrest' ||
                r.category == 'DIGITAL_ARREST',
          )
          .toList(),
      'ATTEMPTED' => items
          .where(
            (r) =>
                r.communityStatus == CommunityStatus.unverifiedCaution ||
                r.category == 'Fake Bill / KYC' ||
                r.category == 'Task Scam' ||
                r.category == 'FAKE_BILL_KYC',
          )
          .toList(),
      'AUTOPAY' => items
          .where(
            (r) =>
                r.category.toLowerCase().contains('autopay') ||
                r.category == 'AUTOPAY_TRAP',
          )
          .toList(),
      'QR PHISH' => items
          .where(
            (r) =>
                r.category.toLowerCase().contains('qr') ||
                r.category == 'QR_PHISH',
          )
          .toList(),
      'VERIFIED' => items
          .where(
            (r) =>
                r.utrVerified ||
                r.communityStatus == CommunityStatus.evidenceWeightedBlock,
          )
          .toList(),
      _ => items,
    };
  }

  Future<void> _handleUpvote(ForumReport report) async {
    final index = _reports.indexWhere((r) => r.id == report.id);
    if (index == -1) return;

    final accountId = ref.read(activeAccountIdProvider);
    if (_isPreviewMode && ForumPreviewStore.instance.containsId(report.id)) {
      final updatedPreview =
          ForumPreviewStore.instance.vote(report.id, VoteType.upvote, accountId);
      setState(() {
        final updated = List<ForumReport>.from(_reports);
        updated[index] = updatedPreview;
        _reports = updated;
      });
      return;
    }
    final previousList = List<ForumReport>.from(_reports);
    final optimistic = _applyOptimisticUpvote(report, accountId);

    setState(() {
      final updated = List<ForumReport>.from(_reports);
      updated[index] = optimistic;
      _reports = updated;
      _apiError = null;
    });

    try {
      final serverUpdated =
          await ref.read(fraudRepositoryProvider).voteForumReport(
                reportId: report.id,
                vote: VoteType.upvote,
                accountId: accountId,
              );
      if (!mounted) return;
      setState(() {
        final updated = List<ForumReport>.from(_reports);
        final refreshIdx = updated.indexWhere((r) => r.id == report.id);
        if (refreshIdx != -1) {
          updated[refreshIdx] = serverUpdated;
          _reports = updated;
        }
      });
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() {
        _reports = previousList;
        _apiError = error;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _reports = previousList);
    }
  }

  ForumReport _applyOptimisticUpvote(ForumReport report, String accountId) {
    final prev = report.voteForAccount(accountId);
    final togglingOff = prev == VoteType.upvote;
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
      upvotes += 1;
      updatedVotes[accountId] = VoteType.upvote;
    }

    return report.copyWith(
      upvotes: upvotes,
      corroborations: corroborations,
      disputes: disputes,
      userVote: togglingOff ? null : VoteType.upvote,
      clearUserVote: togglingOff,
      votesByAccount: Map<String, VoteType>.unmodifiable(updatedVotes),
    );
  }

  Future<void> _openThread(ForumReport report) async {
    await context.push(
      AppRoutes.forumThread(report.id),
      extra: report,
    );
    if (mounted) {
      await _loadReports();
    }
  }

  Future<void> _shareReportSummary(ForumReport report) async {
    final summary =
        'ScamScanner warning — ${report.payeeVpa} (${report.payeeName}) · '
        '${report.category} · ${report.reportCount} report(s). '
        '${report.description}';
    final shared = await ref.read(forumShareGatewayProvider).shareText(
          summary,
          subject: 'UPI Scam Alert: ${report.payeeVpa}',
        );
    if (!shared) {
      await Clipboard.setData(ClipboardData(text: summary));
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Copied PII-masked scam summary to clipboard.'),
        ),
      );
    }
  }

  Future<void> _quickCheckLookupQuery(String rawQuery) async {
    final trimmed = rawQuery.trim();
    if (trimmed.isEmpty) return;
    final intel = TextIntelligenceExtractor.extract(trimmed);
    final candidate = intel.primaryCandidate;
    final String payeeVpa = candidate?.payeeVpa.isNotEmpty == true
        ? candidate!.payeeVpa
        : trimmed;
    final String rawUri = candidate?.normalizedUri ??
        (payeeVpa.contains('@') ? 'upi://pay?pa=$payeeVpa' : trimmed);
    final request = AnalyzeRequest(
      txId: 'FORUM_CID_${DateTime.now().millisecondsSinceEpoch}',
      rawUri: rawUri,
      payeeVpa: payeeVpa,
      untrustedPn: candidate?.payeeName ?? '',
      amountInr: candidate?.amountInr ?? 0,
      txnType: candidate?.txnType ?? 'PAY',
      callerSource: 'FORUM_CALLER_ID',
      timestamp: DateTime.now(),
    );
    try {
      final verdict =
          await ref.read(fraudRepositoryProvider).analyzeTransaction(request);
      if (!mounted) return;
      await context.push(
        AppRoutes.verdict,
        extra: VerdictRouteArgs(request: request, verdict: verdict),
      );
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() => _apiError = error);
    }
  }

  bool _looksLikeVpaOrPhone(String query) {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return false;
    if (trimmed.contains('@')) return true;
    final digitsOnly = trimmed.replaceAll(RegExp(r'[^0-9]'), '');
    return digitsOnly.length >= 10;
  }

  Future<void> _openComposerModal({ForumReportPrefill? initialPrefill}) async {
    if (_composerOpen) return;
    _composerOpen = true;
    try {
      final created = await showModalBottomSheet<ForumReport>(
        context: context,
        useRootNavigator: true,
        isScrollControlled: true,
        backgroundColor: AppColors.card,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        builder: (context) => _ForumReportComposerSheet(
          initialPrefill: initialPrefill,
        ),
      );

      if (created != null && mounted) {
        final isLocalPreviewPost = created.id.startsWith('seed-local-');
        setState(() {
          _reports = [created, ..._reports];
          if (isLocalPreviewPost) {
            _isPreviewMode = true;
            _previewReason ??= 'Sample preview · DB unavailable';
          }
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              isLocalPreviewPost
                  ? 'Added to local preview (DB not connected)'
                  : 'Scam report posted (PII-masked).',
            ),
          ),
        );
      }
    } finally {
      _composerOpen = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<ForumReportPrefill?>(forumReportPrefillProvider, (prev, next) {
      if (next != null && next.openComposerOnOpen) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          _consumePendingPrefill();
        });
      }
    });
    ref.listen<int>(forumComposerTriggerProvider, (prev, next) {
      if (next != prev && !_composerOpen) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && !_composerOpen) {
            _openComposerModal();
          }
        });
      }
    });

    final query = _searchController.text.trim();
    final showCallerIdStrip = _looksLikeVpaOrPhone(query);
    final totalMatchedReports =
        _reports.fold<int>(0, (sum, r) => sum + r.reportCount);
    final safeBottom = MediaQuery.paddingOf(context).bottom;

    return Scaffold(
      backgroundColor: AppColors.canvas,
      body: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Clean bold "Forum" heading ONLY (compose sits on floating dock)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 12),
              child: Text(
                'Forum',
                style: AppText.sans(
                  fontSize: 28,
                  fontWeight: FontWeight.w800,
                  color: AppColors.ink,
                  letterSpacing: -0.7,
                ),
              ),
            ),
            // #FFFFFF rounded search pill + slim single-line filter pills
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                    key: const Key('forum_search_input'),
                    controller: _searchController,
                    style: AppText.sans(fontSize: 14),
                    decoration: InputDecoration(
                      hintText: 'Search UPI ID, number, or scam',
                      filled: true,
                      fillColor: AppColors.card,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 12,
                      ),
                      prefixIcon: const Icon(
                        Icons.search_rounded,
                        size: 20,
                        color: AppColors.inkMuted,
                      ),
                      suffixIcon: query.isNotEmpty
                          ? IconButton(
                              key: const Key('forum_search_clear_button'),
                              onPressed: () {
                                _searchController.clear();
                                _loadReports();
                              },
                              icon: const Icon(
                                Icons.close_rounded,
                                size: 18,
                                color: AppColors.inkMuted,
                              ),
                            )
                          : null,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(999),
                        borderSide: const BorderSide(color: AppColors.hairline),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(999),
                        borderSide: const BorderSide(color: AppColors.hairline),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(999),
                        borderSide: const BorderSide(
                          color: AppColors.ink,
                          width: 1.4,
                        ),
                      ),
                    ),
                    onChanged: (_) => _loadReports(),
                  ),
                  const SizedBox(height: 10),
                  SizedBox(
                    height: 34,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: _filterChips.length,
                      separatorBuilder: (_, _) => const SizedBox(width: 8),
                      itemBuilder: (context, index) {
                        final chip = _filterChips[index];
                        final selected = _selectedFilter == chip.id;
                        return InkWell(
                          key: Key('forum_category_${chip.id}'),
                          borderRadius: BorderRadius.circular(999),
                          onTap: () {
                            setState(() => _selectedFilter = chip.id);
                            _loadReports();
                          },
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 13,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              color: selected
                                  ? AppColors.ink
                                  : AppColors.cardSubtle,
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(
                                color: selected
                                    ? AppColors.ink
                                    : AppColors.hairline,
                              ),
                            ),
                            alignment: Alignment.center,
                            child: Text(
                              chip.label,
                              style: AppText.sans(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: selected
                                    ? AppColors.card
                                    : AppColors.inkSecondary,
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
            if (_isPreviewMode && _previewReason != null)
              Container(
                key: const Key('forum_preview_strip'),
                padding: const EdgeInsets.fromLTRB(16, 7, 12, 7),
                decoration: const BoxDecoration(
                  color: AppColors.cautionBg,
                  border: Border(
                    bottom: BorderSide(color: AppColors.hairline, width: 1),
                  ),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 6,
                      height: 6,
                      decoration: const BoxDecoration(
                        color: AppColors.cautionText,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _previewReason!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppText.sans(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: AppColors.cautionText,
                        ),
                      ),
                    ),
                    InkWell(
                      key: const Key('forum_preview_retry_button'),
                      borderRadius: BorderRadius.circular(8),
                      onTap: _loadReports,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        child: Text(
                          'Retry',
                          style: AppText.sans(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: AppColors.ink,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            if (showCallerIdStrip)
              InkWell(
                key: const Key('forum_caller_id_banner'),
                onTap: () => _quickCheckLookupQuery(query),
                child: Container(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
                  decoration: const BoxDecoration(
                    color: AppColors.cardSubtle,
                    border: Border(
                      top: BorderSide(color: AppColors.hairline),
                      bottom: BorderSide(color: AppColors.hairline),
                    ),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          '$query · $totalMatchedReports report${totalMatchedReports == 1 ? '' : 's'} found',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppText.sans(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: AppColors.ink,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        key: const Key('forum_caller_id_risk_button'),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 11,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.ink,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          'Check Risk',
                          style: AppText.sans(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: AppColors.card,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              )
            else
              const Divider(height: 1),
            if (_apiError != null)
              Container(
                width: double.infinity,
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                decoration: const BoxDecoration(
                  color: AppColors.dangerBg,
                  border: Border(
                    bottom: BorderSide(color: AppColors.hairline),
                  ),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        _apiError!.message,
                        style: AppText.sans(
                          fontSize: 12.5,
                          color: AppColors.dangerText,
                        ),
                      ),
                    ),
                    if (_apiError!.isRetryable)
                      TextButton(
                        onPressed: _loadReports,
                        child: const Text('Retry'),
                      ),
                  ],
                ),
              ),
            Expanded(
              child: _isLoading
                  ? const Center(child: CircularProgressIndicator())
                  : _reports.isEmpty
                      ? Center(
                          child: Padding(
                            padding: const EdgeInsets.all(24),
                            child: Text(
                              'No matching reports yet.',
                              style: AppText.sans(
                                fontSize: 13.5,
                                color: AppColors.inkSecondary,
                              ),
                            ),
                          ),
                        )
                      : RefreshIndicator(
                          onRefresh: _loadReports,
                          child: ListView.separated(
                            padding: EdgeInsets.only(bottom: safeBottom + 100),
                            itemCount: _reports.length,
                            separatorBuilder: (_, _) => const Divider(
                              height: 1,
                              thickness: 1,
                              color: AppColors.hairline,
                            ),
                            itemBuilder: (context, index) {
                              final report = _reports[index];
                              final activeAccountId =
                                  ref.watch(activeAccountIdProvider);
                              return Material(
                                color: AppColors.card,
                                child: _TruecallerForumPost(
                                  report: report,
                                  activeAccountId: activeAccountId,
                                  mediaRevealed: _revealedPostMediaIds
                                      .contains(report.id),
                                  onRevealMedia: () {
                                    setState(() {
                                      _revealedPostMediaIds.add(report.id);
                                    });
                                  },
                                  onUpvote: () => _handleUpvote(report),
                                  onOpenThread: () => _openThread(report),
                                  onShare: () => _shareReportSummary(report),
                                ),
                              );
                            },
                          ),
                        ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Un-boxed full-width #FFFFFF Truecaller-style feed row adhering to the exact
/// 5-row vertical anatomy separated solely by 1px #EBEBE8 hairline dividers.
class _TruecallerForumPost extends StatelessWidget {
  const _TruecallerForumPost({
    required this.report,
    required this.activeAccountId,
    required this.mediaRevealed,
    required this.onRevealMedia,
    required this.onUpvote,
    required this.onOpenThread,
    required this.onShare,
  });

  final ForumReport report;
  final String activeAccountId;
  final bool mediaRevealed;
  final VoidCallback onRevealMedia;
  final VoidCallback onUpvote;
  final VoidCallback onOpenThread;
  final VoidCallback onShare;

  static const List<Color> _neutralAvatarPalette = [
    Color(0xFFEFECE6),
    Color(0xFFEAF0EC),
    Color(0xFFF2ECE1),
    Color(0xFFE9ECEF),
  ];

  @override
  Widget build(BuildContext context) {
    final activeVote = report.voteForAccount(activeAccountId);
    final upvoted = activeVote == VoteType.upvote;

    final String reporterName = report.visibleReporterName;
    final String initial = reporterName.isNotEmpty
        ? reporterName.characters.first.toUpperCase()
        : '?';
    final avatarBg = _neutralAvatarPalette[
        report.id.hashCode.abs() % _neutralAvatarPalette.length];

    // ONE soft rounded-8px pill on the top-right
    final ({String label, Color bg, Color fg}) tagSpec =
        report.communityStatus == CommunityStatus.evidenceWeightedBlock
            ? (report.utrVerified && report.corroborations >= 3
                ? (
                    label: 'Evidence Backed',
                    bg: AppColors.safeBg,
                    fg: AppColors.safeText,
                  )
                : (
                    label: 'I Got Scammed',
                    bg: AppColors.dangerBg,
                    fg: AppColors.dangerText,
                  ))
            : (
                label: 'Caution',
                bg: AppColors.cautionBg,
                fg: AppColors.cautionText,
              );

    final primaryAttachment =
        report.attachments.isNotEmpty ? report.attachments.first : null;
    final needsReveal =
        primaryAttachment != null &&
        primaryAttachment.isSensitive &&
        !mediaRevealed;

    return InkWell(
      key: Key('forum_report_card_${report.id}'),
      onTap: onOpenThread,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Row 1: 28dp circular avatar + username/handle left, ONE 8px pill right
            Row(
              children: [
                CircleAvatar(
                  radius: 14,
                  backgroundColor: avatarBg,
                  child: Text(
                    initial,
                    style: AppText.mono(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: AppColors.ink,
                    ),
                  ),
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: Text(
                    reporterName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.sans(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: AppColors.inkSecondary,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  key: Key('forum_tag_pill_${report.id}'),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: tagSpec.bg,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    tagSpec.label,
                    style: AppText.sans(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: tagSpec.fg,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),

            // Row 2: Title (16-17sp bold #121212)
            Text(
              report.payeeName.isNotEmpty
                  ? '${report.payeeVpa} · ${report.payeeName}'
                  : report.payeeVpa,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppText.sans(
                fontSize: 16.5,
                fontWeight: FontWeight.w700,
                color: AppColors.ink,
                letterSpacing: -0.2,
              ),
            ),
            const SizedBox(height: 5),

            // Row 3: Body preview (2 lines max, #6C6C69)
            Text(
              report.description,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: AppText.sans(
                fontSize: 13.5,
                color: AppColors.inkSecondary,
                height: 1.4,
              ),
            ),

            // Row 4: Full-width 12px-rounded evidence preview (when present)
            if (primaryAttachment != null) ...[
              const SizedBox(height: 12),
              InkWell(
                key: Key('forum_attachment_thumb_${primaryAttachment.id}'),
                borderRadius: BorderRadius.circular(12),
                onTap: () {
                  if (needsReveal) {
                    onRevealMedia();
                    return;
                  }
                  showEvidenceLightbox(
                    context,
                    attachments: report.attachments,
                    initialIndex: 0,
                  );
                },
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: Container(
                    decoration: BoxDecoration(
                      color: AppColors.cardSubtle,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: AppColors.hairline),
                    ),
                    child: AspectRatio(
                      aspectRatio: 16 / 10,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          if (needsReveal)
                            ImageFiltered(
                              imageFilter: ImageFilter.blur(
                                sigmaX: 12,
                                sigmaY: 12,
                              ),
                              child: ForumAttachmentImage(
                                attachment: primaryAttachment,
                                fit: BoxFit.cover,
                              ),
                            )
                          else
                            ForumAttachmentImage(
                              attachment: primaryAttachment,
                              fit: BoxFit.cover,
                            ),
                          if (needsReveal)
                            ColoredBox(
                              color: AppColors.card.withValues(alpha: 0.72),
                              child: Center(
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 6,
                                  ),
                                  decoration: BoxDecoration(
                                    color: AppColors.card,
                                    borderRadius: BorderRadius.circular(999),
                                    border:
                                        Border.all(color: AppColors.hairline),
                                  ),
                                  child: Text(
                                    'Sensitive · Tap to view',
                                    style: AppText.sans(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                      color: AppColors.ink,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          if (report.attachments.length > 1)
                            Positioned(
                              top: 8,
                              right: 8,
                              child: Container(
                                key: Key('forum_media_count_${report.id}'),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: AppColors.ink.withValues(alpha: 0.78),
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: Text(
                                  '1/${report.attachments.length}',
                                  style: AppText.mono(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.card,
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],

            const SizedBox(height: 12),

            // Row 5: Footer — STRICTLY 3 CONTROLS ONLY (Upvote, Comments, Share)
            Row(
              key: Key('forum_footer_${report.id}'),
              children: [
                InkWell(
                  key: Key('forum_upvote_${report.id}'),
                  borderRadius: BorderRadius.circular(8),
                  onTap: onUpvote,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 4,
                      vertical: 4,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          upvoted
                              ? Icons.thumb_up_rounded
                              : Icons.thumb_up_outlined,
                          size: 16,
                          color: upvoted
                              ? AppColors.accent
                              : AppColors.inkSecondary,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          formatCompactCount(report.upvotes),
                          style: AppText.mono(
                            fontSize: 12.5,
                            fontWeight:
                                upvoted ? FontWeight.w700 : FontWeight.w500,
                            color: upvoted
                                ? AppColors.accent
                                : AppColors.inkSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 18),
                InkWell(
                  key: Key('forum_comments_${report.id}'),
                  borderRadius: BorderRadius.circular(8),
                  onTap: onOpenThread,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 4,
                      vertical: 4,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.chat_bubble_outline_rounded,
                          size: 16,
                          color: AppColors.inkSecondary,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          '${report.commentCount} comments',
                          style: AppText.sans(
                            fontSize: 12.5,
                            color: AppColors.inkSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const Spacer(),
                InkWell(
                  key: Key('forum_share_${report.id}'),
                  borderRadius: BorderRadius.circular(8),
                  onTap: onShare,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 4,
                      vertical: 4,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.share_outlined,
                          size: 16,
                          color: AppColors.inkSecondary,
                        ),
                        const SizedBox(width: 5),
                        Text(
                          'Share',
                          style: AppText.sans(
                            fontSize: 12.5,
                            color: AppColors.inkSecondary,
                          ),
                        ),
                      ],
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

class _ForumReportComposerSheet extends ConsumerStatefulWidget {
  const _ForumReportComposerSheet({this.initialPrefill});

  final ForumReportPrefill? initialPrefill;

  @override
  ConsumerState<_ForumReportComposerSheet> createState() =>
      _ForumReportComposerSheetState();
}

class _ForumReportComposerSheetState
    extends ConsumerState<_ForumReportComposerSheet> {
  static const List<String> _reportCategories = [
    'Digital Arrest',
    'Fake Bill / KYC',
    'QR Phish',
    'AutoPay Trap',
    'Task Scam',
  ];

  final _formKey = GlobalKey<FormState>();
  final _vpaController = TextEditingController();
  final _payeeNameController = TextEditingController();
  final _amountController = TextEditingController();
  final _utrController = TextEditingController();
  final _descriptionController = TextEditingController();

  String _category = 'QR Phish';
  bool _runningOcr = false;
  bool _ocrPopulated = false;
  bool _submitting = false;
  bool _markAttachmentsSensitive = false;
  final List<ForumAttachment> _attachments = <ForumAttachment>[];
  String? _ocrMessage;
  String? _submitError;

  @override
  void initState() {
    super.initState();
    final prefill = widget.initialPrefill;
    if (prefill != null) {
      _vpaController.text = prefill.vpaOrPayee;
      _payeeNameController.text = prefill.payeeName;
      if (prefill.amountInr > 0) {
        _amountController.text = prefill.amountInr % 1 == 0
            ? prefill.amountInr.toInt().toString()
            : prefill.amountInr.toStringAsFixed(2);
      }
      if (prefill.utr12.trim().isNotEmpty) {
        _utrController.text = _maskUtr12(prefill.utr12);
      }
      if (_reportCategories.contains(prefill.scamCategory)) {
        _category = prefill.scamCategory;
      }
      _descriptionController.text = prefill.description;
      for (var i = 0; i < prefill.evidenceImagePaths.length && i < 3; i++) {
        final rawPath = prefill.evidenceImagePaths[i].trim();
        if (rawPath.isNotEmpty) {
          _attachments.add(
            ForumAttachment.fromPathOrUrl(
              id: 'att_prefill_${i}_${rawPath.hashCode.abs()}',
              pathOrUrl: rawPath,
              caption: 'Evidence carried from check',
            ),
          );
        }
      }
    }
  }

  @override
  void dispose() {
    _vpaController.dispose();
    _payeeNameController.dispose();
    _amountController.dispose();
    _utrController.dispose();
    _descriptionController.dispose();
    super.dispose();
  }

  Future<void> _onPickReceiptScreenshot() async {
    setState(() {
      _runningOcr = true;
      _ocrMessage = null;
      _submitError = null;
    });
    try {
      final gateway = ref.read(receiptOcrGatewayProvider);
      final result = await gateway.pickAndRecognizeReceipt();
      if (!mounted || result == null) return;

      setState(() {
        _ocrPopulated = true;
        if (result.vpa != null && result.vpa!.isNotEmpty) {
          _vpaController.text = result.vpa!;
        }
        if (result.payeeName != null && result.payeeName!.isNotEmpty) {
          _payeeNameController.text = result.payeeName!;
        }
        if (result.amount != null) {
          _amountController.text = result.amount! % 1 == 0
              ? result.amount!.toInt().toString()
              : result.amount!.toStringAsFixed(2);
        }
        if (result.utr12 != null && result.utr12!.isNotEmpty) {
          _utrController.text = _maskUtr12(result.utr12!);
        }
        if (_reportCategories.contains(result.suggestedCategory)) {
          _category = result.suggestedCategory;
        }
        if (gateway is DeviceReceiptOcrGateway &&
            gateway.lastPickedImagePath != null &&
            gateway.lastPickedImagePath!.isNotEmpty &&
            _attachments.length < 3) {
          final pickedPath = gateway.lastPickedImagePath!;
          final duplicate = _attachments.any((a) => a.pathOrUrl == pickedPath);
          if (!duplicate) {
            _attachments.add(
              ForumAttachment.fromPathOrUrl(
                id: 'att_cmp_${DateTime.now().millisecondsSinceEpoch}_${_attachments.length}',
                pathOrUrl: pickedPath,
                caption: 'Receipt OCR screenshot',
                isSensitive: _markAttachmentsSensitive,
              ),
            );
          }
        }
        _ocrMessage = result.needsUserConfirm
            ? 'OCR auto-repaired PSP handle spelling — review before posting.'
            : 'On-device OCR extracted editable fields below. Review before posting.';
      });
    } on PlatformException catch (error) {
      if (!mounted) return;
      setState(() {
        _ocrMessage = error.message ?? 'Could not run OCR on selected image.';
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _ocrMessage = 'OCR failed: $error';
      });
    } finally {
      if (mounted) {
        setState(() => _runningOcr = false);
      }
    }
  }

  Future<void> _onAttachAdditionalScreenshot() async {
    if (_attachments.length >= 3) return;
    final path = await ref.read(forumMediaGatewayProvider).pickImagePath();
    if (!mounted || path == null || path.trim().isEmpty) return;
    setState(() {
      _attachments.add(
        ForumAttachment.fromPathOrUrl(
          id: 'att_cmp_${DateTime.now().millisecondsSinceEpoch}_${_attachments.length}',
          pathOrUrl: path.trim(),
          caption: 'Evidence screenshot ${_attachments.length + 1}',
          isSensitive: _markAttachmentsSensitive,
        ),
      );
    });
  }

  static String _maskUtr12(String utr) {
    final trimmed = utr.trim();
    if (trimmed.length == 12) {
      return '${trimmed.substring(0, 4)}****${trimmed.substring(8)}';
    }
    return trimmed;
  }

  Future<void> _onSubmitReport() async {
    if (!(_formKey.currentState?.validate() ?? false)) {
      return;
    }

    setState(() {
      _submitting = true;
      _submitError = null;
    });

    final amount =
        double.tryParse(_amountController.text.trim().replaceAll(',', '')) ?? 0;
    final accountState = ref.read(currentAccountStateProvider);
    final draft = ForumReportDraft(
      payeeVpa: _vpaController.text.trim(),
      payeeName: _payeeNameController.text.trim(),
      amountInr: amount,
      category: _category,
      description: _descriptionController.text.trim(),
      utrMasked: _maskUtr12(_utrController.text.trim()),
      attachments: _attachments
          .map((a) => a.copyWith(isSensitive: _markAttachmentsSensitive))
          .toList(growable: false),
      reporterAccountId: accountState.effectiveAccountId,
      reporterDisplayName: accountState.isSignedIn
          ? accountState.activeAccount!.displayName
          : 'Local Member',
      reporterTrustTier: accountState.effectiveTrustTier,
      isAnonymous: accountState.isAnonymousPublic,
    );

    try {
      final created =
          await ref.read(fraudRepositoryProvider).submitForumReport(draft);
      await ref.read(accountControllerProvider.notifier).recordReportSubmitted();
      if (!mounted) return;
      Navigator.of(context).pop(created);
    } on ApiException catch (error) {
      if (!mounted) return;
      if (kEnableForumPreviewFallback) {
        final localCreated = ForumPreviewStore.instance.addReport(draft);
        await ref
            .read(accountControllerProvider.notifier)
            .recordReportSubmitted();
        if (!mounted) return;
        Navigator.of(context).pop(localCreated);
        return;
      }
      setState(() => _submitError = error.message);
    } catch (error) {
      if (!mounted) return;
      if (kEnableForumPreviewFallback) {
        final localCreated = ForumPreviewStore.instance.addReport(draft);
        await ref
            .read(accountControllerProvider.notifier)
            .recordReportSubmitted();
        if (!mounted) return;
        Navigator.of(context).pop(localCreated);
        return;
      }
      setState(() => _submitError = 'Submit failed: $error');
    } finally {
      if (mounted) {
        setState(() => _submitting = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;

    return Padding(
      padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + bottomInset),
      child: SingleChildScrollView(
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'New Scam Report (PII-Masked)',
                      style: AppText.sans(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  IconButton(
                    key: const Key('forum_composer_close_button'),
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close_rounded, size: 20),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  OutlinedButton.icon(
                    key: const Key('forum_pick_receipt_ocr_button'),
                    onPressed: _runningOcr ? null : _onPickReceiptScreenshot,
                    icon: _runningOcr
                        ? const SizedBox(
                            width: 15,
                            height: 15,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(
                            Icons.document_scanner_outlined,
                            size: 17,
                          ),
                    label: Text(
                      _runningOcr
                          ? 'Scanning Receipt…'
                          : 'Pick Receipt (OCR)',
                    ),
                  ),
                  OutlinedButton.icon(
                    key: const Key('forum_attach_screenshot_button'),
                    onPressed: _attachments.length >= 3
                        ? null
                        : _onAttachAdditionalScreenshot,
                    icon: const Icon(
                      Icons.add_photo_alternate_outlined,
                      size: 17,
                    ),
                    label: Text('Add Photo (${_attachments.length}/3)'),
                  ),
                ],
              ),
              if (_attachments.isNotEmpty) ...[
                const SizedBox(height: 10),
                AttachmentStrip(
                  attachments: _attachments,
                  thumbWidth: 96,
                  thumbHeight: 72,
                  onRemoveAt: (index) {
                    setState(() => _attachments.removeAt(index));
                  },
                ),
                const SizedBox(height: 8),
                Material(
                  color: AppColors.cardSubtle,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                    side: const BorderSide(color: AppColors.hairline),
                  ),
                  child: CheckboxListTile(
                    key: const Key('forum_composer_sensitive_checkbox'),
                    dense: true,
                    activeColor: AppColors.ink,
                    controlAffinity: ListTileControlAffinity.leading,
                    title: Text(
                      'Default-blur photos as sensitive evidence',
                      style: AppText.sans(fontSize: 12.5),
                    ),
                    value: _markAttachmentsSensitive,
                    onChanged: (v) {
                      setState(() => _markAttachmentsSensitive = v ?? false);
                    },
                  ),
                ),
              ],
              if (_ocrMessage != null) ...[
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: AppColors.safeBg,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    _ocrMessage!,
                    style: AppText.sans(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: AppColors.safeText,
                    ),
                  ),
                ),
              ],
              if (_ocrPopulated) ...[
                const SizedBox(height: 10),
                Wrap(
                  key: const Key('forum_ocr_confirmation_chips'),
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    if (_vpaController.text.isNotEmpty)
                      Chip(
                        label: Text(
                          'VPA: ${_vpaController.text}',
                          style: AppText.mono(fontSize: 11),
                        ),
                      ),
                    if (_amountController.text.isNotEmpty)
                      Chip(
                        label: Text(
                          'INR ${_amountController.text}',
                          style: AppText.mono(fontSize: 11),
                        ),
                      ),
                    if (_utrController.text.isNotEmpty)
                      Chip(
                        label: Text(
                          'UTR: ${_utrController.text}',
                          style: AppText.mono(fontSize: 11),
                        ),
                      ),
                    Chip(
                      label: Text(
                        'Category: $_category',
                        style: AppText.mono(fontSize: 11),
                      ),
                    ),
                  ],
                ),
              ],
              const SizedBox(height: 10),
              TextFormField(
                key: const Key('forum_composer_vpa_field'),
                controller: _vpaController,
                style: AppText.mono(fontSize: 13),
                decoration: const InputDecoration(
                  labelText: 'Suspect Payee VPA',
                  hintText: 'besc0m@okaxis',
                ),
                validator: (val) => (val == null || val.trim().isEmpty)
                    ? 'Enter suspect payee VPA.'
                    : null,
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextFormField(
                      key: const Key('forum_composer_amount_field'),
                      controller: _amountController,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      style: AppText.mono(fontSize: 13),
                      decoration: const InputDecoration(
                        labelText: 'Amount (INR)',
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextFormField(
                      key: const Key('forum_composer_utr_field'),
                      controller: _utrController,
                      style: AppText.mono(fontSize: 13),
                      decoration: const InputDecoration(
                        labelText: 'UTR (auto-masked)',
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              TextFormField(
                key: const Key('forum_composer_name_field'),
                controller: _payeeNameController,
                decoration: const InputDecoration(
                  labelText: 'Payee Display Name',
                ),
              ),
              const SizedBox(height: 10),
              DropdownButtonFormField<String>(
                key: const Key('forum_composer_category_dropdown'),
                initialValue: _category,
                dropdownColor: AppColors.card,
                decoration: const InputDecoration(labelText: 'Scam Category'),
                items: _reportCategories
                    .map(
                      (cat) => DropdownMenuItem<String>(
                        value: cat,
                        child: Text(cat),
                      ),
                    )
                    .toList(),
                onChanged: (val) {
                  if (val != null) {
                    setState(() => _category = val);
                  }
                },
              ),
              const SizedBox(height: 10),
              TextFormField(
                key: const Key('forum_composer_description_field'),
                controller: _descriptionController,
                maxLines: 3,
                minLines: 2,
                decoration: const InputDecoration(
                  labelText: 'Incident Summary (avoid personal PII)',
                  hintText: 'Describe how the scam was attempted',
                ),
                validator: (val) => (val == null || val.trim().isEmpty)
                    ? 'Enter a short summary.'
                    : null,
              ),
              if (_submitError != null) ...[
                const SizedBox(height: 8),
                Text(
                  _submitError!,
                  style: AppText.sans(
                    color: AppColors.dangerText,
                    fontSize: 12.5,
                  ),
                ),
              ],
              const SizedBox(height: 14),
              ElevatedButton.icon(
                key: const Key('forum_composer_submit_button'),
                onPressed: _submitting ? null : _onSubmitReport,
                icon: const Icon(Icons.send_rounded, size: 17),
                label: Text(_submitting ? 'Submitting…' : 'Submit Report'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
