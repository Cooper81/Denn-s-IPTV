import 'package:material_ui/material_ui.dart';

import '../theme/app_theme.dart';

/// Grundbaustein für alles Anwählbare. Fokus per Fernbedienung oder Tastatur
/// zeigt einen Rahmen und vergrößert leicht, Maus und Touch funktionieren auch.
class FocusCard extends StatefulWidget {
  const FocusCard({
    super.key,
    required this.child,
    required this.onTap,
    this.autofocus = false,
    this.focusNode,
    this.borderRadius = AppTheme.radius,
    this.focusedScale = 1.04,
    this.color = AppColors.surface,
    this.gradient,
    this.semanticLabel,
    this.onHighlight,
  });

  final Widget child;

  /// `null` deaktiviert die Karte, sie ist dann nicht anwählbar.
  final VoidCallback? onTap;
  final bool autofocus;
  final FocusNode? focusNode;
  final BorderRadius borderRadius;
  final double focusedScale;
  final Color color;
  final Gradient? gradient;
  final String? semanticLabel;

  /// Meldet, wenn die Karte angewählt oder mit der Maus überfahren wird.
  final VoidCallback? onHighlight;

  @override
  State<FocusCard> createState() => _FocusCardState();
}

class _FocusCardState extends State<FocusCard> {
  static const _duration = Duration(milliseconds: 140);

  /// Zeitpunkt des letzten Fokuswechsels, gemeinsam für alle Karten.
  static DateTime _lastFocusChange = DateTime(0);

  bool _focused = false;
  bool _hovered = false;

  void _onFocusChange(bool focused) {
    if (!focused) return;
    widget.onHighlight?.call();
    // Bei gedrückt gehaltener Taste ohne Animation: Sonst käme die Liste nicht
    // hinterher und der Fokus spränge aus ihr heraus.
    final now = DateTime.now();
    final fast = now.difference(_lastFocusChange) < _duration;
    _lastFocusChange = now;
    Scrollable.ensureVisible(
      context,
      alignment: 0.5,
      duration: fast ? Duration.zero : _duration,
      curve: Curves.easeOut,
    );
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onTap != null;
    return Semantics(
      button: true,
      enabled: enabled,
      label: widget.semanticLabel,
      child: FocusableActionDetector(
        enabled: enabled,
        autofocus: widget.autofocus,
        focusNode: widget.focusNode,
        mouseCursor: enabled
            ? SystemMouseCursors.click
            : SystemMouseCursors.basic,
        onFocusChange: _onFocusChange,
        onShowFocusHighlight: (value) => setState(() => _focused = value),
        onShowHoverHighlight: (value) {
          setState(() => _hovered = value);
          if (value) widget.onHighlight?.call();
        },
        actions: {
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) => widget.onTap?.call(),
          ),
        },
        child: GestureDetector(
          onTap: widget.onTap,
          child: AnimatedScale(
            scale: _focused ? widget.focusedScale : 1,
            duration: _duration,
            curve: Curves.easeOut,
            child: AnimatedContainer(
              duration: _duration,
              decoration: BoxDecoration(
                color: widget.gradient == null ? widget.color : null,
                gradient: widget.gradient,
                borderRadius: widget.borderRadius,
                boxShadow: [
                  if (_focused)
                    BoxShadow(
                      color: AppColors.accent.withValues(alpha: 0.5),
                      blurRadius: 24,
                    ),
                ],
              ),
              foregroundDecoration: BoxDecoration(
                borderRadius: widget.borderRadius,
                color: _hovered && !_focused
                    ? Colors.white.withValues(alpha: 0.06)
                    : null,
                border: Border.all(
                  color: _focused ? Colors.white : Colors.transparent,
                  width: 3,
                ),
              ),
              child: Opacity(opacity: enabled ? 1 : 0.5, child: widget.child),
            ),
          ),
        ),
      ),
    );
  }
}
