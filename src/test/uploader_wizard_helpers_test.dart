import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kol_hashiurim/features/uploader/wizard/name_helpers.dart';
import 'package:kol_hashiurim/features/uploader/wizard/trim_service.dart';
import 'package:kol_hashiurim/services/file_service.dart' show ProcessRunner;

void main() {
  group('trim arguments', () {
    test('formats ffmpeg time', () {
      expect(
        formatFfmpegTime(const Duration(hours: 1, minutes: 2, seconds: 3)),
        '01:02:03.000',
      );
      expect(
        formatFfmpegTime(const Duration(milliseconds: 1500)),
        '00:00:01.500',
      );
    });

    test('builds start and end cut without re-encoding', () {
      final args = buildTrimArguments(
        inputPath: 'in.mp3',
        outputPath: 'out.mp3',
        cutStart: const Duration(seconds: 10),
        cutEnd: const Duration(seconds: 20),
        total: const Duration(minutes: 1),
      );
      expect(args, [
        '-y',
        '-ss',
        '00:00:10.000',
        '-i',
        'in.mp3',
        '-t',
        '00:00:30.000',
        '-c',
        'copy',
        'out.mp3',
      ]);
    });

    test('rejects a trim that leaves nothing', () {
      expect(
        () => buildTrimArguments(
          inputPath: 'in.mp3',
          outputPath: 'out.mp3',
          cutStart: const Duration(seconds: 40),
          cutEnd: const Duration(seconds: 20),
          total: const Duration(minutes: 1),
        ),
        throwsArgumentError,
      );
    });

    test('needs the length to trim the end', () {
      expect(
        () => buildTrimArguments(
          inputPath: 'in.mp3',
          outputPath: 'out.mp3',
          cutStart: Duration.zero,
          cutEnd: const Duration(seconds: 5),
          total: null,
        ),
        throwsArgumentError,
      );
    });

    test('trimmed copy sits next to the original', () {
      final path = trimmedCopyPath(
        '${Directory.systemTemp.path}${Platform.pathSeparator}a.mp3',
      );
      expect(path.endsWith('a - \u05d7\u05ea\u05d5\u05da.mp3'), isTrue);
    });
  });

  group('trimmed copy', () {
    late Directory dir;

    setUp(() => dir = Directory.systemTemp.createTempSync('trim_test_'));
    tearDown(() => dir.deleteSync(recursive: true));

    ProcessRunner fakeRunner({int exitCode = 0, bool writeOutput = true}) {
      return (executable, arguments, {timeout}) async {
        if (writeOutput) {
          File(arguments.last).writeAsStringSync('cut');
        }
        return ProcessResult(1, exitCode, '', '');
      };
    }

    test('a second trim gets a free name and keeps the first', () async {
      final original = File('${dir.path}${Platform.pathSeparator}a.mp3')
        ..writeAsStringSync('audio');
      final first = await createTrimmedCopy(
        original: original,
        cutStart: const Duration(seconds: 1),
        cutEnd: Duration.zero,
        total: null,
        runner: fakeRunner(),
      );
      final second = await createTrimmedCopy(
        original: original,
        cutStart: const Duration(seconds: 2),
        cutEnd: Duration.zero,
        total: null,
        runner: fakeRunner(),
      );
      expect(first.path, isNot(second.path));
      expect(first.existsSync(), isTrue);
      expect(second.existsSync(), isTrue);
      expect(original.readAsStringSync(), 'audio');
    });

    test('a failed cut leaves no partial file', () async {
      final original = File('${dir.path}${Platform.pathSeparator}b.mp3')
        ..writeAsStringSync('audio');
      await expectLater(
        createTrimmedCopy(
          original: original,
          cutStart: const Duration(seconds: 1),
          cutEnd: Duration.zero,
          total: null,
          runner: fakeRunner(exitCode: 1),
        ),
        throwsException,
      );
      expect(dir.listSync().length, 1);
    });
  });

  group('name helpers', () {
    test('next lesson number', () {
      expect(nextLessonNumber(['03- x.mp3', '12- y.mp3', 'other.mp3']), 13);
      expect(nextLessonNumber([]), 1);
    });

    test('available file name keeps a free name', () {
      expect(availableFileName(['a.mp3'], 'b.mp3'), 'b.mp3');
      expect(availableFileName([], 'a.mp3'), 'a.mp3');
    });

    test('available file name bumps a leading lesson number', () {
      expect(
        availableFileName(['01- a.mp3', '02- b.mp3'], '02- b.mp3'),
        '3- b.mp3',
      );
    });

    test('available file name suffixes unnumbered clashes', () {
      expect(availableFileName(['a.mp3'], 'a.mp3'), 'a (2).mp3');
      expect(
        availableFileName(['a.mp3', 'a (2).mp3'], 'a.mp3'),
        'a (3).mp3',
      );
      // Case-insensitive, like the Windows file system.
      expect(availableFileName(['A.mp3'], 'a.mp3'), 'a (2).mp3');
    });

    test('insert piece at the cursor with spaces', () {
      final result = insertPiece('ab cd', 2, 2, 'X');
      expect(result.text, 'ab X cd');
      final atEnd = insertPiece('ab', 2, 2, 'X');
      expect(atEnd.text, 'ab X');
      final empty = insertPiece('', 0, 0, 'X');
      expect(empty.text, 'X');
      expect(empty.cursor, 1);
    });
  });
}
