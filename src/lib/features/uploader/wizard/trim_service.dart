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

/// Creates the trimmed copy next to the original and returns it. The
/// original file is never modified.
Future<File> createTrimmedCopy({
  required File original,
  required Duration cutStart,
  required Duration cutEnd,
  required Duration? total,
  ProcessRunner? runner,
}) async {
  final outputPath = trimmedCopyPath(original.path);
  final arguments = buildTrimArguments(
    inputPath: original.path,
    outputPath: outputPath,
    cutStart: cutStart,
    cutEnd: cutEnd,
    total: total,
  );
  final run = runner ?? runProcess;
  final result = await run(
    ffmpegExecutable(),
    arguments,
    timeout: const Duration(minutes: 10),
  );
  final output = File(outputPath);
  if (result.exitCode != 0 || !await output.exists()) {
    throw Exception('Trimming failed (exit code ${result.exitCode}).');
  }
  return output;
}
