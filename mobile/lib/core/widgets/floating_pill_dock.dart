import 'package:material_ui/material_ui.dart';

import '../theme/daylight_stone_theme.dart';

/// Floating `#121212` stadium pill dock with sliding `#FFFFFF` active pill
/// indicator on the left (`Home`, `Forum`, `Settings`) + contextual circular
/// `+` / compose action button on the right.
class FloatingPillDock extends StatelessWidget {
  const FloatingPillDock({
    super.key,
    required this.selectedIndex,
    required this.onSelected,
    this.onActionPressed,
  });

  final int selectedIndex;
  final ValueChanged<int> onSelected;
  final VoidCallback? onActionPressed;

  static const List<
      ({String keyId, String label, IconData icon, IconData activeIcon})>
      _tabs = [
    (
      keyId: 'home',
      label: 'Home',
      icon: Icons.home_outlined,
      activeIcon: Icons.home_rounded,
    ),
    (
      keyId: 'forum',
      label: 'Forum',
      icon: Icons.forum_outlined,
      activeIcon: Icons.forum_rounded,
    ),
    (
      keyId: 'settings',
      label: 'Settings',
      icon: Icons.settings_outlined,
      activeIcon: Icons.settings_rounded,
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final safeBottom = MediaQuery.paddingOf(context).bottom;
    final clampedIndex = selectedIndex.clamp(0, _tabs.length - 1);
    final showAction = clampedIndex != 2 && onActionPressed != null;

    final double alignmentX = switch (clampedIndex) {
      0 => -1.0,
      1 => 0.0,
      _ => 1.0,
    };

    const dockHeight = 58.0;
    const slotWidth = 60.0;
    const pillPad = 5.0;

    return Padding(
      key: const Key('floating_pill_dock'),
      padding: EdgeInsets.fromLTRB(20, 0, 20, safeBottom + 14),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            height: dockHeight,
            width: slotWidth * _tabs.length + pillPad * 2,
            padding: const EdgeInsets.all(pillPad),
            decoration: BoxDecoration(
              color: AppColors.ink,
              borderRadius: BorderRadius.circular(999),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.14),
                  blurRadius: 18,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            child: Stack(
              children: [
                AnimatedAlign(
                  alignment: Alignment(alignmentX, 0),
                  duration: AppMotion.paperSlide,
                  curve: AppMotion.crispCurve,
                  child: Container(
                    key: Key('dock_indicator_${_tabs[clampedIndex].keyId}'),
                    width: slotWidth,
                    height: dockHeight - pillPad * 2,
                    decoration: const BoxDecoration(
                      color: AppColors.card,
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
                Row(
                  children: List.generate(_tabs.length, (index) {
                    final tab = _tabs[index];
                    final isSelected = clampedIndex == index;
                    return SizedBox(
                      width: slotWidth,
                      height: dockHeight - pillPad * 2,
                      child: Semantics(
                        label: tab.label,
                        button: true,
                        selected: isSelected,
                        child: Tooltip(
                          message: tab.label,
                          child: InkWell(
                            key: Key('dock_tab_${tab.keyId}'),
                            customBorder: const CircleBorder(),
                            onTap: () => onSelected(index),
                            child: Center(
                              child: Icon(
                                isSelected ? tab.activeIcon : tab.icon,
                                size: 22,
                                color: isSelected
                                    ? AppColors.ink
                                    : AppColors.dockInactive,
                              ),
                            ),
                          ),
                        ),
                      ),
                    );
                  }),
                ),
              ],
            ),
          ),
          AnimatedSize(
            duration: AppMotion.fast,
            curve: AppMotion.crispCurve,
            child: showAction
                ? Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const SizedBox(width: 12),
                      Container(
                        width: dockHeight,
                        height: dockHeight,
                        decoration: BoxDecoration(
                          color: AppColors.ink,
                          shape: BoxShape.circle,
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.14),
                              blurRadius: 18,
                              offset: const Offset(0, 6),
                            ),
                          ],
                        ),
                        child: Semantics(
                          label: clampedIndex == 0
                              ? 'Quick check'
                              : 'Report a scam',
                          button: true,
                          child: Tooltip(
                            message: clampedIndex == 0
                                ? 'Quick check'
                                : 'Report a scam',
                            child: InkWell(
                              key: const Key('dock_action_button'),
                              customBorder: const CircleBorder(),
                              onTap: onActionPressed,
                              child: Center(
                                child: Icon(
                                  clampedIndex == 0
                                      ? Icons.add_rounded
                                      : Icons.edit_outlined,
                                  size: 24,
                                  color: AppColors.card,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  )
                : const SizedBox.shrink(),
          ),
        ],
      ),
    );
  }
}
