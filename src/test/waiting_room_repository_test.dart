import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kol_hashiurim/core/database/database.dart';
import 'package:kol_hashiurim/features/waiting_room/waiting_room_repository.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory root;
  late Directory target;
  late Directory private;
  late File original;
  late AppDatabase database;
  late WaitingRoomRepository repository;
  late int rabbi;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('shiurim-room-');
    target = await Directory(
      p.join(root.path, 'lessons', 'weekly'),
    ).create(recursive: true);
    private = Directory(p.join(root.path, 'private'));
    original = await File(
      p.join(root.path, 'recording.wav'),
    ).writeAsBytes([1, 2, 3]);
    database = AppDatabase.forTesting(NativeDatabase.memory());
    repository = WaitingRoomRepository(database, stagingDirectory: private);
    rabbi = await database.insertRabbi(
      RabbisCompanion.insert(name: 'Rabbi', targetPath: target.parent.path),
    );
  });

  tearDown(() async {
    await database.close();
    await root.delete(recursive: true);
  });

  Future<int> submit({String? folder = 'weekly', String? note}) =>
      repository.createWaitingRoomRequest(
        source: original,
        rabbiId: rabbi,
        fileName: 'class.wav',
        relativeTarget: folder,
        senderNote: note,
      );

  test(
    'submission is private and concurrent approvals publish only one copy',
    () async {
      await expectLater(submit(), throwsStateError);
      await repository.saveSettings(enabled: true);
      final existing = await File(
        p.join(target.path, 'class.wav'),
      ).writeAsBytes([9]);
      final id = await submit(note: ' Details for the reviewer ');
      expect(
        (await repository.listRequests()).single.senderNote,
        'Details for the reviewer',
      );
      expect(await target.list().length, 1);
      final preview = await repository.openPreview(id);
      expect(
        p.isWithin(await private.resolveSymbolicLinks(), preview.path),
        isTrue,
      );
      expect(await preview.readAsBytes(), [1, 2, 3]);

      final paths = await Future.wait([
        repository.approve(id),
        repository.approve(id),
      ]);
      expect(paths.first, paths.last);
      expect(p.basename(paths.first), 'class (2).wav');
      expect(await File(paths.first).readAsBytes(), [1, 2, 3]);
      expect(await existing.readAsBytes(), [9]);
      expect(await target.list().length, 2);
      expect(await preview.exists(), isFalse);
      expect(await original.exists(), isTrue);
      expect(await repository.listRequests(), isEmpty);
    },
  );

  test('reject removes only the staged copy', () async {
    await repository.saveSettings(enabled: true);
    final id = await submit();
    final preview = await repository.openPreview(id);
    await repository.reject(id);
    expect(await preview.exists(), isFalse);
    expect(await original.readAsBytes(), [1, 2, 3]);
    expect(await target.list().isEmpty, isTrue);
    expect(await repository.listRequests(), isEmpty);
    await expectLater(repository.approve(id), throwsStateError);
  });

  test(
    'approval resumes after the final file was placed but SQLite was not updated',
    () async {
      await repository.saveSettings(enabled: true);
      final id = await submit();
      final preview = await repository.openPreview(id);
      final finalPath = p.join(
        await target.resolveSymbolicLinks(),
        'class.wav',
      );
      await preview.copy(finalPath);
      await (database.update(
        database.waitingRoomRequests,
      )..where((row) => row.id.equals(id))).write(
        WaitingRoomRequestsCompanion(
          status: const Value(WaitingRoomStatus.publishing),
          publishedPath: Value(finalPath),
        ),
      );

      expect(await repository.approve(id), finalPath);
      expect(await target.list().length, 1);
      expect(await preview.exists(), isFalse);
      expect(await repository.listRequests(), isEmpty);
    },
  );

  test(
    'submission rejects unsafe folders and a publicly exposed staging directory',
    () async {
      await repository.saveSettings(enabled: true);
      await expectLater(submit(folder: '../'), throwsArgumentError);
      await expectLater(submit(folder: 'C:\\outside'), throwsArgumentError);
      final exposed = WaitingRoomRepository(
        database,
        stagingDirectory: Directory(p.join(target.path, 'staging')),
      );
      await expectLater(
        exposed.createWaitingRoomRequest(
          source: original,
          rabbiId: rabbi,
          fileName: 'class.wav',
          relativeTarget: 'weekly',
        ),
        throwsStateError,
      );
      expect(await repository.listRequests(), isEmpty);
      expect(await File(p.join(target.path, 'class.wav')).exists(), isFalse);
    },
  );

  test(
    'a separate reviewer password can grant and revoke decision access',
    () async {
      const password = 'סיסמת בדיקה נפרדת וארוכה';
      await repository.saveSettings(enabled: true, reviewerPassword: password);
      final id = await submit();
      expect(await repository.signInReviewer('wrong'), isNull);
      final access = (await repository.signInReviewer(password))!;
      expect((await repository.listRequests(reviewer: access)).single.id, id);
      await repository.saveSettings(
        enabled: false,
        clearReviewerPassword: true,
      );
      expect(await repository.reviewerAccessIsCurrent(access), isFalse);
      await expectLater(
        repository.reject(id, reviewer: access),
        throwsStateError,
      );
      await repository.reject(id);
    },
  );
}
