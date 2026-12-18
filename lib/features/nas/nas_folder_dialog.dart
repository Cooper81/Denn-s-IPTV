import '../../core/l10n/l10n.dart';

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_theme.dart';
import '../../core/widgets/app_button.dart';
import '../../core/widgets/app_text_field.dart';
import '../../core/widgets/focus_card.dart';
import '../../data/nas/nas_server.dart';
import '../../data/nas/smb_nas_client.dart';
import 'nas_providers.dart';
import '../../core/widgets/marquee_text.dart';

/// Zeigt die Ordner eines NAS: hineingehen, eine Ebene hoch, neue Ordner
/// anlegen und den aktuellen wählen. Liefert den Pfad ab der Freigabe
/// ("/Freigabe/Filme") oder `null`.
Future<String?> pickNasFolder(
  BuildContext context,
  NasServer server, {
  String initial = '',
}) => showDialog<String>(
  context: context,
  builder: (_) => NasFolderDialog(server: server, initial: initial),
);

class NasFolderDialog extends ConsumerStatefulWidget {
  const NasFolderDialog({super.key, required this.server, this.initial = ''});

  final NasServer server;
  final String initial;

  @override
  ConsumerState<NasFolderDialog> createState() => _NasFolderDialogState();
}

class _NasFolderDialogState extends ConsumerState<NasFolderDialog> {
  late String _path = _clean(
    widget.initial.isNotEmpty
        ? widget.initial
        : (widget.server.share.isEmpty ? '/' : '/${widget.server.share}'),
  );
  final _newName = TextEditingController();
  final _first = FocusNode();
  List<String>? _folders;
  String? _error;
  bool _busy = false;

  static String _clean(String path) {
    final parts = path
        .replaceAll('\\', '/')
        .split('/')
        .where((p) => p.isNotEmpty);
    return '/${parts.join('/')}';
  }

  String _join(String name) => _path == '/' ? '/$name' : '$_path/$name';

  @override
  void initState() {
    super.initState();
    unawaited(_load(fallbackToRoot: true));
  }

  @override
  void dispose() {
    _newName.dispose();
    _first.dispose();
    super.dispose();
  }

  Future<void> _load({bool fallbackToRoot = false}) async {
    setState(() {
      _folders = null;
      _error = null;
    });
    try {
      final client = await ref
          .read(nasConnectionsProvider)
          .clientFor(widget.server.id);
      final entries = await client.list(_path);
      if (!mounted) return;
      setState(
        () => _folders = [
          for (final e in entries)
            if (e.isDirectory) e.name,
        ],
      );
      // Der Cursor steht auf dem ersten Ordner, nicht auf „Eine Ebene hoch“.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && (_folders?.isNotEmpty ?? false)) _first.requestFocus();
      });
    } on Object catch (error) {
      if (!mounted) return;
      // Gibt es den Ordner nicht mehr, geht es von oben los.
      if (fallbackToRoot && _path != '/') {
        _path = '/';
        return _load();
      }
      setState(() {
        _folders = const [];
        _error = tr(nasErrorText(error));
      });
    }
  }

  void _enter(String path) {
    _path = path;
    unawaited(_load());
  }

  void _up() {
    final i = _path.lastIndexOf('/');
    _enter(i <= 0 ? '/' : _path.substring(0, i));
  }

  Future<void> _create() async {
    final name = _newName.text.replaceAll(RegExp(r'[\\/:*?"<>|]+'), ' ').trim();
    if (name.isEmpty || _busy) return;
    if (_path == '/') {
      setState(() => _error = tr('Öffne zuerst eine Freigabe.'));
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final client = await ref
          .read(nasConnectionsProvider)
          .clientFor(widget.server.id);
      final path = _join(name);
      await client.makeDirectories(path);
      if (!mounted) return;
      _newName.clear();
      _busy = false;
      _enter(path);
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = tr(nasErrorText(error));
      });
    }
  }

  Widget _row(
    IconData icon,
    String label,
    VoidCallback onTap, {
    FocusNode? focusNode,
  }) => FocusCard(
    focusNode: focusNode,
    focusedScale: 1.01,
    borderRadius: const BorderRadius.all(Radius.circular(12)),
    color: AppColors.surfaceHigh,
    onTap: onTap,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Row(
        spacing: 10,
        children: [
          Icon(icon, size: 20, color: AppColors.cyan),
          Expanded(
            child: MarqueeText(
              label,
              maxLines: 1,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final folders = _folders;
    return AlertDialog(
      title: Text(tr('Ordner auf dem NAS')),
      // Am Fernseher zählt jede Zeile.
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          // Platz für Rahmen und Schein der angewählten Zeile.
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 6,
            children: [
              Text(
                '${widget.server.name}  ›  '
                '${_path == '/' ? tr('Freigaben') : _path.substring(1).replaceAll('/', '  ›  ')}',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              if (_path != '/')
                _row(Icons.arrow_upward_rounded, tr('Eine Ebene hoch'), _up),
              if (folders == null)
                const Padding(
                  padding: EdgeInsets.all(16),
                  child: Center(child: CircularProgressIndicator()),
                )
              else ...[
                for (final (i, name) in folders.indexed)
                  _row(
                    Icons.folder_rounded,
                    name,
                    () => _enter(_join(name)),
                    focusNode: i == 0 ? _first : null,
                  ),
                if (folders.isEmpty && _error == null)
                  Text(
                    tr('Keine Unterordner.'),
                    style: TextStyle(color: AppColors.textMuted),
                  ),
              ],
              const SizedBox(height: 8),
              AppTextField(
                controller: _newName,
                label: tr('Neuer Ordner hier'),
                hint: tr('z. B. Filme'),
                icon: Icons.create_new_folder_outlined,
                textInputAction: TextInputAction.done,
                onSubmitted: () => unawaited(_create()),
              ),
              if (_error != null)
                Text(_error!, style: const TextStyle(color: AppColors.error)),
            ],
          ),
        ),
      ),
      actionsPadding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
      actions: [
        AppButton(
          label: tr('Abbrechen'),
          onPressed: () => Navigator.pop(context),
        ),
        AppButton(
          label: tr('Diesen Ordner wählen'),
          primary: true,
          onPressed: _path == '/'
              ? () => setState(() => _error = tr('Öffne zuerst eine Freigabe.'))
              : () => Navigator.pop(context, _path),
        ),
      ],
    );
  }
}
