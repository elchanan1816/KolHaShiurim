import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:kol_hashiurim/core/providers/providers.dart';
import 'package:kol_hashiurim/features/waiting_room/waiting_room_repository.dart';

const waitingRoomSubmitPath = '/waiting-room-submit';
const waitingRoomReviewPath = '/waiting-room-review';

final waitingRoomRepositoryProvider = Provider<WaitingRoomRepository>((ref) {
  return WaitingRoomRepository(ref.watch(databaseProvider));
});

/// The sender wizard registers its screen at the application root.
final waitingRoomSenderBuilderProvider = Provider<WidgetBuilder?>(
  (ref) => null,
);

typedef WaitingRoomAvailability = ({bool enabled, bool reviewerEnabled});

final waitingRoomAvailabilityProvider =
    StreamProvider.autoDispose<WaitingRoomAvailability>((ref) async* {
      final repository = ref.watch(waitingRoomRepositoryProvider);
      Future<WaitingRoomAvailability> load() async {
        final settings = await repository.getSettings();
        return (
          enabled: settings.enabled,
          reviewerEnabled: settings.reviewerPasswordVerifier != null,
        );
      }

      yield await load();
      // The manager and uploader use separate connections and processes.
      yield* Stream.periodic(
        const Duration(seconds: 3),
      ).asyncMap((_) => load()).distinct();
    });
