import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:denns_iptv/features/nas/watch_sync.dart';
import 'package:denns_iptv/features/favorites/favorites_lan.dart';
import 'package:denns_iptv/features/recordings/recording_providers.dart';
import 'package:denns_iptv/app.dart';
import 'package:denns_iptv/core/platform/device.dart';
import 'package:denns_iptv/core/widgets/app_button.dart';
import 'package:denns_iptv/data/catalog_sync_controller.dart';
import 'package:denns_iptv/data/cover/cover_lookup.dart';
import 'package:denns_iptv/data/download/size_lookup.dart';
import 'package:denns_iptv/data/repositories/settings_repository.dart';
import 'package:denns_iptv/features/downloads/download_providers.dart';
import 'package:denns_iptv/data/database/app_database.dart';
import 'package:denns_iptv/data/providers.dart';
import 'package:denns_iptv/data/repositories/profile_repository.dart';
import 'package:denns_iptv/core/platform/device_levels.dart';
import 'package:denns_iptv/core/platform/window_fullscreen.dart';
import 'package:denns_iptv/features/player/playback.dart';
import 'package:denns_iptv/features/player/player_engine.dart';
import 'package:denns_iptv/features/player/player_settings.dart';
import 'package:denns_iptv/features/settings/about_screen.dart';
import 'package:denns_iptv/features/update/update_dialog.dart';
import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'data/fake_xtream_server.dart';
import 'fake_player.dart';
import 'fake_updates.dart';

/// Startet die vollständige App gegen einen nachgestellten Server.
class AppHarness {
  AppHarness._(
    this.tester,
    this.server,
    this.db,
    this.isTv,
    this.isDesktop,
    this.usePlayer,
  );

  static Future<AppHarness> create(
    WidgetTester tester, {
    Size size = const Size(960, 540),
    bool isTv = false,
    bool isDesktop = false,
    bool usePlayer = false,
  }) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = size;
    addTearDown(tester.view.reset);
    // Ohne eigene Wahl folgt die App dem System: die Tests laufen auf Deutsch.
    tester.platformDispatcher.localeTestValue = const Locale('de', 'DE');
    addTearDown(tester.platformDispatcher.clearLocaleTestValue);
    FocusManager.instance.highlightStrategy =
        FocusHighlightStrategy.alwaysTraditional;

    final server = await tester.runAsync(() {
      // flutter_test blockiert sonst alle Netzwerkzugriffe.
      HttpOverrides.global = null;
      return FakeXtreamServer.start();
    });
    server!.responses.addAll({
      'get_live_categories': <Object>[],
      'get_live_streams': [
        for (var i = 0; i < 1234; i++) {'stream_id': i, 'name': 'Sender $i'},
      ],
      'get_vod_categories': <Object>[],
      'get_vod_streams': [
        {'stream_id': 1, 'name': 'Film'},
      ],
      'get_series_categories': <Object>[],
      'get_series': <Object>[],
    });
    final harness = AppHarness._(
      tester,
      server,
      AppDatabase(NativeDatabase.memory()),
      isTv,
      isDesktop,
      usePlayer,
    );
    addTearDown(harness._dispose);
    return harness;
  }

  /// Sendung in Minuten relativ zu jetzt, wie sie der Server liefert.
  static Map<String, Object> program(String title, int start, int stop) {
    final now = DateTime.now();
    String seconds(int minutes) =>
        '${now.add(Duration(minutes: minutes)).millisecondsSinceEpoch ~/ 1000}';
    return {
      'title': base64Encode(utf8.encode(title)),
      'description': base64Encode(utf8.encode('Über $title')),
      'start': '2026-01-02 03:04:00',
      'start_timestamp': seconds(start),
      'stop_timestamp': seconds(stop),
    };
  }

  final WidgetTester tester;
  final FakeXtreamServer server;
  final AppDatabase db;
  final bool isTv;
  final bool isDesktop;

  /// Öffnet den echten Player-Screen mit nachgestellter Abspieltechnik. Sonst
  /// landet jede Wiedergabe nur in [played].
  final bool usePlayer;
  final engine = FakeEngine();
  final levels = FakeLevels();
  final window = FakeWindow();
  final updates = FakeUpdates();
  bool hasQuit = false;
  final passwords = MemoryPasswordStore();
  final played = <PlaybackRequest>[];

  late final profiles = ProfileRepository(db, passwords);

  Future<void> addProfile(String name) =>
      complete(profiles.add(name: name, credentials: server.credentials));

  /// Lässt echte und künstliche Testzeit abwechselnd laufen. Nur so kommen
  /// Netzwerk, Datenbank und Animationen gemeinsam voran.
  Future<void> _step() async {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await tester.pump(const Duration(milliseconds: 50));
  }

  Future<void> complete(Future<void> action) async {
    var done = false;
    Object? error;
    unawaited(
      action.then<void>(
        (_) {
          done = true;
        },
        onError: (Object e) {
          error = e;
        },
      ),
    );
    for (var i = 0; i < 300 && !done && error == null; i++) {
      await _step();
    }
    if (!done) fail('Nicht abgeschlossen: $error');
  }

  /// Weitere Ersetzungen für einzelne Tests.
  final overrides = <Override>[];
  final lan = FakeLan();

  /// Dateigrößen der Downloads. Ohne Netz kennt der Test keine.
  SizeLookup sizes = _NoSizes();

  /// Erzeugt für Multiview je Bild eine eigene Abspieltechnik.
  PlayerEngine Function(PlayerSettings settings)? engines;

  Future<void> start() => tester.pumpWidget(
    ProviderScope(
      overrides: [
        databaseProvider.overrideWithValue(db),
        passwordStoreProvider.overrideWithValue(passwords),
        isTvProvider.overrideWithValue(isTv),
        isDesktopProvider.overrideWithValue(isDesktop),
        // libmpv gibt es im Test nicht.
        if (!usePlayer)
          playbackLauncherProvider.overrideWithValue(
            (_, request) async => played.add(request),
          ),
        playerEngineProvider.overrideWithValue(
          (settings) => engines?.call(settings) ?? engine,
        ),
        deviceLevelsProvider.overrideWithValue(levels),
        windowFullscreenProvider.overrideWithValue(window),
        // Im Test wird nicht im echten Netz gesucht.
        favoritesLanProvider.overrideWithValue(lan),
        watchLanEnabledProvider.overrideWithValue(false),
        // Ohne libmpv gäbe es im Test kein Bild aus Aufnahmen.
        frameGrabberProvider.overrideWithValue(
          (video, {at = Duration.zero}) async => null,
        ),
        updateServiceProvider.overrideWithValue(updates),
        // Im Test geht nichts ins Internet.
        coverLookupProvider.overrideWithValue(
          _NoCovers(SettingsRepository(db)),
        ),
        sizeLookupProvider.overrideWithValue(sizes),
        ...overrides,
        quitAppProvider.overrideWithValue(() => hasQuit = true),
        appVersionProvider.overrideWith((_) async => '1.0.0'),
      ],
      retry: (_, _) => null,
      child: const DennsIptvApp(),
    ),
  );

  /// Wartet auf echte Netzwerk- und Datenbankzugriffe, bis [finder] zutrifft.
  /// Wartet, bis die Startseite steht und der Katalog geladen ist.
  Future<void> waitForCatalog() async {
    await waitFor(find.text('LIVE-TV'));
    final container = ProviderScope.containerOf(
      tester.element(find.text('LIVE-TV')),
    );
    for (var i = 0; i < 300; i++) {
      await _step();
      final counts = container.read(catalogCountsProvider).value;
      final sync = container.read(catalogSyncControllerProvider);
      if (counts != null && counts.isNotEmpty && !sync.isRunning) {
        await tester.pump(const Duration(milliseconds: 500));
        return;
      }
    }
    fail('Der Katalog wurde nicht geladen.');
  }

  Future<void> waitGone(Finder finder) async {
    for (var i = 0; i < 300; i++) {
      await _step();
      if (finder.evaluate().isEmpty) return;
    }
    fail('Noch da: $finder');
  }

  Future<void> waitFor(Finder finder) async {
    for (var i = 0; i < 300; i++) {
      await _step();
      if (finder.evaluate().isNotEmpty) {
        // Übergänge zu Ende laufen lassen.
        await tester.pump(const Duration(milliseconds: 500));
        return;
      }
    }
    final texts = tester
        .widgetList<Text>(find.byType(Text))
        .map((text) => text.data);
    fail('Nicht erschienen: $finder. Sichtbar: $texts');
  }

  /// Öffnet die Einstellungen und darin die Kachel der Kategorie.
  Future<void> openSettings(String section) async {
    await tester.tap(
      find.byWidgetPredicate(
        (w) => w is AppIconButton && w.label == 'Einstellungen',
      ),
    );
    await waitFor(find.text(section));
    await tester.ensureVisible(find.text(section));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text(section));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
  }

  Future<void> press(LogicalKeyboardKey key) async {
    await tester.sendKeyEvent(key);
    await tester.pump(const Duration(milliseconds: 400));
    // Der verlassene Screen gleitet noch hinaus.
    if (key == LogicalKeyboardKey.escape) {
      await tester.pump(const Duration(milliseconds: 600));
    }
  }

  /// Alle Texte innerhalb des fokussierten Elements.
  String get focusedText {
    final context = FocusManager.instance.primaryFocus!.context!;
    final texts = <String>[];
    void visit(Element element) {
      final widget = element.widget;
      if (widget is Text && widget.data != null) texts.add(widget.data!);
      element.visitChildren(visit);
    }

    (context as Element).visitChildren(visit);
    return texts.join(' ');
  }

  Future<void> _dispose() async {
    await tester.pumpWidget(const SizedBox());
    // Laufende Anfragen zu Ende bringen, samt Wartezeit vor Wiederholungen.
    for (var i = 0; i < 40; i++) {
      await _step();
    }
    await complete(db.close());
    await complete(server.close());
  }
}

/// Cover-Suche ohne Netz: findet nie etwas.
class _NoCovers extends CoverLookup {
  _NoCovers(super.settings);

  @override
  Future<String?> find(String title, {required bool series}) async => null;
}

/// Größenabfrage ohne Netz: kennt keine Größe.
class _NoSizes extends SizeLookup {
  @override
  Future<int?> sizeOf(String key, Uri uri) async => null;
}

/// Steht für die anderen Geräte im WLAN: [shared] ist, was eines freigibt.
class FakeLan implements FavoritesLan {
  String? shared;

  @override
  Future<void> share(String text) async => shared = text;

  @override
  Future<void> stop() async => shared = null;

  @override
  Future<String?> fetch({
    Iterable<InternetAddress>? targets,
    Duration wait = Duration.zero,
  }) async => shared;

  @override
  int get port => 0;

  @override
  Duration get duration => Duration.zero;
}
