part of 'database.dart';

enum SignInMethod { deviceOnly, passwordOnly, passwordAndDevice }

enum WaitingRoomStatus { pending, publishing, approved, rejected }

class Users extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get name => text().withLength(min: 2, max: 50)();

  TextColumn get additionalInfo => text().nullable()();
  TextColumn get signInMethod =>
      textEnum<SignInMethod>().withDefault(const Constant('deviceOnly'))();
  BoolColumn get isDisabled => boolean().withDefault(const Constant(false))();
}

class UserCredentials extends Table {
  IntColumn get userId => integer().references(Users, #id)();
  TextColumn get username => text().unique()();
  TextColumn get passwordVerifier => text()();

  @override
  Set<Column> get primaryKey => {userId};
}

class Devices extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get userId => integer().references(Users, #id)();

  TextColumn get serialNumber => text().unique()();
  TextColumn get sourcePath => text()();
  BoolColumn get isDisabled => boolean().withDefault(const Constant(false))();
  BoolColumn get restrictSourcePath =>
      boolean().withDefault(const Constant(true))();
}

class Rabbis extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get name => text().unique()();

  TextColumn get targetPath => text()();
}

@DataClassName('UserRabbiPermission')
class UserRabbiPermissions extends Table {
  IntColumn get userId => integer().references(Users, #id)();
  IntColumn get rabbiId => integer().references(Rabbis, #id)();
  TextColumn get specificPath => text().nullable()();
  BoolColumn get canManageFiles =>
      boolean().withDefault(const Constant(false))();

  @override
  Set<Column> get primaryKey => {userId, rabbiId};
}

class Transfers extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get userId => integer().references(Users, #id)();
  TextColumn get sourceFile => text()();
  TextColumn get destinationFile => text()();
  DateTimeColumn get timestamp => dateTime()();
}

@DataClassName('AppSetting')
class AppSettings extends Table {
  IntColumn get id => integer().withDefault(const Constant(1))();
  BoolColumn get convertToMp3 => boolean().withDefault(const Constant(false))();
  IntColumn get mp3Bitrate => integer().withDefault(const Constant(128))();
  BoolColumn get allowDocuments =>
      boolean().withDefault(const Constant(false))();

  /// Argon2id verifier for the admin password. Null means no password is set
  /// and the manager program opens without a lock screen.
  TextColumn get adminPasswordVerifier => text().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

class WaitingRoomRequests extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get rabbiId => integer()();
  TextColumn get relativeTarget => text().nullable()();
  TextColumn get fileName => text()();
  TextColumn get stagedName => text().unique()();
  TextColumn get senderNote => text().nullable()();
  TextColumn get status =>
      textEnum<WaitingRoomStatus>().withDefault(const Constant('pending'))();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get decidedAt => dateTime().nullable()();
  TextColumn get publishedPath => text().nullable().unique()();
}

@DataClassName('WaitingRoomSetting')
class WaitingRoomSettings extends Table {
  IntColumn get id => integer()();
  BoolColumn get enabled => boolean().withDefault(const Constant(false))();
  TextColumn get reviewerPasswordVerifier => text().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}
