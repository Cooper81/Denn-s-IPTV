<div align="center">

<img src="assets/branding/icon_256.png" alt="Logo von Denn's IPTV" width="220">

# Denn's IPTV

**Dein Xtream-Zugang, schlank und schnell.**

Ein Player für den Zugang deines Anbieters: Live-TV mit Programmführer, Filme und Serien.
Bedienbar mit der Fernbedienung, leicht genug für schwache Fire TV Sticks.

`LIVE TV` · `FILME` · `SERIEN`

[![Neueste Version](https://img.shields.io/github/v/release/Cooper81/Denn-s-IPTV?style=flat-square&label=Version&color=818CF8)](https://github.com/Cooper81/Denn-s-IPTV/releases/latest)
[![Downloads](https://img.shields.io/github/downloads/Cooper81/Denn-s-IPTV/total?style=flat-square&label=Downloads&color=5EEAD4)](https://github.com/Cooper81/Denn-s-IPTV/releases)
[![Lizenz: MIT](https://img.shields.io/badge/Lizenz-MIT-C084FC?style=flat-square)](LICENSE)

**[🌐 Zur Homepage](https://cooper81.github.io/Denn-s-IPTV/)** · [⬇️ Download](https://github.com/Cooper81/Denn-s-IPTV/releases/latest) · [📝 Was ist neu?](CHANGELOG.md) · [🐞 Fehler melden](https://github.com/Cooper81/Denn-s-IPTV/issues)

</div>

## 🖼️ So sieht es aus

Bilder mit erfundenen Beispieldaten, aufgenommen am Computer.

<table>
  <tr>
    <td width="50%"><img src="docs/screenshots/startseite.png" alt="Startseite mit Live-TV, Filmen und Serien"><br><sub>Startseite</sub></td>
    <td width="50%"><img src="docs/screenshots/live-tv.png" alt="Live-TV mit Senderliste und Vorschau"><br><sub>Live-TV mit Vorschau und Aufnahme</sub></td>
  </tr>
  <tr>
    <td width="50%"><img src="docs/screenshots/filme.png" alt="Filme als Kacheln"><br><sub>Filme</sub></td>
    <td width="50%"><img src="docs/screenshots/serie.png" alt="Serie mit Staffeln und Folgen"><br><sub>Serien mit Folgen und Download</sub></td>
  </tr>
  <tr>
    <td colspan="2" align="center"><img src="docs/screenshots/einstellungen.png" alt="Einstellungen als Kacheln" width="50%"><br><sub>Einstellungen</sub></td>
  </tr>
</table>

## ✨ Funktionen

Alles, was man für den Alltag braucht, ohne Ballast.

| | |
| --- | --- |
| 📺 **Live-TV mit Vorschau** | Kategorien, Senderliste und Sendersuche. Erstes OK zeigt eine Vorschau, zweites OK das Vollbild. |
| 🗓️ **TV-Guide** | Programmübersicht mit Wechsel der Tage und Aufzeichnungen, wenn dein Anbieter Catch-up bietet. |
| 🎬 **Filme und Serien** | Stöbern, Favoriten und „Weitersehen“ mit gemerkter Position. Nächste Folge startet von selbst. |
| 🎮 **Komplett per D-Pad** | Jede Funktion ist mit der Fernbedienung erreichbar. Auch Maus, Tastatur und Touch funktionieren. |
| 🔲 **Multiview** | Zwei oder vier Sender gleichzeitig, der Ton kommt vom gewählten Bild. |
| ⬇️ **Downloads** | Filme, Folgen und ganze Staffeln offline speichern, anhalten und fortsetzen. |
| ⏺️ **Aufnahmen** | Sendungen im TV-Guide vormerken oder sofort aufnehmen, solange die App offen ist. |
| 🗄️ **NAS-Mediathek** | Eigene Videos von einem NAS oder PC im Heimnetz (SMB) abspielen. |
| ⭐ **Ordner für Favoriten** | Eigene Ordner für Sender, Filme und Serien, mit Sichern und Einspielen. |
| 👤 **Mehrere Profile** | Beliebig viele Zugänge. Zugangsdaten liegen verschlüsselt auf dem Gerät. |
| 🔒 **Kindersicherung** | Kategorien ausblenden oder mit PIN sperren. |
| 🪶 **Leicht** | Wenig Arbeitsspeicher, statischer Hintergrund und ein sparsamer Puffer für Fire TV Sticks. |
| 🗣️ **Deutsch und Englisch** | Sprache und Uhrzeit (24 oder 12 Stunden) wählbar, schon beim ersten Anmelden. |
| 🌍 **Überall** | Fire TV, Android TV, Android-Handys, Windows und Linux. |

## ⬇️ Download

Die aktuelle Version findest du unter [Releases](https://github.com/Cooper81/Denn-s-IPTV/releases/latest).

| Gerät | Datei im Release |
| --- | --- |
| 📺 Fire TV Stick, Android TV | `…-android-armeabi-v7a.apk` |
| 📱 Aktuelle Android-Smartphones | `…-android-arm64-v8a.apk` |
| 🪟 Windows | `…-windows-x64-setup.exe` oder `…-windows-x64.zip` |
| 🐧 Linux | `…-linux-x86_64.AppImage` |

Prüfsummen stehen in `SHA256SUMS.txt` im Release.
Fire-TV-Geräte mit Vega OS führen keine Android-Apps aus und werden nicht unterstützt.
Für iOS und macOS gibt es keine fertigen Downloads, weil dafür ein Apple-Entwicklerkonto nötig ist.

## 📺 Auf dem Fire TV installieren

Die App kommt nicht aus dem Amazon-Store, du installierst die APK selbst.

1. **Einstellungen → Mein Fire TV → Entwickleroptionen:** „Apps unbekannter Herkunft“ erlauben (bei neueren Geräten für die Downloader-App).
2. Installiere die App **Downloader** aus dem Amazon-Store.
3. Öffne in Downloader die Adresse `github.com/Cooper81/Denn-s-IPTV/releases/latest` und lade die **32-Bit-APK** herunter.
4. Installieren, öffnen, Zugangsdaten deines Anbieters eingeben. Fertig.

## ℹ️ Gut zu wissen

Denn's IPTV ist nur ein Player. Es enthält keine Sender, Filme oder Zugänge. Du brauchst einen eigenen Xtream-Codes-Zugang eines Anbieters, zu dessen Nutzung du berechtigt bist.
Es gibt weder Werbung noch Tracking: Die App spricht nur mit deinem Anbieter und fragt bei GitHub nach neuen Versionen.

## 🛠️ Für Entwickler

<details>
<summary>Projektstruktur, Build, Signaturschlüssel und Release</summary>

### Projektstruktur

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

### Entwickeln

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

### Signaturschlüssel

Android installiert ein Update nur, wenn es mit demselben Schlüssel signiert ist wie die vorhandene App.
Der Schlüssel wird einmalig erzeugt und als GitHub-Secret hinterlegt:

```powershell
powershell -ExecutionPolicy Bypass -File tool\create_keystore.ps1 -UploadSecrets
```

`android/denns-iptv.p12` und `android/key.properties` danach sicher außerhalb des Projekts aufbewahren.
Beide sind in `.gitignore` eingetragen und gehören nie ins Repository.

### Release veröffentlichen

```sh
git tag v1.0.0
git push origin v1.0.0
```

GitHub Actions testet, baut alle Dateien und veröffentlicht das Release samt Prüfsummen.
Tags müssen die Form `vX.Y.Z` haben, Y und Z höchstens zweistellig.
Über „Run workflow“ lässt sich ein Testbuild ohne Release starten.

### Lizenz

[MIT](LICENSE), Copyright (c) 2026 Cooper81. Verwendete Bibliotheken wie libmpv stehen unter eigenen Lizenzen.

</details>
