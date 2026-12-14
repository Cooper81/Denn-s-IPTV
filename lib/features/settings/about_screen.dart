import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../../core/constants/app_info.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/app_button.dart';
import '../../core/widgets/app_page.dart';
import '../../core/widgets/focus_card.dart';
import '../../core/widgets/message_view.dart';

final appVersionProvider = FutureProvider(
  (ref) async => (await PackageInfo.fromPlatform()).version,
);

Future<void> _push(BuildContext context, Widget screen) =>
    Navigator.push(context, MaterialPageRoute<void>(builder: (_) => screen));

Future<void> openAbout(BuildContext context) =>
    _push(context, const AboutScreen());

class AboutScreen extends ConsumerWidget {
  const AboutScreen({super.key});

  Future<void> _openLicense(BuildContext context) async {
    final text = await rootBundle.loadString('LICENSE');
    if (!context.mounted) return;
    await _push(context, _TextScreen(title: 'MIT-Lizenz', text: text));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final version = ref.watch(appVersionProvider).value;
    const muted = TextStyle(color: AppColors.textMuted);
    return AppPage(
      title: 'Über ${AppInfo.name}',
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(12),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const AppLogo(size: 88),
                const SizedBox(height: 14),
                const Text(
                  AppInfo.name,
                  style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800),
                ),
                Text(version == null ? '' : 'Version $version', style: muted),
                const SizedBox(height: 16),
                const Text(
                  'Entwickelt von ${AppInfo.developer}\n${AppInfo.copyright}\n'
                  'Veröffentlicht unter der MIT-Lizenz',
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 12),
                const Text(
                  'Die App ist ein reiner Player und enthält keine Sender oder '
                  'Inhalte. Die Wiedergabe übernehmen libmpv und FFmpeg, die '
                  'unter eigenen Lizenzen (LGPL/GPL) stehen.',
                  textAlign: TextAlign.center,
                  style: muted,
                ),
                const SizedBox(height: 12),
                const Text(AppInfo.repositoryUrl, style: muted),
                const SizedBox(height: 20),
                Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  alignment: WrapAlignment.center,
                  children: [
                    AppButton(
                      label: 'MIT-Lizenz',
                      icon: Icons.description_outlined,
                      autofocus: true,
                      onPressed: () => _openLicense(context),
                    ),
                    AppButton(
                      label: 'Verwendete Software',
                      icon: Icons.code_rounded,
                      onPressed: () => _push(context, const _LicensesScreen()),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

final _licensesProvider = FutureProvider.autoDispose<Map<String, List<String>>>(
  (ref) async {
    final texts = <String, List<String>>{};
    await for (final entry in LicenseRegistry.licenses) {
      final text = entry.paragraphs
          .map((paragraph) => paragraph.text)
          .join('\n\n');
      for (final package in entry.packages) {
        texts.putIfAbsent(package, () => []).add(text);
      }
    }
    final names = texts.keys.toList()
      ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    return {for (final name in names) name: texts[name]!};
  },
);

/// Eigene Liste statt der von Flutter, weil sich deren Texte mit der
/// Fernbedienung nicht scrollen lassen.
class _LicensesScreen extends ConsumerWidget {
  const _LicensesScreen();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(_licensesProvider);
    final entries = state.value?.entries.toList();
    return AppPage(
      title: 'Verwendete Software',
      child: state.hasError
          ? const MessageView('Die Lizenzen konnten nicht geladen werden.')
          : entries == null
          ? const Center(child: CircularProgressIndicator())
          : ListView.builder(
              itemExtent: 56,
              itemCount: entries.length,
              itemBuilder: (context, index) {
                final MapEntry(:key, :value) = entries[index];
                return Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  child: FocusCard(
                    autofocus: index == 0,
                    focusedScale: 1.01,
                    borderRadius: const BorderRadius.all(Radius.circular(12)),
                    onTap: () => _push(
                      context,
                      _TextScreen(
                        title: key,
                        text: value.join('\n\n──────────\n\n'),
                      ),
                    ),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        child: Text(
                          key,
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
    );
  }
}

/// Langer Text, der sich auch mit Hoch und Runter scrollen lässt.
class _TextScreen extends StatefulWidget {
  const _TextScreen({required this.title, required this.text});

  final String title;
  final String text;

  @override
  State<_TextScreen> createState() => _TextScreenState();
}

class _TextScreenState extends State<_TextScreen> {
  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    final step = switch (event.logicalKey) {
      LogicalKeyboardKey.arrowDown => 80.0,
      LogicalKeyboardKey.arrowUp => -80.0,
      LogicalKeyboardKey.pageDown => 400.0,
      LogicalKeyboardKey.pageUp => -400.0,
      _ => null,
    };
    if (step == null || event is KeyUpEvent || !_scroll.hasClients) {
      return KeyEventResult.ignored;
    }
    _scroll.jumpTo(
      (_scroll.offset + step).clamp(0, _scroll.position.maxScrollExtent),
    );
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) => AppPage(
    title: widget.title,
    child: Focus(
      autofocus: true,
      onKeyEvent: _onKey,
      child: Scrollbar(
        controller: _scroll,
        child: SingleChildScrollView(
          controller: _scroll,
          padding: const EdgeInsets.all(12),
          child: SizedBox(
            width: double.infinity,
            child: Text(
              widget.text,
              style: const TextStyle(color: AppColors.textMuted, height: 1.5),
            ),
          ),
        ),
      ),
    ),
  );
}
