import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scam_scanner/core/config/app_preferences_provider.dart';
import 'package:scam_scanner/core/theme/app_theme.dart';
import 'package:scam_scanner/features/settings/limitations_settings_screen.dart';
import 'package:scam_scanner/features/settings/settings_screen.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
  });

  testWidgets('Limitations sub-screen renders compliance and non-auto-filing notes', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: AppTheme.light(),
          home: const LimitationsSettingsScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Safety Guardrails & Limitations'), findsWidgets);
    expect(find.textContaining('NPCI/UPI/OC-234/2026-27'), findsOneWidget);
    expect(find.textContaining('Non-Auto-Filing 1930 Packet'), findsOneWidget);
    expect(
      find.textContaining('You must still submit it manually via 1930'),
      findsOneWidget,
    );
  });

  testWidgets(
    'Settings main screen omits API & Data Source and Google Sign-In, and toggles preferences cleanly',
    (WidgetTester tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            cachedShareCleanerProvider.overrideWithValue(
              () async => const CacheClearSummary(filesDeleted: 3, bytesFreed: 4096),
            ),
          ],
          child: MaterialApp(
            theme: AppTheme.light(),
            home: const SettingsScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Continue with Google'), findsNothing);
      expect(find.byKey(const Key('settings_row_api')), findsNothing);
      expect(find.text('API & Data Source'), findsNothing);
      expect(find.text('Create Profile'), findsOneWidget);
      expect(find.text('Manage'), findsOneWidget);

      final hapticsSwitch = find.byKey(const Key('settings_haptics_switch'));
      await tester.scrollUntilVisible(
        hapticsSwitch,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(hapticsSwitch);
      await tester.pumpAndSettle();
      await tester.tap(hapticsSwitch);
      await tester.pumpAndSettle();

      final clearRow = find.byKey(const Key('settings_clear_cache_row'));
      await tester.scrollUntilVisible(
        clearRow,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(clearRow);
      await tester.pumpAndSettle();
      await tester.tap(clearRow);
      await tester.pumpAndSettle();
      expect(find.text('Cleared 3 cached file(s) (4.0 KB).'), findsOneWidget);
    },
  );
}
