import '../../core/l10n/l10n.dart';

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_theme.dart';
import '../../core/widgets/app_button.dart';
import '../../core/widgets/app_page.dart';
import '../../core/widgets/app_text_field.dart';
import '../../core/widgets/focus_card.dart';
import '../../core/widgets/message_view.dart';
import '../../data/nas/nas_client.dart';
import '../../data/nas/nas_server.dart';
import '../../data/nas/smb_nas_client.dart';
import '../downloads/downloads_screen.dart' show sizeText;
import '../player/playback.dart';
import 'nas_providers.dart';

Future<void> openNas(BuildContext context) => Navigator.push(
  context,
  MaterialPageRoute<void>(builder: (_) => const NasScreen()),
);

/// Liste der eingerichteten Server.
class NasScreen extends ConsumerWidget {
  const NasScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final servers = ref.watch(nasServersProvider).value ?? const [];
    return AppPage(
      title: tr('NAS-Mediathek'),
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 820),
          child: ListView(
            padding: const EdgeInsets.all(8),
            children: [
              Padding(
                padding: EdgeInsets.fromLTRB(8, 0, 8, 12),
                child: Text(
                  tr(
                    'Spiele eigene Filme und Serien von einem NAS oder PC im Heimnetz ab (SMB-Freigabe).',
                  ),
                  style: TextStyle(color: AppColors.textMuted),
                ),
              ),
              for (final (i, server) in servers.indexed)
                Padding(
                  key: ValueKey(server.id),
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Row(
                    children: [
                      Expanded(
                        child: FocusCard(
                          autofocus: i == 0,
                          focusedScale: 1.015,
                          borderRadius: const BorderRadius.all(
                            Radius.circular(16),
                          ),
                          onTap: () => Navigator.push(
                            context,
                            MaterialPageRoute<void>(
                              builder: (_) => NasBrowser(
                                server: server,
                                path: server.share.isEmpty
                                    ? '/'
                                    : '/${server.share}',
                              ),
                            ),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.all(14),
                            child: Row(
                              children: [
                                const Icon(
                                  Icons.dns_rounded,
                                  size: 30,
                                  color: AppColors.cyan,
                                ),
                                const SizedBox(width: 14),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        server.name,
                                        style: const TextStyle(
                                          fontSize: 16,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                      Text(
                                        server.share.isEmpty
                                            ? server.host
                                            : '${server.host} · ${server.share}',
                                        style: const TextStyle(
                                          color: AppColors.textMuted,
                                          fontSize: 13,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      AppIconButton(
                        icon: Icons.edit_rounded,
                        label: tr('{0} bearbeiten', [server.name]),
                        onPressed: () => _edit(context, ref, server),
                      ),
                      AppIconButton(
                        icon: Icons.delete_outline_rounded,
                        label: tr('{0} löschen', [server.name]),
                        onPressed: () async {
                          final sure = await confirm(
                            context,
                            title: tr('„{0}“ entfernen?', [server.name]),
                            message: tr(
                              'Der Server und sein gespeichertes Passwort werden von diesem Gerät gelöscht.',
                            ),
                            action: tr('Entfernen'),
                          );
                          if (sure) {
                            await ref
                                .read(nasServersProvider.notifier)
                                .delete(server);
                          }
                        },
                      ),
                    ],
                  ),
                ),
              AppButton(
                label: tr('Server hinzufügen'),
                icon: Icons.add_rounded,
                autofocus: servers.isEmpty,
                onPressed: () => _edit(context, ref, null),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _edit(BuildContext context, WidgetRef ref, NasServer? server) =>
      showDialog<void>(context: context, builder: (_) => _ServerDialog(server));
}

class _ServerDialog extends ConsumerStatefulWidget {
  const _ServerDialog(this.server);

  final NasServer? server;

  @override
  ConsumerState<_ServerDialog> createState() => _ServerDialogState();
}

class _ServerDialogState extends ConsumerState<_ServerDialog> {
  late final _name = TextEditingController(text: widget.server?.name);
  late final _host = TextEditingController(text: widget.server?.host);
  late final _share = TextEditingController(text: widget.server?.share);
  late final _user = TextEditingController(text: widget.server?.username);
  final _password = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _host.dispose();
    _share.dispose();
    _user.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    // Auch "\\nas\Filme", "smb://nas/Filme" und "nas/Filme" gehen: der erste
    // Teil ist der Server, der zweite die Freigabe.
    final parts = _host.text
        .trim()
        .replaceAll('\\', '/')
        .replaceFirst(RegExp('^smb://', caseSensitive: false), '')
        .split('/')
        .where((p) => p.isNotEmpty)
        .toList();
    if (parts.isEmpty) {
      setState(
        () => _error = tr('Bitte Adresse oder Name des Servers eingeben.'),
      );
      return;
    }
    final host = parts.first;
    final typedShare = _share.text.trim().replaceAll(RegExp(r'^/+|/+$'), '');
    final share = typedShare.isNotEmpty
        ? typedShare
        : (parts.length > 1 ? parts[1] : '');
    final old = widget.server;
    await ref
        .read(nasServersProvider.notifier)
        .save(
          NasServer(
            id: old?.id ?? 0,
            name: _name.text.trim().isEmpty ? host : _name.text.trim(),
            host: host,
            username: _user.text.trim(),
            share: share,
          ),
          password: _password.text,
        );
    // Die Zugangsdaten könnten sich geändert haben.
    if (old != null) ref.read(nasConnectionsProvider).forget(old.id);
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(
      widget.server == null ? tr('Server hinzufügen') : tr('Server ändern'),
    ),
    content: SizedBox(
      width: 420,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: 10,
          children: [
            AppTextField(
              controller: _name,
              label: tr('Name'),
              hint: tr('z. B. Heim-NAS'),
              icon: Icons.label_outline_rounded,
              autofocus: true,
            ),
            AppTextField(
              controller: _host,
              label: tr('Adresse'),
              hint: tr('192.168.1.20 oder nas.local'),
              icon: Icons.dns_outlined,
              keyboardType: TextInputType.url,
            ),
            AppTextField(
              controller: _share,
              label: tr('Freigabe (optional)'),
              hint: tr('z. B. Filme'),
              icon: Icons.folder_open_rounded,
            ),
            AppTextField(
              controller: _user,
              label: tr('Benutzername'),
              hint: tr('leer für Gast'),
              icon: Icons.person_outline_rounded,
            ),
            AppTextField(
              controller: _password,
              label: tr('Passwort'),
              hint: widget.server == null ? null : tr('Unverändert lassen'),
              icon: Icons.lock_outline_rounded,
              obscure: true,
              textInputAction: TextInputAction.done,
              onSubmitted: () => unawaited(_save()),
            ),
            if (_error != null)
              Text(_error!, style: const TextStyle(color: AppColors.error)),
          ],
        ),
      ),
    ),
    actionsPadding: const EdgeInsets.all(20),
    actions: [
      AppButton(
        label: tr('Abbrechen'),
        onPressed: () => Navigator.pop(context),
      ),
      AppButton(label: tr('Speichern'), primary: true, onPressed: _save),
    ],
  );
}

/// Ordner eines Servers mit Unterordnern und Videodateien.
class NasBrowser extends ConsumerStatefulWidget {
  const NasBrowser({super.key, required this.server, required this.path});

  final NasServer server;
  final String path;

  @override
  ConsumerState<NasBrowser> createState() => _NasBrowserState();
}

class _NasBrowserState extends ConsumerState<NasBrowser> {
  late Future<List<NasEntry>> _entries = _load();

  Future<List<NasEntry>> _load() async {
    try {
      final client = await ref
          .read(nasConnectionsProvider)
          .clientFor(widget.server.id);
      return await client.list(widget.path);
    } on Object {
      // Beim nächsten Versuch neu verbinden.
      ref.read(nasConnectionsProvider).forget(widget.server.id);
      rethrow;
    }
  }

  Future<void> _play(NasEntry entry) async {
    final url = await ref
        .read(nasProxyProvider)
        .urlFor(widget.server.id, entry.path);
    if (!mounted) return;
    await ref.read(playbackLauncherProvider)(
      context,
      PlaybackRequest(
        uri: url,
        title: entry.name.replaceFirst(RegExp(r'\.[^.]+$'), ''),
        subtitle: widget.server.name,
        isLive: false,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final title = widget.path == '/'
        ? widget.server.name
        : widget.path.split('/').last;
    return AppPage(
      title: title,
      child: FutureBuilder(
        future: _entries,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return MessageView(
              tr(nasErrorText(snapshot.error!)),
              icon: Icons.error_outline_rounded,
              onRetry: () => setState(() => _entries = _load()),
            );
          }
          final entries = snapshot.data;
          if (entries == null) {
            return const Center(child: CircularProgressIndicator());
          }
          final shown = [
            for (final e in entries)
              if (e.isDirectory || e.isVideo) e,
          ];
          if (shown.isEmpty) {
            return MessageView(
              tr('Hier liegen keine Ordner oder Videos.'),
              icon: Icons.folder_off_rounded,
            );
          }
          return Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 820),
              child: ListView.builder(
                padding: const EdgeInsets.all(8),
                itemExtent: 70,
                itemCount: shown.length,
                itemBuilder: (context, i) {
                  final entry = shown[i];
                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: FocusCard(
                      autofocus: i == 0,
                      focusedScale: 1.01,
                      borderRadius: const BorderRadius.all(Radius.circular(14)),
                      onTap: () => entry.isDirectory
                          ? Navigator.push(
                              context,
                              MaterialPageRoute<void>(
                                builder: (_) => NasBrowser(
                                  server: widget.server,
                                  path: entry.path,
                                ),
                              ),
                            )
                          : unawaited(_play(entry)),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        child: Row(
                          children: [
                            Icon(
                              entry.isDirectory
                                  ? Icons.folder_rounded
                                  : Icons.movie_rounded,
                              color: entry.isDirectory
                                  ? AppColors.violet
                                  : AppColors.cyan,
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Text(
                                entry.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            if (!entry.isDirectory)
                              Text(
                                sizeText(entry.size),
                                style: const TextStyle(
                                  color: AppColors.textMuted,
                                  fontSize: 13,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          );
        },
      ),
    );
  }
}
