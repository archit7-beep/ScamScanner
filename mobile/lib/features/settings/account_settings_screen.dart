import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/daylight_stone_theme.dart';
import 'account_profile_card.dart';

/// Dedicated `/settings/account` sub-screen managing local community profile,
/// edit profile, anonymity toggle, demo account switcher, and sign out.
class AccountSettingsScreen extends ConsumerWidget {
  const AccountSettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      backgroundColor: AppColors.canvas,
      appBar: AppBar(
        backgroundColor: AppColors.canvas,
        title: Text(
          'Account & Profile',
          style: AppText.sans(fontSize: 18, fontWeight: FontWeight.w700),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
        children: const [
          AccountProfileCard(),
        ],
      ),
    );
  }
}
