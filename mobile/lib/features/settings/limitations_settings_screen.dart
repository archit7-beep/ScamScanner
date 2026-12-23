import 'package:material_ui/material_ui.dart';

import '../../core/theme/daylight_stone_theme.dart';

/// Dedicated `/settings/limitations` screen detailing transparency & safety
/// disclosures without cluttering the Settings hub.
class LimitationsSettingsScreen extends StatelessWidget {
  const LimitationsSettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.canvas,
      appBar: AppBar(
        backgroundColor: AppColors.canvas,
        title: Text(
          'Safety Guardrails & Limitations',
          style: AppText.sans(fontSize: 18, fontWeight: FontWeight.w700),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
        children: [
          Container(
            decoration: BoxDecoration(
              color: AppColors.card,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppColors.hairline),
            ),
            child: const Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _LimitationRow(
                  title: 'No GPay Accessibility Scraping',
                  body:
                      'Google Pay India enforces an Accessibility safety block since mid-Nov 2026. This app never requests AccessibilityService, READ_SMS, or QUERY_ALL_PACKAGES. Users scan, paste, or share screenshots/links explicitly.',
                ),
                Divider(height: 1),
                _LimitationRow(
                  title: 'Masked NPCI Payee IDs (OC-234)',
                  body:
                      'Under NPCI/UPI/OC-234/2026-27, many bank SMS notifications mask or omit payee VPAs. Post-Debit recovery safely handles vpaMissing=true and preserves extracted Payee Name + 12-digit UTR.',
                ),
                Divider(height: 1),
                _LimitationRow(
                  title: 'Live Backend & On-Device Pre-Checks',
                  body:
                      'Payment links and VPAs are analyzed by the ScamScanner backend firewall, while SMS debit parsing, account-suffix checks, and 1930 case tracking run locally on your device.',
                ),
                Divider(height: 1),
                _LimitationRow(
                  title: 'Local Encrypted Storage',
                  body:
                      'Your local community profile, saved account suffixes, recovery cases, and scan history are stored in Android KeyStore via flutter_secure_storage with cloud backups disabled.',
                ),
                Divider(height: 1),
                _LimitationRow(
                  title: 'Non-Auto-Filing 1930 Packet',
                  body:
                      'The generated 1930 PDF packet is a pre-filled incident dossier only. You must still submit it manually via 1930, cybercrime.gov.in, or your bank Nodal Officer.',
                  showBottomBorder: false,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _LimitationRow extends StatelessWidget {
  const _LimitationRow({
    required this.title,
    required this.body,
    this.showBottomBorder = true,
  });

  final String title;
  final String body;
  final bool showBottomBorder;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: AppText.sans(
              fontSize: 14.5,
              fontWeight: FontWeight.w700,
              color: AppColors.ink,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            body,
            style: AppText.sans(
              fontSize: 13,
              color: AppColors.inkSecondary,
              height: 1.45,
            ),
          ),
        ],
      ),
    );
  }
}
