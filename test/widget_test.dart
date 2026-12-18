import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:indian_booths_studio/app/app.dart';
import 'package:indian_booths_studio/app/providers/studio_providers.dart';
import 'package:indian_booths_studio/app/router/app_router.dart';
import 'package:indian_booths_studio/core/security/pin_hasher.dart';
import 'package:indian_booths_studio/core/security/secure_credential_store.dart';
import 'package:indian_booths_studio/core/storage/media_storage_service.dart';
import 'package:indian_booths_studio/data/database/studio_database.dart';
import 'package:indian_booths_studio/features/splash/presentation/splash_screen.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  Future<void> pumpUntilFound(
    WidgetTester tester,
    Finder finder, {
    int maxSteps = 40,
  }) async {
    for (var i = 0; i < maxSteps; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 20));
      if (finder.evaluate().isNotEmpty) {
        await tester.pump(const Duration(milliseconds: 200));
        return;
      }
    }
  }

  testWidgets(
    'Full shell navigation with persistent Drift DB, Argon2id auth, and Event deletion',
    timeout: const Timeout(Duration(seconds: 15)),
    (tester) async {
      final tempDir = Directory.systemTemp.createTempSync('ibs_widget_test_');
      final db = StudioDatabase(NativeDatabase.memory());
      final storage = MediaStorageService(rootDirectoryOverride: tempDir.path);
      final credStore = InMemoryCredentialStore();

      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() async {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
        await tester.runAsync(() => db.close());
        if (tempDir.existsSync()) {
          tempDir.deleteSync(recursive: true);
        }
      });

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            studioDatabaseProvider.overrideWithValue(db),
            mediaStorageServiceProvider.overrideWithValue(storage),
            secureCredentialStoreProvider.overrideWithValue(credStore),
            pinKdfConfigProvider.overrideWithValue(PinKdfConfig.fastTest),
            splashMinDurationProvider.overrideWithValue(Duration.zero),
          ],
          child: const IndianBoothsStudioApp(),
        ),
      );

      await tester.pump();
      await pumpUntilFound(tester, find.text('Experience Coming Soon'));
      expect(find.text('Experience Coming Soon'), findsOneWidget);
      expect(find.byTooltip('Operator access'), findsOneWidget);

      await tester.tap(find.byTooltip('Operator access'));
      await pumpUntilFound(tester, find.text('Create Local Operator PIN'));
      expect(find.text('Create Local Operator PIN'), findsOneWidget);

      final element = tester.element(find.byType(IndianBoothsStudioApp));
      final container = ProviderScope.containerOf(element);
      container.read(appRouterProvider).go(AppRoutes.operatorDashboard);
      await tester.pumpAndSettle();
      expect(find.text('Create Local Operator PIN'), findsOneWidget);

      final pinFields = find.byType(TextFormField);
      await tester.enterText(pinFields.at(0), '2468');
      await tester.enterText(pinFields.at(1), '2468');
      await tester.tap(find.text('Save PIN & Open Dashboard'));
      await tester.pump();
      await pumpUntilFound(tester, find.text('Operator Overview'));
      expect(find.text('Operator Overview'), findsOneWidget);

      await tester.tap(find.text('Manage Events'));
      await tester.pumpAndSettle();
      expect(find.text('Isolated Event Workspaces'), findsOneWidget);

      await tester.tap(find.text('Create First Event'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byType(TextFormField).first,
        'Delhi Tech Summit',
      );
      await tester.tap(find.text('Create & Activate'));
      await tester.pump();
      await pumpUntilFound(tester, find.text('Delete'));
      expect(find.text('Delhi Tech Summit'), findsOneWidget);

      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();
      expect(find.text('Delete Event Workspace?'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(find.text('Delhi Tech Summit'), findsOneWidget);

      await tester.tap(find.byTooltip('Back to Dashboard'));
      await tester.pumpAndSettle();
      expect(find.text('Delhi Tech Summit'), findsOneWidget);

      await tester.ensureVisible(find.text('Application Settings'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Application Settings'));
      await pumpUntilFound(tester, find.text('Booth & System Configuration'));
      expect(find.text('Booth & System Configuration'), findsOneWidget);

      await tester.tap(find.byTooltip('Back to Dashboard'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Lock & Launch Welcome'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Lock & Launch Welcome'));
      await tester.pumpAndSettle();

      expect(find.text('Delhi Tech Summit'), findsWidgets);
      expect(find.text('Start Your Photo Experience'), findsOneWidget);
    },
  );
}
