import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../platform/device.dart';
import '../theme/app_theme.dart';
import 'app_button.dart';
import 'network_picture.dart';

/// Hintergrund und Ränder jeder Seite. Fernseher schneiden oft den Bildrand ab,
/// dort ist der Abstand deshalb größer.
class AppPage extends ConsumerWidget {
  const AppPage({super.key, required this.child, this.title, this.backdrop});

  final Widget child;

  /// Mit Titel erscheint eine Kopfzeile samt Zurück-Knopf.
  final String? title;

  /// Bild hinter dem Inhalt, stark abgedunkelt.
  final String? backdrop;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isTv = ref.watch(isTvProvider);
    final canPop = ModalRoute.canPopOf(context) ?? false;
    return Scaffold(
      body: DecoratedBox(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [AppColors.backgroundTop, AppColors.background],
          ),
        ),
        child: _Backdrop(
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
                              label: 'Zurück',
                              onPressed: () => Navigator.maybePop(context),
                            ),
                            const SizedBox(width: 8),
                          ],
                          Expanded(
                            child: Text(
                              title!,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.headlineSmall
                                  ?.copyWith(fontWeight: FontWeight.w700),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      Expanded(child: child),
                    ],
                  ),
          ),
        ),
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

class AppLogo extends StatelessWidget {
  const AppLogo({super.key, this.size = 40});

  final double size;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(size / 4),
    child: Image.asset(
      'assets/branding/icon_256.png',
      width: size,
      height: size,
      excludeFromSemantics: true,
    ),
  );
}
