# NTFS-RW für macOS

[English](README.md) · **Deutsch** · [MIT-Lizenz](LICENSE)

**NTFS-Laufwerke beschreibbar einhängen, Dateien übertragen und die Kopien byteweise prüfen.** Nutze die Mac-App, starte eine Übertragung im Finder oder arbeite im Terminal. NTFS-RW verwendet standardmäßig [FUSE-T](https://www.fuse-t.org/) und [NTFS-3G](https://github.com/tuxera/ntfs-3g). Dafür bleiben SIP, die Startsicherheit und `/etc/fstab` unverändert.

**1.7.0 · Experimentell** · Apple Silicon und Intel · macOS 12 als Mindestziel des App-Builds

[Installation](#installation) · [Erste Kopie](#erste-kopie) · [Finder](#finder) · [Terminal](#terminal) · [Fehlerhilfe](docs/Fehlerhilfe.md) · [CLI-Handbuch](CLI-Handbuch.md)

> [!WARNING]
> Schreibzugriffe können Daten beschädigen. Sichere wichtige Dateien vorab und teste zuerst mit einem entbehrlichen Medium. Warte vor dem Abziehen auf **Laufwerk ausgeworfen**. Das Schließen der App trennt das Laufwerk nicht.

![Vorschau der App mit einer ausgewählten NTFS-Speicherkarte und den Aktionen zum Kopieren und Einhängen](docs/vorschau.png)

*Die Vorschau zeigt Beispieldaten. Öffne [NTFS-RW-Vorschau.html](NTFS-RW-Vorschau.html) nach dem Download lokal im Browser, um die Oberfläche ohne Laufwerkszugriff auszuprobieren.*

## Installation

Du brauchst einen Mac mit passenden [Apple Command Line Tools](https://developer.apple.com/xcode/resources/) und für die folgenden Paketbefehle [Homebrew](https://brew.sh/). Prüfe, ob die aktuellen Abhängigkeiten deine macOS-Version unterstützen. Starte das Terminal auf Apple Silicon nativ.

### 1. Projekt prüfen

Lade den Quellcode über **Code → Download ZIP** oder per Git herunter. Öffne das Terminal im entpackten Projektordner mit `ntfs-rw.sh`. Starte die Skripte mit deinem normalen Konto. Einzelne Aktionen fragen bei Bedarf nach Administratorrechten.

```bash
chmod +x ntfs-rw.sh build-driver.sh GUI-erstellen.command
./ntfs-rw.sh list
./ntfs-rw.sh doctor
```

`list` funktioniert schon ohne Treiber. Meldet `doctor` einen einsatzbereiten Treiber, gehe direkt zu Schritt 3.

### 2. Treiber einmalig einrichten

Falls `xcode-select -p` fehlschlägt, starte `xcode-select --install` und warte auf den Abschluss. Führe die folgenden Befehle einzeln aus. Halte bei Fehlern an.

```bash
brew install pkgconf
brew install --cask fuse-t
./build-driver.sh fuse-t
./ntfs-rw.sh doctor
```

Der Bauhelfer lädt [NTFS-3G 2026.12.17](https://github.com/tuxera/ntfs-3g/releases/tag/2026.12.17), prüft die SHA-256-Summe vor dem Entpacken und kompiliert lokal. Er installiert `ntfs-3g` und `ntfs-3g.probe` unter `/Library/NTFS-RW-fuse-t/`. Bestehende Installationen bleiben erhalten. [Update und Entfernung](CLI-Handbuch.md#wartung) sind separat beschrieben.

### 3. App lokal erstellen

Öffne **App-erstellen.applescript** im Apple-Skripteditor, klicke auf ▶ und wähle den gesamten Projektordner. Alternativ genügt im Terminal `./GUI-erstellen.command`. Verschiebe die erstellte **NTFS-RW.app** nach **Programme** und öffne sie dort. Für den reinen Terminalbetrieb entfällt dieser Schritt.

Die App wird lokal ad hoc signiert und ist nicht von Apple notarisiert. Stoppe bei einer Signatur-, Prüfsummen- oder Schadsoftwarewarnung und prüfe die Herkunft. [Apple erklärt die Warnmeldungen](https://support.apple.com/de-de/102445).

## Sprache

Wähle in der Seitenleiste unter **Sprache / Language** zwischen **System**, **Deutsch** und **English**. NTFS-RW speichert die Auswahl auf deinem Mac und übernimmt sie sofort. Bei „System“ verwendet die App Deutsch für eine deutsche Systempräferenz und sonst Englisch. Finder-Dienste und macOS-Dialoge folgen der Systemsprache. Das Terminal und die Originalmeldungen der Werkzeuge bleiben in ihrer jeweiligen Sprache.

## Erste Kopie

1. Schließe eine gesicherte NTFS-Karte oder eine externe Festplatte an. Prüfe Größe, Gerätekennung und Volume-UUID. **Ablauf ansehen** zeigt die geplanten Schritte.
2. Wähle **Dateien kopieren** und eine kleine Datei vom Mac mit einem neuen Namen. Bestätige nur die zum Auftrag passenden Systemdialoge. Die App prüft den Schreibzugriff mit einer temporären Datei.
3. Wähle **Hauptverzeichnis** oder **Ordner wählen …**. Bei vorhandener Volume-UUID merkt sich die App den relativen Pfad je Karte.
4. Warte auf **Kopie geprüft**, schließe geöffnete Dateien und wähle **Auswerfen**. Öffne die Kopie nach erneutem Anschließen, bevor du das Original löschst.

Die App vergleicht den Dateiinhalt in einem temporären Ordner auf der Karte. Danach legt sie die geprüften Dateien ohne Überschreiben am Ziel ab und entfernt den leeren Zwischenordner. Bei einem Fehler können Dateien in beiden Verzeichnissen liegen. Prüfe die Pfade im Protokoll und behalte die Originale.

**Grenzen der Kopierfunktion** · Sie überträgt reguläre Dateien. Finder-Tags, Zeitstempel und weitere Mac-Metadaten werden nicht übernommen. Komprimiere Ordner bei Bedarf vorab im Finder. Verschlüsselte BitLocker-Volumes kann NTFS-RW nicht entsperren.

## Finder

Aktiviere zuerst den Schreibzugriff in NTFS-RW. Für die Finder-Dienste muss die Karte eine eindeutige Volume-UUID haben.

| Was du vorhast | So geht es |
| --- | --- |
| Ziel vormerken | Ordner auf der Karte markieren → **Finder → Dienste → NTFS-RW – Zielordner merken** |
| Dateien übertragen | Quelldateien auf dem Mac markieren → **Finder → Dienste → NTFS-RW – Dateien kopieren** → Ziel bestätigen |
| Drag & Drop nutzen | Dateien auf das **NTFS-RW-App-Symbol** im Dock ziehen und Ziel auswählen |

Das direkte Ablegen in einem Finder-Fenster der Karte läuft über den Finder. Bei der Meldung „Datei bereits vorhanden“ mit leerem Namen brich ab und prüfe, ob eine leere Datei zurückgeblieben ist. Verwende dann die App oder den Finder-Dienst. [Weitere Hinweise zu FUSE-T und Finder](docs/Fehlerhilfe.md#optionale-finder-kompatibilität)

## Terminal

Ermittle die aktuelle Kennung mit `./ntfs-rw.sh list`. `disk4s1` ist ein Beispiel und kann sich nach jedem Anschließen ändern. Ersetze beide Werte. Der folgende Aufruf zeigt nur den Plan.

```bash
VOL=disk4s1
UUID='VOLUME-UUID-AUS-LIST'
./ntfs-rw.sh mount "$VOL" --expect-uuid "$UUID" --dry-run
```

Nach Prüfung des Plans startest du mit `./ntfs-rw.sh mount "$VOL" --expect-uuid "$UUID"` den tatsächlichen Schreibmount einschließlich Dateitest.

| Befehl | Wirkung |
| --- | --- |
| `./ntfs-rw.sh test "$VOL" --expect-uuid "$UUID"` | Erneuter Schreibtest auf dem eingebundenen Volume |
| `./ntfs-rw.sh copy "$VOL" --choose --expect-uuid "$UUID"` | Datei auswählen, kopieren und vergleichen. Die CLI behält den Importordner. |
| `./ntfs-rw.sh unmount "$VOL" --expect-uuid "$UUID"` | Einzelnes Volume aushängen |
| `./ntfs-rw.sh eject "$VOL" --whole-disk --expect-uuid "$UUID"` | Gesamtes externes Laufwerk mit allen Volumes auswerfen |

Das [CLI-Handbuch](CLI-Handbuch.md) erklärt die Leseprüfung, Statuswerte, macFUSE als alternatives Backend und die Wartung.

## Wenn etwas schiefgeht

- **RW eingebunden** bestätigt die Einbindung. Erst **Schreibtest** prüft tatsächliche Dateioperationen.
- **Status unklar** oder **Einbindung noch nicht bestätigt** · Karte angeschlossen lassen und mit ⌘R aktualisieren. Keine zweite Einbindung starten.
- **Operation not permitted** · Prüfe im Protokoll, ob der Gerätezugriff oder das Schreiben im Ordner scheitert. Eine Administratorfreigabe und macOS-Datenschutzrechte sind getrennte Schritte.
- **Resource busy** · Schließe Dateien, Vorschau und Terminalfenster im Volume. Versuche anschließend erneut auszuwerfen.

[Fehlerhilfe und Berechtigungen](docs/Fehlerhilfe.md) · [Sicherheit und vertrauliche Meldungen](SECURITY.md)

## Entwicklung und Teststand

Die App verwendet Swift, AppKit und eine lokale WebKit-Oberfläche. Der Bauhelfer bettet die CLI und die Oberfläche ein. Auf Linux wurden 194 CLI-Simulationen und die JavaScript-Oberflächentests ausgeführt. Die Freigabe auf echter Hardware steht für diese Fassung aus. Besonders wichtig sind verzögerte FUSE-T-Mounts, die Zielwahl im Hauptverzeichnis und das sichere Verschieben geprüfter Dateien.

[Build und Tests](CONTRIBUTING.md) · [Änderungen](CHANGELOG.md)

SHA-256 von `GUI-erstellen.command` für diese Ausgabe ist `a249fb31028432286bbfb1d6dea4eb80cbbe8cb44b03e1db8ac0fc361454c584`. Die Prüfsummen im Projekt erkennen inkonsistente Dateien. Sie belegen für sich allein keine vertrauenswürdige Herkunft.

## Lizenz und externe Komponenten

Der eigene Projektcode steht unter der [MIT-Lizenz](LICENSE). [NTFS-3G](https://github.com/tuxera/ntfs-3g), [FUSE-T](https://www.fuse-t.org/) und [macFUSE](https://macfuse.io/) sind eigenständige Projekte mit eigenen Lizenzbedingungen. Ihre Treiber und Installationspakete sind im Repository nicht enthalten.
