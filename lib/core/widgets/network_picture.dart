import 'package:material_ui/material_ui.dart';

/// Bild aus dem Internet, nur so groß geladen und dekodiert wie nötig.
class NetworkPicture extends StatelessWidget {
  const NetworkPicture(
    this.url, {
    super.key,
    required this.width,
    this.height,
    this.fit = BoxFit.cover,
    this.fallback = const SizedBox(),
  });

  final String? url;

  /// Angezeigte Breite, bestimmt die Auflösung.
  final double width;
  final double? height;
  final BoxFit fit;

  /// Solange das Bild fehlt oder nicht geladen werden kann.
  final Widget fallback;

  @override
  Widget build(BuildContext context) {
    final url = this.url;
    final pixels = (width * MediaQuery.devicePixelRatioOf(context)).round();
    Widget picture(String source, ImageErrorWidgetBuilder onError) =>
        Image.network(
          source,
          fit: fit,
          width: width,
          height: height,
          cacheWidth: pixels,
          excludeFromSemantics: true,
          errorBuilder: onError,
          frameBuilder: (_, child, frame, loadedSynchronously) =>
              frame == null && !loadedSynchronously ? fallback : child,
        );

    Widget build(String url) {
      final sized = sizedImageUrl(url, pixels);
      return picture(
        sized,
        (_, _, _) =>
            sized == url ? fallback : picture(url, (_, _, _) => fallback),
      );
    }

    return SizedBox(
      width: width,
      height: height,
      child: url == null ? fallback : build(url),
    );
  }
}

/// Die meisten Cover kommen von TMDB, dort steht die Größe in der Adresse. Eine
/// passende Größe spart auf schwachen Geräten viel Ladezeit. Andere Adressen
/// bleiben unverändert.
String sizedImageUrl(String url, int pixels) {
  final match = RegExp(r'^https?://image\.tmdb\.org/t/p/(\w+)/(\w+\.\w+)$')
      .firstMatch(url);
  if (match == null) return url;
  // Nur diese Breiten gibt es für jede Art von Bild.
  final size = pixels <= 300
      ? 'w300'
      : pixels <= 500
      ? 'w500'
      : pixels <= 780
      ? 'w780'
      : 'w1280';
  return 'https://image.tmdb.org/t/p/$size/${match[2]}';
}
