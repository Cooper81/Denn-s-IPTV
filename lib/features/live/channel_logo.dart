import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_theme.dart';
import '../../data/database/app_database.dart';

class ChannelLogo extends StatelessWidget {
  const ChannelLogo(
    this.channel, {
    super.key,
    this.width = 60,
    this.height = 40,
    this.showName = false,
  });

  final Channel channel;
  final double width;
  final double height;

  /// Ersetzt ein fehlendes Logo durch den Namen, wenn er sonst nirgends steht.
  final bool showName;

  @override
  Widget build(BuildContext context) {
    final fallback = Center(
      child: showName
          ? Text(
              channel.name,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
            )
          : const Icon(
              Icons.live_tv_rounded,
              color: AppColors.textMuted,
              size: 22,
            ),
    );
    final logo = channel.logo;
    return SizedBox(
      width: width,
      height: height,
      child: logo == null
          ? fallback
          : Image.network(
              logo,
              fit: BoxFit.contain,
              excludeFromSemantics: true,
              // Logos kommen oft in voller Auflösung. Klein dekodiert brauchen
              // sie nur einen Bruchteil des Arbeitsspeichers.
              cacheWidth: (width * MediaQuery.devicePixelRatioOf(context))
                  .round(),
              errorBuilder: (_, _, _) => fallback,
            ),
    );
  }
}
