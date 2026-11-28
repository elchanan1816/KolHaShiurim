import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The two programs built from this code base.
/// - manager: settings and management ("ניהול תוכנת העלאה").
/// - uploader: the program recorders use ("העלאת שיעורים"). It opens the
///   sign-in screen before granting access to upload.
enum AppMode { manager, uploader }

/// Command line switch that makes the program start as the uploader.
const uploaderArgument = '--uploader';

final appModeProvider = Provider<AppMode>((_) => AppMode.manager);
