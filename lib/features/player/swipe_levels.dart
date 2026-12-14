import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/platform/device_levels.dart';
import '../../core/theme/app_theme.dart';

/// Senkrechtes Wischen: links Helligkeit, rechts Lautstärke.
class SwipeLevels extends ConsumerStatefulWidget {
  const SwipeLevels({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<SwipeLevels> createState() => _SwipeLevelsState();
}

class _SwipeLevelsState extends ConsumerState<SwipeLevels> {
  /// Am oberen und unteren Rand wischt man die Systemleisten herein.
  static const _edge = 40.0;

  late final _levels = ref.read(deviceLevelsProvider);
  Timer? _hideTimer;
  bool _isVolume = false;
  bool _visible = false;

  /// `null`, solange der Ausgangswert nicht bekannt ist.
  double? _level;
  int _drag = 0;
  bool _brightnessChanged = false;

  Future<void> _begin(DragStartDetails details) async {
    final size = context.size!;
    final start = details.localPosition;
    final drag = ++_drag;
    _level = null;
    if (start.dy < _edge || start.dy > size.height - _edge) return;
    _isVolume = start.dx > size.width / 2;
    double level;
    try {
      level = await (_isVolume ? _levels.volume : _levels.brightness);
    } on PlatformException {
      return;
    }
    if (mounted && drag == _drag) _show(level);
  }

  void _move(DragUpdateDetails details) {
    final level = _level;
    if (level == null) return;
    // Etwa zwei Drittel der Höhe reichen für den ganzen Bereich.
    final change = -details.delta.dy / (context.size!.height * 0.66);
    final next = (level + change).clamp(0.0, 1.0);
    if (_isVolume) {
      unawaited(_levels.setVolume(next));
    } else {
      _brightnessChanged = true;
      unawaited(_levels.setBrightness(next));
    }
    _show(next);
  }

  void _show(double level) {
    _hideTimer?.cancel();
    _hideTimer = Timer(const Duration(milliseconds: 900), () {
      if (mounted) setState(() => _visible = false);
    });
    setState(() {
      _level = level;
      _visible = true;
    });
  }

  void _end() {
    _drag++;
    _level = null;
  }

  @override
  void dispose() {
    _hideTimer?.cancel();
    if (_brightnessChanged) unawaited(_levels.resetBrightness());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
    supportedDevices: const {PointerDeviceKind.touch},
    onVerticalDragStart: (details) => unawaited(_begin(details)),
    onVerticalDragUpdate: _move,
    onVerticalDragEnd: (_) => _end(),
    onVerticalDragCancel: _end,
    child: Stack(
      fit: StackFit.expand,
      children: [
        widget.child,
        IgnorePointer(
          child: AnimatedOpacity(
            opacity: _visible ? 1 : 0,
            duration: const Duration(milliseconds: 150),
            child: LevelIndicator(
              icon: _isVolume
                  ? Icons.volume_up_rounded
                  : Icons.brightness_6_rounded,
              level: _level,
            ),
          ),
        ),
      ],
    ),
  );
}

class LevelIndicator extends StatefulWidget {
  const LevelIndicator({super.key, required this.icon, required this.level});

  final IconData icon;

  /// `null` lässt beim Ausblenden den letzten Wert stehen.
  final double? level;

  @override
  State<LevelIndicator> createState() => _LevelIndicatorState();
}

class _LevelIndicatorState extends State<LevelIndicator> {
  double _last = 0;

  @override
  Widget build(BuildContext context) {
    _last = widget.level ?? _last;
    return Align(
      alignment: const Alignment(0, -0.6),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
        decoration: const BoxDecoration(
          color: Color(0xCC000000),
          borderRadius: BorderRadius.all(Radius.circular(24)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 12,
          children: [
            Icon(widget.icon, size: 22),
            SizedBox(
              width: 140,
              child: LinearProgressIndicator(
                value: _last,
                minHeight: 4,
                color: AppColors.accentBright,
                backgroundColor: AppColors.outline,
                borderRadius: const BorderRadius.all(Radius.circular(2)),
              ),
            ),
            SizedBox(
              width: 44,
              child: Text(
                '${(_last * 100).round()} %',
                textAlign: TextAlign.end,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
