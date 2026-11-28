import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:kol_hashiurim/core/database/database.dart';
import 'package:kol_hashiurim/core/providers/providers.dart';
import 'package:kol_hashiurim/features/uploader/wizard/preview_player.dart';
import 'package:kol_hashiurim/features/waiting_room/waiting_room_providers.dart';
import 'package:kol_hashiurim/features/waiting_room/waiting_room_repository.dart';

class WaitingRoomReviewerGate extends ConsumerStatefulWidget {
  const WaitingRoomReviewerGate({super.key});

  @override
  ConsumerState<WaitingRoomReviewerGate> createState() =>
      _WaitingRoomReviewerGateState();
}

class _WaitingRoomReviewerGateState
    extends ConsumerState<WaitingRoomReviewerGate> {
  final _password = TextEditingController();
  WaitingRoomReviewerAccess? _access;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  Future<void> _signIn() async {
    if (_busy || _password.text.isEmpty) return;
    final password = _password.text;
    _password.clear();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final access = await ref
          .read(waitingRoomRepositoryProvider)
          .signInReviewer(password);
      if (!mounted) return;
      setState(() {
        _access = access;
        if (access == null) _error = 'סיסמת מנהל המשנה שגויה או שהגישה בוטלה.';
      });
    } catch (_) {
      if (mounted) setState(() => _error = 'לא ניתן להתחבר לחדר ההמתנה.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final access = _access;
    if (access != null) {
      return WaitingRoomReviewScreen(
        reviewer: access,
        onAccessExpired: () {
          setState(() {
            _access = null;
            _error = 'הגישה השתנתה. יש להתחבר מחדש.';
          });
        },
      );
    }
    return Scaffold(
      appBar: AppBar(title: const Text('טיפול בבקשות')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 360),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  autofocus: true,
                  enabled: !_busy,
                  controller: _password,
                  obscureText: true,
                  autocorrect: false,
                  enableSuggestions: false,
                  decoration: InputDecoration(
                    labelText: 'סיסמת מנהל משנה',
                    errorText: _error,
                  ),
                  onSubmitted: (_) => _signIn(),
                ),
                const SizedBox(height: 12),
                FilledButton(
                  onPressed: _busy ? null : _signIn,
                  child: const Text('התחברות'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class WaitingRoomReviewScreen extends ConsumerStatefulWidget {
  const WaitingRoomReviewScreen({
    super.key,
    this.reviewer,
    this.onAccessExpired,
  });

  final WaitingRoomReviewerAccess? reviewer;
  final VoidCallback? onAccessExpired;

  @override
  ConsumerState<WaitingRoomReviewScreen> createState() =>
      _WaitingRoomReviewScreenState();
}

class _WaitingRoomReviewScreenState
    extends ConsumerState<WaitingRoomReviewScreen> {
  Timer? _timer;
  List<WaitingRoomRequest>? _requests;
  File? _preview;
  int? _previewId;
  String? _feedback;
  bool _refreshing = false;
  bool _busy = false;

  WaitingRoomRepository get _repository =>
      ref.read(waitingRoomRepositoryProvider);

  @override
  void initState() {
    super.initState();
    unawaited(_refresh(cleanup: true));
    _timer = Timer.periodic(const Duration(seconds: 3), (_) => _refresh());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _refresh({bool cleanup = false}) async {
    if (_refreshing || _busy) return;
    _refreshing = true;
    try {
      final repository = _repository;
      final reviewer = widget.reviewer;
      if (reviewer != null &&
          !await repository.reviewerAccessIsCurrent(reviewer)) {
        if (mounted) widget.onAccessExpired?.call();
        return;
      }
      if (cleanup) await repository.cleanupDecidedStaging(reviewer: reviewer);
      final requests = await repository.listRequests(reviewer: reviewer);
      if (!mounted) return;
      setState(() {
        _requests = requests;
        if (_previewId != null &&
            !requests.any((row) => row.id == _previewId)) {
          _preview = null;
          _previewId = null;
        }
      });
    } catch (_) {
      if (mounted) setState(() => _feedback = 'לא ניתן לטעון את הבקשות.');
    } finally {
      _refreshing = false;
    }
  }

  Future<void> _listen(int id) async {
    try {
      final file = await _repository.openPreview(id, reviewer: widget.reviewer);
      if (!mounted || _busy) return;
      setState(() {
        _preview = file;
        _previewId = id;
        _feedback = null;
      });
    } catch (_) {
      if (mounted) setState(() => _feedback = 'ההקלטה אינה זמינה להשמעה.');
    }
  }

  Future<void> _decide(WaitingRoomRequest row, {required bool approve}) async {
    if (_busy) return;
    final repository = _repository;
    final reviewer = widget.reviewer;
    setState(() {
      _busy = true;
      _feedback = null;
      _preview = null;
      _previewId = null;
    });
    await WidgetsBinding.instance.endOfFrame;
    try {
      if (approve) {
        await repository.approve(row.id, reviewer: reviewer);
      } else {
        await repository.reject(row.id, reviewer: reviewer);
      }
      if (mounted) {
        setState(
          () => _feedback = approve ? 'השיעור אושר והועבר.' : 'הבקשה נדחתה.',
        );
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => _feedback = 'לא ניתן להשלים את הפעולה. בדוק את היעד ונסה שוב.',
        );
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
        await _refresh();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final rabbis = ref.watch(allRabbisProvider).valueOrNull ?? const <Rabbi>[];
    final names = {for (final rabbi in rabbis) rabbi.id: rabbi.name};
    final requests = _requests;
    return Scaffold(
      appBar: AppBar(
        title: const Text('בקשות בחדר ההמתנה'),
        actions: [
          IconButton(
            tooltip: 'רענון בקשות',
            icon: const Icon(Icons.refresh),
            onPressed: _busy ? null : () => _refresh(),
          ),
        ],
      ),
      body: Column(
        children: [
          if (_busy) const LinearProgressIndicator(),
          if (_feedback case final message?)
            Padding(
              padding: const EdgeInsets.all(8),
              child: Semantics(liveRegion: true, child: Text(message)),
            ),
          if (_preview case final file?)
            Padding(
              padding: const EdgeInsets.all(8),
              child: PreviewPlayer(key: ValueKey(_previewId), file: file),
            ),
          Expanded(
            child: switch (requests) {
              null => Center(
                child: _feedback == null
                    ? const CircularProgressIndicator()
                    : TextButton(
                        onPressed: () => _refresh(),
                        child: const Text('נסה שוב'),
                      ),
              ),
              [] => const Center(child: Text('אין בקשות שממתינות לטיפול.')),
              final rows => ListView.builder(
                itemCount: rows.length,
                itemBuilder: (context, index) {
                  final row = rows[index];
                  final target = names[row.rabbiId] ?? 'יעד שאינו זמין';
                  final date = MaterialLocalizations.of(
                    context,
                  ).formatShortDate(row.createdAt.toLocal());
                  return Card(
                    child: ListTile(
                      title: Text(row.fileName),
                      subtitle: Text(
                        [
                          [
                            target,
                            if (row.relativeTarget case final folder?) folder,
                          ].join(' / '),
                          date,
                          if (row.senderNote case final note?) note,
                          if (row.status == WaitingRoomStatus.publishing)
                            'האישור בתהליך. אפשר לחדש אותו.',
                        ].join('\n'),
                      ),
                      trailing: Wrap(
                        children: [
                          IconButton(
                            tooltip: 'האזנה',
                            icon: const Icon(Icons.play_arrow),
                            onPressed: _busy ? null : () => _listen(row.id),
                          ),
                          TextButton(
                            onPressed: _busy
                                ? null
                                : () => _decide(row, approve: false),
                            child: const Text('דחה'),
                          ),
                          FilledButton(
                            onPressed: _busy
                                ? null
                                : () => _decide(row, approve: true),
                            child: const Text('אשר'),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            },
          ),
        ],
      ),
    );
  }
}
