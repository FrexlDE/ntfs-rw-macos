# NTFS-RW unter macOS

[Zurück zur Übersicht](../README.de.md)

## Falls macOS den Zugriff verweigert

Die App fragt den Zugriff auf das ausgewählte Wechselmedium in ihrem eigenen Prozess an, bevor der Verwaltungsauftrag gestartet wird. Die Zugriffsrechte einer anderen App können davon abweichen. macOS entscheidet, ob ein Dialog erscheint. NTFS-RW ändert keine Freigaben und steuert kein Terminal.

- **Nur lesbar.** Über **Zugriff prüfen** kann die App das Stammverzeichnis der Karte öffnen und gleich wieder schließen. Dabei bleibt die Karte eingebunden. Eine erfolgreiche Ordnerprüfung bestätigt noch keinen direkten Zugriff auf die Partition.
- **Ausgehängt.** Über **Lesezugriff prüfen** wird die Partition im Lesemodus geprüft. Dafür kann eine Administratorfreigabe erforderlich sein. Es wird keine Testdatei angelegt. Beim späteren Schreibauftrag fragt NTFS-RW den Zugriff auf die ausgewählte Partition an. Vor der eigentlichen NTFS-Prüfung liest oder schreibt die App dabei keine Rohdaten.
- **Operation not permitted.** Klicke auf **Zugriff & Hilfe → Datenschutz öffnen**. Wenn macOS nur die Übersichtsseite öffnet, gehe zu **Datenschutz & Sicherheit → Dateien & Ordner → NTFS-RW**. Prüfe dort den Zugriff auf Wechselmedien bzw. Wechseldatenträger. FUSE-T kann die eingebundene Karte als lokales Netzwerkvolume darstellen. Bestätige die Freigabe für Netzwerkvolumes nur, wenn dafür eine passende Anfrage erscheint. Unter macOS 12 findest du die Liste unter **Sicherheit → Datenschutz**.
- **Eintrag fehlt oder ein Lesemount bietet keinen Dialog.** Prüfe zuerst über **App im Finder zeigen**, welche Version läuft. Schließe alle Dateien der Karte, wähle in NTFS-RW **Aushängen** und anschließend **Lesezugriff prüfen**. Wenn du die Freigabe geändert hast, beende die App und öffne dieselbe Version erneut. Starte den gewünschten Auftrag bewusst neu. Bei weiter bestehender Sperre lass die Daten unverändert und prüfe das **Protokoll**. Auf verwalteten Macs kann die IT Zugriffe einschränken.
- **Administratorfreigabe abgebrochen.** Es gibt keinen automatischen Wiederholungsversuch. Bei einem Fehler nach dem Aushängen versucht das Skript, eine ursprünglich nur lesende Einbindung wiederherzustellen, sofern Identität und Belegung eindeutig bleiben.

[Apple zur Freigabe von Wechselmedien](https://developer.apple.com/documentation/bundleresources/information-property-list/nsremovablevolumesusagedescription) · [Apple zu Dateien und Ordnern](https://support.apple.com/de-de/guide/mac-help/mchld5a35146/mac) · [Diskussion mit Apple DTS zum Gerätezugriff einer GUI und ihres Hilfsprozesses](https://developer.apple.com/forums/thread/802650)

## Grenzen und typische Meldungen

- **Finder meldet „bereits vorhanden“.** Brich den Kopierversuch dort ab und behalte die Originale. Verwende **Dateien kopieren** in NTFS-RW. Der Finder selbst wird durch das Update nicht verändert.
- **Umfang der Kopie.** Die App legt die Dateien direkt im gewählten Zielordner ab. Die Funktion kopiert reguläre Dateien mit unterschiedlichen Namen und prüft die Inhalte. Finder-Tags, Kommentare, Zeitstempel, Berechtigungen und weitere Mac-Metadaten werden nicht mitkopiert. Für Ordner oder Pakete bei Bedarf zuvor im Finder **Komprimieren** wählen. Quellen mit Ressourcenfork, Links oder problematischen Zeichen können abgewiesen werden. Bei einem Fehler können bereits kopierte oder unvollständige Dateien im angezeigten Zielordner verbleiben.
- **Resource busy.** Finder-Fenster, Vorschau und andere Programme mit Zugriff auf das Laufwerk schließen. Erneut aktualisieren oder aushängen. Keine Zwangstrennung.
- **Alte Sitzung.** Beim nächsten bestätigten Einhängen oder Aushängen prüft die App den alten Eintrag auf dem Mac. Sie bereinigt ihn nur bei bestätigter Identität und freiem Gerät. Aktualisieren allein verändert nichts. Bei **Status unklar** keine Sitzungsdateien löschen und keinen zweiten Treiber starten.
- **Ruhezustand oder unsauberes NTFS.** Bei ausdrücklicher NTFS-Meldung Windows fortsetzen, Arbeit sichern und vollständig herunterfahren, bei Bedarf Schnellstart deaktivieren und das Laufwerk sauber auswerfen. Code 14 zusammen mit „Operation not permitted“ wird als Zugriffsproblem behandelt. Die App erzwingt keine Reparatur.
- **Datenverlust.** Stromausfall, Defekte, Treiberprobleme oder vorzeitiges Abziehen können Daten beschädigen. Nach System- und Treiberupdates erneut mit einer gesicherten Testkarte prüfen. Die App verwaltet nur externe Volumes. Keine Änderungen an `/etc/fstab`.

## Optionale Finder-Kompatibilität

1. Sichere wichtige Dateien. Lass noch laufende Kopien abschließen. Wirf die Karte in der bisherigen App aus und warte auf die Erfolgsmeldung. Beende die alte App. Öffne die aktuelle App und stecke die Karte wieder ein.
2. Wähle **FUSE-T** und das richtige Volume. Klicke **Schreibzugriff aktivieren**. Im macOS-Bestätigungsdialog aktiviere **Finder-Kompatibilität für diese Sitzung**. Die Option erscheint nur bei einem neuen, separaten Schreibmount mit FUSE-T. In der Browserdemo sind die nativen Dialoge nicht enthalten.
3. Warte auf den erfolgreichen Schreibtest. Im Protokoll sollte „Finder-Test · nonamedattr“ stehen. Das zeigt, dass die App die Option angefordert hat. Es bestätigt noch keine erfolgreiche Finder-Kopie.
4. Über **Im Finder** das Volume öffnen und eine kleine lokale Testdatei mit neuem Namen hineinziehen. Bei einer Ersetzen-Meldung abbrechen. Größe und Inhalt nach sicherem Auswerfen und erneutem Anschluss prüfen. Der Finder führt den Bytevergleich von NTFS-RW nicht aus.
5. Scheitert der Versuch, keine wichtigen Daten über Finder übertragen. Verwende den geprüften Kopierweg in der App. Für den normalen Mount nach dem Aushängen das Häkchen beim nächsten Einhängen weglassen.

FUSE-T dokumentiert [nonamedattr](https://github.com/macos-fuse-t/fuse-t/wiki) für die jeweilige Einbindung. Im [Fehlerbericht 75](https://github.com/macos-fuse-t/fuse-t/issues/75) half die entsprechende globale Einstellung. Die App verändert keine FUSE-T-Konfiguration. Der Treiber kann die Option bereits verwenden oder ablehnen. Finder kann zusätzliche Dateien mit dem Präfix `._` erzeugen.
