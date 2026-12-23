import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/auth/account_provider.dart';
import '../../core/theme/daylight_stone_theme.dart';
import '../../data/models/user_account.dart';

/// Daylight Stone local/app community identity card, trust tier, 4-stat summary,
/// anonymity masking, and instant demo account switching.
class AccountProfileCard extends ConsumerWidget {
  const AccountProfileCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final asyncAccount = ref.watch(accountControllerProvider);
    final accountState = asyncAccount.value ?? const AccountState();
    final active = accountState.isSignedIn ? accountState.activeAccount : null;

    return Container(
      key: ValueKey('settings_account_card_${active?.id ?? "signed_out"}'),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.hairline),
      ),
      child: Padding(
        key: const Key('settings_account_card'),
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (asyncAccount.hasError)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Text(
                  'Profile storage error: ${asyncAccount.error}',
                  style: AppText.sans(
                    fontSize: 12,
                    color: AppColors.dangerText,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            if (active == null)
              _SignedOutSection(accountState: accountState)
            else
              _SignedInSection(
                account: active,
                accountState: accountState,
              ),
          ],
        ),
      ),
    );
  }
}

class _SignedOutSection extends ConsumerWidget {
  const _SignedOutSection({required this.accountState});

  final AccountState accountState;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Icon(Icons.person_outline_rounded, size: 20),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'Community Account',
                style: AppText.sans(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: AppColors.ink,
                ),
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
              decoration: BoxDecoration(
                color: AppColors.cardSubtle,
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: AppColors.hairline),
              ),
              child: Text(
                'Local Profile',
                style: AppText.sans(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                  color: AppColors.inkSecondary,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          'Encrypted local profile ready to bind to backend auth (no external OAuth).',
          style: AppText.sans(
            fontSize: 12.5,
            color: AppColors.inkSecondary,
          ),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            ElevatedButton.icon(
              key: const Key('account_sign_in_button'),
              onPressed: () => _showCreateOrSignInSheet(context, ref),
              icon: const Icon(Icons.person_add_alt_1_outlined, size: 17),
              label: const Text('Create Local / Demo Profile'),
            ),
            OutlinedButton.icon(
              key: const Key('account_quick_demo_button'),
              onPressed: () =>
                  _showSwitchAccountSheet(context, ref, accountState),
              icon: const Icon(Icons.swap_horiz_rounded, size: 17),
              label: const Text('Sign In Demo'),
            ),
          ],
        ),
      ],
    );
  }
}

class _SignedInSection extends ConsumerWidget {
  const _SignedInSection({
    required this.account,
    required this.accountState,
  });

  final UserAccount account;
  final AccountState accountState;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final avatarColor = parseAccountColor(account.avatarColorHex);
    final tier = account.effectiveTrustTier;
    final joinedStr =
        '${account.joinedDate.year}-${account.joinedDate.month.toString().padLeft(2, '0')}-${account.joinedDate.day.toString().padLeft(2, '0')}';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AccountAvatar(account: account, radius: 22),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      Text(
                        account.displayName,
                        key: const Key('account_display_name_text'),
                        style: AppText.sans(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: AppColors.ink,
                        ),
                      ),
                      if (account.isVerifiedReporter)
                        Icon(
                          Icons.verified_rounded,
                          size: 16,
                          color: avatarColor,
                        ),
                      TrustTierBadge(tier: tier),
                    ],
                  ),
                  const SizedBox(height: 3),
                  Wrap(
                    spacing: 8,
                    runSpacing: 2,
                    children: [
                      Text(
                        account.handle,
                        style: AppText.mono(
                          fontSize: 11.5,
                          color: AppColors.inkSecondary,
                        ),
                      ),
                      if (account.emailOrPhoneMasked.isNotEmpty)
                        Text(
                          account.emailOrPhoneMasked,
                          style: AppText.mono(
                            fontSize: 11.5,
                            color: AppColors.inkSecondary,
                          ),
                        ),
                      Text(
                        'Joined $joinedStr',
                        style: AppText.sans(
                          fontSize: 11.5,
                          color: AppColors.inkMuted,
                        ),
                      ),
                    ],
                  ),
                  if (account.isAnonymousPublic) ...[
                    const SizedBox(height: 4),
                    Text(
                      'Posting publicly as ${account.anonymousPublicName}',
                      key: const Key('account_anonymous_preview_text'),
                      style: AppText.mono(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: AppColors.accent,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        Row(
          children: [
            Expanded(
              child: _StatTile(
                label: 'Reports',
                value: account.reportsSubmitted.toString(),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _StatTile(
                label: 'Comments',
                value: account.commentsPosted.toString(),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _StatTile(
                label: 'Tags',
                value: account.occupationTagsAdded.toString(),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _StatTile(
                label: 'Helpful',
                value: account.helpfulVotesReceived.toString(),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Material(
          color: AppColors.cardSubtle,
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: const BorderSide(color: AppColors.hairline),
          ),
          child: SwitchListTile(
            key: const Key('account_anonymity_switch'),
            dense: true,
            activeThumbColor: AppColors.card,
            activeTrackColor: AppColors.ink,
            title: Text(
              'Post anonymously as ${account.anonymousPublicName}',
              style: AppText.sans(fontSize: 13, fontWeight: FontWeight.w600),
            ),
            subtitle: Text(
              'Masks your display name on public Scam Forum posts and replies.',
              style: AppText.sans(fontSize: 11.5, color: AppColors.inkSecondary),
            ),
            value: account.isAnonymousPublic,
            onChanged: (enabled) {
              ref
                  .read(accountControllerProvider.notifier)
                  .toggleAnonymity(enabled);
            },
          ),
        ),
        const SizedBox(height: 8),
        Text(
          'Encrypted local profile ready to bind to backend session auth.',
          style: AppText.sans(fontSize: 11.5, color: AppColors.inkMuted),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            OutlinedButton.icon(
              key: const Key('account_edit_button'),
              onPressed: () => _showEditProfileSheet(context, ref, account),
              icon: const Icon(Icons.edit_outlined, size: 16),
              label: const Text('Edit Profile'),
            ),
            OutlinedButton.icon(
              key: const Key('account_switch_demo_button'),
              onPressed: () =>
                  _showSwitchAccountSheet(context, ref, accountState),
              icon: const Icon(Icons.swap_horiz_rounded, size: 16),
              label: const Text('Switch Demo Account'),
            ),
            TextButton.icon(
              key: const Key('account_sign_out_button'),
              onPressed: () {
                ref.read(accountControllerProvider.notifier).signOutAndReset();
              },
              icon: const Icon(
                Icons.logout_rounded,
                size: 16,
                color: AppColors.dangerText,
              ),
              label: Text(
                'Sign Out / Reset',
                style: AppText.sans(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: AppColors.dangerText,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _StatTile extends StatelessWidget {
  const _StatTile({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
      decoration: BoxDecoration(
        color: AppColors.cardSubtle,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.hairline),
      ),
      child: Column(
        children: [
          Text(
            value,
            style: AppText.mono(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: AppColors.ink,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: AppText.sans(
              fontSize: 10.5,
              color: AppColors.inkSecondary,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

/// Shared reputation badge displayed in Account Profile, Forum, and Thread replies.
class TrustTierBadge extends StatelessWidget {
  const TrustTierBadge({super.key, required this.tier});

  final AccountTrustTier tier;

  @override
  Widget build(BuildContext context) {
    final (fg, bg) = switch (tier) {
      AccountTrustTier.trustedReporter => (AppColors.safeText, AppColors.safeBg),
      AccountTrustTier.contributor => (
          AppColors.accent,
          AppColors.accentSoft,
        ),
      AccountTrustTier.newMember => (
          AppColors.inkSecondary,
          AppColors.cardSubtle,
        ),
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        tier.wireValue,
        style: AppText.mono(
          fontSize: 9.5,
          fontWeight: FontWeight.w700,
          color: fg,
        ),
      ),
    );
  }
}

/// Publicly exported sheet launchers used by Settings Hero card and `/settings/account`.
Future<void> showCreateOrSignInSheet(BuildContext context, WidgetRef ref) =>
    _showCreateOrSignInSheet(context, ref);

Future<void> showSwitchAccountSheet(
  BuildContext context,
  WidgetRef ref,
  AccountState accountState,
) =>
    _showSwitchAccountSheet(context, ref, accountState);

/// Renders colored initials avatar cleanly offline without remote image URLs.
class AccountAvatar extends StatelessWidget {
  const AccountAvatar({
    super.key,
    required this.account,
    this.radius = 22,
  });

  final UserAccount account;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final bg = parseAccountColor(account.avatarColorHex);
    return _InitialsAvatar(
      initials: account.initials,
      bg: bg,
      radius: radius,
    );
  }
}

class _InitialsAvatar extends StatelessWidget {
  const _InitialsAvatar({
    required this.initials,
    required this.bg,
    required this.radius,
  });

  final String initials;
  final Color bg;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final fg = ThemeData.estimateBrightnessForColor(bg) == Brightness.dark
        ? Colors.white
        : AppColors.ink;
    return CircleAvatar(
      radius: radius,
      backgroundColor: bg,
      child: Text(
        initials,
        style: AppText.mono(
          color: fg,
          fontWeight: FontWeight.w700,
          fontSize: radius * 0.62,
        ),
      ),
    );
  }
}

Future<void> _showCreateOrSignInSheet(BuildContext context, WidgetRef ref) {
  return showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    backgroundColor: AppColors.card,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (ctx) => _CreateOrEditProfileSheet(
      onSave: (name, contact, isAnon, colorHex) async {
        await ref
            .read(accountControllerProvider.notifier)
            .createOrSignInLocalProfile(
              displayName: name,
              contactInput: contact,
              isAnonymousPublic: isAnon,
              avatarColorHex: colorHex,
            );
      },
      onPickDemo: (demo) async {
        await ref
            .read(accountControllerProvider.notifier)
            .signInWithProfile(demo);
      },
    ),
  );
}

Future<void> _showEditProfileSheet(
  BuildContext context,
  WidgetRef ref,
  UserAccount current,
) {
  return showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    backgroundColor: AppColors.card,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (ctx) => _CreateOrEditProfileSheet(
      initialAccount: current,
      onSave: (name, contact, isAnon, colorHex) async {
        await ref.read(accountControllerProvider.notifier).updateProfile(
              displayName: name,
              contactInput: contact,
              isAnonymousPublic: isAnon,
              avatarColorHex: colorHex,
            );
      },
    ),
  );
}

Future<void> _showSwitchAccountSheet(
  BuildContext context,
  WidgetRef ref,
  AccountState accountState,
) {
  final profiles = accountState.availableProfiles;
  final activeId = accountState.activeAccount?.id;

  return showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    backgroundColor: AppColors.card,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (ctx) {
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 18, 16, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Switch Local / Demo Account',
                style: AppText.sans(fontSize: 17, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 4),
              Text(
                'Switch accounts to verify strict 1-vote-per-account anti-brigading in Scam Forum.',
                style: AppText.sans(
                  fontSize: 12.5,
                  color: AppColors.inkSecondary,
                ),
              ),
              const SizedBox(height: 12),
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: profiles.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (context, index) {
                    final profile = profiles[index];
                    final isSelected = profile.id == activeId;
                    return Material(
                      color: isSelected
                          ? AppColors.safeBg
                          : AppColors.cardSubtle,
                      clipBehavior: Clip.antiAlias,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                        side: BorderSide(
                          color: isSelected
                              ? AppColors.safeText.withValues(alpha: 0.45)
                              : AppColors.hairline,
                        ),
                      ),
                      child: ListTile(
                        key: Key('account_demo_option_${profile.id}'),
                        leading: _InitialsAvatar(
                          initials: profile.initials,
                          bg: _parseHexColor(profile.avatarColorHex),
                          radius: 19,
                        ),
                        title: Wrap(
                          spacing: 6,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              profile.displayName,
                              style: AppText.sans(
                                fontWeight: FontWeight.w700,
                                fontSize: 14,
                              ),
                            ),
                            TrustTierBadge(tier: profile.effectiveTrustTier),
                          ],
                        ),
                        subtitle: Text(
                          '${profile.handle} · ${profile.reportsSubmitted} reports · ${profile.commentsPosted} comments',
                          style: AppText.mono(
                            fontSize: 11,
                            color: AppColors.inkSecondary,
                          ),
                        ),
                        trailing: isSelected
                            ? const Icon(
                                Icons.check_circle_rounded,
                                color: AppColors.safeText,
                              )
                            : const Icon(Icons.chevron_right_rounded),
                        onTap: () async {
                          await ref
                              .read(accountControllerProvider.notifier)
                              .signInWithProfile(profile);
                          if (ctx.mounted) Navigator.of(ctx).pop();
                        },
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}

class _CreateOrEditProfileSheet extends StatefulWidget {
  const _CreateOrEditProfileSheet({
    this.initialAccount,
    required this.onSave,
    this.onPickDemo,
  });

  final UserAccount? initialAccount;
  final Future<void> Function(
    String name,
    String contact,
    bool isAnon,
    String colorHex,
  ) onSave;
  final Future<void> Function(UserAccount demo)? onPickDemo;

  @override
  State<_CreateOrEditProfileSheet> createState() =>
      _CreateOrEditProfileSheetState();
}

class _CreateOrEditProfileSheetState extends State<_CreateOrEditProfileSheet> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameController;
  late final TextEditingController _contactController;
  late bool _isAnon;
  late String _selectedColor;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final initial = widget.initialAccount;
    _nameController = TextEditingController(text: initial?.displayName ?? '');
    _contactController =
        TextEditingController(text: initial?.emailOrPhoneMasked ?? '');
    _isAnon = initial?.isAnonymousPublic ?? false;
    _selectedColor =
        initial?.avatarColorHex ?? UserAccount.avatarPaletteHex.first;
  }

  @override
  void dispose() {
    _nameController.dispose();
    _contactController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    setState(() => _saving = true);
    try {
      await widget.onSave(
        _nameController.text.trim(),
        _contactController.text.trim(),
        _isAnon,
        _selectedColor,
      );
      if (mounted) Navigator.of(context).pop();
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isEdit = widget.initialAccount != null;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        16,
        18,
        16,
        MediaQuery.viewInsetsOf(context).bottom + 20,
      ),
      child: SingleChildScrollView(
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      isEdit
                          ? 'Edit Community Profile'
                          : 'Create Local / Demo Profile',
                      style: AppText.sans(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
              Text(
                'Stored locally in Android KeyStore. Email/phone inputs are masked automatically before saving.',
                style: AppText.sans(
                  fontSize: 12.5,
                  color: AppColors.inkSecondary,
                ),
              ),
              const SizedBox(height: 12),
              TextFormField(
                key: const Key('account_form_name_field'),
                controller: _nameController,
                decoration: const InputDecoration(
                  labelText: 'Display Name',
                  hintText: 'e.g. Kavya Nair',
                ),
                validator: (val) => (val == null || val.trim().isEmpty)
                    ? 'Display name is required.'
                    : null,
              ),
              const SizedBox(height: 10),
              TextFormField(
                key: const Key('account_form_contact_field'),
                controller: _contactController,
                decoration: const InputDecoration(
                  labelText: 'Optional Email or Phone (stored masked)',
                  hintText: 'kavya@example.in or 9876543210',
                ),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    'Avatar badge:',
                    style: AppText.sans(
                      fontSize: 12.5,
                      color: AppColors.inkSecondary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  ...UserAccount.avatarPaletteHex.map((hex) {
                    final selected = hex == _selectedColor;
                    return InkWell(
                      onTap: () => setState(() => _selectedColor = hex),
                      borderRadius: BorderRadius.circular(999),
                      child: Container(
                        width: 24,
                        height: 24,
                        decoration: BoxDecoration(
                          color: _parseHexColor(hex),
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: selected
                                ? AppColors.ink
                                : AppColors.hairline,
                            width: selected ? 2.5 : 1,
                          ),
                        ),
                      ),
                    );
                  }),
                ],
              ),
              const SizedBox(height: 12),
              Material(
                color: AppColors.cardSubtle,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                  side: const BorderSide(color: AppColors.hairline),
                ),
                child: SwitchListTile(
                  dense: true,
                  activeThumbColor: AppColors.card,
                  activeTrackColor: AppColors.ink,
                  title: Text(
                    'Mask name publicly by default',
                    style: AppText.sans(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  value: _isAnon,
                  onChanged: (v) => setState(() => _isAnon = v),
                ),
              ),
              const SizedBox(height: 14),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  key: const Key('account_create_submit_button'),
                  onPressed: _saving ? null : _submit,
                  child: Text(isEdit ? 'Save Profile' : 'Create & Sign In'),
                ),
              ),
              if (!isEdit && widget.onPickDemo != null) ...[
                const SizedBox(height: 14),
                const Divider(height: 1),
                const SizedBox(height: 10),
                Text(
                  'Or sign in instantly with a demo profile:',
                  style: AppText.sans(
                    fontSize: 12.5,
                    color: AppColors.inkSecondary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: UserAccount.demoProfiles.map((demo) {
                    return ActionChip(
                      key: Key('account_quick_chip_${demo.id}'),
                      label:
                          Text('${demo.displayName} (${demo.trustTier.label})'),
                      onPressed: () async {
                        await widget.onPickDemo!(demo);
                        if (context.mounted) Navigator.of(context).pop();
                      },
                    );
                  }).toList(),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

Color parseAccountColor(String hex) {
  final clean = hex.replaceAll('#', '').trim();
  if (clean.length == 6) {
    final parsed = int.tryParse('FF$clean', radix: 16);
    if (parsed != null) return Color(parsed);
  }
  return AppColors.ink;
}

Color _parseHexColor(String hex) => parseAccountColor(hex);
