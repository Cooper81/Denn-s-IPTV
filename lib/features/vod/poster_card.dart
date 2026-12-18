import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_theme.dart';
import '../../core/widgets/focus_card.dart';
import '../../core/widgets/network_picture.dart';
import 'vod_providers.dart';
import '../../core/widgets/marquee_text.dart';

/// Cover mit Titel im Gitter.
class PosterCard extends StatelessWidget {
  const PosterCard(this.item, {super.key, required this.onTap, this.handle});

  static const titleHeight = 44.0;

  final VodItem item;
  final VoidCallback onTap;

  /// Die Streifen zum Ziehen, solange sich ein Ordner anordnen lässt.
  final Widget? handle;

  @override
  Widget build(BuildContext context) => FocusCard(
    onTap: onTap,
    semanticLabel: item.title,
    borderRadius: const BorderRadius.all(Radius.circular(12)),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: ClipRRect(
            borderRadius: const BorderRadius.vertical(top: Radius.circular(12)),
            child: LayoutBuilder(
              builder: (context, constraints) => Stack(
                fit: StackFit.expand,
                children: [
                  NetworkPicture(
                    item.image,
                    width: constraints.maxWidth,
                    height: constraints.maxHeight,
                    fallback: const PosterFallback(),
                  ),
                  if (item.rating case final rating? when rating > 0)
                    Positioned(top: 6, right: 6, child: _Rating(rating)),
                ],
              ),
            ),
          ),
        ),
        ExcludeSemantics(
          child: Container(
            height: titleHeight,
            alignment: Alignment.centerLeft,
            padding: EdgeInsets.only(left: 8, right: handle == null ? 8 : 0),
            child: Row(
              children: [
                Expanded(
                  child: MarqueeText(
                    item.title,
                    maxLines: 2,
                    style: const TextStyle(
                      fontSize: 13,
                      height: 1.2,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                ?handle,
              ],
            ),
          ),
        ),
      ],
    ),
  );
}

class PosterFallback extends StatelessWidget {
  const PosterFallback({super.key});

  @override
  Widget build(BuildContext context) => const ColoredBox(
    color: AppColors.surfaceHigh,
    child: Center(
      child: Icon(Icons.movie_rounded, size: 36, color: AppColors.textMuted),
    ),
  );
}

class _Rating extends StatelessWidget {
  const _Rating(this.rating);

  final double rating;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: const BoxDecoration(
      color: Color(0xB3000000),
      borderRadius: BorderRadius.all(Radius.circular(6)),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.star_rounded, size: 13, color: AppColors.warning),
          const SizedBox(width: 2),
          Text(
            ratingText(rating),
            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
          ),
        ],
      ),
    ),
  );
}

/// "7,4"
String ratingText(double rating) =>
    rating.toStringAsFixed(1).replaceFirst('.', ',');
