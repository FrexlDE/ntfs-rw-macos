# Sicherheit und Datenschutz

NTFS-RW arbeitet mit Blockgeräten und benötigt für einzelne Operationen Administratorrechte. Verwende vertrauenswürdige Installationsquellen und gesicherte Testmedien. Die App fragt kein Passwort in einem eigenen Eingabefeld ab.

## Bei einem unerwarteten Schreibvorgang

1. Starte keine weiteren Schreibaufträge und behalte die Originale.
2. Schließe offene Dateien. Wirf das Laufwerk regulär aus. Wenn das fehlschlägt, lass es angeschlossen und prüfe das Protokoll. Erzwinge keine Trennung.
3. Notiere Version, Backend, den letzten bestätigten Schritt und die genaue Meldung. Teile keine vollständigen Protokolle oder Abbilder des Datenträgers.

## Sicherheitsprobleme melden

Verwende **Security → Report a vulnerability**, sofern die private Meldung im Repository aktiviert ist. Falls sie fehlt, frage in einem Issue lediglich nach einem vertraulichen Meldeweg. Veröffentliche keine technischen Angriffsschritte oder vertraulichen Daten.

Entferne vor jeder öffentlichen Fehlermeldung Benutzernamen, Volume-Namen, UUIDs, Seriennummern, Gerätepfade und Dateinamen aus Text und Bildern. Ersetze unterschiedliche Volumes durch unterscheidbare Platzhalter.

## Rechte und lokale Daten

Der Treiber benötigt Gerätezugriff. Die Kopie läuft als angemeldeter Benutzer. Prüfe bei verweigertem Zugriff, welcher Prozess und welche Ressource betroffen sind. Vermeide pauschale Freigaben. Deaktiviere weder Gatekeeper noch SIP. Die App merkt sich Zielordner pro Volume-UUID lokal. Sitzungsdateien unter `/private/var/run/` dienen der Zuordnung aktiver Mounts. Lösche sie bei unklarem Status nicht manuell.
