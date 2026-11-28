import 'dart:io';

import 'package:path/path.dart' as p;

/// Returns the ffmpeg executable to run: the copy bundled next to the
/// application executable when it exists, otherwise `ffmpeg` from PATH.
String ffmpegExecutable() {
  try {
    final bundled = p.join(
      p.dirname(Platform.resolvedExecutable),
      Platform.isWindows ? 'ffmpeg.exe' : 'ffmpeg',
    );
    if (File(bundled).existsSync()) {
      return bundled;
    }
  } catch (_) {
    // Fall back to PATH.
  }
  return 'ffmpeg';
}
