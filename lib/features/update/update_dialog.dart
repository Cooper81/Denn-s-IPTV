import '../../core/l10n/l10n.dart';

import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/constants/app_info.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/app_button.dart';
import '../../data/providers.dart';
import '../../data/update/update_service.dart';
import '../downloads/downloads_screen.dart' show sizeText;

final updateServiceProvider = Provider((ref) => UpdateService());

/// Beendet die App, damit das Setup ihre Dateien ersetzen kann.
final quitAppProvider = Provider<void Function()>(
  (ref) =>
      () => exit(0),
);

const _skippedKey = 'update.skipped';

/// Prüft einmal je Start, kurz nach dem Dashboard. Fehler bleiben still, denn
/// ohne Internet soll niemand beim Start eine Meldung sehen.
class UpdateCheck extends ConsumerStatefulWidget {
  const UpdateCheck({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<UpdateCheck> createState() => _UpdateCheckState();
}

/// Überlebt den Wechsel des Profils.
final _checkedProvider = Provider((ref) => _Checked());

class _Checked {
  bool done = false;
}

class _UpdateCheckState extends ConsumerState<UpdateCheck> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    if (ref.read(_checkedProvider).done) return;
    // Der Katalog hat beim Start Vorrang.
    _timer = Timer(const Duration(seconds: 4), _check);
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _check() async {
    ref.read(_checkedProvider).done = true;
    final settings = ref.read(settingsRepositoryProvider);
    final AppUpdate? update;
    try {
      update = await ref.read(updateServiceProvider).check();
    } on UpdateException {
      return;
    }
    if (update == null) return;
    final skipped = (await settings.readAll())[_skippedKey];
    if (skipped == '${update.version}') return;
    // Nie über einen laufenden Film oder einen anderen Screen legen. In den
    // Einstellungen lässt sich jederzeit von Hand suchen.
    if (!mounted || !(ModalRoute.isCurrentOf(context) ?? false)) return;
    await _showUpdate(context, update, canSkip: true);
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Suche auf Wunsch, meldet auch Fehler und "ist aktuell".
Future<void> checkForUpdate(BuildContext context) async {
  final container = ProviderScope.containerOf(context, listen: false);
  final messenger = ScaffoldMessenger.of(context);
  void show(String text) => messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));

  show(tr('Suche nach Updates …'));
  try {
    final update = await container.read(updateServiceProvider).check();
    if (update == null) {
      show(tr('{0} ist auf dem neuesten Stand.', [AppInfo.name]));
      return;
    }
    messenger.hideCurrentSnackBar();
    if (context.mounted) await _showUpdate(context, update, canSkip: false);
  } on UpdateException catch (error) {
    show(tr(error.message));
  }
}

Future<void> _showUpdate(
  BuildContext context,
  AppUpdate update, {
  required bool canSkip,
}) => showDialog<void>(
  context: context,
  // Ein Fehltipp daneben soll den Download nicht abbrechen.
  barrierDismissible: false,
  builder: (_) => _UpdateDialog(update, canSkip: canSkip),
);

class _UpdateDialog extends ConsumerStatefulWidget {
  const _UpdateDialog(this.update, {required this.canSkip});

  final AppUpdate update;
  final bool canSkip;

  @override
  ConsumerState<_UpdateDialog> createState() => _UpdateDialogState();
}

class _UpdateDialogState extends ConsumerState<_UpdateDialog> {
  CancelToken? _cancelToken;

  /// `null`, solange nichts lädt.
  double? _progress;
  File? _file;
  String? _message;

  /// Der Hub hat die Aktualisierung übernommen oder wird gerade gefragt.
  bool _waitingForHub = false;

  @override
  void dispose() {
    _cancelToken?.cancel();
    super.dispose();
  }

  Future<void> _update() async {
    final service = ref.read(updateServiceProvider);
    final quit = ref.read(quitAppProvider);
    if (service.usesHub) return _updateViaHub(service);
    try {
      var file = _file;
      if (file == null) {
        final token = _cancelToken = CancelToken();
        setState(() {
          _progress = 0;
          _message = null;
        });
        file = await service.download(
          widget.update,
          cancelToken: token,
          onProgress: (progress) {
            if (mounted) setState(() => _progress = progress);
          },
        );
        if (!mounted) return;
        setState(() {
          _file = file;
          _progress = null;
        });
      }
      if (await service.install(file)) {
        quit();
      } else if (mounted) {
        setState(
          () => _message = tr(
            'Bestätige jetzt die Installation. Fragt Android nach einer Erlaubnis für unbekannte Apps, schalte sie für {0} ein und tippe danach auf „Installieren“.',
            [AppInfo.name],
          ),
        );
      }
    } on UpdateException catch (error) {
      if (!mounted) return;
      setState(() {
        _progress = null;
        _message = tr(error.message);
      });
    }
  }

  /// Der Hub schließt die App selbst, daher beendet sie sich hier nicht.
  Future<void> _updateViaHub(UpdateService service) async {
    setState(() {
      _waitingForHub = true;
      _message = null;
    });
    try {
      await service.requestHubUpdate();
      if (mounted) {
        setState(
          () => _message = tr('Wird aktualisiert, die App startet gleich neu'),
        );
      }
    } on UpdateException catch (error) {
      if (!mounted) return;
      setState(() {
        _waitingForHub = false;
        _message = tr(error.message);
      });
    }
  }

  Future<void> _skip() async {
    await ref
        .read(settingsRepositoryProvider)
        .write(_skippedKey, '${widget.update.version}');
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final update = widget.update;
    final service = ref.read(updateServiceProvider);
    final canInstall = service.canInstall(update);
    final progress = _progress;
    return AlertDialog(
      title: Row(
        spacing: 12,
        children: [
          const Icon(
            Icons.system_update_rounded,
            color: AppColors.accentBright,
          ),
          Expanded(child: Text(tr('Update auf {0}', [update.version]))),
        ],
      ),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: [
              if (update.installed case final installed?)
                Text(
                  tr('Installiert: {0}', [installed]),
                  style: const TextStyle(color: AppColors.textMuted),
                ),
              if (canInstall && !service.usesHub && update.size > 0)
                Text(
                  tr('Datei: {0} ({1})', [
                    update.fileName,
                    sizeText(update.size),
                  ]),
                  style: const TextStyle(color: AppColors.textMuted),
                ),
              if (update.notes.isNotEmpty) ...[
                Text(
                  tr('Das ist neu'),
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
                ),
                Text(
                  update.notes,
                  style: const TextStyle(color: AppColors.textMuted),
                ),
              ],
              if (!canInstall)
                Text(
                  tr('Die neue Version findest du hier:\n{0}/releases', [
                    AppInfo.repositoryUrl,
                  ]),
                ),
              if (progress != null) ...[
                LinearProgressIndicator(
                  value: progress,
                  color: AppColors.accentBright,
                  backgroundColor: AppColors.outline,
                ),
                Text(tr('Wird geladen … {0} %', [(progress * 100).floor()])),
              ],
              if (_waitingForHub)
                const LinearProgressIndicator(
                  color: AppColors.accentBright,
                  backgroundColor: AppColors.outline,
                ),
              if (_message case final message?) Text(message),
            ],
          ),
        ),
      ),
      actionsPadding: const EdgeInsets.all(20),
      actionsOverflowButtonSpacing: 12,
      actions: [
        if (progress != null)
          AppButton(
            key: const ValueKey('cancel'),
            label: tr('Abbrechen'),
            autofocus: true,
            onPressed: () => _cancelToken?.cancel(),
          )
        else if (!_waitingForHub) ...[
          if (widget.canSkip)
            AppButton(label: tr('Überspringen'), onPressed: _skip),
          AppButton(
            label: canInstall ? tr('Später') : tr('Schließen'),
            autofocus: !canInstall,
            onPressed: () => Navigator.pop(context),
          ),
          if (canInstall)
            AppButton(
              label: _file == null
                  ? tr('Jetzt aktualisieren')
                  : tr('Installieren'),
              icon: Icons.download_rounded,
              primary: true,
              autofocus: true,
              onPressed: () => unawaited(_update()),
            ),
        ],
      ],
    );
  }
}
