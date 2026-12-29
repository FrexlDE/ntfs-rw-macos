# NTFS-RW 1.7.0 für macOS

**Zweck** · Ein bestimmtes NTFS-Volume bei Bedarf beschreibbar einhängen und wieder zuverlässig trennen. Die Kommandozeile verwendet die mitgelieferte Bash ab macOS 12. Der Bauhelfer kompiliert nativ für Apple Silicon oder Intel. Die installierte FUSE-Version, die Command Line Tools und Homebrew müssen das konkrete macOS und die Architektur unterstützen.

**Vor dem ersten Versuch** · Ein gesichertes, entbehrliches NTFS-Testmedium verwenden. Dateien schließen und andere automatische NTFS-Mounter für dieses Laufwerk beenden. Während der Aktion kein Laufwerk umstecken. Die Beispiele verwenden `disk4s1` als Platzhalter. Immer die aktuelle Kennung aus `list` einsetzen.

## Nutzen und Grenzen

| Thema | Was du beachten solltest |
|---|---|
| Schreibzugriff | NTFS-3G verarbeitet das Dateisystem im Benutzerraum. Im Standardweg vermittelt FUSE-T über einen lokalen NFS-Mount. SIP und Startsicherheit bleiben unverändert. |
| Sicherheit | Kein Eingriff in `/etc/fstab`, keine ausgetauschten Systemdateien, kein Autostart. Das Tool verwendet weder Zwangstrennung noch automatische Dateisystemreparatur. |
| Datenverlust | Falsches Abziehen, defekte Hardware, Treiberfehler oder Stromausfall können auch bei NTFS zu Datenverlust führen. Backup und stabile Stromversorgung bleiben wichtig. |
| Systemupdates | Betriebssystem, Treiber und FUSE können sich unabhängig verändern. Nach Updates zuerst `doctor` und anschließend einen Test mit unwichtigen Daten ausführen. |
| Zugriff | Der Treiber läuft für den Gerätezugriff mit Administratorrechten. Nur vertrauenswürdige Datenträger und eine vertrauenswürdige lokale Softwareinstallation verwenden. |
| Kompatibilität | Das Programm bearbeitet eindeutig als NTFS erkannte, zugängliche Volumes. Es entsperrt kein BitLocker. Die Leistung über NFS kann geringer ausfallen. Ein erfolgreicher Dateitest prüft weder alle NTFS-Funktionen noch die Ausfallsicherheit. |

**Teststand** · Die Shell-Syntax und 194 simulierte CLI-Fälle wurden unter Linux überprüft. Die Simulation ersetzt macOS-Werkzeuge und verwendet temporäre Verzeichnisse. Der native Build und ein Hardwaretest der neuen GUI unter macOS stehen noch aus. Für den ersten Einsatz den folgenden Testablauf nutzen.

## 1 · Entpacken und ausführbar machen

Das ZIP im Finder entpacken. Öffne das Terminal im Projektordner. Passe den Beispielpfad an, falls GitHub einen Branch- oder Versionsnamen angehängt hat.

```bash
cd "$HOME/Downloads/NTFS-RW-1.7.0"
chmod +x ntfs-rw.sh build-driver.sh
./ntfs-rw.sh --help
./ntfs-rw.sh list
```

`list` funktioniert bereits ohne Zusatztreiber. Der Gerätename und die UUID sind aussagekräftiger als ein mehrfach vorhandenes Label. Die UUID-Spalte enthält die von macOS gemeldete Volume-UUID. Ein Strich bedeutet, dass der Wert fehlt. Eine GPT-Partitionskennung wird intern separat behandelt.

## 2 · Standardweg mit FUSE-T ohne Kernel-Erweiterung

1. Im normalen Terminal arbeiten. Auf Apple Silicon das Terminal nativ öffnen. `uname -m` zeigt dann `arm64`, auf einem Intel-Mac `x86_64`.
2. Mit `xcode-select -p` prüfen, ob die Apple Command Line Tools vorhanden sind. Falls die Prüfung fehlschlägt, `xcode-select --install` aufrufen und die Installation vollständig abschließen.
3. `brew --version` prüfen. Wenn Homebrew fehlt, der [offiziellen Installation](https://brew.sh/) folgen und das Terminal gemäß den Hinweisen neu öffnen. Der Bauhelfer verwendet die üblichen Pfade `/opt/homebrew` auf Apple Silicon und `/usr/local` auf Intel.
4. Die Pakete installieren und den Treiber bauen. Jeden Befehl einzeln ausführen und bei einem Fehler anhalten.

```bash
brew install pkgconf
brew install --cask fuse-t
./build-driver.sh
./ntfs-rw.sh doctor
```

Der Bauhelfer lädt das [offizielle NTFS-3G-Archiv 2026.12.17](https://github.com/tuxera/ntfs-3g/releases/tag/2026.12.17) per HTTPS, prüft die dort veröffentlichte SHA-256-Summe und entpackt es erst bei Übereinstimmung. Diese Version enthält unter anderem eine Korrektur für Schreibfehler bei komprimierten Dateien. Vor einer späteren Installation die [neueren Veröffentlichungen](https://github.com/tuxera/ntfs-3g/releases) prüfen. Die Versionsbindung verhindert unbeabsichtigte Änderungen des Quellcodes.

FUSE-T ist die Schnittstelle zum Mac. Die NTFS-Implementierung kommt aus NTFS-3G. Der Helfer ermittelt die FUSE-2-API aus den installierten Headern, prüft die Bibliothek mit einem kleinen C-Programm und erzeugt eine temporäre `fuse.pc` für diesen Bau. Ein Linktest und `otool -L` prüfen, welches Backend geladen wird. Es werden keine globalen Bibliothekslinks geändert. Mit `./build-driver.sh --build-only` kannst du den Download und Bau ohne dauerhafte Treiberinstallation prüfen.

Die Installation kopiert nur `ntfs-3g` und `ntfs-3g.probe` nach `/Library/NTFS-RW-fuse-t/`. Der Quellcode wird als normaler Benutzer gebaut. Für das Anlegen des Zielordners und das Kopieren fragt `sudo` bei Bedarf nach dem Administratorpasswort. Auch das FUSE-T-Installationspaket kann eine Freigabe erfordern. Die CLI akzeptiert für privilegierte Aufrufe die installierten Dateien und deren Ordner mit Eigentümer root und Modus 0755. Eine beliebige ausführbare Datei aus dem Suchpfad wird nicht als Treiber gestartet.

**Wichtig** · Beide Skripte ohne vorangestelltes `sudo` ausführen. Das normale Konto soll Eigentümer der gemounteten Dateien sein. An der Passwortabfrage zeigt Terminal beim Tippen keine Zeichen. `doctor` prüft Pfade, Rechte und die ladbare Treiberbibliothek. Erst ein echter Mount kann die macOS-Freigaben und das Medium bestätigen.

## 3 · Erstes Volume auswählen und testen

### Auswahl und Vorschau

```bash
./ntfs-rw.sh list
diskutil info /dev/disk4s1
./ntfs-rw.sh mount disk4s1 --dry-run
```

Name, Größe und UUID abgleichen. Du kannst im Terminal auch eine Variable für die bestätigte Gerätekennung setzen. Für jeden neuen Anschluss erneut prüfen, da macOS die Nummer neu vergeben kann.

```bash
VOL=disk4s1
./ntfs-rw.sh mount "$VOL"
./ntfs-rw.sh list
```

Optional kann eine bekannte Volume-UUID als zusätzlicher Schutz mitgegeben werden. Die folgende Zeile ist eine **Alternative** zum obigen Mount. Beide Platzhalter vorher ersetzen.

```bash
./ntfs-rw.sh mount disk4s1 --expect-uuid 12345678-ABCD-EFAB-CDEF-1234567890AB
```

### Zugriff separat prüfen

`probe` führt ausschließlich die Leseprüfung durch. Voraussetzung ist ein eindeutig zugeordnetes externes NTFS-Volume im Zustand `offline`. Ein belegtes oder gemountetes Volume bleibt unberührt. Für die Prüfung am Gerät und die lokale Sperre werden Administratorrechte angefordert. Den Befehl als normaler Benutzer starten. Zum Abgleich der Geräteangaben zunächst `list` aufrufen. Die Kennung und die Beispiel-UUID in den folgenden Zeilen durch die eigenen Werte ersetzen. Bei fehlender UUID die Option weglassen und alle verfügbaren Identitätsmerkmale sorgfältig prüfen.

```bash
./ntfs-rw.sh list
./ntfs-rw.sh probe disk4s1 --dry-run
./ntfs-rw.sh probe disk4s1 --expect-uuid 12345678-ABCD-EFAB-CDEF-1234567890AB
```

Ein Erfolg bestätigt nur den Zugriff mit `--readonly`. Der Mount prüft `--readwrite` separat. Wenn es nur um vorhandene Dateien geht und die Karte weiterhin eindeutig identifiziert, frei und `offline` ist, kann macOS das Volume mit `diskutil mount readOnly /dev/disk4s1` wieder im Finder bereitstellen. Vorher anhand von `list` und `diskutil info` sicherstellen, dass kein anderer Treiber das Gerät belegt. Bei Unklarheit keine zweite Einbindung starten.

### Was beim Mounten geschieht

1. Die CLI prüft das Dateisystem mit `diskutil info -plist`. Allein der Partitionstyp „Microsoft Basic Data“ könnte auch exFAT sein. Ein bereits anderweitig beschreibbar gemountetes Volume bleibt unberührt.
2. Nach der Administratorfreigabe sperrt die CLI parallele Änderungen desselben Laufwerks durch dieses Skript. Sie prüft die Geräteidentität erneut und hängt einen bestätigten nativen Lesemount mit `diskutil unmount` aus.
3. Bei vorübergehend fehlenden Angaben nach dem Aushängen wartet die CLI bis zu acht Abfragen ab. Bei geänderten Gerätekennungen, einem anderen Dateisystem oder einem neuen Schreibschutz stoppt der Schreibvorgang. Es wird keine zweite Trennung erzwungen. Bei freiem Gerät prüft `ntfs-3g.probe --readwrite` die Einhängbarkeit. Ein Fehler stoppt den Schreibversuch. Die Option `norecover` unterbindet die automatische Wiederherstellung durch den Treiber. Eine Windows-Ruhezustandsdatei wird niemals gelöscht.
4. Der Treiber erhält einen neu erzeugten Mountpunkt nach dem Muster `/Volumes/NTFS-disk4s1.A1b2C3d4`. Die CLI übernimmt keinen Ordner aus dem Volume-Namen. `windows_names` beschränkt neue Namen auf Windows-kompatible Zeichen.
5. Die Mount-Tabelle muss zum Treiber passen und einen Schreibmount ausweisen. Das normale Konto prüft, ob der Mountpunkt ein eigenes Dateisystem ist, und protokolliert die sichtbaren Zugriffsrechte. Es erstellt über `mkdir` einen neuen Ordner mit Zufallsnamen und darin `Schreibprobe.txt`. Es schreibt eine Kennung, vergleicht den zurückgelesenen Inhalt und entfernt die Datei und den leeren Testordner. Bei Erfolg erscheint der genaue Pfad. Im Finder mit **Umschalt + Befehl + G** öffnen.
6. Schlägt die Umstellung fehl, versucht das Skript seinen neuen Mount sauber zu lösen und den vorherigen Lesemount wiederherzustellen. Bei unklarer Zuordnung, belegtem Gerät oder geänderter Identität hält es an. Dann `list` und `mount` prüfen und das Laufwerk angeschlossen lassen.

Die Erfolgsmeldung bezieht sich auf diesen Dateitest. Für einen Test der dauerhaften Speicherung eine unwichtige Kopie im Finder auf das Volume ziehen. Das Original behalten. Anschließend über NTFS-RW auswerfen, wieder anschließen und beide Dateien mit `cmp` vergleichen.

Das Skript fordert `allow_other` an, weil der Treiber mit root läuft. `uid` und `gid` stammen vom aufrufenden Konto. `fmask=0177` und `dmask=0077` sollen den Zugriff auf dieses Konto beschränken. Die tatsächliche Durchsetzung hängt von Backend und vorhandener NTFS-Benutzerzuordnung ab. Für vertrauliche Mehrbenutzersysteme die Rechte separat prüfen. NTFS-Berechtigungen unter Windows können abweichen.

### Dateien direkt über NTFS-RW kopieren

Bei einem bereits mit NTFS-RW eingebundenen externen Volume im Zustand `owned-rw` kann die CLI den Datenstrom unabhängig vom Finder schreiben. Für eine einzelne Datei öffnet `--choose` einen macOS-Auswahldialog. Den Befehl als normaler Benutzer starten. Gerätekennung und Beispiel-UUID ersetzen.

```bash
./ntfs-rw.sh list
./ntfs-rw.sh copy disk4s1 --choose --expect-uuid 12345678-ABCD-EFAB-CDEF-1234567890AB
```

Für mehrere normale Dateien je einmal `--file` verwenden. Bei einer Vorschau findet keine Kopie statt.

```bash
./ntfs-rw.sh copy "$VOL" --file "$HOME/Downloads/Bild.jpg" --file "$HOME/Downloads/Notizen.pdf" --dry-run
./ntfs-rw.sh copy "$VOL" --file "$HOME/Downloads/Bild.jpg" --file "$HOME/Downloads/Notizen.pdf"
```

Jeder Auftrag erhält ein eigenes Verzeichnis `NTFS-Import-…` mit privatem Zugriff. Das Skript kontrolliert die Zuordnung des Mounts, öffnet die neuen Zieldateien wie beim Schreibtest und überträgt den Inhalt mit `cat`. Nach dem Schließen öffnet `cmp` die Datei erneut und vergleicht sie byteweise mit der Quelle. Bei einer geänderten Quelle, einer Kollision oder einem Fehler bricht der Auftrag ab. Der Zielordner bleibt zur Prüfung erhalten und kann unvollständige Dateien enthalten. Beim erneuten Versuch wird ein weiterer eigener Ordner erstellt.

**Grenzen** · Der Befehl kopiert ausschließlich Dateinamen und Dateiinhalte. Tags, erweiterte Attribute einschließlich Quarantänekennzeichen, Zugriffslisten und Zeitstempel werden nicht übertragen. Nur eigene, vertrauenswürdige Datendateien auswählen. Keine Programme übertragen. Für Ordner und Dateien mit wichtigen Zusatzdaten ein geeignetes Archiv auf dem Mac anlegen. Ordner, symbolische Links, erkannte nicht leere Ressourcenforks und einige inkompatible Namen lehnt die CLI ab. Innerhalb eines Auftrags unterschiedliche Namen wählen, auch bei unterschiedlicher Groß- und Kleinschreibung. Quellen unverändert lassen. Erst nach erneutem Anschluss den dauerhaft gespeicherten Inhalt mit dem Original prüfen.

### Separater Test und Auswerfen

```bash
./ntfs-rw.sh test "$VOL" --dry-run
./ntfs-rw.sh test "$VOL"
./ntfs-rw.sh unmount "$VOL"
./ntfs-rw.sh eject "$VOL" --whole-disk
```

`unmount` löst nur das ausgewählte Volume. `eject` kann das ausgewählte Volume auch direkt aushängen und wirft danach **das komplette externe Laufwerk mit allen Partitionen** aus. Andere durch dieses Tool verwaltete Volumes desselben Laufwerks müssen vorher mit `unmount` getrennt sein. Auch Kopiervorgänge auf anderen Partitionen vorher beenden. Erst nach bestätigtem Auswerfen abziehen.

Für einen Test über den Schreibcache hinaus eine kleine, unwichtige Datei unter einem neuen Namen auf das Testmedium kopieren, auswerfen, erneut anschließen und den Inhalt mit dem Original vergleichen. Dazu genügen Finder und `cmp`. Der interne Kurztest allein kann einen späteren Stromausfall oder defekten Speicher nicht erkennen.

## 4 · Grafische Oberfläche

Die App enthält die CLI 1.7.0. Mit **App-erstellen.applescript** im Skripteditor lässt sich die GUI lokal erstellen. Siehe [README.de.md](README.de.md) für die grafische Einrichtung. Die App bleibt unter deinem Benutzerkonto aktiv. Das System autorisiert Verwaltungsaufträge einzeln. **Dateien kopieren** kann bei vorhandener UUID Einhängen, Schreibtest und Übertragen zusammen ausführen. Die interne Option `--expect-session` bindet eine Folgeaktion zusätzlich an den davor bestätigten Mountpunkt.

## 5 · Alternative mit macFUSE

Nur verwenden, wenn das Kernel-Backend auf dem Mac bewusst zugelassen ist. [macFUSE](https://macfuse.io/) nach der [Anleitung des Herstellers](https://github.com/macfuse/macfuse/wiki/Getting-Started) installieren. Die Installation kann auf Apple Silicon eine Änderung der Startsicherheitsrichtlinie und einen Neustart erfordern. Auf verwalteten Geräten vorher die IT-Richtlinie beachten. Für den FUSE-T-Weg ist diese Änderung entbehrlich. SIP bleibt aktiv.

```bash
brew install pkgconf
./build-driver.sh macfuse
./ntfs-rw.sh doctor --backend macfuse
./ntfs-rw.sh mount disk4s1 --backend macfuse --dry-run
./ntfs-rw.sh mount disk4s1 --backend macfuse
```

Der entsprechende Installationsordner lautet `/Library/NTFS-RW-macfuse/`. Der explizite macFUSE-Weg nutzt das übliche VFS-Backend. Es gibt keinen automatischen Wechsel von FUSE-T zu macFUSE. macFUSE bietet zusätzlich FSKit an. Die direkte Kombination aus einem als root gestarteten Blockgeräte-Treiber und der benutzerspezifischen FSKit-Erweiterung kann jedoch scheitern, siehe [macFUSE #1192](https://github.com/macfuse/macfuse/issues/1192). Die CLI aktiviert diesen Modus nicht.

## Status und Diagnose

| Status bei `list` | Bedeutung |
|---|---|
| `native-ro` | Von macOS nur lesend eingehängt. Die CLI kann die Umstellung versuchen. |
| `native-stale` | macOS liest die Karte und der frühere FUSE-T-Pfad ist unbenutzt. Die nächste ausdrücklich gestartete Aktion `unmount`, `mount` oder `eject` prüft und bereinigt die alte Sitzung nach dem Aushängen. |
| `offline` | Kein zugeordneter Mount. Vor Schreibzugriff prüft das Tool zusätzlich die Gerätebelegung. |
| `owned-rw` | Verwalteter Mount ohne Leseschutz in der Mount-Tabelle. `test` prüft den aktuellen Schreibzugriff. |
| `owned-ro` | Verwalteter Mount mit Leseschutz. Aushängen und Ursache klären. |
| `foreign-ro` / `foreign-rw` | Bestehender anderer Mount. Über den zuständigen Treiber verwalten. |
| `stale` | Sitzungsdaten ohne zugehörigen aktiven Mount. `unmount` versucht die sichere Bereinigung. |
| `conflict` | Geräteangaben und Mount-Tabelle lassen keine sichere Zuordnung zu. Keine automatische Änderung. |

`--dry-run` liest Metadaten und zeigt geplante Schritte. Es erfolgt kein `sudo`, kein Aushängen, keine Geräteprobe und keine Testdatei. Eine Vorschau bei fehlendem Treiber endet mit Code 3. Ein erfolgreicher Plan garantiert keinen späteren Schreibzugriff.

Die CLI schreibt Ergebnisse nach stdout und Zeitstempel, Warnungen und Treibermeldungen nach stderr. Bei Bedarf ein privates Diagnoseprotokoll erzeugen.

```bash
(umask 077; ./ntfs-rw.sh mount disk4s1 --dry-run 2>>"$HOME/Library/Logs/ntfs-rw.log")
```

Bei Weitergabe des Logs Namen, Kennungen und Pfade prüfen. Die Exitcodes sind 0 für Erfolg, 2 für Bedienfehler, 3 für fehlende Voraussetzungen, 4 für ein ungeeignetes oder geändertes Ziel, 5 für Sperren, Berechtigungs- oder Trennfehler, 6 für eine fehlgeschlagene NTFS-Prüfung, 7 für Mount- oder Schreibtestfehler und 8 für einen explizit verweigerten Gerätezugriff.

## FAQ

**Die App zeigt „Alte Sitzung“ oder „Status unklar“**

Bei `native-stale` kannst du mit `unmount` den macOS-Lesemount trennen und die alte Sitzung ohne Schreibmount bereinigen. Für den direkten Wechsel genügt `mount` mit der aktuellen Gerätekennung und `--expect-uuid`. Ein vorhandenes, leeres lokales Mountverzeichnis wird nur über `rmdir` entfernt. Eine andere UUID, ein belegtes Gerät, zwei aktive Mounts oder ein geänderter Sitzungseintrag verhindern die Bereinigung. Bei `conflict` keine zweite Einbindung und keine manuelle Löschung versuchen. Künftig über NTFS-RW auswerfen.

**Terminal funktioniert, die App meldet „Operation not permitted“**

Wähle in NTFS-RW **Zugriff & Hilfe → Datenschutz öffnen** und prüfe die Freigabe für Wechselmedien unter **Dateien & Ordner**. Nach Änderungen nur die aktuelle App neu öffnen. Die neuen Aufträge fragen den Zugriff im GUI-Prozess an. Das Betriebssystem entscheidet über die Freigabe. Unter **Zugriff prüfen** lässt sich bei einem Lesemount der Ordnerzugriff prüfen. Bei ausgehängter Karte steht die separate Leseprüfung des Geräts zur Verfügung.

**Finder meldet einen vorhandenen Eintrag mit leerem Namen**

Ein erfolgreiches `test` bestätigt den Schreibweg des Skripts. Der Finder kann beim Kopieren weitere Operationen ausführen. Die gleiche Meldung wurde im [FUSE-T-Projekt für NTFS-3G](https://github.com/macos-fuse-t/fuse-t/issues/75) beschrieben. Die Ursache ist damit im Einzelfall noch offen. Nichts ersetzen und den Befehl `copy` auf dem vorhandenen Schreibmount verwenden.

Für einen **späteren, neuen** Mount gibt es einen optionalen Versuch. FUSE-T empfiehlt bei einem [verwandten Kopierproblem](https://github.com/macos-fuse-t/sshfs/issues/4) die Option `nonamedattr`. Sie fordert für diesen Mount an, erweiterte NFS-Attribute zu deaktivieren. Das ist je nach Version bereits voreingestellt oder kann als unbekannte Option abgelehnt werden. macOS kann Begleitdateien mit dem Präfix `._` anlegen. Es ist keine garantierte Finder-Reparatur. Die globale Konfiguration von FUSE-T bleibt unberührt.

```bash
./ntfs-rw.sh mount "$VOL" --finder-compat --dry-run
./ntfs-rw.sh mount "$VOL" --finder-compat
```

Diesen Versuch nur bei `native-ro` oder `offline` nach Prüfung der Gerätekennung und Sicherung ausführen. Bei Ablehnung der Option zunächst `list` prüfen und den normalen Mount ohne die Option nutzen. Einen aktiven Schreibmount verändert der Befehl nicht.

**„Aushängen nicht sicher bestätigt. Größe hat sich geändert“**

Bis Version 1.3 hat das Skript beim Abgleich zuerst `TotalSize` verwendet. Bei NTFS kann dieser Wert im eingehängten Zustand die Größe des Dateisystems widerspiegeln und nach dem Aushängen abweichen. Ein solcher Abbruch vor „Prüfe … --readwrite“ bedeutet, dass der Treiber für diesen Versuch noch keinen Schreibmount gestartet hat.

Ab Version 1.4 ermittelt das Skript die Größe aus `diskutil info -plist` in der Reihenfolge `IOKitSize`, `Size`, `TotalSize`. Es protokolliert die verwendete Quelle und vergleicht während des Vorgangs immer dasselbe Feld bytegenau. Es gibt keine pauschale Toleranz für einen Größenunterschied. Wenn verfügbar, müssen auch der Partitionsanfang (`PartitionMapPartitionOffset`) und die Blockgröße (`DeviceBlockSize`) unverändert bleiben. Die Mount-Tabelle und der Mountpunkt werden auch geprüft, wenn `Mounted` fehlt.

Mit `./ntfs-rw.sh list` den aktuellen Zustand feststellen. Bei `owned-rw` den vorhandenen Mount verwenden. Bei `native-ro` oder `offline` nach Abgleich der Gerätekennung und Volume-UUID den normalen Mount-Befehl verwenden. Bei einer tatsächlich geänderten Größe, einer anderen UUID oder einem Konflikt den Vorgang stoppen und die Zuordnung prüfen. Weder einen zweiten Treiber starten noch eine Trennung erzwingen.

**„Resource busy“ oder „Device busy“**

Im Terminal mit `cd ~` das Laufwerk verlassen. Finder-Fenster, Quick Look, Editoren, offene Dateien und andere Mountprogramme schließen. Für einen eingehängten Pfad etwa `sudo lsof +f -- "/Volumes/Mein Laufwerk"` verwenden. Bei einer belegten Partition hilft `sudo lsof -nP /dev/disk4s1 /dev/rdisk4s1`. Platzhalter ersetzen. Prozesse geordnet beenden, dann erneut versuchen. Kein erzwungenes Aushängen.

**Windows-Ruhezustand, Schnellstart oder eine unsaubere Partition**

Windows fortsetzen, Arbeit speichern und alle Programme schließen. Externe Datenlaufwerke dort sicher auswerfen. Für ein vollständiges Herunterfahren in Windows `shutdown /s /t 0` ausführen. Bei Wiederholungen die Schnellstart-Einstellung prüfen. Bei einem unsauber getrennten Volume zuerst Daten sichern, dann in Windows als Administrator z. B. `chkdsk X: /scan` mit dem richtigen Laufwerksbuchstaben ausführen. Reparaturen erst nach Prüfung des Befunds. Keine Ruhezustandsdatei löschen.

**„Permission denied“ erst nach „Starte fuse-t“**

`ntfs-3g.probe --readwrite` prüft die Einhängbarkeit der Partition. Die Dateioperationen erfolgen anschließend mit den Rechten des aufrufenden Kontos. FUSE-T verwendet standardmäßig lokal NFS. Entsprechend können andere Rechte gelten als beim Öffnen des Gerätes durch den Administrator.

| Im Protokoll | Bedeutung und nächster Schritt |
|---|---|
| „Benutzer“ und „Volume UID“ unterscheiden sich | Prüfen, welchem Benutzer das Volume zugeordnet wird. Eine abweichende Kennung allein beweist keinen Fehler. Die Angaben zum Modus und der tatsächliche Schreibtest sind ebenfalls relevant. |
| „Schreiben nein“ und Ordnererstellung scheitert | Das Konto hat am Hauptverzeichnis keinen bestätigten Schreibzugriff. Verzeichnisrechte und angezeigte Zuordnung prüfen. Ein von macOS eingeblendeter Zugriffs-Dialog kann für dieses Programm Netzwerkvolumes betreffen. |
| „Schreiben ja“, aber der Testordner scheitert | Die Vorabfrage und die tatsächliche Dateisystemoperation liefern unterschiedliche Ergebnisse. Die erste Systemfehlermeldung, macOS-Version und die Rechtezeilen sichern. |
| Datei sichtbar · UID:GID:Modus:Bytes | Die letzte Zahl gibt die Größe in Byte an. Bei 0 und einem Fehler beim Öffnen existiert der Name, der Test hat keine Nutzdaten geschrieben. Die leere Datei bleibt zur Prüfung erhalten. |
| Kein Dateieintrag sichtbar | Nach dem fehlgeschlagenen Öffnen konnte das Tool keine Datei feststellen. Die erste Systemfehlermeldung im Protokoll beachten. |
| Testordner ist nicht privat | Der Ordner muss dem aktuellen Konto gehören und den Modus 700 haben. Ohne diese Bestätigung stoppt der Test vor dem Öffnen der Datei. |
| Dateizuordnung, Eigentümer, Linkanzahl oder Größe unerwartet | Der offene Dateideskriptor oder der Pfad ist unerwartet. Der Test schreibt keine Daten. Den angezeigten Ordner zunächst nur lesend prüfen. |
| Benutzerzuordnung vorhanden | NTFS-3G kann durch `.NTFS-3G/UserMapping` die Optionen `uid`, `gid` und die Masken ignorieren. Die Datei unverändert lassen. |
| Testordner bitte prüfen | Das Entfernen war nicht möglich. Der Ordner wird niemals rekursiv gelöscht. Vorhandene Inhalte vor einer späteren manuellen Bereinigung prüfen. |

Version 1.1 verwendete `mkstemp`. Version 1.2 nutzte den Bash-Überschreibschutz `set -C` und die Umleitung `>`. Beide Wege können bei einer neuen Datei die exklusive Erstellung anfordern. Bei NFSv4 kann dafür eine weitere Operation zum Setzen der Attribute nötig sein. Eine Datei mit 0 Byte belegt keine bestimmte Ursache für den Öffnungsfehler.

Version 1.3 reserviert mit `mkdir` einen neuen privaten Ordner und prüft auf einen vorhandenen Namen einschließlich defekter Links. Die Umleitung `3<>` öffnet zum Lesen und Schreiben, ohne vorhandene Inhalte zu kürzen. Vor dem ersten Schreibzugriff müssen Dateisystem, Inode, Eigentümer, ein einzelner Link und die Größe 0 für die offene Datei und ihren Pfad übereinstimmen. Zum Rücklesen öffnet `cmp` die Datei erneut. Das Tool kontrolliert die Identität auch vor dem Löschen. Es gibt keine rekursive Bereinigung und keine nachträgliche Suche nach alten Testordnern.

Der Test bestätigt diesen Öffnungsmodus. Programme, die eine Datei exklusiv anlegen oder beim Sichern ersetzen, können sich anders verhalten. Das Tool behält die Mount-Optionen und die Rechte des aufrufenden Kontos bei. Nur mit vertrauenswürdigen Medien arbeiten und parallele Änderungen am Testordner vermeiden. Eine Shell kann mehrere aufeinanderfolgende Pfadprüfungen und Zugriffe nicht zu einer einzigen atomaren Operation verbinden.

[Bash-Umleitungen](https://www.gnu.org/software/bash/manual/html_node/Redirections.html) · [NFSv4 und exklusive Erstellung](https://www.rfc-editor.org/rfc/rfc7530#section-16.16.6) · [FUSE-T-Optionen](https://github.com/macos-fuse-t/fuse-t/wiki)

[NTFS-3G zu Eigentümern und Rechten](https://github.com/tuxera/ntfs-3g/wiki/File-Ownership-and-Permissions) · [FUSE-T zur Einbindung über NFS](https://github.com/macos-fuse-t/fuse-t)

**„Operation not permitted“ oder „Permission denied“ beim Öffnen des Geräts**

Bei `Error opening '/dev/disk…': Operation not permitted` ist bereits das Öffnen des Gerätes gescheitert. NTFS-3G kann für diese Meldung Code 14 liefern. Version 1.0 hat ihn pauschal als Ruhezustand gewertet. Version 1.1 priorisiert die konkrete Fehlermeldung. Ein Code 14 ohne weitere Details ist uneindeutig. Aus einem Zugriffsfehler allein folgt kein Anlass zur Reparatur.

- Unter **Systemeinstellungen → Datenschutz & Sicherheit → Dateien & Ordner** die Freigabe für Wechseldatenträger beim tatsächlich verwendeten Programm kontrollieren. Auch mit Administratorrechten gelten die macOS-Datenschutzregeln. Nach Änderungen die betroffene App vollständig beenden und neu starten.
- Für einen optionalen Vergleich mit der CLI den Befehl `probe` im Apple-Terminal unter dem normalen Benutzerkonto ausführen. Gelingt er nur im Terminal, unterscheiden sich die Startumgebungen. Die GUI und die CLI können unterschiedliche Freigaben erhalten.
- Bei fortgesetzter Blockade auf einem privaten Mac kann man dem vertrauenswürdigen Terminal gezielt und vorübergehend **Festplattenvollzugriff** gewähren, Terminal neu starten und nur die geprüften Befehle ausführen. Diese weitreichende Freigabe gilt auch für von dort gestartete Programme. Nach dem Test wieder entziehen und das Terminal schließen. Auf verwalteten Macs die Richtlinien der IT prüfen. Keine Sicherheitsfunktionen ausschalten.
- Läuft die Leseprüfung durch, scheitert aber der Schreibzugriff, die erste Meldung der Schreibprüfung sichern. Meldet der Datenträger Schreibschutz, die Karte erst sicher auswerfen, danach den Lock-Schieber am Adapter und gegebenenfalls einen anderen USB-Leser prüfen. Erst bei Problemen mit Dateien auf einem bestehenden FUSE-T-Mount auch die Freigabe für Netzwerkvolumes prüfen.

[Apple zum Dateizugriff](https://support.apple.com/de-de/guide/security/secddd1d86a6/web) · [Apple zu Dateisystemberechtigungen](https://developer.apple.com/forums/thread/678819) · [NTFS-3G-Prüfmodi](https://manpages.debian.org/testing/ntfs-3g/ntfs-3g.probe.8.en.html)

**FUSE-T ist installiert, aber der Treiber fehlt**

`brew install ntfs-3g` aus dem Homebrew-Kern ist für Linux. Der FUSE-T-Cask allein stellt den NTFS-Treiber ebenfalls nicht bereit. `./build-driver.sh` ausführen. Fehlen die Header unter `/usr/local/include/fuse` oder `/usr/local/lib/libfuse-t.dylib`, zuerst die Installation des FUSE-T-Pakets prüfen. Bei einem Prüfsummenfehler anhalten und das Archiv und die offizielle Veröffentlichung abgleichen. Keine Prüfung überspringen.

**Festplattendienstprogramm meldet „nicht aktiviert“, obwohl ich Dateien sehe**

Bei FUSE-T kann das normal sein. Die Partition selbst ist in `diskutil` getrennt, und `mount` zeigt die NFS-Ansicht. Den in `list` genannten Mountpunkt verwenden. Das Gerät niemals parallel ein zweites Mal einhängen.

**Abbruch, alte Sperre oder widersprüchlicher Status**

Das Tool führt pro Gerät einen kleinen Sitzungsdatensatz und pro Laufwerk eine temporäre Sperre in `/private/var/run`. Bei `stale` zuerst `unmount` versuchen. Bei `conflict` mit `diskutil info /dev/disk4s1`, `mount` und `lsof` die Zuordnung prüfen. Ein anderer Prozess könnte weiterhin schreiben. Bei unklarer Zuordnung alle Programme ordentlich schließen und den Mac mit angeschlossenem Medium regulär neu starten. Keine Sperrdateien blind löschen und kein `rm -rf` unter `/Volumes` verwenden.

**Interne Partition, Boot Camp oder fehlende UUID**

Die Liste zeigt auch interne NTFS-Volumes. Für eine ausdrücklich bestätigte interne Datenpartition gibt es `--allow-internal`. Ein internes Laufwerk wird nie per `eject` ausgeworfen. Vor Änderungen an Windows-Systempartitionen besonders auf Ruhezustand und Sicherungen achten. Ohne Volume-UUID prüft das Skript weitere verfügbare Merkmale. Wenn macOS keine ausreichenden Identitätsdaten liefert, bricht es ab. Die Prüfung kann einen Hardwarewechsel mit identischen Kennungen nicht ausschließen.

## Wartung

Die enthaltenen Simulationen lassen sich mit `/bin/bash tests/smoke.sh` ohne angeschlossenes Laufwerk ausführen. Sie verändern eine temporäre Kopie für die Tests. Die ausgelieferte CLI akzeptiert keine Umgebungsvariable zum Austauschen von Gerätewerkzeugen.

Vor einem Treiberwechsel alle verwalteten Volumes sauber aushängen. Der Bauhelfer überschreibt kein vorhandenes Installationsverzeichnis. Für die Deinstallation des FUSE-T-Treibers nur die folgenden beiden Dateien und das danach leere Verzeichnis entfernen. Bei macFUSE entsprechend den Ordnernamen anpassen. Für das Update anschließend den geprüften neuen Bauhelfer starten.

```bash
sudo /bin/rm /Library/NTFS-RW-fuse-t/ntfs-3g /Library/NTFS-RW-fuse-t/ntfs-3g.probe
sudo /bin/rmdir /Library/NTFS-RW-fuse-t
```

Die FUSE-Laufzeit bleibt dabei für andere Programme installiert. Das CLI-Paket und die selbst erstellte App lassen sich im Finder entfernen.

## Technische Quellen

- [Apple zur NTFS-Unterstützung](https://support.apple.com/de-de/101830) und [Homebrew zur Installation](https://docs.brew.sh/Installation)
- [FUSE-T und seine Backends](https://github.com/macos-fuse-t/fuse-t) und [Homebrew-Cask](https://formulae.brew.sh/cask/fuse-t)
- [NTFS-3G-Quellcode und Veröffentlichungen](https://github.com/tuxera/ntfs-3g/releases), [Mountoptionen](https://manpages.debian.org/testing/ntfs-3g/ntfs-3g.8.en.html) und [Prüfcodes](https://manpages.debian.org/testing/ntfs-3g/ntfs-3g.probe.8.en.html)
- [macFUSE-Backends](https://github.com/macfuse/macfuse/wiki/FUSE-Backends) und [Homebrew-Formel für Linux](https://formulae.brew.sh/formula/ntfs-3g)
- [Microsoft zum vollständigen Herunterfahren](https://learn.microsoft.com/en-us/troubleshoot/windows-client/setup-upgrade-and-drivers/fast-startup-causes-system-hibernation-shutdown-fail) und [chkdsk](https://learn.microsoft.com/de-de/windows-server/administration/windows-commands/chkdsk)
- Lokale macOS-Handbücher mit `man diskutil`, `man mount`, `man plutil` und `man lsof`
