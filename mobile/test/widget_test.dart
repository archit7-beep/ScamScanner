import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scam_scanner/data/repositories/repository_providers.dart';
import 'package:scam_scanner/features/scan_check/scan_check_screen.dart';
import 'package:scam_scanner/main.dart';

import 'helpers/fake_fraud_repository.dart';

class _StubQrScanGateway implements QrScanGateway {
  @override
  Widget buildCameraPreview({
    required void Function(String rawValue) onQrDetected,
    required bool isActive,
  }) {
    return Center(
      child: Text(isActive ? 'Camera Preview Active' : 'Camera Preview Paused'),
    );
  }

  @override
  Future<void> setCameraActive(bool active) async {}

  @override
  Future<String?> pickAndDecodeGalleryQr() async => null;

  @override
  Future<String?> decodeImageFile(String path) async => null;

  @override
  Future<String?> retrieveLostGalleryQr() async => null;

  @override
  void dispose() {}
}

void main() {
  testWidgets('App shell renders 3 bottom nav tabs and switches cleanly', (
    WidgetTester tester,
  ) async {
    FlutterSecureStorage.setMockInitialValues({});

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          qrScanGatewayProvider.overrideWithValue(_StubQrScanGateway()),
          fraudRepositoryProvider.overrideWithValue(FakeFraudRepository()),
        ],
        child: const UpiShieldApp(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('floating_pill_dock')), findsOneWidget);
    expect(find.byKey(const Key('dock_tab_home')), findsOneWidget);
    expect(find.byKey(const Key('dock_tab_forum')), findsOneWidget);
    expect(find.byKey(const Key('dock_tab_settings')), findsOneWidget);
    expect(find.text('What are we checking?'), findsOneWidget);
    expect(find.byKey(const Key('home_tile_scan_qr')), findsOneWidget);

    await tester.tap(find.byKey(const Key('dock_tab_forum')));
    await tester.pumpAndSettle();
    expect(find.text('Forum'), findsOneWidget);

    await tester.tap(find.byKey(const Key('dock_tab_settings')));
    await tester.pumpAndSettle();

    expect(find.text('Data & Protection'), findsOneWidget);
    expect(find.text('API & Data Source'), findsNothing);
    expect(find.text('Mock Mode · Offline demo data'), findsNothing);
  });
}
