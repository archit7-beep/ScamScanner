import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'core/share/shared_intake_coordinator.dart';
import 'core/theme/app_theme.dart';
import 'router/app_router.dart';

void main() {
  runApp(
    const ProviderScope(
      child: UpiShieldApp(),
    ),
  );
}

class UpiShieldApp extends ConsumerStatefulWidget {
  const UpiShieldApp({super.key});

  @override
  ConsumerState<UpiShieldApp> createState() => _UpiShieldAppState();
}

class _UpiShieldAppState extends ConsumerState<UpiShieldApp> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      // Ensure GoRouter is mounted inside MaterialApp.router before consuming initial share.
      ref.read(sharedIntakeCoordinatorProvider.notifier).start();
    });
  }

  @override
  Widget build(BuildContext context) {
    final router = ref.watch(appRouterProvider);

    return MaterialApp.router(
      title: 'ScamScanner',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.carbon(),
      routerConfig: router,
    );
  }
}
