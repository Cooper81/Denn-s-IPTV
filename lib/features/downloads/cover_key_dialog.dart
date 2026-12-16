import '../../core/l10n/l10n.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/widgets/app_button.dart';
import '../../core/widgets/app_text_field.dart';
import '../../data/cover/cover_lookup.dart';
import '../../data/providers.dart';
import 'download_providers.dart';

/// Ist ein TMDB-Schlüssel gespeichert? Für die Anzeige in den Einstellungen.
final hasTmdbKeyProvider = FutureProvider<bool>((ref) async {
  final key = (await ref
      .watch(settingsRepositoryProvider)
      .readAll())[CoverLookup.tmdbKeySetting];
  return key != null && key.isNotEmpty;
});

/// Fragt den TMDB-Schlüssel ab und speichert ihn. Gibt eine Meldung oder
/// `null` zurück.
Future<String?> editCoverKey(BuildContext context, WidgetRef ref) async {
  final settings = ref.read(settingsRepositoryProvider);
  final current = (await settings.readAll())[CoverLookup.tmdbKeySetting] ?? '';
  if (!context.mounted) return null;
  final controller = TextEditingController(text: current);
  final result = await showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(tr('Cover aus dem Internet')),
      content: SizedBox(
        width: 440,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 12,
          children: [
            Text(
              tr(
                'Serien findet die App automatisch über TVmaze. Für Filme braucht sie einen kostenlosen Schlüssel von themoviedb.org (Konto, Einstellungen, API). Gesendet werden nur Titel und Jahr.',
              ),
            ),
            AppTextField(
              controller: controller,
              label: tr('TMDB-Schlüssel oder Lesezugriffstoken'),
              hint: tr('leer lassen für nur Serien'),
              icon: Icons.key_rounded,
              autofocus: true,
              textInputAction: TextInputAction.done,
              onSubmitted: () => Navigator.pop(context, controller.text),
            ),
          ],
        ),
      ),
      actionsPadding: const EdgeInsets.all(20),
      actions: [
        AppButton(
          label: tr('Abbrechen'),
          onPressed: () => Navigator.pop(context),
        ),
        AppButton(
          label: tr('Speichern'),
          primary: true,
          onPressed: () => Navigator.pop(context, controller.text),
        ),
      ],
    ),
  );
  controller.dispose();
  if (result == null) return null;
  final key = result.trim();
  await settings.write(CoverLookup.tmdbKeySetting, key.isEmpty ? null : key);
  // Neu suchen: auch Titel, zu denen bisher nichts gefunden wurde.
  ref
    ..invalidate(hasTmdbKeyProvider)
    ..invalidate(coverLookupProvider);
  return key.isEmpty
      ? tr(
          'Der Schlüssel ist entfernt. Filme bekommen keine Cover mehr aus dem Internet.',
        )
      : tr('Gespeichert. Fehlende Cover werden jetzt gesucht.');
}
