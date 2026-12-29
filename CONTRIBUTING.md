# Entwicklung und Veröffentlichung

## Lokal prüfen

Starte im Projektordner mit einem normalen Konto. Für die Oberflächentests wird Node.js benötigt. Die Shell-Simulation verwendet Linux-Werkzeuge und temporäre Verzeichnisse. Es sind weder ein Datenträger noch FUSE-T erforderlich.

```bash
./scripts/check.sh
node tests/gui.test.cjs
# Auf Linux
/bin/bash tests/smoke.sh
```

Prüfe auf einem Mac zusätzlich den nativen Build mit installierten Apple Command Line Tools. Verwende einen frischen Projektordner ohne vorhandene App.

```bash
./GUI-erstellen.command --check-sources
./GUI-erstellen.command
./NTFS-RW.app/Contents/MacOS/NTFS-RW --self-test
```

Der Selbsttest prüft interne Zustände und das eingebettete Skript. Für einen Hardwaretest nutze ausschließlich ein gesichertes Testmedium.

## Änderungen an eingebetteten Dateien

Prüfe den Diff vor der Aktualisierung der Hashes. Die fünf Eingabedateien des App-Builds sind an feste SHA-256-Werte gebunden.

```bash
shasum -a 256 main.swift ntfs-rw.sh NTFS-RW-Vorschau.html Info.plist NTFS-RW.icns
```

1. Übernimm die geprüften Zeilen in den Block `NTFS_HASHES` in `GUI-erstellen.command`.
2. Berechne anschließend `shasum -a 256 GUI-erstellen.command` und aktualisiere `expectedHash` in `App-erstellen.applescript` sowie den Wert in README.md und README.de.md.
3. Wiederhole die Tests in einem frischen Checkout. Bei unerwarteten Abweichungen die Ursache klären.

## Vor einer Freigabe

- [ ] Versionen, Lizenzstatus, Abhängigkeiten und Prüfsummen prüfen.
- [ ] Installation und App-Bau auf Apple Silicon und Intel mit macOS-Version dokumentieren. Ungeprüfte Plattformen ausdrücklich kennzeichnen.
- [ ] Mit einem Testmedium Lesemount, Schreibtest, verzögerten Mount, Abbruch, Aushängen und Auswerfen testen.
- [ ] Im Hauptverzeichnis und Unterordner kopieren. Gleichnamige vorhandene Datei unverändert lassen. Kopie nach erneutem Anschließen vergleichen.
- [ ] Finder-Dienste, Dock und direkte Finder-Kopie separat prüfen. Fehlgeschlagene Übertragungen auf Reste untersuchen.
- [ ] Nur geprüfte Quellen veröffentlichen. Keine persönlichen Protokolle, lokalen Apps oder Treiberpakete anhängen.
