import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/recovery/recovery_providers.dart';
import '../../core/theme/daylight_stone_theme.dart';

/// Opens a clean Daylight Stone modal bottom sheet to manage optional
/// local-only `(bankName, last4Digits)` pairs for SMS account-suffix checks.
Future<void> showSavedAccountSuffixesSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: AppColors.card,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (ctx) => const _SavedAccountSuffixesSheet(),
  );
}

class _SavedAccountSuffixesSheet extends ConsumerStatefulWidget {
  const _SavedAccountSuffixesSheet();

  @override
  ConsumerState<_SavedAccountSuffixesSheet> createState() =>
      _SavedAccountSuffixesSheetState();
}

class _SavedAccountSuffixesSheetState
    extends ConsumerState<_SavedAccountSuffixesSheet> {
  final _bankController = TextEditingController();
  final _last4Controller = TextEditingController();
  String? _errorText;
  bool _saving = false;

  @override
  void dispose() {
    _bankController.dispose();
    _last4Controller.dispose();
    super.dispose();
  }

  Future<void> _onAddSuffix() async {
    final bank = _bankController.text.trim();
    final last4 = _last4Controller.text.trim();
    if (bank.isEmpty) {
      setState(
        () => _errorText = 'Enter bank name (e.g. SBI, CanaraBank, HDFC).',
      );
      return;
    }
    if (!RegExp(r'^\d{4}$').hasMatch(last4)) {
      setState(() => _errorText = 'Enter exact 4 trailing account digits.');
      return;
    }
    setState(() {
      _saving = true;
      _errorText = null;
    });
    try {
      await ref
          .read(savedAccountSuffixesProvider.notifier)
          .addSuffix(bankName: bank, last4Digits: last4);
      if (!mounted) return;
      _bankController.clear();
      _last4Controller.clear();
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final suffixesAsync = ref.watch(savedAccountSuffixesProvider);
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;

    return Padding(
      padding: EdgeInsets.fromLTRB(16, 18, 16, 18 + bottomInset),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Icon(Icons.credit_card_outlined, size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Saved Account Suffixes',
                    style: AppText.sans(
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                      color: AppColors.ink,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Close',
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ),
            Text(
              'Stores only bank name + last 4 digits in encrypted device storage — never full account numbers, balances, or PINs.',
              style: AppText.sans(
                fontSize: 12.5,
                color: AppColors.inkSecondary,
              ),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: ['SBI', 'CanaraBank', 'HDFC', 'ICICI', 'Axis'].map(
                (bank) {
                  return ActionChip(
                    label: Text(bank),
                    onPressed: () => _bankController.text = bank,
                  );
                },
              ).toList(),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  flex: 3,
                  child: TextField(
                    key: const Key('suffix_bank_input'),
                    controller: _bankController,
                    decoration: const InputDecoration(
                      labelText: 'Bank Name',
                      hintText: 'SBI',
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  flex: 2,
                  child: TextField(
                    key: const Key('suffix_last4_input'),
                    controller: _last4Controller,
                    maxLength: 4,
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    style: AppText.mono(fontSize: 14),
                    decoration: const InputDecoration(
                      labelText: 'Last 4',
                      hintText: '5924',
                      counterText: '',
                    ),
                  ),
                ),
              ],
            ),
            if (_errorText != null) ...[
              const SizedBox(height: 6),
              Text(
                _errorText!,
                style: AppText.sans(
                  fontSize: 12,
                  color: AppColors.dangerText,
                ),
              ),
            ],
            const SizedBox(height: 12),
            ElevatedButton.icon(
              key: const Key('suffix_add_button'),
              onPressed: _saving ? null : _onAddSuffix,
              icon: const Icon(Icons.add_rounded, size: 18),
              label: const Text('Save Account Suffix'),
            ),
            const SizedBox(height: 14),
            const Divider(height: 1),
            const SizedBox(height: 10),
            suffixesAsync.when(
              loading: () => const Center(
                child: Padding(
                  padding: EdgeInsets.all(12),
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ),
              error: (e, _) => Text(
                'Could not load saved suffixes: $e',
                style: AppText.sans(
                  color: AppColors.dangerText,
                  fontSize: 12,
                ),
              ),
              data: (suffixes) {
                if (suffixes.isEmpty) {
                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Text(
                      'No account suffixes saved yet.',
                      style: AppText.sans(
                        fontSize: 12.5,
                        color: AppColors.inkMuted,
                      ),
                    ),
                  );
                }
                return Column(
                  children: suffixes.map((s) {
                    return ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(
                        Icons.verified_user_outlined,
                        size: 18,
                        color: AppColors.ink,
                      ),
                      title: Text(
                        '${s.bankName} · ••••${s.last4Digits}',
                        style: AppText.mono(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: AppColors.ink,
                        ),
                      ),
                      trailing: IconButton(
                        key: Key('suffix_delete_${s.id}'),
                        tooltip: 'Remove',
                        onPressed: () => ref
                            .read(savedAccountSuffixesProvider.notifier)
                            .removeSuffix(s.id),
                        icon: const Icon(
                          Icons.delete_outline_rounded,
                          size: 18,
                          color: AppColors.inkMuted,
                        ),
                      ),
                    );
                  }).toList(),
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}
