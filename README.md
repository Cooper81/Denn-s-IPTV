# Denn's IPTV

Schlanker Xtream-Codes-Player für Android TV, Fire TV, Smartphones und Desktop.
Privates Projekt von Cooper81. Die App enthält keine Sender oder Inhalte; du brauchst einen eigenen Xtream-Zugang.

## Welche Datei brauche ich?

| Gerät | Datei im Release |
| --- | --- |
| Fire TV Stick, Android TV | `…-android-armeabi-v7a.apk` |
| Aktuelle Android-Smartphones | `…-android-arm64-v8a.apk` |
| Windows | `…-windows-x64-setup.exe` oder `…-windows-x64.zip` |
| Linux | `…-linux-x86_64.AppImage` |

Fire-TV-Geräte mit Vega OS führen keine Android-Apps aus und werden nicht unterstützt.
Für iOS und macOS gibt es keine fertigen Downloads, weil dafür ein Apple-Entwicklerkonto nötig ist.

## Projektstruktur

```text
lib/
  main.dart          Einstiegspunkt
  app.dart           MaterialApp
  core/              Konstanten, Theme, D-Pad-Fokus, Hilfsfunktionen
  data/              Xtream-Client, Datenmodelle, drift-Datenbank, Repositories
  features/          Je Funktion ein Ordner: auth, catalog, continue_watching, dashboard,
                     epg, live, parental (Kategorien und PIN), player, search, settings,
                     update, vod (Filme und Serien)
installer/           Windows-Setup und Linux-AppImage
tool/                Skripte für Branding und Signaturschlüssel
```

## Entwickeln

Benötigt wird Flutter 3.50.3 (stable).

```sh
flutter pub get
flutter analyze
flutter test
flutter run
```

Nach Änderungen an `lib/data/database/` muss der Datenbankcode neu erzeugt und mit eingecheckt werden:

```sh
dart run build_runner build
```

Unter Windows braucht der Build zusätzlich Visual Studio mit „Desktopentwicklung mit C++“ samt ATL und den Entwicklermodus,
für Android das Android SDK und unter Linux die Pakete aus `.github/workflows/release.yml`.
Lege das Projekt dort in einen kurzen Pfad wie `C:\dev\denns_iptv`, sonst scheitern Tests an der Pfadlänge.

## Signaturschlüssel

Android installiert ein Update nur, wenn es mit demselben Schlüssel signiert ist wie die vorhandene App.
Der Schlüssel wird einmalig erzeugt und als GitHub-Secret hinterlegt:

```powershell
powershell -ExecutionPolicy Bypass -File tool\create_keystore.ps1 -UploadSecrets
```

`android/denns-iptv.p12` und `android/key.properties` danach sicher außerhalb des Projekts aufbewahren.
Beide sind in `.gitignore` eingetragen und gehören nie ins Repository.

## Release veröffentlichen

```sh
git tag v1.0.0
git push origin v1.0.0
```

GitHub Actions testet, baut alle Dateien und veröffentlicht das Release samt Prüfsummen.
Tags müssen die Form `vX.Y.Z` haben, Y und Z höchstens zweistellig.
Über „Run workflow“ lässt sich ein Testbuild ohne Release starten.

## Lizenz

[MIT](LICENSE), Copyright (c) 2026 Cooper81. Verwendete Bibliotheken wie libmpv stehen unter eigenen Lizenzen.
