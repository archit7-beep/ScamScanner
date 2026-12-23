import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/auth/account_provider.dart';
import '../../core/config/app_preferences_provider.dart';
import '../../core/recovery/recovery_providers.dart';
import '../../core/theme/daylight_stone_theme.dart';
import '../../data/models/user_account.dart';
import '../../router/app_router.dart';
import 'account_profile_card.dart';
import 'saved_account_suffixes_sheet.dart';

/// Daylight Stone grouped settings screen: `#F4F4F2` canvas with `#FFFFFF`
/// 16px-radius grouped cards and `1px #EBEBE8` borders/dividers.
class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final prefs = ref.watch(activeAppPreferencesProvider);
    final accountState =
        ref.watch(accountControllerProvider).value ?? const AccountState();
    final activeAccount =
        accountState.isSignedIn ? accountState.activeAccount : null;
    final suffixes = ref.watch(savedAccountSuffixesProvider).value ?? const [];
    final safeBottom = MediaQuery.paddingOf(context).bottom;

    return Scaffold(
      backgroundColor: AppColors.canvas,
      body: SafeArea(
        bottom: false,
        child: ListView(
          padding: EdgeInsets.fromLTRB(16, 14, 16, safeBottom + 100),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 0, 4, 14),
              child: Text(
                'Settings',
                style: AppText.sans(
                  fontSize: 28,
                  fontWeight: FontWeight.w800,
                  color: AppColors.ink,
                  letterSpacing: -0.7,
                ),
              ),
            ),
            // 1. Account Card
            _SettingsSectionCard(
              children: [
                _buildAccountRow(context, ref, accountState, activeAccount),
              ],
            ),
            const SizedBox(height: 16),

            // 2. Data & Protection Group
            const _SectionLabel('Data & Protection'),
            const SizedBox(height: 8),
            _SettingsSectionCard(
              children: [
                _NavRow(
                  rowKey: const Key('settings_row_suffixes'),
                  icon: Icons.credit_card_outlined,
                  title: 'Saved Account Suffixes',
                  subtitle: suffixes.isEmpty
                      ? 'Add optional bank + last-4 for SMS mismatch guard'
                      : '${suffixes.length} bank suffix${suffixes.length == 1 ? '' : 'es'} protected',
                  onTap: () => showSavedAccountSuffixesSheet(context),
                ),
              ],
            ),
            const SizedBox(height: 16),

            // 3. Preferences Group
            const _SectionLabel('Preferences'),
            const SizedBox(height: 8),
            _SettingsSectionCard(
              children: [
                _SwitchRow(
                  switchKey: const Key('settings_alerts_switch'),
                  icon: Icons.notifications_none_rounded,
                  title: 'Silent Risk Banners',
                  subtitle: 'Show silent heads-up alerts on Medium & High checks',
                  value: prefs.alertsEnabled,
                  onChanged: (enabled) => ref
                      .read(appPreferencesProvider.notifier)
                      .setAlertsEnabled(enabled),
                ),
                const Divider(height: 1),
                _SwitchRow(
                  switchKey: const Key('settings_haptics_switch'),
                  icon: Icons.vibration_rounded,
                  title: 'Tactile Haptics',
                  subtitle: 'Subtle vibration on alerts and Golden-Hour steps',
                  value: prefs.hapticsEnabled,
                  onChanged: (enabled) => ref
                      .read(appPreferencesProvider.notifier)
                      .setHapticsEnabled(enabled),
                ),
                const Divider(height: 1),
                _NavRow(
                  rowKey: const Key('settings_clear_cache_row'),
                  icon: Icons.cleaning_services_outlined,
                  title: 'Clear Cached Share & OCR Files',
                  subtitle: 'Remove temporary intake screenshots from cache',
                  onTap: () async {
                    final summary =
                        await ref.read(cachedShareCleanerProvider)();
                    if (!context.mounted) return;
                    final kb = (summary.bytesFreed / 1024).toStringAsFixed(1);
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          'Cleared ${summary.filesDeleted} cached file(s) ($kb KB).',
                        ),
                      ),
                    );
                  },
                ),
              ],
            ),
            const SizedBox(height: 16),

            // 4. Safety Disclosures
            const _SectionLabel('Safety Disclosures'),
            const SizedBox(height: 8),
            _SettingsSectionCard(
              children: [
                _NavRow(
                  rowKey: const Key('settings_row_limitations'),
                  icon: Icons.policy_outlined,
                  title: 'Safety Guardrails & Limitations',
                  subtitle:
                      'NPCI masked VPAs, Google Pay policy, no auto-1930 filing',
                  onTap: () => context.push(AppRoutes.settingsLimitations),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildAccountRow(
    BuildContext context,
    WidgetRef ref,
    AccountState accountState,
    UserAccount? active,
  ) {
    if (active == null) {
      return Padding(
        key: const Key('settings_account_card'),
        padding: const EdgeInsets.all(16),
        child: Column(
          key: const Key('settings_account_signed_out'),
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                CircleAvatar(
                  radius: 22,
                  backgroundColor: AppColors.cardSubtle,
                  child: const Icon(
                    Icons.person_outline_rounded,
                    size: 22,
                    color: AppColors.inkSecondary,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Local Profile',
                        style: AppText.sans(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: AppColors.ink,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Create a local profile for 1-vote-per-account protection.',
                        style: AppText.sans(
                          fontSize: 12.5,
                          color: AppColors.inkSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: ElevatedButton(
                    key: const Key('settings_create_profile_button'),
                    onPressed: () => showCreateOrSignInSheet(context, ref),
                    child: const Text('Create Profile'),
                  ),
                ),
                const SizedBox(width: 8),
                OutlinedButton(
                  key: const Key('settings_row_account'),
                  onPressed: () => context.push(AppRoutes.settingsAccount),
                  child: const Text('Manage'),
                ),
              ],
            ),
          ],
        ),
      );
    }

    return Material(
      key: const Key('settings_account_card'),
      color: AppColors.card,
      child: InkWell(
        key: const Key('settings_row_account'),
        onTap: () => context.push(AppRoutes.settingsAccount),
        child: Padding(
          key: const Key('settings_account_signed_in'),
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              AccountAvatar(account: active, radius: 24),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          active.displayName,
                          style: AppText.sans(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: AppColors.ink,
                          ),
                        ),
                        TrustTierBadge(tier: active.effectiveTrustTier),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      active.isAnonymousPublic
                          ? '${active.anonymousPublicName} · ${active.reportsSubmitted} reports'
                          : '${active.handle} · ${active.reportsSubmitted} reports · ${active.commentsPosted} comments',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppText.mono(
                        fontSize: 11.5,
                        color: AppColors.inkSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              const Icon(
                Icons.chevron_right_rounded,
                size: 20,
                color: AppColors.inkMuted,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.title);

  final String title;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Text(
        title,
        style: AppText.sans(
          fontSize: 13,
          fontWeight: FontWeight.w700,
          color: AppColors.inkSecondary,
        ),
      ),
    );
  }
}

class _SettingsSectionCard extends StatelessWidget {
  const _SettingsSectionCard({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: AppColors.hairline),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    );
  }
}

class _NavRow extends StatelessWidget {
  const _NavRow({
    required this.rowKey,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final Key rowKey;
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      key: rowKey,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Row(
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: AppColors.cardSubtle,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(icon, size: 19, color: AppColors.ink),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: AppText.sans(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: AppColors.ink,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: AppText.sans(
                      fontSize: 12.5,
                      color: AppColors.inkSecondary,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            const Icon(
              Icons.chevron_right_rounded,
              size: 20,
              color: AppColors.inkMuted,
            ),
          ],
        ),
      ),
    );
  }
}

class _SwitchRow extends StatelessWidget {
  const _SwitchRow({
    required this.switchKey,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });

  final Key switchKey;
  final IconData icon;
  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.card,
      child: SwitchListTile(
        key: switchKey,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        secondary: Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(
            color: AppColors.cardSubtle,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Icon(icon, size: 19, color: AppColors.ink),
        ),
        title: Text(
          title,
          style: AppText.sans(
            fontSize: 15,
            fontWeight: FontWeight.w600,
            color: AppColors.ink,
          ),
        ),
        subtitle: Text(
          subtitle,
          style: AppText.sans(
            fontSize: 12.5,
            color: AppColors.inkSecondary,
          ),
        ),
        value: value,
        activeThumbColor: AppColors.card,
        activeTrackColor: AppColors.ink,
        onChanged: onChanged,
      ),
    );
  }
}
