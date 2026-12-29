#!/bin/bash
# Diagnose für NTFS-RW mit FUSE-T unter macOS 12+. Ohne sudo ausführen.
# Liest nur Metadaten. Kein Umhängen, Schreiben auf die Karte oder Installieren.
# Keine Ausgabe von Namen, Benutzerpfaden, Seriennummern oder UUIDs.
set -u
set -o pipefail
export PATH=/usr/bin:/bin:/usr/sbin:/sbin LC_ALL=C
unset CDPATH
fail() { printf 'Abbruch · %s\n' "$*" >&2; exit 1; }
[[ $(uname -s) == Darwin ]] || fail 'Dieses Werkzeug läuft auf macOS.'
[[ $EUID -ne 0 ]] || fail 'Bitte als normaler Benutzer ohne sudo starten.'
os=$(sw_vers -productVersion)
[[ ${os%%.*} =~ ^[0-9]+$ && ${os%%.*} -ge 12 ]] || fail 'macOS 12 oder neuer erforderlich.'
base=/Library/NTFS-RW-fuse-t
lib=/usr/local/lib/libfuse-t.dylib
run=/private/var/run
printf 'NTFS-Kartencheck · macOS %s · %s\n' "$os" "$(uname -m)"
printf 'Nur Diagnose · keine Dateien auf der Karte werden geöffnet.\n\n'

# Die im Paket verlangten Pfade und Rechte überprüfen. Den Treiber nur
# aus dem vorgesehenen Ordner mit --version abfragen, nie ein Gerät übergeben.
check_driver() {
    local f attrs link
    if [[ -r $lib ]]; then echo 'FUSE-T · Bibliothek im Standardpfad gefunden'
    else echo 'FUSE-T · Bibliothek im Standardpfad fehlt'; fi
    for f in "$base" "$base/ntfs-3g" "$base/ntfs-3g.probe"; do
        if [[ ! -x $f || -L $f ]]; then
            echo "TREIBER-FEHLT · $f fehlt, ist ein Link oder ist nicht ausführbar."
            echo '  Die letzten Zeilen von build-driver.sh prüfen. Keine Ordner löschen.'
            return 1
        fi
        attrs=$(stat -f '%u:%Lp' "$f" 2>/dev/null)
        if [[ $attrs != 0:755 ]]; then
            echo "TREIBER-RECHTE · $f hat nicht die erwarteten Rechte (root, 0755)."
            return 1
        fi
    done
    if ! xcode-select -p >/dev/null 2>&1; then
        echo 'WERKZEUGE · Apple Command Line Tools sind nicht aktiv.'
        return 1
    fi
    link=$(otool -L "$base/ntfs-3g" 2>/dev/null) || { echo 'TREIBER-FORMAT · otool konnte den Treiber nicht lesen.'; return 1; }
    if [[ $link != *'/libfuse-t.'* || $link == *'/libfuse.'* ]]; then
        echo 'TREIBER-BINDUNG · NTFS-RW erkennt die Verknüpfung zu FUSE-T nicht eindeutig.'
        return 1
    fi
    if ! "$base/ntfs-3g" --version >/dev/null 2>&1; then
        echo 'TREIBER-LADEN · ntfs-3g --version scheitert. Ausgabe von doctor prüfen.'
        return 1
    fi
    echo 'TREIBER-OK · NTFS-3G startet mit FUSE-T. Prüfprogramm vorhanden.'
}
ready=no
if check_driver; then ready=yes; fi

# Fehlende Schlüssel bleiben unbekannt. Ein fehlender Wert ist kein „Nein“.
prop() {
    local v
    v=$(printf '%s\n' "$1" | plutil -extract "$2" raw - 2>/dev/null) || return 1
    printf '%s' "$v"
}
flag() { case "$1" in true) printf ja ;; false) printf nein ;; *) printf '?' ;; esac; }
info() { prop "$xml" "$1"; }
table=$(mount 2>/dev/null) || fail 'Mount-Tabelle nicht lesbar.'
[[ -n $table ]] || fail 'Mount-Tabelle leer.'
all=$(diskutil list -plist external physical 2>/dev/null) || fail 'Externe Laufwerke konnten nicht aufgelistet werden.'
n=$(prop "$all" AllDisks) || fail 'Geräteliste konnte nicht gelesen werden.'
[[ $n =~ ^[0-9]+$ ]] || fail 'Unbekanntes Format der Geräteliste.'
echo
echo 'Externe Datenträger · Die Größe hilft beim Zuordnen. Ein ? bedeutet unbekannt.'
seen=0
for ((i=0;i<n;i++)); do
    id=$(prop "$all" "AllDisks.$i") || continue
    [[ $id =~ ^disk[0-9]+(s[0-9]+)?$ ]] || continue
    dev=/dev/$id
    xml=$(diskutil info -plist "$dev" 2>/dev/null) || { echo "$id · nicht mehr erreichbar"; continue; }
    [[ $(info DeviceIdentifier) == "$id" ]] || continue
    size=$(info IOKitSize)
    [[ -n $size ]] || size=$(info Size)
    [[ -n $size ]] || size=$(info TotalSize)
    gb='?'
    if [[ $size =~ ^[1-9][0-9]*$ ]]; then gb=$(awk -v b="$size" 'BEGIN{printf "%.2f", b/1000000000}'); fi
    fs=$(info FilesystemType | tr '[:upper:]' '[:lower:]')
    if [[ -z $fs ]]; then
        case "$(info FilesystemName)" in
            NTFS|'Windows NT File System (NTFS)'|'Windows NT Filesystem (NTFS)'|'NTFS (Windows NT File System)') fs=ntfs ;;
        esac
    fi
    case "$fs" in ntfs|exfat|msdos|apfs|hfs|nfs|macfuse|osxfuse) ;; '') fs='?' ;; *) fs=anderes ;; esac
    medium=$(info WritableMedia)
    vol=$(info WritableVolume)
    point=$(info MountPoint)
    inside=$(info Internal)
    bus=$(info BusProtocol)
    case "$bus" in USB|'Secure Digital'|Thunderbolt|SATA|PCI-Express) ;; *) bus='?' ;; esac
    printf '\n%s · %s GB · %s · Dateisystem %s\n' "$id" "$gb" "$bus" "$fs"
    printf '  Medium beschreibbar %s · Volume beschreibbar %s · intern %s\n' "$(flag "$medium")" "$(flag "$vol")" "$(flag "$inside")"
    seen=$((seen+1))
    direct=0
    fuset=0
    native=no
    readonly=no
    while IFS= read -r line; do
        if [[ $line == "$dev on "* || $line == "/dev/r$id on "* ]]; then
            direct=$((direct+1))
            opts=${line##* (}
            if [[ -n $point && $line == "$dev on $point (ntfs,"* ]]; then native=yes; fi
            case "$opts" in *read-only*|*rdonly*) readonly=yes ;; esac
        elif [[ $line == fuse-t:/*" on /Volumes/NTFS-$id."*" (nfs"* ]]; then
            fuset=$((fuset+1))
        fi
    done <<< "$table"
    if [[ $medium == false ]]; then
        echo '  SCHREIBSCHUTZ · Sicher auswerfen. Schieber, Adapter und Kartenleser prüfen.'
    elif (( fuset > 0 )); then
        if (( direct == 0 && fuset == 1 )) && [[ -f $run/ntfs-rw.$id.state ]]; then
            echo '  FUSE-MOUNT · In NTFS-RW den Status prüfen und „Im Finder öffnen“ verwenden.'
        else
            echo '  ZUORDNUNG · Mounts nicht eindeutig. Angeschlossen lassen und Protokoll prüfen.'
        fi
    elif [[ -e $run/ntfs-rw.$id.state ]]; then
        echo '  SITZUNG · Eintrag ohne passenden FUSE-T-Mount. In NTFS-RW aktualisieren und bei „Alte Sitzung“ die Aktion „Aushängen“ prüfen.'
    elif [[ $fs == '?' && $native == no && $id != *s[0-9]* ]]; then
        echo '  Ganzer Datenträger. Auch die darunter aufgeführten Partitionen prüfen.'
    elif [[ $fs != ntfs ]]; then
        if [[ $native == yes ]]; then echo '  ERKENNUNG · Mount meldet NTFS, diskutil meldet es nicht eindeutig.'
        else echo '  KEIN NTFS-NACHWEIS · Keine NTFS-Aktion für diese Zeile ausführen.'; fi
    elif [[ $medium != true || $inside != false || $(info DeviceNode) != "$dev" || $gb == '?' ]]; then
        echo '  METADATEN · Geräteangaben für NTFS-RW unvollständig oder widersprüchlich.'
    elif (( direct == 1 )) && [[ $native == yes && $readonly == yes && $vol != true && $(info Mounted) != false ]]; then
        echo '  MAC-LESEMODUS · macOS hat das Volume mit dem NTFS-Lesetreiber eingebunden.'
        if [[ $ready == yes ]]; then
            echo '  In NTFS-RW die Karte auswählen und „Vorschau“ prüfen. Bei Fehler die erste Fehlermeldung im Protokoll lesen.'
        fi
    elif (( direct == 0 )) && [[ -z $point && $(info Mounted) != true ]]; then
        echo '  KEIN DIREKTER MOUNT · Keine direkte Einbindung am Gerät. NTFS-RW aktualisieren.'
    elif (( direct == 1 )) && [[ $readonly == no && $vol == true ]]; then
        echo '  BEREITS BESCHREIBBAR · Volume meldet Schreibzugriff. Kein zusätzlicher NTFS-Mount nötig.'
    else
        echo '  ZUORDNUNG · Mount und Geräteinformationen in NTFS-RW prüfen. Kein erzwungener Wechsel.'
    fi
done
if (( seen == 0 )); then echo 'Keine externen physischen Geräte auslesbar. Mit diskutil list prüfen.'; fi
echo
echo 'Der Check prüft weder den NTFS-Zustand noch echte Schreibvorgänge.'
echo 'Zum Teilen reichen die Treiberzeile und die Zeilen zur Karte.'
