import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:kol_hashiurim/core/providers/providers.dart';
import 'package:kol_hashiurim/tray/window_actions.dart';

/// First screen of the uploader program. It scans the connected devices and
/// opens the upload screen as soon as it finds an authorized one.
class ScanScreen extends ConsumerStatefulWidget {
  const ScanScreen({super.key});

  @override
  ConsumerState<ScanScreen> createState() => _ScanScreenState();
}

class _ScanScreenState extends ConsumerState<ScanScreen> {
  Timer? _timer;
  bool _scanning = false;
  int _attempts = 0;

  @override
  void initState() {
    super.initState();
    _scan();
    _timer = Timer.periodic(const Duration(seconds: 2), (_) => _scan());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _scan() async {
    if (_scanning || !mounted) return;
    _scanning = true;
    try {
      await ref
          .read(authStateProvider.notifier)
          .openUploadScreenForConnectedDevice();
    } catch (e, st) {
      ref.read(logServiceProvider).logError('Device scan failed', e, st);
    } finally {
      _scanning = false;
      if (mounted) setState(() => _attempts++);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final notFoundYet = _attempts >= 3;
    return Scaffold(
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(
              width: 64,
              height: 64,
              child: CircularProgressIndicator(strokeWidth: 5),
            ),
            const SizedBox(height: 32),
            Text(
              'מתבצעת סריקה אם מדובר בהתקן מורשה להעלאת שיעור',
              style: theme.textTheme.headlineMedium,
              textAlign: TextAlign.center,
            ),
            if (notFoundYet) ...[
              const SizedBox(height: 16),
              Text(
                'לא נמצא התקן מורשה. חבר את ההתקן ופתח את התוכנה שוב אם הסריקה לא מסתיימת.',
                style: theme.textTheme.titleMedium,
                textAlign: TextAlign.center,
              ),
            ],
            const SizedBox(height: 32),
            OutlinedButton.icon(
              icon: const Icon(Icons.close),
              label: const Text('סגור'),
              onPressed: WindowActions.exitUploader,
            ),
          ],
        ),
      ),
    );
  }
}
