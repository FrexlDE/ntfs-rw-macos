# Änderungen

## 1.7.0 · Experimental

- English and German app interface with a saved language preference and a system default.
- Localized Finder service names and macOS privacy prompts.
- English and German README files, localized preview screenshots and MIT license for the project code.
- The CLI protocol and mount logic remain unchanged.

## 1.6.1 · Experimentell

- Die Zielauswahl bietet das Hauptverzeichnis als eigene Aktion an. Die App prüft den Mountpunkt gegen das lokale Verzeichnis `/Volumes`.
- Bei verzögerter FUSE-T-Einbindung prüft die App die Sitzung erneut. Eine ausstehende Bestätigung und ein fehlgeschlagener Schreibtest haben eigene Meldungen.

## 1.6.0

- Finder-Dienste zum Vormerken eines Zielordners und zum Übertragen ausgewählter Dateien.
- Die App merkt sich das relative Ziel pro Volume-UUID und legt geprüfte Dateien bei erfolgreicher Übertragung ohne dauerhaften Importordner ab.
