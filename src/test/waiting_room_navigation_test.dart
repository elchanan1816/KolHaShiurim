import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kol_hashiurim/core/app_mode.dart';
import 'package:kol_hashiurim/core/database/database.dart';
import 'package:kol_hashiurim/core/providers/providers.dart';
import 'package:kol_hashiurim/core/router/router.dart';
import 'package:kol_hashiurim/features/waiting_room/waiting_room_providers.dart';
import 'package:kol_hashiurim/features/waiting_room/waiting_room_repository.dart';

import 'helpers/test_log_service.dart';

void main() {
  testWidgets(
    'the kiosk exposes the sender and gates the separate review screen',
    (tester) async {
      final database = AppDatabase.forTesting(NativeDatabase.memory());
      final repository = WaitingRoomRepository(database);
      await tester.runAsync(() => repository.saveSettings(enabled: true));
      final container = ProviderContainer(
        overrides: [
          appModeProvider.overrideWithValue(AppMode.uploader),
          databaseProvider.overrideWithValue(database),
          logServiceProvider.overrideWithValue(TestLogService()),
          authStateProvider.overrideWith(
            (ref) => AuthStateNotifier(ref, enableDevicePolling: false),
          ),
          waitingRoomRepositoryProvider.overrideWithValue(repository),
          waitingRoomSenderBuilderProvider.overrideWithValue(
            (context) => const Text('Sender wizard'),
          ),
          waitingRoomAvailabilityProvider.overrideWith(
            (ref) => Stream.value((enabled: true, reviewerEnabled: true)),
          ),
        ],
      );
      final router = container.read(routerProvider);
      addTearDown(() async {
        router.dispose();
        container.dispose();
        await database.close();
      });
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('שלח שיעור לחדר ההמתנה'), findsOneWidget);

      await tester.tap(find.byTooltip('טיפול בבקשות'));
      await tester.pumpAndSettle();
      expect(find.text('סיסמת מנהל משנה'), findsOneWidget);
      expect(find.text('בקשות בחדר ההמתנה'), findsNothing);

      router.go('/admin');
      await tester.pumpAndSettle();
      expect(router.routeInformationProvider.value.uri.path, '/scan');

      await tester.tap(find.text('שלח שיעור לחדר ההמתנה'));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pumpAndSettle();
      expect(find.text('Sender wizard'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
