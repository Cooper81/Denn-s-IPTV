import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

import 'highlight.dart';

/// Text, der als Laufschrift durchläuft, wenn er nicht in seine [maxLines]
/// Zeilen passt. Passt er, steht er wie jeder andere Text.
///
/// Am Handy läuft er immer. Am Fernseher und am Computer erst, wenn sein
/// Eintrag markiert ist oder der Zeiger darüber steht.
class MarqueeText extends StatefulWidget {
  const MarqueeText(
    this.text, {
    super.key,
    this.style,
    this.maxLines = 1,
    this.textAlign,
  });

  final String text;
  final TextStyle? style;
  final int maxLines;
  final TextAlign? textAlign;

  @override
  State<MarqueeText> createState() => _MarqueeTextState();
}

class _MarqueeTextState extends State<MarqueeText> {
  /// Auch Text ohne anwählbare Fläche läuft unter dem Zeiger.
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final highlighted =
        MarqueeAlways.of(context) || Highlight.of(context) || _hovered;
    return MouseRegion(
      opaque: false,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: _Marquee(
        // Wer Bewegungen abgestellt hat, bekommt die Auslassungspunkte.
        animate:
            highlighted &&
            TickerMode.valuesOf(context).enabled &&
            !MediaQuery.disableAnimationsOf(context),
        child: Text(
          widget.text,
          maxLines: widget.maxLines,
          overflow: TextOverflow.ellipsis,
          textAlign: widget.textAlign,
          style: widget.style,
        ),
      ),
    );
  }
}

class _Marquee extends SingleChildRenderObjectWidget {
  const _Marquee({required this.animate, required super.child});

  final bool animate;

  @override
  RenderMarquee createRenderObject(BuildContext context) =>
      RenderMarquee(animate);

  @override
  void updateRenderObject(BuildContext context, RenderMarquee renderObject) =>
      renderObject.animate = animate;
}

/// Gibt einem abgeschnittenen Text seine volle Breite und schiebt ihn hinter
/// einem Ausschnitt hin und her. Ein eigenes Layout statt eines
/// `LayoutBuilder`, damit es auch in Dialogen funktioniert, die nach der
/// natürlichen Breite fragen.
class RenderMarquee extends RenderProxyBox {
  RenderMarquee(this._animate);

  /// Stillstand am Anfang und am Ende, damit man beides lesen kann.
  static const _pause = 1200;

  /// Punkte je Sekunde.
  static const _speed = 40;

  /// In einem winzigen Spalt liefe nichts Lesbares durch.
  static const _narrowest = 40.0;

  bool _animate;
  set animate(bool value) {
    if (value == _animate) return;
    _animate = value;
    markNeedsLayout();
  }

  Ticker? _ticker;
  Duration _elapsed = Duration.zero;

  /// So weit ragt der Text über den Platz hinaus, 0 heißt: er passt.
  double _overflow = 0;

  /// Wie weit der Text gerade nach links geschoben ist.
  double get shift {
    if (_overflow <= 0) return 0;
    final travel = _overflow / _speed * 1000;
    final time = _elapsed.inMilliseconds % (travel + 2 * _pause);
    return _overflow * ((time - _pause) / travel).clamp(0.0, 1.0);
  }

  @override
  void performLayout() {
    final box = child!;
    box.layout(constraints, parentUsesSize: true);
    size = box.size;
    var overflow = 0.0;
    final width = constraints.maxWidth;
    if (_animate && width.isFinite && width >= _narrowest && _cutOff(box)) {
      final full = box.getMaxIntrinsicWidth(double.infinity).ceilToDouble() + 1;
      if (full > width) {
        box.layout(
          BoxConstraints(minWidth: full, maxWidth: full),
          parentUsesSize: true,
        );
        size = constraints.constrain(Size(width, box.size.height));
        overflow = full - size.width;
      }
    }
    if (overflow != _overflow) _elapsed = Duration.zero;
    _overflow = overflow;
    _run();
  }

  static bool _cutOff(RenderObject object) {
    if (object is RenderParagraph) return object.didExceedMaxLines;
    var cut = false;
    object.visitChildren((inner) => cut = cut || _cutOff(inner));
    return cut;
  }

  void _run() {
    final wanted = _overflow > 0 && attached;
    if (!wanted) {
      _ticker?.stop();
      return;
    }
    final ticker = _ticker ??= Ticker((elapsed) {
      _elapsed = elapsed;
      markNeedsPaint();
    });
    if (!ticker.isActive) ticker.start();
  }

  @override
  void detach() {
    _ticker?.dispose();
    _ticker = null;
    super.detach();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    if (_overflow > 0) markNeedsLayout();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    if (_overflow <= 0) {
      layer = null;
      super.paint(context, offset);
      return;
    }
    layer = context.pushClipRect(
      needsCompositing,
      offset,
      Offset.zero & size,
      (context, offset) =>
          context.paintChild(child!, offset.translate(-shift, 0)),
      oldLayer: layer as ClipRectLayer?,
    );
  }

  @override
  void applyPaintTransform(RenderObject child, Matrix4 transform) =>
      transform.translateByDouble(-shift, 0, 0, 1);
}
