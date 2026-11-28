import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:kol_hashiurim/core/providers/providers.dart';
import 'package:kol_hashiurim/models/device_info.dart';

class RemovableSourcePicker extends ConsumerWidget {
  const RemovableSourcePicker({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return ref
        .watch(connectedDevicesProvider)
        .when(
          loading: () => const CircularProgressIndicator(),
          error: (_, __) => const Text('אירעה שגיאה בזיהוי ההתקנים.'),
          data: (devices) {
            if (devices.isEmpty) {
              return const Text('חבר התקן נשלף שממנו יועלו השיעורים.');
            }
            return DropdownButton<ConnectedDeviceInfo>(
              hint: const Text('בחר התקן להעלאת שיעורים'),
              items: devices
                  .map(
                    (device) => DropdownMenuItem(
                      value: device,
                      child: Text(
                        '${device.mountPath} (${device.serialNumber})',
                      ),
                    ),
                  )
                  .toList(),
              onChanged: (source) async {
                if (source == null) return;
                final selected = await ref
                    .read(authStateProvider.notifier)
                    .selectRemovableSource(source);
                if (!selected && context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('ההתקן אינו זמין. חבר אותו ונסה שוב.'),
                    ),
                  );
                }
              },
            );
          },
        );
  }
}
