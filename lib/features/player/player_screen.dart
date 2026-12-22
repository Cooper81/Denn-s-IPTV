import '../../core/l10n/l10n.dart';

import 'dart:async';
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/platform/device.dart';
import '../../core/platform/window_fullscreen.dart';
import '../../core/widgets/app_button.dart';
import '../catalog/catalog_providers.dart';
import 'playback.dart';
import 'playback_controller.dart';
import 'player_controls.dart';
import 'player_engine.dart';
import 'player_settings.dart';
import 'swipe_levels.dart';

/// Vollbild-Wiedergabe eines Streams.
class PlayerScreen extends ConsumerWidget {
  const PlayerScreen(this.request, {super.key});

  final PlaybackRequest request;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isReady = ref.watch(
      playerSettingsProvider.select((s) => s.hasValue || s.hasError),
    );
    return isReady
        ? _Player(request)
        : const ColoredBox(color: Colors.black, child: SizedBox.expand());
  }
}

class _Player extends ConsumerStatefulWidget {
  const _Player(this.request);

  final PlaybackRequest request;

  @override
  ConsumerState<_Player> createState() => _PlayerState();
}

class _PlayerState extends ConsumerState<_Player> {
  static const _smallStep = Duration(seconds: 10);
  static const _largeStep = Duration(seconds: 30);

  late final bool _isTv = ref.read(isTvProvider);
  late final bool _isDesktop = ref.read(isDesktopProvider);
  late final bool _kiosk = ref.read(kioskProvider);
  late final WindowFullscreen _window = ref.read(windowFullscreenProvider);
  late final PlayerEngine _engine;
  late final PlaybackController _controller;
  late final AppLifecycleListener _lifecycle;

  /// Empfängt alle Tasten, auch wenn ein Knopf der Leiste angewählt ist.
  final _keys = FocusNode(
    debugLabel: 'Player',
    canRequestFocus: false,
    skipTraversal: true,
  );
  final _surface = FocusNode(debugLabel: tr('Video'));
  final _firstButton = FocusNode(debugLabel: tr('Bedienleiste'));

  Timer? _hideTimer;
  bool _visible = true;
  bool _dialogOpen = false;

  /// Wie oft die Pfeiltaste schon wiederholt wurde.
  int _repeats = 0;
  bool _fullscreen = false;

  /// Nur wenn der Player das Vollbild eingeschaltet hat, schaltet er es beim
  /// Verlassen auch wieder aus.
  bool _ownsFullscreen = false;
  double? _volumeHint;
  Timer? _volumeTimer;
  double _volumeBeforeMute = 100;
  Offset _lastTap = Offset.zero;

  bool get _inControls => _surface.canRequestFocus && !_surface.hasPrimaryFocus;

  bool get _showsMessage =>
      _controller.phase == PlaybackPhase.failed ||
      _controller.phase == PlaybackPhase.ended;

  @override
  void initState() {
    super.initState();
    final settings =
        ref.read(playerSettingsProvider).value ?? const PlayerSettings();
    _engine =
        widget.request.adopted ?? ref.read(playerEngineProvider)(settings);
    _controller = PlaybackController(
      _engine,
      widget.request,
      settings: settings,
      onSettingsChanged: ref.read(playerSettingsProvider.notifier).change,
      userData: ref.read(currentSessionProvider)?.userData,
      adopt: widget.request.adopted != null,
    )..addListener(_onPlaybackChanged);
    _lifecycle = AppLifecycleListener(onStateChange: _onLifecycle);
    unawaited(
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky),
    );
    // Android läuft laut Manifest immer im Querformat.
    if (Platform.isIOS) {
      unawaited(
        SystemChrome.setPreferredOrientations(const [
          DeviceOrientation.landscapeLeft,
          DeviceOrientation.landscapeRight,
        ]),
      );
    }
    if (_isDesktop) unawaited(_readFullscreen());
    _scheduleHide();
  }

  Future<void> _readFullscreen() async {
    final active = await _window.isActive;
    if (mounted) setState(() => _fullscreen = active);
  }

  void _onLifecycle(AppLifecycleState state) {
    // Ein minimiertes Fenster darf auf dem Desktop weiterlaufen.
    if (_isDesktop) return;
    if (state == AppLifecycleState.paused) _controller.suspend();
    if (state == AppLifecycleState.resumed) _controller.resume();
  }

  late PlaybackRequest _shownRequest = widget.request;
  PlaybackPhase _shownPhase = PlaybackPhase.loading;

  /// Die Leiste wurde mit Zurück ausgeblendet. Startet der Stream erst danach,
  /// bleibt sie weg.
  bool _hiddenByBack = false;

  void _onPlaybackChanged() {
    if (_shownRequest != _controller.request ||
        _shownPhase != _controller.phase) {
      final newTitle = _shownRequest != _controller.request;
      _shownRequest = _controller.request;
      _shownPhase = _controller.phase;
      // Ein neuer Titel und Meldungen zeigt sie wieder, das Fortschreiten des
      // Verbindens nicht.
      if (newTitle || !_hiddenByBack || _showsMessage) _reveal();
    }
    setState(() {});
    // Verschwindet der angewählte Knopf, käme sonst keine Taste mehr an.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _dialogOpen || _keys.hasFocus || _showsMessage) return;
      _surface.requestFocus();
    });
  }

  void _scheduleHide() {
    _hideTimer?.cancel();
    _hideTimer = Timer(Duration(seconds: _inControls ? 8 : 4), () {
      final busy =
          _controller.isPaused || _controller.phase != PlaybackPhase.playing;
      if (busy || _dialogOpen) {
        _scheduleHide();
      } else {
        _hide();
      }
    });
  }

  void _reveal() {
    _hiddenByBack = false;
    if (!_visible) setState(() => _visible = true);
    _scheduleHide();
  }

  void _hide() {
    _hideTimer?.cancel();
    if (!mounted) return;
    if (!_showsMessage) _surface.requestFocus();
    setState(() => _visible = false);
  }

  void _enterControls() {
    if (_visible) {
      _firstButton.requestFocus();
      _reveal();
      return;
    }
    _reveal();
    // Die Knöpfe sind erst nach dem nächsten Bild anwählbar.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _visible) _firstButton.requestFocus();
    });
  }

  Future<T?> _withDialog<T>(Future<T?> Function() show) async {
    _dialogOpen = true;
    try {
      return await show();
    } finally {
      _dialogOpen = false;
      if (mounted) _reveal();
    }
  }

  void _togglePause() {
    _controller.togglePause();
    _reveal();
  }

  void _seek(Duration step) {
    _controller.seekBy(step);
    _reveal();
  }

  void _changeVolume(double step) =>
      _setVolume(_controller.settings.volume + step);

  void _setVolume(double volume) {
    _controller.setVolume(volume);
    _volumeTimer?.cancel();
    setState(() => _volumeHint = _controller.settings.volume);
    _volumeTimer = Timer(const Duration(milliseconds: 900), () {
      if (mounted) setState(() => _volumeHint = null);
    });
  }

  void _toggleMute() {
    final volume = _controller.settings.volume;
    if (volume > 0) _volumeBeforeMute = volume;
    _setVolume(volume > 0 ? 0 : _volumeBeforeMute);
  }

  Future<void> _setFullscreen(bool active) async {
    setState(() => _fullscreen = active);
    _ownsFullscreen = active;
    await _window.set(active);
  }

  void _toggleFullscreen() {
    // Im Kiosk-Modus bleibt das Fenster im Vollbild.
    if (_isDesktop && !_kiosk) unawaited(_setFullscreen(!_fullscreen));
  }

  /// Schließt zuerst die Leiste, dann das Vollbild, dann den Player.
  void _onBack() {
    // Ist die Leiste noch da, blendet das erste Zurück sie nur aus.
    // Am Computer führt Esc dagegen gleich aus dem Vollbild.
    if (!_showsMessage && _visible && (_inControls || !_isDesktop)) {
      _hide();
      _hiddenByBack = true;
    } else if (_ownsFullscreen) {
      unawaited(_setFullscreen(false));
    } else {
      Navigator.pop(context);
    }
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final isRepeat = event is KeyRepeatEvent;
    _repeats = isRepeat ? _repeats + 1 : 0;
    return _handleKey(event.logicalKey, isRepeat: isRepeat)
        ? KeyEventResult.handled
        : KeyEventResult.ignored;
  }

  bool _handleKey(LogicalKeyboardKey key, {required bool isRepeat}) {
    final isLive = _controller.request.isLive;
    final onSurface = _surface.hasPrimaryFocus;

    // Gilt immer, auch in der Leiste und bei Fehlermeldungen.
    switch (key) {
      case LogicalKeyboardKey.channelUp || LogicalKeyboardKey.pageUp:
        return _controller.zap(1) || isLive;
      case LogicalKeyboardKey.channelDown || LogicalKeyboardKey.pageDown:
        return _controller.zap(-1) || isLive;
      case LogicalKeyboardKey.arrowUp when isLive:
        _controller.zap(1);
        _reveal();
        return true;
      case LogicalKeyboardKey.arrowDown when isLive:
        _controller.zap(-1);
        _reveal();
        return true;
      case LogicalKeyboardKey.mediaPlayPause ||
              LogicalKeyboardKey.mediaPlay ||
              LogicalKeyboardKey.mediaPause
          when !isRepeat:
        final wantsPause = key == LogicalKeyboardKey.mediaPause;
        final wantsPlay = key == LogicalKeyboardKey.mediaPlay;
        if (!(wantsPause && _controller.isPaused) &&
            !(wantsPlay && !_controller.isPaused)) {
          _togglePause();
        }
        return true;
      case LogicalKeyboardKey.mediaFastForward:
        _seek(_largeStep);
        return true;
      case LogicalKeyboardKey.mediaRewind:
        _seek(-_largeStep);
        return true;
      case LogicalKeyboardKey.mediaTrackNext when !isRepeat:
        if (!_controller.zap(1)) _controller.playNext();
        return true;
      case LogicalKeyboardKey.mediaTrackPrevious when !isRepeat:
        _controller.zap(-1);
        return true;
      case LogicalKeyboardKey.keyF || LogicalKeyboardKey.f11
          when _isDesktop && !isRepeat:
        _toggleFullscreen();
        return true;
      case LogicalKeyboardKey.keyM when _isDesktop && !isRepeat:
        _toggleMute();
        return true;
      case LogicalKeyboardKey.add || LogicalKeyboardKey.numpadAdd
          when _isDesktop:
        _changeVolume(5);
        return true;
      case LogicalKeyboardKey.minus || LogicalKeyboardKey.numpadSubtract
          when _isDesktop:
        _changeVolume(-5);
        return true;
    }
    if (_showsMessage) return false;

    if (!onSurface) {
      _reveal();
      // Aus der Leiste führt „hoch“ zurück zur Zeitleiste.
      if (key == LogicalKeyboardKey.arrowUp) {
        _surface.requestFocus();
        return true;
      }
      // Unter und über der Leiste liegt nichts Anwählbares.
      return key == LogicalKeyboardKey.arrowUp ||
          key == LogicalKeyboardKey.arrowDown;
    }
    // Wer die Taste hält, kommt schneller voran.
    final step = _repeats > 15
        ? const Duration(minutes: 1)
        : _repeats > 5
        ? _largeStep
        : _smallStep;
    switch (key) {
      case LogicalKeyboardKey.arrowLeft:
        _seek(-step);
      case LogicalKeyboardKey.arrowRight:
        _seek(step);
      case LogicalKeyboardKey.arrowUp when _isDesktop:
        _changeVolume(5);
      case LogicalKeyboardKey.arrowDown when _isDesktop:
        _changeVolume(-5);
      case LogicalKeyboardKey.arrowUp ||
          LogicalKeyboardKey.arrowDown ||
          LogicalKeyboardKey.contextMenu:
        _enterControls();
      case LogicalKeyboardKey.space:
        if (!isRepeat) _togglePause();
      case LogicalKeyboardKey.select ||
          LogicalKeyboardKey.enter ||
          LogicalKeyboardKey.numpadEnter ||
          LogicalKeyboardKey.gameButtonA:
        if (isRepeat) return true;
        // Bei Live führt OK in die Leiste, bei Filmen hält es an.
        if (isLive) {
          _enterControls();
        } else {
          _togglePause();
        }
      default:
        return false;
    }
    return true;
  }

  void _onTap() {
    if (_visible) {
      _hide();
    } else {
      _reveal();
    }
  }

  void _onDoubleTap() {
    if (_isDesktop) {
      _toggleFullscreen();
      return;
    }
    final width = context.size!.width;
    if (_lastTap.dx < width / 3) {
      _seek(-_smallStep);
    } else if (_lastTap.dx > width * 2 / 3) {
      _seek(_smallStep);
    } else {
      _togglePause();
    }
  }

  void _onPointerSignal(PointerSignalEvent event) {
    if (_isDesktop &&
        event is PointerScrollEvent &&
        event.scrollDelta.dy != 0) {
      _changeVolume(event.scrollDelta.dy < 0 ? 5 : -5);
    }
  }

  @override
  void dispose() {
    _hideTimer?.cancel();
    _volumeTimer?.cancel();
    _lifecycle.dispose();
    _controller
      ..removeListener(_onPlaybackChanged)
      ..dispose();
    // Die Vorschau der Senderliste läuft nach dem Verkleinern weiter.
    final phase = _controller.phase;
    final keep =
        _controller.request.isLive &&
        phase == PlaybackPhase.playing &&
        (widget.request.release?.call(_engine) ?? false);
    if (keep) {
      _engine
        ..onCompleted = null
        ..onFailed = null;
    } else {
      unawaited(_engine.dispose());
    }
    _keys.dispose();
    _surface.dispose();
    _firstButton.dispose();
    if (_ownsFullscreen) unawaited(_window.set(false));
    unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge));
    if (Platform.isIOS) {
      unawaited(SystemChrome.setPreferredOrientations(const []));
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: false,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) _onBack();
    },
    child: Scaffold(
      backgroundColor: Colors.black,
      body: Focus(
        focusNode: _keys,
        onKeyEvent: _onKey,
        child: Stack(
          fit: StackFit.expand,
          children: [
            _Picture(engine: _engine, format: _controller.settings.format),
            if (_showsMessage) _buildMessage() else _buildSurface(),
            if (_volumeHint != null)
              IgnorePointer(
                child: LevelIndicator(
                  icon: _volumeHint == 0
                      ? Icons.volume_off_rounded
                      : Icons.volume_up_rounded,
                  level: _volumeHint! / 100,
                ),
              ),
          ],
        ),
      ),
    ),
  );

  Widget _buildMessage() {
    final request = _controller.request;
    final next = _controller.next;
    void leave() => Navigator.pop(context);
    if (_controller.phase == PlaybackPhase.failed) {
      return _Message(
        // Jeder Sender bekommt eine neue Meldung samt Fokus auf dem Knopf.
        key: ValueKey(('failed', request)),
        title: request.title,
        text: tr('Der Stream lässt sich gerade nicht abspielen.'),
        action: tr('Erneut versuchen'),
        onAction: _controller.retry,
        onBack: leave,
      );
    }
    if (next != null) {
      return _Message(
        key: const ValueKey('next'),
        title: _controller.settings.autoNext
            ? tr('Nächste Folge in {0} s', [_controller.nextIn])
            : tr('Nächste Folge'),
        text: next.subtitle ?? next.title,
        action: tr('Jetzt abspielen'),
        onAction: _controller.playNext,
        onBack: leave,
      );
    }
    return _Message(
      key: const ValueKey('ended'),
      title: request.title,
      text: request.watched == null
          ? tr('Ende der Aufzeichnung')
          : tr('Du hast alles gesehen.'),
      action: tr('Nochmal ansehen'),
      onAction: _controller.restart,
      onBack: leave,
    );
  }

  /// Nimmt Maus und Touch entgegen und zeigt die Bedienleiste.
  Widget _buildSurface() {
    final surface = Listener(
      onPointerSignal: _onPointerSignal,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _onTap,
        onDoubleTapDown: (details) => _lastTap = details.localPosition,
        onDoubleTap: _onDoubleTap,
        child: Focus(
          focusNode: _surface,
          autofocus: true,
          child: Center(
            child: switch (_controller.phase) {
              PlaybackPhase.reconnecting => _Waiting(
                tr('Verbindung wird wiederhergestellt …'),
              ),
              PlaybackPhase.loading => const _Waiting(null),
              _ => ValueListenableBuilder(
                valueListenable: _engine.buffering,
                builder: (_, buffering, _) => buffering && !_controller.isPaused
                    ? const _Waiting(null)
                    : const SizedBox(),
              ),
            },
          ),
        ),
      ),
    );
    return MouseRegion(
      cursor: _visible ? MouseCursor.defer : SystemMouseCursors.none,
      onHover: (_) => _reveal(),
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (_isTv || _isDesktop) surface else SwipeLevels(child: surface),
          IgnorePointer(
            ignoring: !_visible,
            child: ExcludeFocus(
              excluding: !_visible,
              child: AnimatedOpacity(
                opacity: _visible ? 1 : 0,
                duration: const Duration(milliseconds: 180),
                child: PlayerControls(
                  controller: _controller,
                  engine: _engine,
                  firstButton: _firstButton,
                  isTv: _isTv,
                  isDesktop: _isDesktop,
                  canToggleFullscreen: !_kiosk,
                  isFullscreen: _fullscreen,
                  onBack: () => Navigator.pop(context),
                  onStop: () => Navigator.pop(context),
                  onToggleFullscreen: _toggleFullscreen,
                  onToggleMute: _toggleMute,
                  onInteraction: _scheduleHide,
                  onDialog: _withDialog,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Picture extends StatelessWidget {
  const _Picture({required this.engine, required this.format});

  final PlayerEngine engine;
  final PictureFormat format;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => Center(
      child: AspectRatio(
        aspectRatio: format == PictureFormat.wide
            ? 16 / 9
            : constraints.maxWidth / constraints.maxHeight,
        child: engine.buildVideo(switch (format) {
          PictureFormat.fit => BoxFit.contain,
          PictureFormat.zoom => BoxFit.cover,
          PictureFormat.fill || PictureFormat.wide => BoxFit.fill,
        }),
      ),
    ),
  );
}

class _Waiting extends StatelessWidget {
  const _Waiting(this.text);

  final String? text;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    spacing: 16,
    children: [
      const CircularProgressIndicator(color: Colors.white),
      if (text != null) Text(text!, style: const TextStyle(fontSize: 16)),
    ],
  );
}

class _Message extends StatelessWidget {
  const _Message({
    super.key,
    required this.title,
    required this.text,
    required this.action,
    required this.onAction,
    required this.onBack,
  });

  final String title;
  final String text;
  final String action;
  final VoidCallback onAction;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: const Color(0xB3000000),
    child: Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              title,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            Text(
              text,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 17),
            ),
            const SizedBox(height: 20),
            Wrap(
              spacing: 12,
              runSpacing: 12,
              alignment: WrapAlignment.center,
              children: [
                AppButton(
                  label: action,
                  autofocus: true,
                  primary: true,
                  onPressed: onAction,
                ),
                AppButton(label: tr('Zurück'), onPressed: onBack),
              ],
            ),
          ],
        ),
      ),
    ),
  );
}
