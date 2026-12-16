import '../l10n/l10n.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../platform/device.dart';
import '../theme/app_theme.dart';
import 'app_background.dart';
import 'app_button.dart';
import 'network_picture.dart';

/// Hintergrund und Ränder jeder Seite. Fernseher schneiden oft den Bildrand ab,
/// dort ist der Abstand deshalb größer.
class AppPage extends ConsumerWidget {
  const AppPage({
    super.key,
    required this.child,
    this.title,
    this.trailing,
    this.backdrop,
  });

  final Widget child;

  /// Mit Titel erscheint eine Kopfzeile samt Zurück-Knopf.
  final String? title;

  /// Rechts in der Kopfzeile, zum Beispiel ein Suchfeld.
  final Widget? trailing;

  /// Bild hinter dem Inhalt, stark abgedunkelt.
  final String? backdrop;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isTv = ref.watch(isTvProvider);
    final canPop = ModalRoute.canPopOf(context) ?? false;
    return Scaffold(
      body: Stack(
        fit: StackFit.expand,
        children: [
          const AppBackground(),
          _Backdrop(
            url: backdrop,
            child: SafeArea(
              minimum: isTv
                  ? const EdgeInsets.symmetric(horizontal: 48, vertical: 27)
                  : const EdgeInsets.all(16),
              child: title == null
                  ? child
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            // Auf dem Fernseher übernimmt das die Zurück-Taste.
                            if (canPop && !isTv) ...[
                              AppIconButton(
                                icon: Icons.arrow_back_rounded,
                                label: tr('Zurück'),
                                bordered: true,
                                onPressed: () => Navigator.maybePop(context),
                              ),
                              const SizedBox(width: 14),
                            ],
                            Container(
                              width: 5,
                              height: 26,
                              decoration: const BoxDecoration(
                                borderRadius: BorderRadius.all(
                                  Radius.circular(3),
                                ),
                                gradient: LinearGradient(
                                  begin: Alignment.topCenter,
                                  end: Alignment.bottomCenter,
                                  colors: [AppColors.cyan, AppColors.violet],
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                title!,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context).textTheme.headlineSmall
                                    ?.copyWith(fontWeight: FontWeight.w800),
                              ),
                            ),
                            ?trailing,
                          ],
                        ),
                        const SizedBox(height: 16),
                        Expanded(child: child),
                      ],
                    ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Backdrop extends StatelessWidget {
  const _Backdrop({required this.url, required this.child});

  final String? url;
  final Widget child;

  @override
  Widget build(BuildContext context) => url == null
      ? child
      : Stack(
          fit: StackFit.expand,
          children: [
            Opacity(
              opacity: 0.22,
              child: LayoutBuilder(
                builder: (context, constraints) => NetworkPicture(
                  url,
                  width: constraints.maxWidth,
                  height: constraints.maxHeight,
                ),
              ),
            ),
            child,
          ],
        );
}
