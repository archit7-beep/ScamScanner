import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../core/recovery/recovery_models.dart';
import '../core/share/incoming_check_screen.dart';
import '../core/widgets/floating_pill_dock.dart';
import '../data/models/models.dart';
import '../features/dossier_1930/dossier_models.dart';
import '../features/dossier_1930/dossier_screen.dart';
import '../features/forum/forum_prefill_provider.dart';
import '../features/forum/forum_screen.dart';
import '../features/forum/thread_detail_screen.dart';
import '../features/post_debit/post_debit_screen.dart';
import '../features/scan_check/scan_check_controller.dart';
import '../features/scan_check/scan_check_screen.dart';
import '../features/settings/account_settings_screen.dart';
import '../features/settings/limitations_settings_screen.dart';
import '../features/settings/settings_screen.dart';
import '../features/verdict/verdict_screen.dart';

abstract final class AppRoutes {
  static const String scan = '/scan';
  static const String scanner = '/scanner';
  static const String recover = '/recover';
  static const String recovery = '/recovery';
  static const String forum = '/forum';
  static const String settings = '/settings';
  static const String settingsAccount = '/settings/account';
  static const String settingsLimitations = '/settings/limitations';
  static const String verdict = '/verdict';
  static const String verdictFromShare = '/scan/verdict';
  static const String dossier = '/dossier';
  static const String incomingCheck = '/incoming-check';

  static String forumThread(String reportId) =>
      '$forum/${Uri.encodeComponent(reportId)}';
}

final appRouterProvider = Provider<GoRouter>((ref) {
  final router = createAppRouter();
  var disposed = false;

  void syncScannerVisibility() {
    Future<void>.microtask(() {
      if (disposed) return;
      if (router.routerDelegate.currentConfiguration.matches.isEmpty) return;
      final currentPath = router.state.uri.path;
      ref
          .read(scanRouteVisibleProvider.notifier)
          .setVisible(currentPath == AppRoutes.scanner);
    });
  }

  router.routerDelegate.addListener(syncScannerVisibility);
  ref.onDispose(() {
    disposed = true;
    router.routerDelegate.removeListener(syncScannerVisibility);
    router.dispose();
  });
  return router;
});

GoRouter createAppRouter({String initialLocation = AppRoutes.scan}) {
  final rootNavigatorKey = GlobalKey<NavigatorState>(debugLabel: 'root');

  return GoRouter(
    navigatorKey: rootNavigatorKey,
    initialLocation: initialLocation,
    redirect: (context, state) {
      if (state.uri.scheme == 'upi') {
        return AppRoutes.scan;
      }
      return null;
    },
    onException: (context, state, router) {
      router.go(AppRoutes.scan);
    },
    routes: [
      StatefulShellRoute.indexedStack(
        builder: (context, state, navigationShell) {
          return _AppShellScaffold(navigationShell: navigationShell);
        },
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.scan,
                builder: (context, state) => const ScanCheckScreen(),
                routes: [
                  GoRoute(
                    path: 'verdict',
                    parentNavigatorKey: rootNavigatorKey,
                    builder: (context, state) {
                      final args = state.extra is VerdictRouteArgs
                          ? state.extra! as VerdictRouteArgs
                          : null;
                      return VerdictScreen(
                        key: ValueKey(
                          args?.request.txId ??
                              args?.verdict.txId ??
                              'share_verdict',
                        ),
                        args: args,
                      );
                    },
                  ),
                ],
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.forum,
                builder: (context, state) => const ForumScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.settings,
                builder: (context, state) => const SettingsScreen(),
                routes: [
                  GoRoute(
                    path: 'account',
                    parentNavigatorKey: rootNavigatorKey,
                    builder: (context, state) => const AccountSettingsScreen(),
                  ),
                  GoRoute(
                    path: 'limitations',
                    parentNavigatorKey: rootNavigatorKey,
                    builder: (context, state) =>
                        const LimitationsSettingsScreen(),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
      GoRoute(
        path: AppRoutes.scanner,
        parentNavigatorKey: rootNavigatorKey,
        builder: (context, state) => const ScannerScreen(),
      ),
      GoRoute(
        path: AppRoutes.recover,
        redirect: (context, state) => AppRoutes.recovery,
      ),
      GoRoute(
        path: AppRoutes.recovery,
        parentNavigatorKey: rootNavigatorKey,
        builder: (context, state) {
          final args = state.extra is RecoveryRouteArgs
              ? state.extra! as RecoveryRouteArgs
              : null;
          return PostDebitScreen(
            key: ValueKey(
              args != null
                  ? '${args.fromShare}_${args.openSavedCases}_${args.rawText?.hashCode ?? 0}'
                  : 'recovery_manual',
            ),
            initialArgs: args,
          );
        },
      ),
      GoRoute(
        path: '${AppRoutes.forum}/:id',
        parentNavigatorKey: rootNavigatorKey,
        builder: (context, state) {
          final reportId = state.pathParameters['id'] ?? '';
          final initial = state.extra is ForumReport
              ? state.extra! as ForumReport
              : null;
          return ThreadDetailScreen(
            reportId: reportId,
            initialReport: initial,
          );
        },
      ),
      GoRoute(
        path: AppRoutes.incomingCheck,
        parentNavigatorKey: rootNavigatorKey,
        builder: (context, state) => const IncomingCheckScreen(),
      ),
      GoRoute(
        path: AppRoutes.verdict,
        parentNavigatorKey: rootNavigatorKey,
        builder: (context, state) {
          final args = state.extra is VerdictRouteArgs
              ? state.extra! as VerdictRouteArgs
              : null;
          return VerdictScreen(args: args);
        },
      ),
      GoRoute(
        path: AppRoutes.dossier,
        parentNavigatorKey: rootNavigatorKey,
        builder: (context, state) {
          return Dossier1930Screen(
            initialInput: _extractDossierInput(state.extra),
          );
        },
      ),
    ],
  );
}

class _AppShellScaffold extends ConsumerWidget {
  const _AppShellScaffold({required this.navigationShell});

  final StatefulNavigationShell navigationShell;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final index = navigationShell.currentIndex;

    VoidCallback? actionCallback;
    if (index == 0) {
      actionCallback = () {
        ref.read(homeQuickCheckTriggerProvider.notifier).triggerOpen();
      };
    } else if (index == 1) {
      actionCallback = () {
        ref.read(forumComposerTriggerProvider.notifier).triggerOpen();
      };
    }

    return Scaffold(
      extendBody: true,
      body: navigationShell,
      bottomNavigationBar: FloatingPillDock(
        selectedIndex: index,
        onSelected: (nextIndex) {
          navigationShell.goBranch(
            nextIndex,
            initialLocation: nextIndex == index,
          );
        },
        onActionPressed: actionCallback,
      ),
    );
  }
}

DossierInput? _extractDossierInput(Object? extra) {
  if (extra is DossierInput) {
    return extra;
  }
  if (extra is Map) {
    final request = extra['request'];
    final verdict = extra['verdict'];
    if (request is AnalyzeRequest && verdict is RiskVerdict) {
      return DossierInput.fromVerdict(request: request, verdict: verdict);
    }
  }
  return null;
}
