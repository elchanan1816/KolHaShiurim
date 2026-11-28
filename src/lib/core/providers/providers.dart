import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:kol_hashiurim/core/app_mode.dart';
import 'package:kol_hashiurim/core/database/database.dart';
import 'package:kol_hashiurim/models/app_user.dart';
import 'package:kol_hashiurim/services/device_service.dart';
import 'package:kol_hashiurim/services/file_service.dart';
import 'package:kol_hashiurim/services/log_service.dart';
import 'package:kol_hashiurim/models/device_info.dart';
import 'package:kol_hashiurim/tray/window_actions.dart';
import 'package:window_manager/window_manager.dart';

final databaseProvider = Provider<AppDatabase>((_) => AppDatabase());

final logServiceProvider = Provider<LogService>((_) => LogService());

final deviceServiceProvider = Provider<DeviceService>((ref) {
  final logService = ref.watch(logServiceProvider);
  final deviceService = DeviceService(logService);
  ref.onDispose(() => deviceService.dispose());
  return deviceService;
});

final fileServiceProvider = Provider<FileService>((ref) {
  final logService = ref.watch(logServiceProvider);
  return FileService(logService);
});

final connectedDevicesProvider = StreamProvider<List<ConnectedDeviceInfo>>((
  ref,
) {
  return ref.watch(deviceServiceProvider).watchConnectedDevices();
});

final authStateProvider =
    StateNotifierProvider<AuthStateNotifier, AppUserState>((ref) {
      // Only the uploader program watches the devices (to log out when the
      // device is unplugged). The manager program no longer opens the upload
      // screen by itself when a device is plugged in.
      final isUploader = ref.read(appModeProvider) == AppMode.uploader;
      return AuthStateNotifier(ref, enableDevicePolling: isUploader);
    });

class AuthStateNotifier extends StateNotifier<AppUserState> {
  final Ref _ref;
  late final LogService _logService;
  late final DeviceService _deviceService;

  AuthStateNotifier(this._ref, {bool enableDevicePolling = true})
    : super(const AppUserState.loggedOut()) {
    _logService = _ref.read(logServiceProvider);
    _deviceService = _ref.read(deviceServiceProvider);
    if (enableDevicePolling) {
      _listenForDevices();

      _deviceService.startPolling();
      _logService.logInfo('Application started, device polling initiated.');
    }
  }

  void _listenForDevices() {
    _ref.listen<
      AsyncValue<List<ConnectedDeviceInfo>>
    >(connectedDevicesProvider, (_, asyncValue) {
      asyncValue.when(
        data: (List<ConnectedDeviceInfo> devices) async {
          if (state.isAdmin) {
            return;
          }

          state.whenOrNull(
            user: (user, device, mountPath) {
              final stillConnected = devices.any(
                (d) => d.serialNumber == device.serialNumber,
              );
              if (!stillConnected) {
                _logService.logUserActivity(
                  'User ${user.name} disconnected (device ${device.serialNumber}). Logging out.',
                );
                logout();
              }
            },
          );

          final isWindowVisible = await windowManager.isVisible();
          if (state.isLoggedOut && !isWindowVisible) {
            await _loginIfAuthorizedDevice(devices);
          }
        },
        loading: () {},
        error: (err, st) {
          _logService.logError('Error in device stream', err, st);
        },
      );
    });
  }

  /// Opens the upload screen for the first connected device that belongs to a
  /// user. Returns true if a user was logged in.
  Future<bool> _loginIfAuthorizedDevice(
    List<ConnectedDeviceInfo> devices,
  ) async {
    final db = _ref.read(databaseProvider);
    for (final dev in devices) {
      final dbDevice = await db.getDeviceBySerial(dev.serialNumber);
      if (dbDevice != null) {
        final user = await (db.select(
          db.users,
        )..where((u) => u.id.equals(dbDevice.userId))).getSingle();

        state = AppUserState.user(
          user: user,
          device: dbDevice,
          mountPath: dev.mountPath,
        );

        _logService.logUserActivity(
          'User ${user.name} logged in via device ${dev.serialNumber}.',
        );
        WindowActions.showUserPanel();
        return true;
      }
    }
    return false;
  }

  /// Manual way back to the upload screen (tray menu): scans the connected
  /// devices right now and opens the upload screen for an authorized one, so
  /// returning does not depend on re-plugging the device.
  Future<bool> openUploadScreenForConnectedDevice() async {
    if (state.isAdmin) return false;
    final devices = await _deviceService.getConnectedDevices();
    if (state.isUser) return true;
    return _loginIfAuthorizedDevice(devices);
  }

  Future<void> loginAsAdmin() async {
    _logService.logUserActivity(
      'Admin login requested. Stopping device polling.',
    );
    _deviceService.stopPolling();
    state = const AppUserState.admin();
    WindowActions.showAdminPanel();
  }

  void logout() {
    _logService.logUserActivity('User logged out. Resuming device polling.');
    state = const AppUserState.loggedOut();
    if (_ref.read(appModeProvider) == AppMode.uploader) {
      // The uploader program ends on logout, which brings the kiosk back.
      WindowActions.exitUploader();
      return;
    }
    WindowActions.hide(resizeToAdmin: false);
    _deviceService.startPolling();
  }
}

final allUsersProvider = StreamProvider<List<User>>((ref) {
  return ref.watch(databaseProvider).watchAllUsers();
});

final allRabbisProvider = StreamProvider<List<Rabbi>>((ref) {
  return ref.watch(databaseProvider).watchAllRabbis();
});

final allDevicesProvider = StreamProvider<List<DeviceWithUser>>((ref) {
  return ref.watch(databaseProvider).watchAllDevicesWithUser();
});

final appSettingsProvider = StreamProvider<AppSetting>((ref) {
  return ref.watch(databaseProvider).watchAppSettings();
});
