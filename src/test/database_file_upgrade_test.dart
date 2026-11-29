import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kol_hashiurim/core/database/database.dart';
import 'package:path/path.dart' as p;

Future<AppDatabase> createLegacyDatabase(
  Directory directory, {
  int version = 5,
}) async {
  final database = AppDatabase.forTesting(
    NativeDatabase(
      File(p.join(directory.path, 'torah_shiurim.sqlite')),
      setup: (database) => database.execute('PRAGMA journal_mode=WAL;'),
    ),
  );
  await database.getAllUsers();
  await database.customStatement('DROP TABLE waiting_room_requests');
  await database.customStatement('DROP TABLE waiting_room_settings');
  await database.customStatement('DROP TABLE user_credentials');
  await database.customStatement(
    'ALTER TABLE users DROP COLUMN sign_in_method',
  );
  await database.customStatement('ALTER TABLE users DROP COLUMN is_disabled');
  await database.customStatement('ALTER TABLE devices DROP COLUMN is_disabled');
  await database.customStatement(
    'ALTER TABLE devices DROP COLUMN restrict_source_path',
  );
  await database.customStatement(
    'ALTER TABLE user_rabbi_permissions DROP COLUMN can_manage_files',
  );
  await database.customStatement(
    'ALTER TABLE app_settings DROP COLUMN allow_documents',
  );
  await database.customStatement(
    'ALTER TABLE app_settings DROP COLUMN admin_password_verifier',
  );
  if (version == 5) {
    await database.customStatement(
      "ALTER TABLE devices ADD COLUMN mount_path TEXT NOT NULL DEFAULT 'E:'",
    );
  }
  await database.customStatement(
    "INSERT INTO users (id, name, additional_info) VALUES (1, 'Old user', 'note')",
  );
  await database.customStatement(
    "INSERT INTO devices (user_id, serial_number, source_path) "
    "VALUES (1, 'OLD-DEVICE', 'recordings')",
  );
  await database.customStatement(
    "INSERT INTO rabbis (id, name, target_path) VALUES (1, 'Rabbi', 'D:/lessons')",
  );
  await database.customStatement(
    "INSERT INTO user_rabbi_permissions (user_id, rabbi_id, specific_path) "
    "VALUES (1, 1, '[\"weekly\"]')",
  );
  await database.customStatement(
    "INSERT INTO transfers (user_id, source_file, destination_file, timestamp) "
    "VALUES (1, 'source.mp3', 'D:/lessons/target.mp3', 1)",
  );
  await database.customStatement(
    'INSERT INTO app_settings (id, convert_to_mp3, mp3_bitrate) '
    'VALUES (1, 1, 192)',
  );
  await database.customStatement('PRAGMA user_version = $version');
  return database;
}

void main() {
  final previousWarningSetting =
      driftRuntimeOptions.dontWarnAboutMultipleDatabases;
  setUpAll(() {
    // These tests intentionally open separate connections to preserve a WAL.
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  });
  tearDownAll(() {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = previousWarningSetting;
  });

  test(
    'opens and upgrades the legacy database without losing its data',
    () async {
      final directory = await Directory.systemTemp.createTemp('shiurim-db-');
      final legacy = await createLegacyDatabase(directory);
      final database = AppDatabase.forDirectory(directory);
      try {
        final signIn = (await database.findDeviceOnlySignIn('OLD-DEVICE'))!;
        expect(signIn.user.name, 'Old user');
        expect(signIn.user.signInMethod, SignInMethod.deviceOnly);
        expect(signIn.user.isDisabled, isFalse);
        expect(signIn.device.isDisabled, isFalse);
        expect(signIn.device.sourcePath, 'recordings');
        expect(signIn.device.restrictSourcePath, isTrue);
        expect((await database.getAppSettings()).mp3Bitrate, 192);
        expect((await database.getAppSettings()).convertToMp3, isTrue);
        expect((await database.watchAllRabbis().first).single.name, 'Rabbi');
        expect(
          (await database.getPermissionsForUser(1)).single.specificPath,
          '["weekly"]',
        );
        expect(
          (await database
                  .customSelect('SELECT source_file FROM transfers')
                  .get())
              .single
              .read<String>('source_file'),
          'source.mp3',
        );
        expect(
          (await database.customSelect('PRAGMA user_version').getSingle())
              .read<int>('user_version'),
          10,
        );
        expect(
          File(p.join(directory.path, 'torah_shiurim.sqlite')).existsSync(),
          isTrue,
        );
        expect(
          File(p.join(directory.path, 'kol_hashiurim.sqlite')).existsSync(),
          isFalse,
        );
      } finally {
        await database.close();
        await legacy.close();
        await directory.delete(recursive: true);
      }
    },
  );

  test('upgrades v6 and retains the grant with upload-only access', () async {
    final directory = await Directory.systemTemp.createTemp('shiurim-db-');
    final legacy = await createLegacyDatabase(directory, version: 6);
    final database = AppDatabase.forDirectory(directory);
    try {
      final permission =
          (await database.watchPermissionsForUser(1).first).single;
      expect(permission.specificPaths, ['weekly']);
      expect(permission.canManageFiles, isFalse);
      expect(await database.select(database.userCredentials).get(), isEmpty);
      expect(await database.findDeviceOnlySignIn('OLD-DEVICE'), isNotNull);
    } finally {
      await database.close();
      await legacy.close();
      await directory.delete(recursive: true);
    }
  });

  test('prefers an existing database under the current filename', () async {
    final directory = await Directory.systemTemp.createTemp('shiurim-db-');
    final firstOpen = AppDatabase.forDirectory(directory);
    await firstOpen.getAllUsers();
    await firstOpen.customStatement(
      "INSERT INTO users (name) VALUES ('Current user')",
    );
    await firstOpen.close();
    final legacy = await createLegacyDatabase(directory);
    final current = AppDatabase.forDirectory(directory);
    try {
      expect((await current.getAllUsers()).single.name, 'Current user');
    } finally {
      await current.close();
      await legacy.close();
      await directory.delete(recursive: true);
    }
  });

  test('creates the current filename for a fresh installation', () async {
    final directory = await Directory.systemTemp.createTemp('shiurim-db-');
    final database = AppDatabase.forDirectory(directory);
    try {
      expect(await database.getAllUsers(), isEmpty);
      expect(
        File(p.join(directory.path, 'kol_hashiurim.sqlite')).existsSync(),
        isTrue,
      );
      expect(
        File(p.join(directory.path, 'torah_shiurim.sqlite')).existsSync(),
        isFalse,
      );
    } finally {
      await database.close();
      await directory.delete(recursive: true);
    }
  });

  test(
    'opening a v7 database adds the waiting room and keeps existing users',
    () async {
      final directory = await Directory.systemTemp.createTemp('shiurim-db-');
      final old = AppDatabase.forDirectory(directory);
      await old.insertUser(UsersCompanion.insert(name: 'V7 user'));
      await old.customStatement('DROP TABLE waiting_room_requests');
      await old.customStatement('DROP TABLE waiting_room_settings');
      await old.customStatement(
        'ALTER TABLE app_settings DROP COLUMN allow_documents',
      );
      await old.customStatement(
        'ALTER TABLE app_settings DROP COLUMN admin_password_verifier',
      );
      await old.customStatement('PRAGMA user_version = 7');
      await old.close();
      final upgraded = AppDatabase.forDirectory(directory);
      try {
        expect((await upgraded.getAllUsers()).single.name, 'V7 user');
        expect(
          await upgraded.select(upgraded.waitingRoomRequests).get(),
          isEmpty,
        );
        expect(
          await upgraded.select(upgraded.waitingRoomSettings).get(),
          isEmpty,
        );
      } finally {
        await upgraded.close();
        await directory.delete(recursive: true);
      }
    },
  );
}
