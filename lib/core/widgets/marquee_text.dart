import 'package:material_ui/material_ui.dart';

/// Einzeiliger Text, der als Laufschrift durchläuft, solange die umgebende
/// Fläche angewählt ist und er nicht ganz hineinpasst. Sonst endet er mit
/// Auslassungspunkten.
class MarqueeText extends StatefulWidget {
  const MarqueeText(this.text, {super.key, this.style});

  final String text;
  final TextStyle? style;

  @override
  State<MarqueeText> createState() => _MarqueeTextState();
}

class _MarqueeTextState extends State<MarqueeText>
    with SingleTickerProviderStateMixin {
  /// Stillstand am Anfang und am Ende, damit man beides lesen kann.
  static const _pause = 1200;

  /// Punkte je Sekunde.
  static const _speed = 40;

  late final _controller = AnimationController(vsync: this);

  @override
  void didUpdateWidget(MarqueeText old) {
    super.didUpdateWidget(old);
    if (old.text != widget.text) _controller.reset();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final focused = Focus.maybeOf(context)?.hasFocus ?? false;
    return LayoutBuilder(
      builder: (context, constraints) {
        final style = DefaultTextStyle.of(context).style.merge(widget.style);
        final painter = TextPainter(
          text: TextSpan(text: widget.text, style: style),
          maxLines: 1,
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
        )..layout();
        final size = painter.size;
        painter.dispose();
        final overflow = size.width - constraints.maxWidth;
        // In einem winzigen Spalt liefe nichts Lesbares durch.
        if (!focused || overflow <= 0 || constraints.maxWidth < 40) {
          _controller.reset();
          return Text(
            widget.text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: widget.style,
          );
        }
        final travel = (overflow / _speed * 1000).round();
        final total = Duration(milliseconds: travel + 2 * _pause);
        if (!_controller.isAnimating || _controller.duration != total) {
          _controller
            ..duration = total
            ..repeat();
        }
        return SizedBox(
          width: constraints.maxWidth,
          height: size.height,
          child: ClipRect(
            child: AnimatedBuilder(
              animation: _controller,
              builder: (context, child) {
                final time = _controller.value * total.inMilliseconds;
                final progress = ((time - _pause) / travel).clamp(0.0, 1.0);
                return Transform.translate(
                  offset: Offset(-overflow * progress, 0),
                  child: child,
                );
              },
              child: OverflowBox(
                alignment: Alignment.centerLeft,
                maxWidth: double.infinity,
                child: Text(
                  widget.text,
                  maxLines: 1,
                  softWrap: false,
                  style: widget.style,
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
