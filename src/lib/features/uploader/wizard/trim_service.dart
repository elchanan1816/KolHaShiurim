import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:kol_hashiurim/services/file_service.dart' show ProcessRunner;
import 'package:kol_hashiurim/services/process_runner.dart';
import 'package:kol_hashiurim/utils/ffmpeg_locator.dart';

/// Formats a duration as HH:MM:SS.mmm for ffmpeg.
String formatFfmpegTime(Duration duration) {
  final totalMs = duration.inMilliseconds;
  final totalSeconds = totalMs ~/ 1000;
  final millis = totalMs % 1000;
  final hours = totalSeconds ~/ 3600;
  final minutes = (totalSeconds % 3600) ~/ 60;
  final seconds = totalSeconds % 60;
  String two(int v) => v.toString().padLeft(2, '0');
  return '${two(hours)}:${two(minutes)}:${two(seconds)}.'
      '${millis.toString().padLeft(3, '0')}';
}

/// Path of the trimmed copy, next to the original ("name - חתוך.ext").
String trimmedCopyPath(String originalPath) {
  final dir = p.dirname(originalPath);
  final base = p.basenameWithoutExtension(originalPath);
  final ext = p.extension(originalPath);
  return p.join(dir, '$base - \u05d7\u05ea\u05d5\u05da$ext');
}

/// ffmpeg arguments that keep the audio between [cutStart] from the start and
/// [cutEnd] from the end of a file that is [total] long, without re-encoding.
List<String> buildTrimArguments({
  required String inputPath,
  required String outputPath,
  required Duration cutStart,
  required Duration cutEnd,
  required Duration? total,
}) {
  if (cutStart < Duration.zero || cutEnd < Duration.zero) {
    throw ArgumentError('Trim values cannot be negative.');
  }
  Duration? keep;
  if (total != null) {
    keep = total - cutStart - cutEnd;
    if (keep <= Duration.zero) {
      throw ArgumentError('Nothing is left after trimming.');
    }
  } else if (cutEnd > Duration.zero) {
    throw ArgumentError('The file length is needed to trim the end.');
  }
  return [
    '-y',
    '-ss',
    formatFfmpegTime(cutStart),
    '-i',
    inputPath,
    if (keep != null) ...['-t', formatFfmpegTime(keep)],
    '-c',
    'copy',
    outputPath,
  ];
}

/// First free path for the trimmed copy: "name - חתוך.ext", then
/// "name - חתוך (2).ext" and so on, so an earlier copy is never overwritten.
String freeTrimmedCopyPath(String originalPath, {bool Function(String)? exists}) {
  final taken = exists ?? (String path) => File(path).existsSync();
  final first = trimmedCopyPath(originalPath);
  if (!taken(first)) return first;
  final dir = p.dirname(first);
  final ext = p.extension(first);
  final base = p.basenameWithoutExtension(first);
  var index = 2;
  while (true) {
    final candidate = p.join(dir, '$base ($index)$ext');
    if (!taken(candidate)) return candidate;
    index++;
  }
}

/// Creates the trimmed copy next to the original and returns it. The
/// original file is never modified. The cut is written to a temporary file
/// first and renamed only after ffmpeg succeeded, so a failure leaves no
/// partial file on the device.
Future<File> createTrimmedCopy({
  required File original,
  required Duration cutStart,
  required Duration cutEnd,
  required Duration? total,
  ProcessRunner? runner,
}) async {
  final outputPath = freeTrimmedCopyPath(original.path);
  final tempPath = p.join(
    p.dirname(outputPath),
    '.trim-${DateTime.now().microsecondsSinceEpoch}${p.extension(outputPath)}',
  );
  final arguments = buildTrimArguments(
    inputPath: original.path,
    outputPath: tempPath,
    cutStart: cutStart,
    cutEnd: cutEnd,
    total: total,
  );
  final run = runner ?? runProcess;
  final temp = File(tempPath);
  try {
    final result = await run(
      ffmpegExecutable(),
      arguments,
      timeout: const Duration(minutes: 10),
    );
    if (result.exitCode != 0 || !await temp.exists()) {
      throw Exception('Trimming failed (exit code ${result.exitCode}).');
    }
    return await temp.rename(outputPath);
  } catch (_) {
    try {
      if (await temp.exists()) await temp.delete();
    } catch (_) {
      // Best effort cleanup of the partial file.
    }
    rethrow;
  }
}
