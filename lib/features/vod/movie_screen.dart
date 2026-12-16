import '../../core/l10n/l10n.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_theme.dart';
import '../../core/widgets/app_button.dart';
import '../../core/widgets/app_page.dart';
import '../../core/widgets/network_picture.dart';
import '../../data/repositories/user_data_repository.dart';
import '../../data/database/app_database.dart';
import '../downloads/download_button.dart';
import 'poster_card.dart';
import 'vod_info.dart';
import 'vod_playback.dart';
import 'vod_providers.dart';

class MovieScreen extends ConsumerWidget {
  const MovieScreen(this.movie, {super.key});

  final VodItem movie;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(movieDetailsProvider(movie.id));
    final details = state.value;
    final info = details?.info;
    final progress = ref.watch(movieProgressProvider(movie.id)).value;
    final started = progress != null && progress.isStarted;
    final width = MediaQuery.sizeOf(context).width;
    final wide = width >= 600;
    final posterWidth = !wide
        ? 160.0
        : width >= 900
        ? 240.0
        : 170.0;

    void play([Duration startAt = Duration.zero]) => ref.playMovie(
      context,
      movie,
      extension: details?.extension,
      startAt: startAt,
    );

    final poster = ClipRRect(
      borderRadius: AppTheme.radius,
      child: NetworkPicture(
        info?.image ?? movie.image,
        width: posterWidth,
        height: posterWidth * 1.5,
        fallback: const PosterFallback(),
      ),
    );
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        VodFacts(item: movie, info: info, duration: details?.duration),
        const SizedBox(height: 16),
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            AppButton(
              label: started
                  ? tr('Fortsetzen ab {0}', [positionText(progress.position)])
                  : tr('Abspielen'),
              icon: Icons.play_arrow_rounded,
              primary: true,
              autofocus: true,
              onPressed: () =>
                  play(started ? progress.position : Duration.zero),
            ),
            if (started)
              AppButton(
                label: tr('Von Anfang'),
                icon: Icons.replay_rounded,
                onPressed: play,
              ),
            FavoriteButton(movie),
            DownloadButton(
              kind: MediaKind.movie,
              itemId: movie.id,
              title: movie.title,
              extension: details?.extension ?? movie.extension ?? 'mp4',
              image: movie.image,
            ),
          ],
        ),
        if (started) ...[
          const SizedBox(height: 12),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 360),
            child: LinearProgressIndicator(
              value: progress.progress,
              color: AppColors.accentBright,
              backgroundColor: AppColors.outline,
            ),
          ),
        ],
        const SizedBox(height: 12),
        if (info != null)
          VodPlot(title: movie.title, info: info)
        else if (state.isLoading)
          const Padding(
            padding: EdgeInsets.all(10),
            child: CircularProgressIndicator(),
          )
        else
          // Abspielen geht auch ohne die Beschreibung.
          Padding(
            padding: EdgeInsets.all(10),
            child: Text(
              tr('Die Beschreibung ist gerade nicht verfügbar.'),
              style: TextStyle(color: AppColors.textMuted),
            ),
          ),
      ],
    );

    return AppPage(
      title: movie.title,
      backdrop: info?.backdrop,
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(8),
        child: wide
            ? Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  poster,
                  const SizedBox(width: 28),
                  Expanded(child: content),
                ],
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(child: poster),
                  const SizedBox(height: 20),
                  content,
                ],
              ),
      ),
    );
  }
}
