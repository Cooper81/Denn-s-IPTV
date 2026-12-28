# Änderungen

Jeder Abschnitt heißt wie die Version. Der Text daraus erscheint im Update-Fenster und auf der Release-Seite.

## 1.5.24

- Meine Videos: Ordner, also Serien und Staffeln, lassen sich mit dem Löschen-Knopf samt Inhalt vom NAS löschen. Vorher kommt eine Rückfrage
- Meine Videos: DVD-Abbilder (.iso) werden angezeigt und spielen den Hauptfilm mit richtiger Länge, ohne Menü. Die Tonspur wird in der eingestellten Sprache gewählt, die Spuren tragen ihre Namen
- Das Ton-Menü markiert die Spur, die gerade läuft
- Ohne eigene Wahl folgt die Sprache der App der Sprache des Systems. Unter Einstellungen → Allgemein gibt es dafür „Wie das System“

## 1.5.23

- Vollbild: Die Leiste hat den Knopf „Zu Ordner“ für Sender, Filme und Serien
- Fernseher: In Live-TV lädt eine Kategorie von selbst, wenn der Fokus eine Weile darauf liegt. Unter Einstellungen → Allgemein lässt sich das abschalten, die Wartezeit wählen und festlegen, ob der Cursor bei den Kategorien bleibt oder in die Senderliste springt

## 1.5.21

- Der Seh-Verlauf liegt im Wurzelordner der NAS-Freigabe, damit ihn auch Denn's Downloader findet. Die bisherige Datei wird weiter mitgepflegt

## 1.5.20

- Der Seh-Verlauf wird auch ohne NAS direkt zwischen Geräten im WLAN abgeglichen, wenn beide Geräte gleichzeitig laufen. Voraussetzung sind gleicher Profilname und gleiches Anbieter-Konto, der Austausch ist durch das Konto-Passwort gesichert

## 1.5.19

- Suche: Alle Treffer stehen als Raster untereinander und lassen sich durch Scrollen erreichen, es werden bis zu 300 je Art geladen
- Downloads zeigen oben links ein Häkchen für Gesehenes oder den Fortschritt in Prozent, Serienordner zählen ihre gesehenen Folgen
- Der Seh-Verlauf wird über das NAS zwischen Geräten mit gleichem Profilnamen und gleichem Anbieter-Konto abgeglichen. Dafür braucht es ein eingerichtetes NAS

## 1.5.18

- Bugfixes

## 1.5.16

- Bugfixes

## 1.5.15

- Bugfixes

## 1.5.14

- Live-TV: Beim Verkleinern aus dem Vollbild läuft die Wiedergabe als Vorschau weiter
- Meine Videos: Der Cursor beginnt auf der ersten Freigabe; Gesehenes zeigt ein Häkchen, Angefangenes den Fortschritt in Prozent
- Meine Videos: Der Fortschritt wird je Profil über das NAS auf allen Geräten abgeglichen. Dafür müssen die Profile auf allen Geräten gleich heißen
- Serien aus Meine Videos: „Nächste Folge“ und „Von Anfang an“ in der Leiste; Tempo und Decoder sind aus der Leiste entfernt
- Zurück blendet die eingeblendete Leiste erst aus

## 1.5.13

- Downloads bringen die Beschreibung mit; „Meine Videos“ zeigt sie vor der Wiedergabe
- „Meine Videos“ erscheint nur, solange das NAS erreichbar ist
- Folgen in „Meine Videos“ zeigen Nummer und Name

## 1.5.12

- Fernseher: Die Info unter der Minivorschau folgt wieder dem angewählten Sender, die Vorschau läuft weiter

## 1.5.11

- Favoriten einspielen: Eine leere Sicherung wird abgelehnt und kann beim Ersetzen nichts mehr löschen
- Beim Kopieren meldet die App, wenn das Profil noch keine Favoriten und Ordner hat

## 1.5.10

- Die installierte Version steht jetzt auf der Startseite unter dem Logo

## 1.5.9

- Favoriten einspielen: Die App fragt jetzt, ob deine Ordner und Favoriten erhalten bleiben oder durch den Stand des freigebenden Geräts ersetzt werden
- Fire TV Stick: Bei defekten Sendern bleibt die App besser bedienbar

## 1.5.8

- Favoriten einspielen: Auf Geräten, die noch keinen eigenen Ordner hatten (etwa nach einer neuen Installation), brach das Einspielen ab. Jetzt kommen Ordner und Favoriten an
- Scheitert das Einspielen, zeigt die App eine Meldung, statt bei „Suche im WLAN …“ stehen zu bleiben

## 1.5.7

- Die Minivorschau läuft weiter, wenn du aus dem Vollbild oder der großen Ansicht zur Senderliste zurückkommst
- Windows: Die App merkt sich Bildschirm, Größe und Maximierung und öffnet sich beim nächsten Start wieder dort
- Android-Handy: Downloads und Aufnahmen lassen sich in jeden Ordner speichern, den du in der Ordnerauswahl antippst. Android fragt dabei nach der Erlaubnis für genau diesen Ordner, den Zugriff auf alle Dateien braucht die App nicht
- Android-Handy: „Pfad eingeben“ und der Ordner „Movies“ sind durch die Ordnerauswahl ersetzt (am Fernseher bleibt die Eingabe)

## 1.5.6

- Bugfixes

## 1.5.5

- Bugfixes

## 1.5.4

- Bugfixes

## 1.5.3

- Bugfixes

## 1.5.2

- Bugfixes

## 1.5.1

- Linux-Kiosk: „Jetzt aktualisieren“ bittet den Hub, die App zu aktualisieren (mit DENNS_KIOSK=1 und DENNS_HUB_URL)

## 1.5.0

- Neu: Linux auf ARM (arm64), zum Beispiel Raspberry Pi, als AppImage und als Archiv zum Entpacken
- Linux: roter Knopf „App beenden“ in der Kopfzeile der Startseite
- Linux: Mit der Umgebungsvariable DENNS_KIOSK=1 startet die App im Vollbild ohne Titelleiste
- Linux: Absturz beim Start auf Geräten ohne Mixer-Element behoben

## 1.4.1

- Fernseher: Die Bildschirmtastatur schließt sich mit „Zurück“, auch wenn die Suche nichts findet
- Der Rahmen um Eingabefelder läuft nicht mehr durch die Beschriftung

## 1.4.0

- Angefangene Folgen, Downloads und eigene Videos: Die App fragt, ob weiter oder von Anfang
- Stopp-Knopf im Player und Ton-Versatz zum Nachstellen
- Vom NAS flüssiger: Die App lädt weiter voraus, damit Bild und Ton zusammenbleiben
- Zweimal Zurück auf der Startseite beendet die App
- Größere Kacheln auf der Startseite, bequemere Ordnerauswahl auf dem NAS
- Von den Knöpfen im Player führt „hoch“ zurück zur Zeitleiste

## 1.3.1

- Meine Videos zeigt Cover aus deinen NAS-Ordnern, auch aus „Cover“-Unterordnern und Staffeln, sonst aus dem Internet
- Cover-Suche nimmt auch das lange Lesezugriffstoken von TMDB an
- DVD-Ordner (VIDEO_TS) bekommen ein Cover und starten direkt den Hauptfilm
- Filme in zwei Teilen (CD1, CD2) gelten nicht mehr als Serie

## 1.3.0

- Neue Kachel „Meine Videos“ auf der Startseite für eigene Videos vom NAS, unter Einstellungen → Downloads einschaltbar
- Mehrere Ordner möglich, auf Wunsch mit eigenen Namen, oben auf der Seite auswählbar

## 1.2.3

- MIT-Lizenz entfernt

## 1.2.2

- Die Android-App läuft jetzt immer im Querformat

## 1.2.1

Bugfixes

## 1.2.0

- Sprache wählbar: Deutsch oder Englisch, auch schon beim ersten Anmelden
- Einstellungen als Kacheln nach Kategorien, neu dabei die Uhrzeit mit 24 oder 12 Stunden
- Startseite zeigt wieder die Anzahl der Sender, Filme und Serien; die Knöpfe oben haben die Farben der Kacheln
- Downloads-Seite aufgeräumt, das Ziel wählst du in den Einstellungen
- Die Handy-Fernbedienung wurde entfernt

## 1.1.5

- Aufnahme-Ziel in den Einstellungen: Gerät (eigener Ordner) oder NAS, bei NAS mit eigenem Ordner
- Aufnahmen auf dem NAS lassen sich abspielen und löschen und stehen in den Downloads im Reiter „NAS“

## 1.1.4

- Live-TV aufnehmen: Knopf „Aufnehmen“ im Vollbild-Player, „Jetzt aufnehmen“ direkt unter der Vorschau und im TV-Guide bei laufenden Sendungen
- Serien: Dateigröße und Download-Knopf sitzen jetzt im Feld jeder Folge
- Update-Fenster zeigt, was neu ist

## 1.1.3

- Downloads als Cover-Kacheln, Cover werden aus dem Internet geholt
- Dateigrößen bei Filmen, Folgen und Staffeln

## 1.1.2

- Neues Aussehen für Startseite, Einstellungen und Downloads
- NAS über SMB2/3, Downloads direkt aufs NAS
