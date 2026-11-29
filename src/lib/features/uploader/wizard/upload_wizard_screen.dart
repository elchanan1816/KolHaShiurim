import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:kosher_dart/kosher_dart.dart';
import 'package:material_hebrew_date_picker/material_hebrew_date_picker.dart';
import 'package:path/path.dart' as p;
import 'package:kol_hashiurim/core/database/database.dart';
import 'package:kol_hashiurim/core/providers/providers.dart';
import 'package:kol_hashiurim/features/uploader/wizard/device_file_browser.dart';
import 'package:kol_hashiurim/features/uploader/wizard/name_helpers.dart';
import 'package:kol_hashiurim/features/uploader/wizard/preview_player.dart';
import 'package:kol_hashiurim/features/uploader/wizard/trim_service.dart';
import 'package:kol_hashiurim/features/user_panel/providers/user_panel_providers.dart';
import 'package:kol_hashiurim/models/app_user.dart';
import 'package:kol_hashiurim/features/uploader/removable_source_picker.dart';
import 'package:kol_hashiurim/utils/file_name_sanitizer.dart';

/// What was uploaded last, so the upload can be undone for a short time.
class _UploadRecord {
  _UploadRecord({
    required this.destinationPath,
    required this.originals,
    required this.deleteSource,
  });

  final String destinationPath;

  /// Files on the device that are removed once the undo window closes, when
  /// the recorder chose to delete the source.
  final List<File> originals;
  final bool deleteSource;
}

/// Upload wizard of the uploader program: choose a file on the device, name
/// and trim it, then review and upload. Every step has a back button.
class UploaderSessionScreen extends ConsumerWidget {
  const UploaderSessionScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(authStateProvider).mapOrNull(user: (user) => user);
    if (session == null) return const SizedBox.shrink();
    // A new source starts a new file selection, including after unplugging.
    return UploadWizardScreen(
      key: ValueKey((session.user.id, session.mountPath, session.sourceSerial)),
    );
  }
}

class UploadWizardScreen extends ConsumerStatefulWidget {
  const UploadWizardScreen({super.key});

  @override
  ConsumerState<UploadWizardScreen> createState() => _UploadWizardScreenState();
}

class _UploadWizardScreenState extends ConsumerState<UploadWizardScreen> {
  static const _undoSeconds = 20;

  int _step = 0;
  File? _selectedFile;
  Duration? _duration;
  JewishDate _date = JewishDate();
  final TextEditingController _nameController = TextEditingController();
  final TextEditingController _startH = TextEditingController();
  final TextEditingController _startM = TextEditingController();
  final TextEditingController _startS = TextEditingController();
  final TextEditingController _endH = TextEditingController();
  final TextEditingController _endM = TextEditingController();
  final TextEditingController _endS = TextEditingController();
  UserPermissionInfo? _permission;
  String? _specificPath;
  bool _busy = false;
  String? _message;

  _UploadRecord? _record;
  bool _logoutAfterBubble = false;
  Timer? _undoTimer;
  int _undoLeft = 0;

  @override
  void dispose() {
    _undoTimer?.cancel();
    unawaited(_finalizeRecord());
    for (final c in [
      _nameController,
      _startH,
      _startM,
      _startS,
      _endH,
      _endM,
      _endS,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  Duration _readDuration(
    TextEditingController h,
    TextEditingController m,
    TextEditingController s,
  ) {
    int v(TextEditingController c) => int.tryParse(c.text.trim()) ?? 0;
    return Duration(hours: v(h), minutes: v(m), seconds: v(s));
  }

  Duration get _cutStart => _readDuration(_startH, _startM, _startS);
  Duration get _cutEnd => _readDuration(_endH, _endM, _endS);
  bool get _hasTrim => _cutStart > Duration.zero || _cutEnd > Duration.zero;

  bool get _isPasswordAccount => ref.read(authStateProvider).maybeMap(
        user: (u) => u.user.signInMethod != SignInMethod.deviceOnly,
        orElse: () => false,
      );

  String get _extension =>
      _selectedFile == null ? '' : p.extension(_selectedFile!.path);

  String get _finalFileName {
    final base = _nameController.text.trim();
    final fallback = '\u05e9\u05d9\u05e2\u05d5\u05e8$_extension';
    if (base.isEmpty) return fallback;
    return sanitizeFileName('$base$_extension', fallback: fallback);
  }

  String? get _destinationDirectory {
    final permission = _permission;
    if (permission == null) return null;
    final base = permission.rabbi.targetPath;
    final specific = _specificPath;
    return (specific != null && specific.isNotEmpty)
        ? p.join(base, specific)
        : base;
  }

  /// A permission with several subfolders forces a choice; without one the
  /// upload would land in the rabbi's base folder against the restriction.
  bool get _needsFolderChoice {
    final permission = _permission;
    return permission != null &&
        permission.specificPaths.length > 1 &&
        _specificPath == null;
  }

  Future<List<String>> _existingNames(String directory) async {
    try {
      final dir = Directory(directory);
      if (!await dir.exists()) return <String>[];
      return await dir
          .list()
          .where((e) => e is File)
          .map((e) => p.basename(e.path))
          .toList();
    } catch (_) {
      return <String>[];
    }
  }

  void _insert(String piece) {
    final value = _nameController.value;
    final selection = value.selection;
    final result = insertPiece(
      value.text,
      selection.isValid ? selection.start : value.text.length,
      selection.isValid ? selection.end : value.text.length,
      piece,
    );
    _nameController.value = TextEditingValue(
      text: result.text,
      selection: TextSelection.collapsed(offset: result.cursor),
    );
    setState(() {});
  }

  Future<void> _insertLessonNumber() async {
    final dir = _destinationDirectory;
    var names = <String>[];
    if (dir != null) {
      try {
        final directory = Directory(dir);
        if (await directory.exists()) {
          names = await directory
              .list()
              .where((e) => e is File)
              .map((e) => p.basename(e.path))
              .toList();
        }
      } catch (_) {
        names = <String>[];
      }
    }
    _insert('${nextLessonNumber(names)}-');
  }

  Future<void> _pickDate() async {
    final currentYear = JewishDate().getJewishYear();
    final first = (JewishDate()
          ..setJewishDate(currentYear - 30, JewishDate.TISHREI, 1))
        .getGregorianCalendar();
    final last = (JewishDate()
          ..setJewishDate(currentYear + 50, JewishDate.ELUL, 29))
        .getGregorianCalendar();
    final picked = await showMaterialHebrewDatePicker(
      context: context,
      initialDate: _date.getGregorianCalendar(),
      firstDate: first,
      lastDate: last,
      hebrewFormat: true,
    );
    if (picked != null && mounted) {
      setState(() => _date = JewishDate.fromDateTime(picked));
    }
  }

  void _ensureTarget(List<UserPermissionInfo> permissions) {
    if (_permission == null && permissions.length == 1) {
      _permission = permissions.first;
    }
    final permission = _permission;
    if (permission != null &&
        _specificPath == null &&
        permission.specificPaths.length == 1) {
      _specificPath = permission.specificPaths.first;
    }
  }

  // ---------------------------------------------------------------- upload

  Future<void> _upload({
    required bool deleteSource,
    bool logoutAfter = false,
  }) async {
    final source = _selectedFile;
    final destinationDirectory = _destinationDirectory;
    final authState = ref.read(authStateProvider);
    if (source == null || destinationDirectory == null) {
      setState(() => _message = 'יש לבחור קובץ ויעד להעלאה');
      return;
    }
    if (_needsFolderChoice) {
      setState(() => _message = 'יש לבחור תיקיית משנה ליעד בשלב שם וחיתוך');
      return;
    }
    setState(() {
      _busy = true;
      _message = null;
    });
    final fileService = ref.read(fileServiceProvider);
    final originals = <File>[source];
    try {
      var toUpload = source;
      if (_hasTrim) {
        toUpload = await createTrimmedCopy(
          original: source,
          cutStart: _cutStart,
          cutEnd: _cutEnd,
          total: _duration,
        );
        originals.add(toUpload);
      }
      // Never overwrite an existing lesson: auto-number on a name clash.
      final fileName = availableFileName(
        await _existingNames(destinationDirectory),
        _finalFileName,
      );
      await fileService.copyFile(
        sourceFile: toUpload,
        destinationDirectory: destinationDirectory,
        newFileName: fileName,
      );
      final destinationPath = p.join(destinationDirectory, fileName);
      await authState.maybeMap(
        user: (session) async {
          await ref.read(databaseProvider).logTransfer(
                TransfersCompanion.insert(
                  userId: session.user.id,
                  sourceFile: source.path,
                  destinationFile: destinationPath,
                  timestamp: DateTime.now(),
                ),
              );
        },
        orElse: () async {},
      );
      if (!mounted) return;
      _logoutAfterBubble = logoutAfter;
      _startUndoWindow(
        _UploadRecord(
          destinationPath: destinationPath,
          originals: originals,
          deleteSource: deleteSource,
        ),
      );
      setState(() {
        _busy = false;
        _step = 3;
      });
    } catch (e) {
      ref.read(logServiceProvider).logError('Wizard upload failed', e, null);
      if (!mounted) return;
      setState(() {
        _busy = false;
        _message = 'שגיאה בהעלאה: $e';
      });
    }
  }

  void _startUndoWindow(_UploadRecord record) {
    unawaited(_finalizeRecord());
    _undoTimer?.cancel();
    _record = record;
    _undoLeft = _undoSeconds;
    _undoTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      setState(() => _undoLeft--);
      if (_undoLeft <= 0) {
        timer.cancel();
        unawaited(_closeBubble());
      }
    });
  }

  /// Applies the delete-source choice once the upload can no longer be undone.
  Future<void> _finalizeRecord() async {
    final record = _record;
    _record = null;
    if (record == null) return;
    // The trimmed copy is a working file - remove it once the upload can
    // no longer be undone, even when the user keeps the source (#21).
    final filesToDelete = record.deleteSource
        ? record.originals
        : record.originals.skip(1).toList();
    for (final file in filesToDelete) {
      try {
        if (await file.exists()) await file.delete();
      } catch (_) {
        // The device may already be unplugged.
      }
    }
  }

  Future<void> _closeBubble() async {
    _undoTimer?.cancel();
    await _finalizeRecord();
    if (!mounted) return;
    if (_logoutAfterBubble) {
      _logoutAfterBubble = false;
      ref.read(authStateProvider.notifier).logout();
      return;
    }
    setState(() {});
  }

  /// Removes the uploaded copy and returns to the editing step with every
  /// choice kept, so a wrong date can be fixed.
  Future<void> _undoUpload() async {
    final record = _record;
    if (record == null) return;
    _undoTimer?.cancel();
    _logoutAfterBubble = false;
    _record = null;
    try {
      final uploaded = File(record.destinationPath);
      if (await uploaded.exists()) await uploaded.delete();
      final trimmed = record.originals.length > 1 ? record.originals[1] : null;
      if (trimmed != null && await trimmed.exists()) await trimmed.delete();
    } catch (e) {
      ref.read(logServiceProvider).logError('Undo upload failed', e, null);
    }
    if (!mounted) return;
    setState(() {
      _step = 1;
      _message = 'ההעלאה בוטלה. אפשר לערוך ולהעלות שוב.';
    });
  }

  void _startOver() {
    unawaited(_closeBubble());
    setState(() {
      _step = 0;
      _selectedFile = null;
      _duration = null;
      _nameController.clear();
      for (final c in [_startH, _startM, _startS, _endH, _endM, _endS]) {
        c.clear();
      }
      _message = null;
    });
  }

  // ----------------------------------------------------------------- build

  @override
  Widget build(BuildContext context) {
    final authState = ref.watch(authStateProvider);
    final permissionsAsync = ref.watch(allowedRabbisProvider);
    final permissions = permissionsAsync.valueOrNull ?? const [];
    _ensureTarget(permissions);
    final userName = authState.maybeMap(user: (u) => u.user.name, orElse: () => '');
    final deviceLabel = authState.maybeMap(
      user: (u) => u.sourceSerial ?? u.device?.serialNumber ?? 'לא נבחר',
      orElse: () => '',
    );
    const titles = ['בחירת קובץ', 'שם וחיתוך', 'סיכום והעלאה', 'ההעלאה הושלמה'];
    return Scaffold(
      appBar: AppBar(
        title: Text('העלאת שיעור - שלום, $userName'),
        actions: [
          IconButton(
            icon: const Icon(Icons.logout),
            tooltip: 'התנתקות',
            onPressed: () => ref.read(authStateProvider.notifier).logout(),
          ),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(24),
          child: Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Text(
              'שלב ${_step + 1} מתוך 4: ${titles[_step]}    |    התקן: $deviceLabel',
            ),
          ),
        ),
      ),
      body: Stack(
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: _buildStep(authState, permissions),
          ),
          if (_record != null) _buildUndoBubble(),
        ],
      ),
    );
  }

  Widget _buildStep(AppUserState authState, List<UserPermissionInfo> permissions) {
    switch (_step) {
      case 0:
        return _buildPickStep(authState);
      case 1:
        return _buildEditStep(permissions);
      case 2:
        return _buildSummaryStep();
      default:
        return _buildDoneStep();
    }
  }

  Widget _navRow({VoidCallback? onBack, String? nextLabel, VoidCallback? onNext}) {
    return Row(
      children: [
        if (onBack != null)
          OutlinedButton.icon(
            onPressed: _busy ? null : onBack,
            icon: const Icon(Icons.arrow_forward),
            label: const Text('חזור'),
          ),
        const Spacer(),
        if (nextLabel != null)
          FilledButton(
            onPressed: _busy ? null : onNext,
            child: Text(nextLabel),
          ),
      ],
    );
  }

  // Step 1: choose the file on the device.
  Widget _buildPickStep(AppUserState authState) {
    final allowDocuments =
        ref.watch(appSettingsProvider).valueOrNull?.allowDocuments ?? false;
    final session = authState.mapOrNull(user: (user) => user);
    final mountPath = session?.mountPath;
    if (mountPath == null) return const Center(child: RemovableSourcePicker());

    final mountRoot = p.normalize(mountPath);
    final device = session?.device;
    final startPath = p.normalize(p.join(mountRoot, device?.sourcePath ?? ''));
    if (!p.equals(mountRoot, startPath) && !p.isWithin(mountRoot, startPath)) {
      return const Center(child: Text('תיקיית המקור אינה בתוך ההתקן שנבחר.'));
    }
    final rootPath = device?.restrictSourcePath == true ? startPath : mountRoot;
    final file = _selectedFile;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                flex: 3,
                child: Card(
                  child: DeviceFileBrowser(
                    rootPath: rootPath,
                    startPath: startPath,
                    includeDocuments: allowDocuments,
                    selected: file,
                    onSelected: (f) => setState(() {
                      _selectedFile = f;
                      _duration = null;
                    }),
                  ),
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                flex: 2,
                child: Card(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: file == null
                        ? const Center(child: Text('בחר קובץ מהרשימה כדי לשמוע אותו'))
                        : Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                p.basename(file.path),
                                style: Theme.of(context).textTheme.titleMedium,
                              ),
                              const SizedBox(height: 12),
                              PreviewPlayer(
                                file: file,
                                onDuration: (d) => _duration = d,
                              ),
                            ],
                          ),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        _navRow(
          nextLabel: 'בחר',
          onNext: file == null ? null : () => setState(() => _step = 1),
        ),
      ],
    );
  }

  // Step 2: file name and trimming.
  Widget _buildEditStep(List<UserPermissionInfo> permissions) {
    final permission = _permission;
    final paths = permission?.specificPaths ?? const <String?>[];
    return ListView(
      children: [
        if (permissions.length > 1 || paths.length > 1) ...[
          Text('יעד ההעלאה', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          Row(
            children: [
              if (permissions.length > 1)
                DropdownButton<int>(
                  hint: const Text('בחר רב'),
                  value: permission?.rabbi.id,
                  items: permissions
                      .map(
                        (e) => DropdownMenuItem<int>(
                          value: e.rabbi.id,
                          child: Text(e.rabbi.name),
                        ),
                      )
                      .toList(),
                  onChanged: (id) => setState(() {
                    _permission = permissions.firstWhere((e) => e.rabbi.id == id);
                    _specificPath = null;
                  }),
                ),
              const SizedBox(width: 16),
              if (paths.length > 1)
                DropdownButton<String>(
                  hint: const Text('בחר תיקייה'),
                  value: _specificPath,
                  items: paths
                      .map(
                        (e) => DropdownMenuItem<String>(
                          value: e ?? '',
                          child: Text(e == null || e.isEmpty ? '(ראשי)' : e),
                        ),
                      )
                      .toList(),
                  onChanged: (v) => setState(() => _specificPath = v),
                ),
            ],
          ),
          const SizedBox(height: 16),
        ],
        Text('שם הקובץ', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        TextField(
          controller: _nameController,
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(
            border: const OutlineInputBorder(),
            hintText: 'כתוב שם או הוסף חלקים בכפתורים',
            suffixText: _extension,
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            ActionChip(
              label: const Text('הוסף תאריך'),
              onPressed: () => _insert(hebrewDatePiece(_date)),
            ),
            ActionChip(
              label: const Text('הוסף תאריך לועזי'),
              onPressed: () => _insert(gregorianDatePiece(_date)),
            ),
            ActionChip(
              label: const Text('הוסף יום ופרשת שבוע'),
              onPressed: () => _insert(weekdayAndParshaPiece(_date)),
            ),
            ActionChip(
              label: const Text('הוסף מספר שיעור'),
              onPressed: _insertLessonNumber,
            ),
            ActionChip(
              label: const Text('הוסף שנה'),
              onPressed: () => _insert(hebrewYearPiece(_date)),
            ),
            ActionChip(
              avatar: const Icon(Icons.calendar_month, size: 18),
              label: Text(
                'תאריך נבחר: ${hebrewDatePiece(_date)} (${gregorianDatePiece(_date)})',
              ),
              onPressed: _pickDate,
            ),
          ],
        ),
        const SizedBox(height: 24),
        Text('חיתוך הקובץ', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 4),
        const Text(
          'החיתוך נעשה על עותק. בהתקן יישארו הקובץ המקורי והעותק החתוך.',
        ),
        const SizedBox(height: 8),
        _trimRow('מחק מתחילת השיעור', _startH, _startM, _startS),
        const SizedBox(height: 8),
        _trimRow('מחק מסוף השיעור', _endH, _endM, _endS),
        if (_message != null) ...[
          const SizedBox(height: 12),
          Text(_message!),
        ],
        const SizedBox(height: 24),
        _navRow(
          onBack: () => setState(() => _step = 0),
          nextLabel: 'הבא',
          onNext: () {
            if (_trimError() != null) {
              setState(() => _message = _trimError());
              return;
            }
            setState(() {
              _message = null;
              _step = 2;
            });
          },
        ),
      ],
    );
  }

  String? _trimError() {
    if (!_hasTrim) return null;
    final total = _duration;
    if (total == null) {
      return _cutEnd > Duration.zero ? 'אורך הקובץ לא ידוע, לא ניתן לחתוך את הסוף' : null;
    }
    if (_cutStart + _cutEnd >= total) {
      return 'החיתוך גדול מאורך הקובץ';
    }
    return null;
  }

  Widget _trimRow(
    String label,
    TextEditingController h,
    TextEditingController m,
    TextEditingController s,
  ) {
    Widget field(String hint, TextEditingController c) => SizedBox(
          width: 80,
          child: TextField(
            controller: c,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              border: const OutlineInputBorder(),
              labelText: hint,
              isDense: true,
            ),
          ),
        );
    return Row(
      children: [
        SizedBox(width: 170, child: Text(label)),
        field('שעות', h),
        const SizedBox(width: 8),
        field('דקות', m),
        const SizedBox(width: 8),
        field('שניות', s),
      ],
    );
  }

  // Step 3: summary and upload.
  Widget _buildSummaryStep() {
    final source = _selectedFile;
    final destination = _destinationDirectory;
    final rows = <MapEntry<String, String>>[
      MapEntry('קובץ מקור', source == null ? '' : p.basename(source.path)),
      MapEntry('שם אחרי העלאה', _finalFileName),
      MapEntry('יעד', destination ?? 'לא נבחר'),
      MapEntry(
        'חיתוך',
        _hasTrim
            ? 'מתחילה: ${_cutStart.inSeconds} שניות, מהסוף: ${_cutEnd.inSeconds} שניות'
            : 'ללא',
      ),
    ];
    return ListView(
      children: [
        for (final row in rows)
          ListTile(title: Text(row.key), subtitle: Text(row.value)),
        if (_message != null)
          Padding(
            padding: const EdgeInsets.all(8),
            child: Text(_message!),
          ),
        if (_busy) const LinearProgressIndicator(),
        const SizedBox(height: 16),
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            if (_needsFolderChoice)
              const Text('יש לחזור לשלב "שם וחיתוך" ולבחור תיקיית משנה ליעד.'),
            FilledButton(
              onPressed: _busy || destination == null || _needsFolderChoice
                  ? null
                  : () => _upload(deleteSource: true),
              child: const Text('העלה ומחק קובץ מקור לחיסכון במקום בהתקן'),
            ),
            FilledButton.tonal(
              onPressed: _busy || destination == null || _needsFolderChoice
                  ? null
                  : () => _upload(deleteSource: false),
              child: const Text('העלה את הקובץ בלבד'),
            ),
            if (_isPasswordAccount)
              FilledButton.tonal(
                onPressed: _busy || destination == null || _needsFolderChoice
                    ? null
                    : () => _upload(deleteSource: false, logoutAfter: true),
                child: const Text('העלה והתנתק'),
              ),
          ],
        ),
        const SizedBox(height: 24),
        _navRow(onBack: () => setState(() => _step = 1)),
      ],
    );
  }

  // After the upload.
  Widget _buildDoneStep() {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.check_circle, color: Colors.green, size: 64),
          const SizedBox(height: 12),
          Text('השיעור הועלה', style: Theme.of(context).textTheme.headlineSmall),
          const SizedBox(height: 24),
          FilledButton(
            onPressed: _startOver,
            child: const Text('העלה שיעור נוסף'),
          ),
          const SizedBox(height: 12),
          OutlinedButton(
            onPressed: () => ref.read(authStateProvider.notifier).logout(),
            child: const Text('סיום והתנתקות'),
          ),
        ],
      ),
    );
  }

  Widget _buildUndoBubble() {
    return Positioned(
      left: 16,
      bottom: 16,
      child: Material(
        elevation: 6,
        borderRadius: BorderRadius.circular(12),
        color: Theme.of(context).colorScheme.inverseSurface,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'השיעור הועלה. לביטול ועריכה: $_undoLeft ש׳',
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onInverseSurface,
                ),
              ),
              const SizedBox(width: 8),
              TextButton(
                onPressed: _undoUpload,
                child: const Text('בטל וערוך'),
              ),
              IconButton(
                icon: Icon(
                  Icons.close,
                  color: Theme.of(context).colorScheme.onInverseSurface,
                ),
                tooltip: 'סגור הודעה',
                onPressed: _closeBubble,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
