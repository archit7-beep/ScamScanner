import 'package:material_ui/material_ui.dart';

import '../../core/theme/daylight_stone_theme.dart';

/// Zero-MB pure-Flutter evidence mockup card rendered for `preview://` URIs
/// in Forum feed, Thread Detail, and fullscreen InteractiveViewer lightbox.
///
/// Built on a fixed `320×200` (`16:10`) logical canvas with
/// [TextScaler.noScaling] and [FittedBox] so it scales cleanly like a real
/// screenshot at any thumbnail or fullscreen size without RenderFlex overflows.
class PreviewEvidenceFrame extends StatelessWidget {
  const PreviewEvidenceFrame({
    super.key,
    required this.uri,
    this.caption = '',
    this.fit = BoxFit.cover,
  });

  final String uri;
  final String caption;
  final BoxFit fit;

  @override
  Widget build(BuildContext context) {
    final keyName = uri.replaceFirst('preview://', '');
    final card = switch (keyName) {
      'sms_bescom' => const _SmsMockCard(
          sender: 'VM-BESCOM',
          tag: 'SPOOFED SMS',
          body:
              'URGENT: Power disconnection tonight at 9:30 PM. Pay Rs.12 verification fee via QR or call 98XXXXXX10.',
          highlight: 'Disconnection threat · ₹12 bait',
        ),
      'qr_mandate' => const _QrMockCard(
          title: 'BESCOM Verification',
          vpa: 'besc0m-bill••••@okaxis',
          amount: '₹4,850',
          warning: 'AUTOPAY',
        ),
      'call_cbi' => const _CallAlertMockCard(
          caller: '+91 ••••••4910',
          label: 'WhatsApp Video Call · "CBI Desk"',
          note: 'Demanded transfer to "RBI clearing account"',
        ),
      'receipt_cbi' => const _ReceiptMockCard(
          title: 'Fake Warrant Notice',
          amount: '₹25,000',
          utr: 'UTR 6351 •••• 1192',
          status: '1930 REPORTED',
        ),
      'chat_cbi' => const _SmsMockCard(
          sender: 'Unknown (+91 ••••••4910)',
          tag: 'COERCION CHAT',
          body:
              'Stay on video call. Do not inform family or bank. Transfer ₹25,000 for verification.',
          highlight: 'Digital Arrest pattern',
        ),
      'qr_olx' => const _QrMockCard(
          title: 'Receive Advance ₹8,000',
          vpa: 'army-pay••••@ybl',
          amount: '₹8,000',
          warning: 'PIN-TO-RECEIVE',
        ),
      'sms_sbi_swap' => const _SmsMockCard(
          sender: 'AD-SBIUPI',
          tag: 'HELPLINE SWAP',
          body:
              'Dear UPI user A/C X5924 debited by 120.00. If not u? call-98XXXXXX02 -SBI',
          highlight: '10-digit mobile replaced 1800111109',
        ),
      _ => const _ReceiptMockCard(
          title: 'UPI Transaction Slip',
          amount: '₹120',
          utr: 'UTR 6348 •••• 9910',
          status: 'EVIDENCE',
        ),
    };

    return MediaQuery(
      data: MediaQuery.of(context).copyWith(textScaler: TextScaler.noScaling),
      child: ColoredBox(
        color: AppColors.canvas,
        child: ClipRect(
          child: FittedBox(
            fit: fit,
            alignment: Alignment.center,
            child: SizedBox(
              width: 320,
              height: 200,
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Center(child: card),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SmsMockCard extends StatelessWidget {
  const _SmsMockCard({
    required this.sender,
    required this.tag,
    required this.body,
    required this.highlight,
  });

  final String sender;
  final String tag;
  final String body;
  final String highlight;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 292,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.hairline),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.sms_outlined, size: 15, color: AppColors.inkMuted),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  sender,
                  maxLines: 1,
                  softWrap: false,
                  overflow: TextOverflow.ellipsis,
                  style: AppText.mono(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: AppColors.ink,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Flexible(
                flex: 0,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.dangerBg,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    tag,
                    maxLines: 1,
                    softWrap: false,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.mono(
                      fontSize: 9.5,
                      fontWeight: FontWeight.w700,
                      color: AppColors.dangerText,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            body,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: AppText.sans(
              fontSize: 12,
              color: AppColors.inkSecondary,
              height: 1.35,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            highlight,
            maxLines: 1,
            softWrap: false,
            overflow: TextOverflow.ellipsis,
            style: AppText.mono(
              fontSize: 10.5,
              fontWeight: FontWeight.w600,
              color: AppColors.cautionText,
            ),
          ),
        ],
      ),
    );
  }
}

class _QrMockCard extends StatelessWidget {
  const _QrMockCard({
    required this.title,
    required this.vpa,
    required this.amount,
    required this.warning,
  });

  final String title;
  final String vpa;
  final String amount;
  final String warning;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 292,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.hairline),
      ),
      child: Row(
        children: [
          Container(
            width: 68,
            height: 68,
            decoration: BoxDecoration(
              color: AppColors.cardSubtle,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: AppColors.hairline),
            ),
            child: const Icon(
              Icons.qr_code_2_rounded,
              size: 48,
              color: AppColors.ink,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 7,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.dangerBg,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    warning,
                    maxLines: 1,
                    softWrap: false,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.mono(
                      fontSize: 9.5,
                      fontWeight: FontWeight.w700,
                      color: AppColors.dangerText,
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  title,
                  maxLines: 1,
                  softWrap: false,
                  overflow: TextOverflow.ellipsis,
                  style: AppText.sans(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: AppColors.ink,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '$vpa · $amount',
                  maxLines: 1,
                  softWrap: false,
                  overflow: TextOverflow.ellipsis,
                  style: AppText.mono(
                    fontSize: 11,
                    color: AppColors.inkSecondary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _CallAlertMockCard extends StatelessWidget {
  const _CallAlertMockCard({
    required this.caller,
    required this.label,
    required this.note,
  });

  final String caller;
  final String label;
  final String note;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 292,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.hairline),
      ),
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: const BoxDecoration(
              color: AppColors.dangerBg,
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.videocam_off_outlined,
              size: 20,
              color: AppColors.dangerText,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  maxLines: 1,
                  softWrap: false,
                  overflow: TextOverflow.ellipsis,
                  style: AppText.sans(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: AppColors.ink,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  caller,
                  maxLines: 1,
                  softWrap: false,
                  overflow: TextOverflow.ellipsis,
                  style: AppText.mono(
                    fontSize: 11,
                    color: AppColors.inkSecondary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  note,
                  maxLines: 1,
                  softWrap: false,
                  overflow: TextOverflow.ellipsis,
                  style: AppText.sans(
                    fontSize: 11,
                    color: AppColors.dangerText,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ReceiptMockCard extends StatelessWidget {
  const _ReceiptMockCard({
    required this.title,
    required this.amount,
    required this.utr,
    required this.status,
  });

  final String title;
  final String amount;
  final String utr;
  final String status;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 292,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.hairline),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  softWrap: false,
                  overflow: TextOverflow.ellipsis,
                  style: AppText.sans(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: AppColors.ink,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(
                  color: AppColors.safeBg,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  status,
                  maxLines: 1,
                  softWrap: false,
                  overflow: TextOverflow.ellipsis,
                  style: AppText.mono(
                    fontSize: 9.5,
                    fontWeight: FontWeight.w700,
                    color: AppColors.safeText,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            amount,
            maxLines: 1,
            softWrap: false,
            style: AppText.mono(
              fontSize: 18,
              fontWeight: FontWeight.w700,
              color: AppColors.ink,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            utr,
            maxLines: 1,
            softWrap: false,
            overflow: TextOverflow.ellipsis,
            style: AppText.mono(
              fontSize: 11,
              color: AppColors.inkSecondary,
            ),
          ),
        ],
      ),
    );
  }
}
