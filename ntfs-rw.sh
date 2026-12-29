#!/bin/bash
# NTFS-RW 1.7.0 für macOS 12+ — Bash 3.2, Apple Silicon und Intel
# CLI normal starten. Nur der eingebettete GUI-Auftrag akzeptiert den
# macOS-Admin-Kontext. Schreibtests laufen immer als Konsolenbenutzer.
# Die Plist-Felder kommen von diskutil. Zusätzlich die Mounttabelle auswerten:
# FUSE-T zeigt dort ein NFS-Volume, diskutil oft nur die freie Partition.
set -u
set -o pipefail
export PATH=/usr/bin:/bin:/usr/sbin:/sbin
export LC_ALL=C
unset CDPATH
umask 077

# Bewusst feste Pfade für privilegierte Programme und Laufzeitdaten.
RUN=/private/var/run
VOLS=/Volumes
LIB=/Library
BACKEND=fuse-t
DRY=0
INTERNAL_OK=0
WHOLE_OK=0
HEADER=1
GUI_LIST=0
GUI_UID=
SNAPSHOT=
EXPECTED_SESSION=
EXPECT=
ACTION=
TARGET=
LOCKED=0
RESTORE=0
CREATED=
HAS_RECORD=0
NFILES=0
CHOOSE=0
FINDER_COMPAT=0
COPY_INPUTS=()

help_text() {
    cat <<'HELP'
NTFS-RW 1.7.0 für macOS 12+
  ./ntfs-rw.sh list [--no-header]
  ./ntfs-rw.sh doctor [--backend fuse-t|macfuse]
  ./ntfs-rw.sh probe   disk4s1 [--dry-run] [--backend fuse-t|macfuse]
  ./ntfs-rw.sh mount   disk4s1 [--dry-run] [--backend fuse-t|macfuse]
  ./ntfs-rw.sh test    disk4s1 [--dry-run]
  ./ntfs-rw.sh copy    disk4s1 --choose
  ./ntfs-rw.sh copy    disk4s1 --file "/Pfad/Foto.jpg" [--file ...] [--dry-run]
  ./ntfs-rw.sh unmount disk4s1 [--dry-run]
  ./ntfs-rw.sh eject   disk4s1 --whole-disk [--dry-run]

Auch /dev/disk4s1 ist zulässig. Keine Auswahl nach Namen.
--expect-uuid UUID    Auswahl gegen die angezeigte Volume-UUID absichern.
--finder-compat       Optionaler FUSE-T-Mount mit nonamedattr für diese Sitzung.
--allow-internal      Interne NTFS-Volumes ausdrücklich zulassen (kein eject).
--whole-disk          eject betrifft alle Volumes des externen Datenträgers.
--dry-run             Nur lesen und Plan zeigen, kein sudo und kein Schreibtest.
Standard ist FUSE-T ohne KEXT. macfuse verwendet das Kernel-Backend.
probe prüft nur den Lesezugriff auf ein ausgehängtes externes Gerät.
mount prüft einen neuen Mount mit einer Datei im neuen temporären Testordner.
native-stale zeigt einen macOS-Lesemount mit altem, passendem FUSE-T-Eintrag.
mount, unmount und eject können diesen nach dem Aushängen sicher bereinigen.
copy überträgt normale Dateien in einen frischen Ordner und prüft den Inhalt.
Nur Dateidaten, keine Mac-Metadaten, Programme, Ordner oder symbolischen Links.
Vorher Backup erstellen, Windows komplett herunterfahren und Dateien schließen.
HELP
}
log() { printf '%s  %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$*" >&2; }
fail() { local code=$1; shift; log "FEHLER  $*"; exit "$code"; }
syntax() { fail 2 "$*  Hilfe mit --help."; }
# Steuerzeichen aus fremden Volume-Namen weder ans Terminal noch an die GUI geben.
printable() { printf '%s' "$1" | tr '[:cntrl:]' '?'; }
valid_id() { [[ $1 =~ ^disk[0-9]+(s[0-9]+)?$ ]]; }
valid_uuid() { [[ $1 =~ ^[[:xdigit:]-]{8,64}$ ]]; }

while (( $# )); do
    case "$1" in
        -h|--help|help) help_text; exit 0 ;;
        --dry-run) DRY=1 ;;
        --allow-internal) INTERNAL_OK=1 ;;
        --whole-disk) WHOLE_OK=1 ;;
        --finder-compat) FINDER_COMPAT=1 ;;
        --choose) CHOOSE=1 ;;
        --file)
            (( $# >= 2 )) || syntax 'Dateipfad fehlt.'
            shift; [[ -n $1 ]] || syntax 'Leerer Dateipfad.'
            COPY_INPUTS[$NFILES]=$1; NFILES=$((NFILES+1)) ;;
        --no-header) HEADER=0 ;;
        --gui-list) GUI_LIST=1; HEADER=0 ;;
        --snapshot)
            (( $# >= 2 )) || syntax 'Auswahl fehlt.'
            shift; SNAPSHOT=$1; [[ -n $SNAPSHOT ]] || syntax 'Leere Auswahl.' ;;
        --expect-session)
            (( $# >= 2 )) || syntax 'Sitzung fehlt.'
            shift; EXPECTED_SESSION=$1
            [[ -n $EXPECTED_SESSION ]] || syntax 'Leere Sitzung.' ;;
        --gui-uid)
            (( $# >= 2 )) || syntax 'Benutzerkennung fehlt.'
            shift; GUI_UID=$1
            [[ $GUI_UID =~ ^[1-9][0-9]{0,9}$ ]] || syntax 'Ungültige Benutzerkennung.' ;;
        --backend)
            (( $# >= 2 )) || syntax 'Backend fehlt.'
            shift; BACKEND=$1
            case "$BACKEND" in fuse-t|macfuse) ;; *) syntax 'Backend muss fuse-t oder macfuse sein.' ;; esac ;;
        --expect-uuid)
            (( $# >= 2 )) || syntax 'Volume-UUID fehlt.'
            shift; EXPECT=$1; valid_uuid "$EXPECT" || syntax 'Ungültige Volume-UUID.' ;;
        -*) syntax "Unbekannte Option $1." ;;
        *)
            if [[ -z $ACTION ]]; then ACTION=$1
            elif [[ -z $TARGET && -n $1 ]]; then TARGET=$1
            else syntax 'Bitte genau ein Ziel angeben.'
            fi ;;
    esac
    shift
done
case "$ACTION" in
    '') help_text; exit 0 ;;
    list|doctor) [[ -z $TARGET && -z $EXPECT ]] || syntax 'Ziel hier nicht zulässig.' ;;
    mount|probe|test|copy|unmount|eject)
        ID=${TARGET#/dev/}
        valid_id "$ID" || syntax 'Exakte Gerätekennung erforderlich, z. B. disk4s1.'
        [[ $ACTION != eject || $WHOLE_OK == 1 ]] || syntax 'Auswerfen betrifft das ganze Laufwerk. --whole-disk erforderlich.' ;;
    *) syntax 'Unbekannter Befehl.' ;;
esac
if [[ -n $EXPECTED_SESSION ]]; then
    [[ $ACTION == copy || $ACTION == test || $ACTION == unmount || $ACTION == eject ]] || syntax 'Keine bestehende Sitzung für diesen Auftrag.'
fi
if [[ $ACTION == copy ]]; then
    (( (NFILES > 0 && ! CHOOSE) || (NFILES == 0 && CHOOSE) )) ||
        syntax 'Für copy entweder --choose oder mindestens eine --file angeben.'
    [[ -z $GUI_UID && $INTERNAL_OK == 0 ]] || syntax 'Kopieren nur als Benutzer auf externe Volumes.'
else
    (( NFILES == 0 && CHOOSE == 0 )) || syntax '--file und --choose gehören zu copy.'
fi
if (( FINDER_COMPAT )); then
    [[ $ACTION == mount && $BACKEND == fuse-t ]] || syntax '--finder-compat gilt nur für mount mit FUSE-T.'
fi
[[ $ACTION == eject || $WHOLE_OK == 0 ]] || syntax '--whole-disk gilt nur für eject.'
[[ $ACTION == list || $HEADER == 1 ]] || syntax '--no-header gilt nur für list.'
[[ $(uname -s) == Darwin ]] || fail 3 'macOS erforderlich.'
os=$(sw_vers -productVersion) || fail 3 'macOS-Version nicht lesbar.'
[[ ${os%%.*} =~ ^[0-9]+$ && ${os%%.*} -ge 12 ]] || fail 3 'plutil -extract raw erfordert macOS 12 oder neuer.'
for cmd in diskutil plutil mount; do
    command -v "$cmd" >/dev/null || fail 3 "$cmd fehlt."
done
# Der GUI-Auftrag enthält eine vor der Freigabe erfasste Auswahl.
# Interne Geräte und beliebige Aktionen sind auch als Admin gesperrt.
if [[ -n $GUI_UID ]]; then
    [[ $EUID == 0 && $DRY == 0 && $INTERNAL_OK == 0 && -n $SNAPSHOT ]] ||
        fail 4 'Ungültiger GUI-Kontext.'
    case "$ACTION" in mount|probe|unmount|eject) ;; *) fail 4 'Aktion ohne Freigabe ausführen.' ;; esac
    [[ $(stat -f '%u' /dev/console) == "$GUI_UID" ]] || fail 4 'Aktiver Benutzer hat sich geändert.'
    CLIENT_UID=$GUI_UID
    CLIENT_GID=$(id -g "$GUI_UID") || fail 4 'Benutzergruppe unbekannt.'
    [[ $CLIENT_GID =~ ^[0-9]+$ ]] || fail 4 'Ungültige Gruppe.'
else
    CLIENT_UID=$(id -u)
    CLIENT_GID=$(id -g)
fi
# Das GUI-Hilfsskript wurde bereits von macOS autorisiert. Der normale
# CLI-Pfad benutzt weiterhin nur einzelne sudo-Aufrufe.
admin() {
    if [[ -n $GUI_UID ]]; then "$@"; else sudo -n "$@"; fi
}
DRIVER="$LIB/NTFS-RW-$BACKEND/ntfs-3g"
PROBE="$DRIVER.probe"

# Der Bauhelfer installiert zwei zusammengehörige, root-eigene Programme.
# Keine ungeprüfte PATH-Suche nach einem später mit sudo gestarteten Treiber.
driver_check() {
    local f dep info
    for f in "${DRIVER%/*}" "$DRIVER" "$PROBE"; do
        if [[ ! -x $f || -L $f ]]; then
            log "Fehlt oder ist ein Link: $f"
            if [[ $BACKEND == fuse-t ]]; then
                log 'Installation: brew install pkgconf && brew install --cask fuse-t'
            else
                log 'macFUSE von https://macfuse.io installieren, dazu brew install pkgconf.'
            fi
            log "Dann ./build-driver.sh $BACKEND aus dem Paket ausführen."
            return 1
        fi
        [[ $(stat -f '%u:%Lp' "$f") == 0:755 ]] || {
            log "Unsichere oder unerwartete Rechte für $f. Erwartet werden root und 0755."
            return 1
        }
    done
    dep=$(otool -L "$DRIVER" 2>/dev/null) || { log 'otool fehlt oder Treiber ungültig. xcode-select --install prüfen.'; return 1; }
    case "$BACKEND" in
        fuse-t) [[ $dep == *'/libfuse-t.'* && $dep != *'/libfuse.'* ]] || { log 'Keine eindeutige Bindung an FUSE-T.'; return 1; } ;;
        macfuse) [[ $dep == *'/libfuse.'* && $dep != *'/libfuse-t.'* ]] || { log 'Keine eindeutige Bindung an macFUSE.'; return 1; }
                 log 'macFUSE gewählt. Das VFS-Backend kann eine freigegebene Kernel-Erweiterung benötigen.' ;;
    esac
    info=$("$DRIVER" --version 2>&1) || { log "Treiber nicht ladbar. $info"; return 1; }
    log "$BACKEND  $info"
    for f in sudo lsof umount mktemp; do
        command -v "$f" >/dev/null || { log "$f fehlt."; return 1; }
    done
}
if [[ $ACTION == doctor ]]; then
    printf 'macOS %s | %s | Bash %s\n' "$os" "$(uname -m)" "$BASH_VERSION"
    if [[ -x /opt/homebrew/bin/brew || -x /usr/local/bin/brew ]]; then
        echo 'Homebrew im Standardpfad gefunden.'
    else
        echo 'Homebrew fehlt im Standardpfad. Nur für die Einrichtung nötig. https://brew.sh/'
    fi
    driver_check || fail 3 'Abhängigkeiten vor dem Mounten prüfen.'
    printf 'Treiber und Probe gefunden. Kein Gerät geöffnet. Freigaben werden erst beim Mounten geprüft.\n'
    exit 0
fi

# Fehler bei nicht vorhandenen Schlüsseln nicht als Textwert übernehmen.
# raw gibt bei Booleans true/false und bei Arrays die Anzahl zurück.
prop() {
    local value
    value=$(printf '%s\n' "$1" | plutil -extract "$2" raw - 2>/dev/null) || return 1
    printf '%s' "$value"
}
field() { prop "$INFO" "$1"; }
read_info() {
    INFO=$(diskutil info -plist "$NODE" 2>/dev/null) || return 1
    [[ $(field DeviceIdentifier) == "$ID" && $(field DeviceNode) == "$NODE" ]] || return 1
    FS=$(field FilesystemType | tr '[:upper:]' '[:lower:]')
    if [[ -z $FS ]]; then
        case "$(field FilesystemName)" in
            NTFS|'Windows NT File System (NTFS)'|'Windows NT Filesystem (NTFS)'|'NTFS (Windows NT File System)') FS=ntfs ;;
        esac
    fi
    # Microsoft Basic Data und die MBR-Kennung 07 sind kein NTFS-Nachweis.
    [[ $FS == ntfs || -f $RECORD ]] || return 2
    UUID=$(field VolumeUUID)
    PART=$(field DiskUUID)
    valid_uuid "$UUID" || UUID=
    valid_uuid "$PART" || PART=
    # Für alte Sitzungen ist nur die tatsächlich am Gerät gelesene UUID
    # aussagekräftig. record_read kann die Anzeige aus dem Protokoll ergänzen.
    LIVE_UUID=$UUID
    # TotalSize kann beim nativen Lesemount die kleinere Größe des
    # Dateisystems melden. Die Identität an dieselbe Quelle für die
    # Größe des Blockgeräts binden. Keine Rundung und kein Toleranzwert.
    TOTAL=$(field TotalSize)
    [[ $TOTAL =~ ^[1-9][0-9]*$ ]] || TOTAL=
    SIZE_FIELD=IOKitSize
    SIZE=$(field IOKitSize)
    if [[ -z $SIZE ]]; then
        SIZE_FIELD=Size
        SIZE=$(field Size)
        if [[ -z $SIZE ]]; then SIZE_FIELD=TotalSize; SIZE=$TOTAL; fi
    fi
    OFFSET=$(field PartitionMapPartitionOffset)
    BLOCK=$(field DeviceBlockSize)
    [[ -z $OFFSET || $OFFSET =~ ^[0-9]+$ ]] || return 1
    [[ -z $BLOCK || $BLOCK =~ ^[1-9][0-9]*$ ]] || return 1
    LABEL=$(field VolumeName)
    INSIDE=$(field Internal)
    MEDIUM=$(field WritableMedia)
    POINT=$(field MountPoint)
    # Mounted fehlt auf manchen Macs. Den Mountpunkt und die Ausgabe
    # von mount prüft inspect auch dann. Kein einzelnes Feld genügt.
    ATTACHED=$(field Mounted) || ATTACHED=
    WRITABLE=$(field WritableVolume)
    PARENT=$(field ParentWholeDisk)
    [[ -n $PARENT ]] || PARENT=${ID%%s[0-9]*}
    [[ $PARENT =~ ^disk[0-9]+$ && ( $ID == "$PARENT" || $ID == "$PARENT"s* ) ]] || return 1
    [[ $SIZE =~ ^[1-9][0-9]*$ ]] || return 1
}
select_node() {
    ID=$1
    NODE="/dev/$ID"
    RECORD="$RUN/ntfs-rw.$ID.state"
}
# Ein Datensatz unter /var/run verbindet den tatsächlichen FUSE-Mount mit
# seinem Blockgerät. Niemals eine Datei sourcen oder einen fremden Pfad ausführen.
record_read() {
    local n bytes vu pu orig_label
    {
        IFS=' ' read -r OWNER_BE n bytes vu pu OWN_MP || return 1
        IFS= read -r orig_label || orig_label=
    } < "$RECORD"
    [[ $n == "$ID" && $bytes == "$SIZE" && ( $OWNER_BE == fuse-t || $OWNER_BE == macfuse ) ]] || return 1
    [[ $OWN_MP == "$VOLS/NTFS-$ID."* && ${OWN_MP##*.} =~ ^[[:alnum:]]{8}$ ]] || return 1
    [[ $OWN_MP == "$VOLS/NTFS-$ID.${OWN_MP##*.}" ]] || return 1
    if [[ $vu != - ]]; then
        valid_uuid "$vu" && [[ -z $UUID || $UUID == "$vu" ]] || return 1
        UUID=$vu
    fi
    [[ $pu == - || $PART == "$pu" ]] || return 1
    RECORD_UUID=$vu
    case "$FS" in ntfs|''|macfuse|macfuse_*|osxfuse|nfs) ;; *) return 1 ;; esac
    if [[ -n $orig_label && ( -z $LABEL || $FS != ntfs ) ]]; then LABEL=$orig_label; fi
    return 0
}

# Nur für die Kombination aus aktivem Lesemount und alter Sitzungsdatei.
# Der diskutil-Wert muss die gespeicherte UUID direkt bestätigen. Eine
# abweichende oder aus der Sitzung ergänzte UUID reicht dafür nicht.
old_stamp() {
    local stamp
    [[ $OWNER_BE == fuse-t && $INSIDE == false && $FS == ntfs &&
       -n $LIVE_UUID && $LIVE_UUID == "$RECORD_UUID" && -f $RECORD && ! -L $RECORD ]] || return 1
    stamp=$(stat -f '%u:%Lp:%l:%d:%i:%z:%m:%c' "$RECORD") || return 1
    [[ $stamp == 0:644:1:* || $stamp == 0:0644:1:* ]] || return 1
    printf '%s' "$stamp"
}

# Vergleich mit dem vollständigen Device- bzw. Mountpunktfeld. So wird z. B.
# disk4s10 nicht mit disk4s1 verwechselt. Kein grep auf das Volume-Label.
inspect() {
    local table line opts hit=0 devhits=0 ownhits=0 drow= orow= mode
    STATE=conflict; OWN_MP=; OWNER_BE=; AT=$POINT; RECORD_UUID=; SESSION_STAMP=
    if [[ -e $RECORD || -L $RECORD ]]; then
        [[ -f $RECORD && ! -L $RECORD ]] && record_read || return 0
    fi
    table=$(mount) || return 1
    [[ -n $table ]] || return 1
    while IFS= read -r line; do
        if [[ $line == "$NODE on "* || $line == "/dev/r$ID on "* ]]; then
            devhits=$((devhits+1)); drow=$line
        fi
        if [[ -n $OWN_MP && $line == *" on $OWN_MP ("* ]]; then
            ownhits=$((ownhits+1)); orow=$line
        elif [[ $line == *" on $VOLS/NTFS-$ID."* && $line == *' ('* ]]; then
            hit=1
        fi
    done <<< "$table"
    (( devhits <= 1 && ownhits <= 1 && ! hit )) || return 0
    if (( ownhits )); then
        [[ -z $POINT || $POINT == "$OWN_MP" ]] || return 0
        if [[ $OWNER_BE == fuse-t ]]; then
            [[ $orow == fuse-t:/*" on $OWN_MP (nfs"* && $devhits == 0 ]] || return 0
        else
            [[ $devhits == 1 && $drow == "$orow" && $orow == *" on $OWN_MP (macfuse"* ]] || return 0
        fi
        opts=${orow##* (}
        AT=$OWN_MP
        case "$opts" in *read-only*|*rdonly*) STATE=owned-ro ;; *) STATE=owned-rw ;; esac
    elif (( devhits )); then
        [[ $FS == ntfs && -n $POINT && $ATTACHED != false ]] || return 0
        [[ $drow == "$NODE on $POINT ("* ]] || return 0
        opts=${drow##* (}
        case "$opts" in *read-only*|*rdonly*) mode=ro ;; *) mode=rw ;; esac
        if [[ -n $OWN_MP ]]; then
            # Hier gibt es genau einen direkten Mount, keinen Mount am
            # alten FUSE-Pfad und keinen weiteren NTFS-RW-Pfad zum Gerät.
            [[ $mode == ro && $WRITABLE == false && $opts == ntfs,* &&
               $POINT == /Volumes/* && $POINT != "$OWN_MP" ]] || return 0
            SESSION_STAMP=$(old_stamp) || return 0
            STATE=native-stale
        elif [[ $mode == ro && $WRITABLE != true && $opts == ntfs[,\)]* ]]; then
            STATE=native-ro
        elif [[ $mode == rw ]]; then
            STATE=foreign-rw
        else
            STATE=foreign-ro
        fi
    else
        [[ -z $POINT && $ATTACHED != true ]] || return 0
        if [[ -n $OWN_MP ]]; then STATE=stale
        elif [[ $FS == ntfs ]]; then STATE=offline
        fi
    fi
    return 0
}

list_volumes() {
    local all count i key where rc found=0
    all=$(diskutil list -plist) || fail 4 'Geräteliste nicht lesbar.'
    count=$(prop "$all" AllDisks) || fail 4 'AllDisks fehlt.'
    [[ $count =~ ^[0-9]+$ ]] || fail 4 'Unerwartete Geräteliste.'
    if (( HEADER )); then
        printf 'GERÄT\tVOLUME-UUID\tLABEL\tSTATUS\tMOUNTPUNKT\tLAGE\n'
    fi
    for (( i=0; i<count; i++ )); do
        key=$(prop "$all" "AllDisks.$i") || continue
        valid_id "$key" || continue
        select_node "$key"
        read_info; rc=$?
        if (( rc )); then
            (( rc == 2 )) || log "$NODE nicht mehr verfügbar oder Metadaten unvollständig."
            continue
        fi
        inspect || fail 4 'Mount-Tabelle nicht lesbar.'
        case "$INSIDE" in true) where=intern ;; false) where=extern ;; *) where='?' ;; esac
        printf '%s\t%s\t%s\t%s\t%s\t%s' "$NODE" "${UUID:--}" \
            "$(printable "${LABEL:--}")" "$STATE" "$(printable "${AT:--}")" "$where"
        if (( GUI_LIST )); then
            printf '\t%s\t%s\t%s\t%s' "$SIZE" "${PART:--}" "${MEDIUM:-unknown}" "${OWNER_BE:--}"
        fi
        printf '\n'
        found=$((found+1))
    done
    if (( ! found && HEADER )); then log 'Kein eindeutig erkanntes NTFS-Volume.'; fi
    return 0
}
if [[ $ACTION == list ]]; then list_volumes; exit $?; fi
[[ $EUID != 0 || -n $GUI_UID ]] || fail 2 'Das Skript ohne sudo starten. Die Benutzer-ID steuert die Zugriffsrechte.'
select_node "$ID"
read_info || fail 4 "$NODE ist nicht verfügbar oder kein eindeutig erkanntes NTFS-Volume."
inspect || fail 4 'Mount-Tabelle nicht lesbar.'
[[ -z $EXPECT || $UUID == "$EXPECT" ]] || fail 4 'Volume-UUID weicht von der Auswahl ab. Erneut list ausführen.'
[[ $INSIDE == false || ( $INSIDE == true && $INTERNAL_OK == 1 ) ]] ||
    fail 4 'Interner oder unbekannter Datenträger. Nur für bestätigte interne NTFS-Volumes gibt es --allow-internal.'
[[ $ACTION != eject || $INSIDE == false ]] || fail 4 'Interne Datenträger werden nicht ausgeworfen.'
[[ $ACTION != probe || $INSIDE == false ]] || fail 4 'Geräteprüfung nur für externe Volumes.'
[[ $STATE != conflict ]] || fail 4 'Widersprüchliche Mount-Daten. Mit diskutil info und mount prüfen.'
if [[ -n $SNAPSHOT ]]; then
    [[ $SNAPSHOT == "$ID|${UUID:--}|${PART:--}|$SIZE|$STATE" ]] ||
        fail 4 'Auswahl hat sich geändert. Liste aktualisieren und erneut auswählen.'
fi
# Nach dem macOS-Dateidialog nur die zuvor angezeigte Sitzung zulassen.
# Das Argument wird ausschließlich verglichen, nie als Pfad geöffnet.
if [[ -n $EXPECTED_SESSION ]]; then
    [[ $OWN_MP == "$EXPECTED_SESSION" && ( $STATE == owned-* ||
         ( $STATE == stale && ( $ACTION == unmount || $ACTION == eject ) ) ) ]] ||
        fail 4 'Die Sitzung hat sich geändert. Ziellaufwerk erneut prüfen.'
fi
ORIG=$STATE
ORIG_POINT=$AT
OLD_MP=
OLD_STAMP=$SESSION_STAMP
if [[ $ORIG == native-stale ]]; then
    OLD_MP=$OWN_MP
    log 'macOS-Lesemount mit passender alter FUSE-T-Sitzung. Kein aktiver Mount am früheren Pfad.'
fi
BASE_UUID=$UUID
BASE_PART=$PART
BASE_LABEL=$(printable "$LABEL")
BASE_SIZE=$SIZE
BASE_SIZE_FIELD=$SIZE_FIELD
BASE_OFFSET=$OFFSET
BASE_BLOCK=$BLOCK
BASE_TOTAL=$TOTAL
BASE_PARENT=$PARENT
BASE_INSIDE=$INSIDE
BASE_TREE=$(field DeviceTreePath)
LOCK="$RUN/ntfs-rw.$PARENT.lock"
log "$NODE  $(printable "${LABEL:--}")  UUID ${UUID:--}  $STATE"
log "Größe · $SIZE_FIELD $SIZE Byte · TotalSize ${TOTAL:--} · Offset ${OFFSET:--} · Block ${BLOCK:--}"

# Nach Passwortdialog, Unmount und Probe erneut abgleichen. UUID und
# Partition-GUID sind verschiedene Kennungen. MBR hat oft keine DiskUUID.
# Erst nach einer vollständigen, passenden Abfrage weiterarbeiten. Nur
# fehlende Antworten und uneinheitliche Mount-Daten kurz erneut abfragen.
# Eine explizit andere Identität beendet die gesamte laufende Aktion.
REASON=
RETRY=0
CHANGED=0
pending() { REASON=$1; RETRY=1; return 1; }
changed() { REASON=$1; CHANGED=1; return 1; }
refresh() {
    local rc tree
    (( ! CHANGED )) || return 1
    RETRY=0; REASON=
    read_info; rc=$?
    if (( rc == 2 )); then
        [[ -z $FS ]] || { changed 'Dateisystem stimmt nicht mehr mit NTFS überein.'; return 1; }
        pending 'NTFS wird von diskutil nicht mehr bestätigt.'; return 1
    elif (( rc != 0 )); then
        pending 'Gerät fehlt oder diskutil liefert unvollständige Angaben.'; return 1
    fi
    [[ $PARENT == "$BASE_PARENT" ]] || { changed 'Übergeordnetes Laufwerk hat gewechselt.'; return 1; }
    [[ $SIZE_FIELD == "$BASE_SIZE_FIELD" ]] ||
        { pending "Größenangabe $BASE_SIZE_FIELD nicht konsistent verfügbar ($SIZE_FIELD)."; return 1; }
    [[ $SIZE == "$BASE_SIZE" ]] ||
        { changed "Größe hat sich geändert ($SIZE_FIELD von $BASE_SIZE auf $SIZE Byte)."; return 1; }
    if [[ -n $BASE_OFFSET ]]; then
        [[ -n $OFFSET ]] || { pending 'Partitionsoffset fehlt.'; return 1; }
        [[ $OFFSET == "$BASE_OFFSET" ]] ||
            { changed "Partitionsoffset hat sich geändert ($BASE_OFFSET auf $OFFSET Byte)."; return 1; }
    fi
    if [[ -n $BASE_BLOCK ]]; then
        [[ -n $BLOCK ]] || { pending 'Geräteblockgröße fehlt.'; return 1; }
        [[ $BLOCK == "$BASE_BLOCK" ]] || { changed 'Geräteblockgröße hat sich geändert.'; return 1; }
    fi
    [[ -n $INSIDE ]] || { pending 'Lage des Datenträgers fehlt.'; return 1; }
    [[ $INSIDE == "$BASE_INSIDE" ]] || { changed 'Lage des Datenträgers hat gewechselt.'; return 1; }
    if [[ -n $BASE_TREE ]]; then
        tree=$(field DeviceTreePath)
        [[ -n $tree ]] || { pending 'Gerätepfad im System fehlt.'; return 1; }
        [[ $tree == "$BASE_TREE" ]] || { changed 'Gerätepfad im System hat gewechselt.'; return 1; }
    fi
    if [[ -n $BASE_PART ]]; then
        [[ -n $PART ]] || { pending 'Partitionskennung fehlt.'; return 1; }
        [[ $PART == "$BASE_PART" ]] || { changed 'Partitionskennung hat gewechselt.'; return 1; }
    fi
    if [[ -n $BASE_UUID && -n $UUID && $UUID != "$BASE_UUID" ]]; then
        changed 'Volume-UUID hat gewechselt.'; return 1
    fi
    inspect || { pending 'Mount-Tabelle nicht lesbar.'; return 1; }
    if [[ -n $BASE_UUID && $BASE_UUID != "$UUID" ]]; then
        if [[ -n $UUID ]]; then changed 'Volume-UUID hat gewechselt.'; return 1; fi
        [[ -n $BASE_PART ]] || { pending 'Volume-UUID fehlt und keine Partitionskennung ist verfügbar.'; return 1; }
    fi
    [[ $STATE != conflict ]] || { pending 'diskutil, Mount-Tabelle oder Sitzung widersprechen sich.'; return 1; }
    return 0
}

# Die Wiederherstellung ist nur für die beim Start geprüfte Datei zulässig.
old_matches() {
    [[ -n $OLD_MP && $OWN_MP == "$OLD_MP" && -n $OLD_STAMP &&
       $LIVE_UUID == "$BASE_UUID" && $(old_stamp) == "$OLD_STAMP" ]]
}
clear_old_session() {
    local parentdev
    [[ $STATE == stale ]] && old_matches || return 1
    wait_free && refresh && [[ $STATE == stale ]] && old_matches || return 1
    if [[ -e $OLD_MP || -L $OLD_MP ]]; then
        parentdev=$(stat -f '%d' "$VOLS") || return 1
        [[ -d $OLD_MP && ! -L $OLD_MP && $(stat -f '%u:%d' "$OLD_MP") == "0:$parentdev" ]] || return 1
    fi
    # Letzte Kontrolle vor rmdir. Nie einen inzwischen aktiven Mount
    # trennen, nie einen fremden oder nicht leeren Ordner löschen.
    device_free && refresh && [[ $STATE == stale ]] && old_matches || return 1
    drop_session || return 1
    OLD_MP=
    log 'Alte FUSE-T-Sitzung auf dem Mac bereinigt.'
}

# Disk Arbitration und Mount-Tabelle können nach dem Unmount vorübergehend
# verschiedene Zustände anzeigen. Nie ein zweites Mal aushängen oder erzwingen.
wait_offline() {
    local i
    for ((i=1;i<=8;i++)); do
        if refresh; then
            case "$STATE" in
                offline)
                    [[ -z $OLD_MP ]] || { changed 'Sitzungsdatei während des Wartens verschwunden.'; return 1; }
                    if [[ $ACTION != mount || $MEDIUM == true ]]; then
                        if [[ -n $BASE_TOTAL && -n $TOTAL && $BASE_TOTAL != "$TOTAL" ]]; then
                            log "Größe · TotalSize $BASE_TOTAL → $TOTAL Byte · $SIZE_FIELD unverändert bei $SIZE Byte."
                        fi
                        if (( i > 1 )); then log "Aushängen nach $i Abfragen bestätigt."; fi
                        return 0
                    fi
                    if [[ $MEDIUM == false ]]; then REASON='Medium meldet Schreibschutz.'; return 1; fi
                    REASON='Schreibfähigkeit des Mediums fehlt.' ;;
                stale)
                    if [[ -z $OLD_MP ]]; then
                        REASON='Unerwartete Sitzung nach dem Aushängen.'; return 1
                    fi
                    clear_old_session || {
                        REASON='Alte Sitzung nicht sicher freigegeben. Status prüfen und Karte angeschlossen lassen.'; return 1
                    }
                    # Nach Entfernen des Eintrags die freie Partition
                    # nochmals vollständig ohne Sitzungsdaten prüfen.
                    i=0; continue ;;
                native-ro|native-stale) REASON='macOS zeigt weiterhin oder erneut einen NTFS-Lesemount.' ;;
                *) REASON="Unerwarteter Mount-Status $STATE. Keine weitere Trennung."; return 1 ;;
            esac
        elif (( ! RETRY )); then return 1
        fi
        if (( i == 1 )); then log "Warte auf stabile Geräteangaben. $REASON"; fi
        if (( i < 8 )); then sleep 0.35; fi
    done
    return 1
}
same_initial() {
    refresh && [[ $STATE == "$ORIG" && $AT == "$ORIG_POINT" ]] &&
        { [[ $ORIG != native-stale ]] || old_matches; }
}
# Bei FUSE-T ist das Gerät ggf. laut diskutil frei, obwohl ntfs-3g es
# noch geöffnet hält. Auch das rohe Gegenstück prüfen, aber nie darüber mounten.
device_free() {
    local pids rc
    pids=$(admin /usr/sbin/lsof -nP -t "$NODE" "/dev/r$ID" 2>&1); rc=$?
    [[ $rc == 1 && -z $pids ]]
}
wait_free() {
    local i
    for (( i=0; i<10; i++ )); do
        device_free && return 0
        sleep 0.3
    done
    log "Gerät nicht nachweislich frei. Prüfen mit sudo lsof -nP $NODE /dev/r$ID"
    return 1
}
# Keine Löschung von Verzeichnisinhalten. Ein vom System entfernter
# Mountpunkt ist ebenfalls in Ordnung. root hat das Verzeichnis angelegt.
drop_session() {
    if [[ -e $OWN_MP || -L $OWN_MP ]]; then
        [[ -d $OWN_MP && ! -L $OWN_MP ]] || return 1
        admin /bin/rmdir "$OWN_MP" || return 1
    fi
    admin /bin/rm -f "$RECORD" || return 1
    HAS_RECORD=0; CREATED=
}
end_owned() {
    local i saved=$OWN_MP
    if [[ $STATE == owned-* ]]; then
        log "Hänge $saved aus."
        admin /sbin/umount "$saved" >&2 || return 1
    fi
    for (( i=0; i<10; i++ )); do
        if refresh && [[ $STATE == stale && $OWN_MP == "$saved" ]]; then
            wait_free && refresh && [[ $STATE == stale && $OWN_MP == "$saved" ]] || return 1
            drop_session || return 1
            return 0
        fi
        sleep 0.3
    done
    return 1
}
# Rückkehr zum ursprünglichen Lesemount nur für dasselbe, nachweislich
# unbenutzte Gerät. Bei unklarer Zuordnung niemals einen zweiten Treiber starten.
cleanup() {
    local rc=$?
    trap - EXIT
    trap '' INT TERM HUP
    if (( rc != 0 )); then
        if (( HAS_RECORD )); then
            if refresh && [[ $OWN_MP == "$CREATED" && ( $STATE == owned-* || $STATE == stale ) ]]; then
                if end_owned; then
                    log 'FUSE-Volume sauber getrennt.'
                else
                    log 'FUSE konnte nicht sicher beendet werden. Nicht abziehen. list und unmount prüfen.'
                fi
            else
                log 'Status unklar. Keine automatische Trennung. Nicht abziehen. Mount-Tabelle prüfen.'
            fi
        elif [[ -n $CREATED ]]; then
            admin /bin/rmdir "$CREATED" 2>/dev/null || log "Leeren Ordner prüfen: $CREATED"
        fi
        if (( RESTORE )); then
            if refresh && [[ $STATE == offline ]] && device_free && refresh && [[ $STATE == offline ]]; then
                log 'Versuche, die ursprüngliche Partition wieder nur lesend einzuhängen.'
                if diskutil mount readOnly "$NODE" >&2 && refresh && [[ $STATE == native-ro ]]; then
                    log 'Lesemount wiederhergestellt.'
                else
                    log 'Lesemount nicht bestätigt. Bitte list prüfen.'
                fi
            else
                log 'Kein automatischer Lesemount bei belegtem, geändertem oder unklarem Gerät.'
            fi
        fi
    fi
    if (( LOCKED )); then
        admin /bin/rmdir "$LOCK" || log "Sperrverzeichnis prüfen: $LOCK"
    fi
    exit "$rc"
}
begin_change() {
    # Ein gemeinsames Schloss pro physischem Laufwerk schützt auch eject.
    if [[ -z $GUI_UID ]]; then sudo -v || fail 5 'Administratorfreigabe fehlgeschlagen.'; fi
    trap cleanup EXIT
    trap 'exit 130' INT
    trap 'exit 143' TERM HUP
    admin /bin/mkdir -m 700 "$LOCK" || fail 5 "Vorgang läuft oder alte Sperre vorhanden: $LOCK"
    LOCKED=1
    if [[ -n $GUI_UID ]]; then
        [[ $(stat -f '%u' /dev/console) == "$GUI_UID" ]] || fail 4 'Konsolenbenutzer gewechselt.'
    fi
    same_initial || fail 4 'Gerät oder Mount-Status hat sich geändert. Erneut auflisten.'
}
# Nur mit der effektiven ID des aufrufenden Kontos arbeiten. Der
# Mountpunkt unter /Volumes bleibt auf dem Mac im Besitz von root.
# Die auf dem Mount sichtbaren Rechte kommen vom Dateisystem.
write_bytes() (
    local path=$1 caller=$2 backend=$3 device parent rootmeta owner gid mode
    local i canread canwrite cansearch work file token payload
    local workmeta fdmeta pathmeta fdev fino fuid links size filetoken=
    local madefile=0 importing=0 source srcmeta source_fd n=0
    local purpose=Schreibtest folder=Testordner
    shift 3
    if (( $# )); then importing=1; purpose=Kopie; folder=Zielordner; fi
    [[ $EUID != 0 && $EUID == "$caller" ]] || {
        log 'Schreibtest abgebrochen. Falsches Benutzerkonto.'; exit 1
    }
    umask 077
    log "Rechte · Treiber $backend · Benutzer $EUID · Gruppe $(id -g)"
    parent=$(stat -f '%d' "${path%/*}") || { log 'Übergeordneter Ordner nicht prüfbar.'; exit 1; }
    cd -P "$path" || { log 'Volume lässt sich als Benutzer nicht betreten.'; exit 1; }
    device=$(stat -f '%d' .) || { log 'Dateisystem des Mountpunkts nicht prüfbar.'; exit 1; }
    [[ $device =~ ^-?[0-9]+$ && $parent =~ ^-?[0-9]+$ && $device != "$parent" ]] ||
        { log 'Kein eigenes Dateisystem am Mountpunkt. Kein Schreibversuch.'; exit 1; }

    # Der NFS-Client kann bei der ersten Abfrage noch uneinheitliche
    # Attribute sehen. Nur die Metadaten abfragen, nie mehrfach schreiben.
    for ((i=0;i<4;i++)); do
        rootmeta=$(stat -f '%u:%g:%Lp' .) || { log 'Rechte des Volumes fehlen.'; exit 1; }
        IFS=: read -r owner gid mode <<< "$rootmeta"
        canread=nein; canwrite=nein; cansearch=nein
        [[ ! -r . ]] || canread=ja
        [[ ! -w . ]] || canwrite=ja
        [[ ! -x . ]] || cansearch=ja
        if [[ $canwrite == ja && $cansearch == ja ]]; then break; fi
        if (( i < 3 )); then sleep 0.3; fi
    done
    log "Rechte · Volume UID $owner · GID $gid · Modus $mode · Lesen $canread · Schreiben $canwrite · Betreten $cansearch"
    if [[ -d .NTFS-3G && ! -L .NTFS-3G && -e .NTFS-3G/UserMapping ]]; then
        log 'Rechte · NTFS-Benutzerzuordnung vorhanden. Sie kann UID und Masken übersteuern.'
    fi
    if [[ $owner != "$EUID" ]]; then
        log 'Rechte · Eigentümer des Volumes und aufrufendes Konto weichen voneinander ab.'
    fi
    # Nur einen atomar neu angelegten Ordner benutzen. Kopien bleiben
    # dauerhaft in ihrem eigenen Verzeichnis, getrennt von den Tests.
    # mkdir ohne -p darf niemals einen bereits existierenden Ordner nutzen.
    if (( importing )); then
        work="./NTFS-Import-$(date '+%Y%m%d-%H%M%S')-$RANDOM-$RANDOM"
        file=
    else
        work="./NTFS-RW-Test-$$-$RANDOM-$RANDOM-$RANDOM"
        file="$work/Schreibprobe.txt"
    fi
    if ! mkdir "$work"; then
        log "$purpose · $folder konnte im Hauptverzeichnis nicht angelegt werden."
        if [[ $backend == fuse-t ]]; then
            log 'Zugriff auf die FUSE-T-Netzwerkansicht und die oben gemeldeten Rechte prüfen.'
        fi
        exit 1
    fi
    token=$(stat -f '%d:%i' "$work") || { log "$folder prüfen · $work"; exit 1; }
    same_work() {
        [[ $token == "$device:"* && -d $work && ! -L $work &&
           $(stat -f '%d:%i' "$work") == "$token" ]]
    }
    same_file() {
        same_work && [[ -n $filetoken && -f $file && ! -L $file &&
            $(stat -f '%d:%i:%u:%l' "$file") == "$filetoken" ]]
    }
    describe_file() {
        local info
        if [[ -L $file ]]; then
            log 'Schreibtest · Unerwarteter symbolischer Link. Keine weiteren Zugriffe.'
        elif [[ -f $file ]]; then
            info=$(stat -f '%u:%g:%Lp:%z' "$file" 2>/dev/null) || info=unbekannt
            log "Schreibtest · Datei sichtbar · UID:GID:Modus:Bytes $info"
        elif [[ -e $file ]]; then
            log 'Schreibtest · Unerwarteter Dateityp.'
        else
            log 'Schreibtest · Kein Dateieintrag sichtbar.'
        fi
    }
    clean_test() {
        # Keine fremden Dateien aufräumen. Bei einem Konflikt nur den
        # Pfad des eigenen Tests nennen und kein rekursives Löschen.
        same_work || { log "Testordner nicht mehr eindeutig · $work"; return 1; }
        if (( madefile )); then
            same_file && rm "$file" || {
                log "Testdatei bitte prüfen · $file"; return 1
            }
            madefile=0
        fi
        same_work && [[ ! -e $file && ! -L $file ]] && rmdir "$work" ||
            { log "Testordner bitte prüfen · $work"; return 1; }
    }
    if (( importing )); then
        # Auf einem Kopierpfad niemals die Aufräumroutine des Tests
        # ausführen. Ein Abbruch darf keine geprüfte Kopie entfernen.
        trap 'log "Kopie abgebrochen. Der Ordner kann unvollständige Dateien enthalten · $path/${work#./}"' EXIT
    else
        trap 'clean_test || :' EXIT
    fi
    trap 'exit 1' INT TERM HUP
    same_work || { log "$folder wurde verändert."; exit 1; }
    workmeta=$(stat -f '%u:%g:%Lp' "$work") || { log "$folder nicht prüfbar."; exit 1; }
    log "Rechte · $folder UID:GID:Modus $workmeta"
    IFS=: read -r owner gid mode <<< "$workmeta"
    [[ $owner == "$EUID" && ( $mode == 700 || $mode == 0700 ) ]] ||
        { log "$folder ist nicht privat oder gehört einem anderen Konto."; exit 1; }
    open_target() {
        filetoken=
        # Die atomare Reservierung erfolgt mit mkdir. Auf dem FUSE-T-Mount
        # kann die exklusive Dateierstellung (mkstemp, noclobber) scheitern.
        # <> öffnet zum Lesen und Schreiben, ohne einen Inhalt abzuschneiden.
        # Vor dem ersten Byte den offenen Deskriptor und das Ziel vergleichen.
        same_work || { log "$folder wurde verändert."; exit 1; }
        [[ ! -e $file && ! -L $file ]] || { log "Unerwartetes Ziel im $folder."; exit 1; }
        log "$purpose · Öffne die neue Datei zum Lesen und Schreiben."
        exec 3<>"$file" || {
            if (( importing )); then log 'Kopie · Zieldatei konnte nicht geöffnet werden.'
            else log 'Schreibtest · Testdatei konnte nicht geöffnet werden.'; fi
            same_work && describe_file
            exit 1
        }
        # macOS stat ohne Pfad verwendet fstat für die Standardeingabe.
        fdmeta=$(stat -f '%d:%i:%u:%l:%z' <&3) || { log 'Offene Datei nicht prüfbar.'; exit 1; }
        IFS=: read -r fdev fino fuid links size <<< "$fdmeta"
        pathmeta=$(stat -f '%d:%i:%u:%l:%z' "$file") || { log 'Dateipfad nicht prüfbar.'; exit 1; }
        if ! same_work || [[ ! -f $file || -L $file || $pathmeta != "$fdmeta" ||
            $fdev != "$device" || ! $fino =~ ^[0-9]+$ || $fuid != "$EUID" ||
            $links != 1 || $size != 0 ]]; then
            log "$purpose · Dateizuordnung, Eigentümer, Linkanzahl oder Größe unerwartet. Kein Schreibzugriff."
            same_work && describe_file
            exit 1
        fi
        filetoken="$fdev:$fino:$fuid:$links"
        same_file || { log 'Datei wurde verändert.'; exit 1; }
    }
    if (( importing )); then
        log "Kopiere nur die Dateiinhalte nach $path/${work#./}."
        for source in "$@"; do
            n=$((n+1))
            log "Kopie · Datei $n von $#"
            same_work || { log 'Zielordner hat sich geändert.'; exit 1; }
            [[ -f $source && ! -L $source && -r $source ]] ||
                { log 'Die Quelle ist nicht mehr lesbar.'; exit 1; }
            srcmeta=$(stat -f '%d:%i:%z:%m:%c' "$source") || exit 1
            exec 4<"$source" || { log 'Quelle konnte nicht geöffnet werden.'; exit 1; }
            source_fd=$(stat -f '%d:%i:%z:%m:%c' <&4) || exit 1
            [[ -n $srcmeta && $source_fd == "$srcmeta" && $source_fd != "$device:"* ]] ||
                { log 'Quelle geändert oder bereits auf dem Zielvolume.'; exit 1; }
            file="$work/${source##*/}"
            open_target
            # Reiner Datenstrom, ohne Finder-Metadaten oder chmod. Der
            # offene Ziel-Deskriptor gehört zur bereits geprüften Datei.
            cat <&4 >&3 || { log 'Kopie · Schreib- oder Lesefehler.'; exit 1; }
            exec 3>&- || { log 'Kopie · Schließen der Zieldatei fehlgeschlagen.'; exit 1; }
            [[ $(stat -f '%d:%i:%z:%m:%c' <&4) == "$srcmeta" ]] ||
                { log 'Quelle wurde während des Kopierens verändert.'; exit 1; }
            exec 4<&-
            log "Kopie · Prüfe Datei $n von $#"
            same_file && [[ -f $source && ! -L $source &&
                $(stat -f '%d:%i:%z:%m:%c' "$source") == "$srcmeta" ]] &&
                cmp -s "$source" "$file" && same_file &&
                [[ $(stat -f '%d:%i:%z:%m:%c' "$source") == "$srcmeta" ]] ||
                { log 'Kopie · Rücklesen, Dateizuordnung oder Datenvergleich fehlgeschlagen.'; exit 1; }
            log "Kopie · Datei $n stimmt bytegenau mit der Quelle überein."
        done
        trap - EXIT
        printf '%s\n' "$path/${work#./}"
        exit 0
    fi
    open_target
    madefile=1
    payload="NTFS-RW $$ $RANDOM $RANDOM"
    printf '%s\n' "$payload" >&3 || {
        log 'Schreibtest · Schreiben fehlgeschlagen.'
        same_file && describe_file
        exit 1
    }
    exec 3>&- || { log 'Schreibtest · Schließen der Testdatei fehlgeschlagen.'; exit 1; }
    same_file &&
        printf '%s\n' "$payload" | cmp -s - "$file" ||
        { log 'Schreibtest · Rücklesen oder Datenvergleich fehlgeschlagen.'; exit 1; }
    trap - EXIT
    clean_test || exit 1
    [[ ! -e $work && ! -L $work ]] || { log 'Testordner noch sichtbar.'; exit 1; }
)
write_check() (
    local path=$OWN_MP runner
    refresh && [[ $STATE == owned-rw && $OWN_MP == "$path" ]] || {
        log 'Mount vor dem Dateitest nicht mehr zugeordnet.'; exit 1
    }
    if [[ -n $GUI_UID ]]; then
        # Fest eingebettete Funktionen. Alle variablen Werte sind Argumente.
        runner=$(declare -f log write_bytes) || exit 1
        runner="$runner"$'\n''write_bytes "$1" "$2" "$3"'
        /usr/bin/sudo -n -H -u "#$GUI_UID" -- /bin/bash -p -c "$runner" ntfs-test "$path" "$CLIENT_UID" "$OWNER_BE" || exit 1
    else
        write_bytes "$path" "$CLIENT_UID" "$OWNER_BE" || exit 1
    fi
    refresh && [[ $STATE == owned-rw && $OWN_MP == "$path" ]] ||
        { log 'Mount nach dem Dateitest nicht mehr zugeordnet.'; exit 1; }
)
# Nur der normale Benutzer darf Dateien kopieren. Der Auswahldialog
# liefert einen Pfad als Daten. Das Schlusszeichen erhält Zeilenumbrüche
# am Ende des Pfads, damit die anschließende Validierung sie ablehnt.
do_copy() {
    local path=$OWN_MP src name selected destination i
    [[ $STATE == owned-rw && $INSIDE == false && $EUID != 0 && -n $path ]] ||
        fail 4 'Kopie nur auf einen verwalteten externen Schreibmount möglich.'
    if (( CHOOSE )); then
        selected=$(osascript -e 'return (POSIX path of (choose file with prompt "Datei für NTFS-Import auswählen. Nur Dateiinhalte werden kopiert.")) & "."') ||
            fail 2 'Dateiauswahl abgebrochen oder nicht verfügbar.'
        [[ $selected == /*. ]] || fail 2 'Unerwarteter Auswahldialog.'
        COPY_INPUTS[0]=${selected%.}; NFILES=1
    fi
    for ((i=0;i<NFILES;i++)); do
        src=${COPY_INPUTS[$i]}
        [[ $src == /* ]] || src="$PWD/$src"
        [[ -f $src && ! -L $src && -r $src ]] ||
            fail 4 "Quelle $((i+1)) ist keine lesbare reguläre Datei. Ordner und Links sind ausgeschlossen."
        name=${src##*/}
        case "$name" in
            ''|.|..|.DS_Store|._*|*[[:cntrl:]]*|*:*|*'\'*|*'?'*|*'*'*|*'<'*|*'>'*|*'|'*|*'"'*|*' '|*.)
                fail 4 "Name der Datei $((i+1)) ist für die Datenkopie ungeeignet." ;;
        esac
        [[ ! -s "$src/..namedfork/rsrc" ]] ||
            fail 4 'Die Datei enthält eine Ressourcenfork. Zur vollständigen Übertragung auf dem Mac vorher als ZIP verpacken.'
        COPY_INPUTS[$i]=$src
    done
    [[ ! -e $LOCK && ! -L $LOCK ]] || fail 5 'Die Laufwerksverwaltung ist noch beschäftigt.'
    refresh && [[ $STATE == owned-rw && $OWN_MP == "$path" ]] ||
        fail 4 'Mount vor dem Kopieren nicht mehr sicher zugeordnet.'
    if (( DRY )); then
        printf 'PLAN  %s Datei(en) nach %s/NTFS-Import-… kopieren und byteweise prüfen. Nur Dateidaten.\n' "$NFILES" "$path"
        return 0
    fi
    destination=$(write_bytes "$path" "$CLIENT_UID" "$OWNER_BE" "${COPY_INPUTS[@]}") ||
        fail 7 'Kopie nicht abgeschlossen. Originale behalten. Protokoll und Zielordner prüfen.'
    refresh && [[ $STATE == owned-rw && $OWN_MP == "$path" &&
        $destination == "$path/NTFS-Import-"* && -d $destination && ! -L $destination ]] ||
        fail 7 'Kopie nicht abschließend bestätigt. Originale behalten und Zuordnung prüfen.'
    printf 'Kopie geprüft · %s Datei(en)\nZielordner · %s\n' "$NFILES" "$destination"
}
# Beim Öffnen des Blockgeräts kann EPERM denselben Rückgabecode
# auslösen wie ein Ruhezustand. Die konkrete Systemmeldung hat Vorrang.
access_denied() {
    local caller=Terminal
    [[ -z $GUI_UID ]] || caller=NTFS-RW
    log "Zugriff auf $NODE verweigert. $1, Code $2. Kein Schreibmount."
    log "Systemeinstellungen → Datenschutz & Sicherheit → Dateien & Ordner → $caller. Zugriff auf Wechseldatenträger prüfen und die App neu starten."
    if [[ -n $GUI_UID && $ACTION == mount ]]; then
        log 'In NTFS-RW unter „Zugriff“ die Freigabe prüfen. Bei einem neuen Versuch den Vorgang selbst starten.'
    fi
    fail 8 'Gerätezugriff blockiert. Aus dieser Meldung folgt kein Windows-Ruhezustand.'
}
run_probe() {
    local mode=$1 output rc
    case "$mode" in --readonly|--readwrite) ;; *) fail 2 'Unbekannter Prüfmodus.' ;; esac
    log "Prüfe $NODE mit ntfs-3g.probe $mode."
    output=$(admin "$PROBE" "$mode" "$NODE" 2>&1); rc=$?
    if [[ -n $output ]]; then
        printf '%s\n' "$output" | tr '\000-\010\013-\037\177' '?' >&2
    fi
    (( rc != 0 )) || return 0
    case "$output" in
        *'Operation not permitted'*|*'Permission denied'*|*'Operation nicht erlaubt'*|*'Zugriff verweigert'*|*'nicht zulässig'*)
            access_denied ntfs-3g.probe "$rc" ;;
        *'Resource busy'*|*'Device busy'*) fail 5 'Gerät belegt. Dateien schließen und andere Mount-Tools beenden.' ;;
        *'Read-only file system'*) fail 6 'Das Gerät meldet Schreibschutz. Kartenadapter und Leser prüfen.' ;;
    esac
    case "$rc" in
        12) fail 6 'Kein gültiges NTFS. Verschlüsselung oder falsches Ziel prüfen.' ;;
        13) fail 6 'Inkonsistentes NTFS oder Hardwarefehler. Daten sichern und unter Windows prüfen.' ;;
        14)
            case "$output" in
                *'hibernated'*|*'hibernation'*)
                    fail 6 'NTFS-3G meldet Ruhezustand. Windows fortsetzen und vollständig herunterfahren.' ;;
                *) fail 6 'Prüfcode 14 ist hier uneindeutig. Gerätezugriff und Windows-Ruhezustand prüfen. Keine Reparatur erzwingen.' ;;
            esac ;;
        15) fail 6 'Volume unsauber getrennt. Unter Windows prüfen und sauber auswerfen.' ;;
        16) fail 5 'Gerät exklusiv belegt. Dateien schließen und andere Mount-Tools beenden.' ;;
        19) access_denied ntfs-3g.probe "$rc" ;;
        *) fail 6 "NTFS-Prüfung fehlgeschlagen (Code $rc). Kein Schreibmount." ;;
    esac
}
# Eigenständiger, rein lesender Zugriffstest. Er löst keinen Mount und
# erstellt keine Testdatei. Wie beim Mount wird nur die lokale Sperre gesetzt.
do_probe() {
    [[ $STATE == offline && $INSIDE == false ]] || fail 4 'Zugriffstest nur für ausgehängte externe NTFS-Volumes. Keine automatische Trennung.'
    [[ -n $BASE_PART || -n $BASE_UUID || -n $BASE_TREE ]] || fail 4 'Keine ausreichende Gerätekennung.'
    driver_check || fail 3 'Kein passender Treiber.'
    if (( DRY )); then
        echo "PLAN  sudo $PROBE --readonly $NODE"
        return 0
    fi
    begin_change
    wait_free || busy
    refresh && [[ $STATE == offline ]] || fail 4 "Gerät vor Leseprüfung verändert. $REASON"
    run_probe --readonly
    refresh && [[ $STATE == offline ]] || fail 4 "Gerät nach Leseprüfung verändert. $REASON"
    echo 'Leseprüfung erfolgreich. Das Volume bleibt ausgehängt. Schreibrechte wurden nicht getestet.'
}
busy() { fail 5 'Aushängen nicht bestätigt. Dateien, Finder-Fenster und Shells im Volume schließen. Nicht abziehen.'; }

do_mount() {
    local options i rc ready=1
    case "$STATE" in
        owned-rw) printf 'Bereits eingebunden unter %s. Für einen neuen Schreibtest den Befehl test verwenden.\n' "$AT"; return 0 ;;
        native-ro|native-stale|offline) ;;
        stale) fail 4 'Verwaiste Sitzung. Zuerst unmount für dieses Gerät aufrufen.' ;;
        *) fail 4 'Bereits anderweitig eingebunden. Der bestehende Mount bleibt unverändert.' ;;
    esac
    [[ $MEDIUM == true ]] || fail 4 'Medium schreibgeschützt oder Schreibfähigkeit unbekannt.'
    [[ -n $BASE_PART || -n $BASE_UUID || -n $BASE_TREE ]] || fail 4 'Keine ausreichende Gerätekennung.'
    driver_check || ready=0
    if (( ! ready && ! DRY )); then fail 3 'Kein passender Treiber. Bestehender Mount bleibt unverändert.'; fi
    # no_def_opts deaktiviert u. a. nonempty. Der Root-Daemon braucht
    # allow_other, damit der aufrufende Benutzer auf das Volume zugreifen kann.
    options="rw,norecover,windows_names,no_def_opts,allow_other,uid=$CLIENT_UID,gid=$CLIENT_GID"
    options="$options,fmask=0177,dmask=0077,nodev,nosuid,noexec,noatime"
    if [[ $BACKEND == macfuse ]]; then options="$options,local"; fi
    if (( FINDER_COMPAT )); then
        options="$options,nonamedattr"
        log 'Finder-Test · nonamedattr für diesen Mount. macOS kann Begleitdateien mit ._ anlegen.'
    fi
    if (( DRY )); then
        echo "PLAN  $NODE mit $BACKEND"
        [[ $STATE != native-ro && $STATE != native-stale ]] || echo "  diskutil unmount $NODE"
        [[ $STATE != native-stale ]] || echo "  Alte FUSE-T-Sitzung nach Identitäts- und Freigabeprüfung bereinigen"
        echo "  Identität prüfen, auf freie Partition warten"
        echo "  sudo $PROBE --readwrite $NODE"
        echo "  Neuen privaten Mountpunkt anlegen und Sitzung vermerken"
        echo "  sudo $DRIVER $NODE $VOLS/NTFS-$ID.<zufällig> -o $options,volname=NTFS-$ID.<zufällig>"
        echo "  Rechte prüfen, Testordner und Datei als Benutzer anlegen, vergleichen und löschen"
        (( ready )) || fail 3 'Nur Vorschau. Treiber vor dem echten Mount einrichten.'
        return 0
    fi
    begin_change
    [[ $MEDIUM == true ]] || fail 4 'Schreibschutz hat sich geändert.'
    if [[ $STATE == native-ro || $STATE == native-stale ]]; then
        log 'Hänge das schreibgeschützte NTFS-Volume aus.'
        diskutil unmount "$NODE" >&2 || busy
        RESTORE=1
        wait_offline || fail 4 "Aushängen nicht sicher bestätigt. $REASON"
    fi
    wait_free || busy
    refresh && [[ $STATE == offline && $MEDIUM == true ]] || fail 4 "Gerät vor Prüfung verändert. $REASON"
    run_probe --readwrite
    refresh && [[ $STATE == offline && $MEDIUM == true ]] || fail 4 "Gerät nach Prüfung verändert. $REASON"
    CREATED=$(admin /usr/bin/mktemp -d "$VOLS/NTFS-$ID.XXXXXXXX") || fail 5 'Mountpunkt konnte nicht erstellt werden.'
    [[ ! -e $RECORD && ! -L $RECORD ]] || fail 5 'Unerwartete Sitzung vorhanden.'
    printf '%s %s %s %s %s %s\n%s\n' "$BACKEND" "$ID" "$SIZE" "${BASE_UUID:--}" "${BASE_PART:--}" "$CREATED" "$BASE_LABEL" |
        admin /usr/bin/tee "$RECORD" >/dev/null || fail 5 'Sitzung konnte nicht angelegt werden.'
    HAS_RECORD=1
    admin /bin/chmod 644 "$RECORD" || fail 5 'Sitzung nicht lesbar.'
    device_free && refresh && [[ $STATE == stale && $OWN_MP == "$CREATED" && $MEDIUM == true ]] ||
        fail 4 'Gerät kurz vor Mount nicht mehr frei oder verändert.'
    log "Starte $BACKEND unter $CREATED."
    log "Mount · angeforderte UID $CLIENT_UID · GID $CLIENT_GID · fmask 0177 · dmask 0077"
    # Für die Dateinamen benötigt der Treiber eine UTF-8-Locale.
    LC_ALL=en_US.UTF-8 admin "$DRIVER" "$NODE" "$CREATED" -o "$options,volname=${CREATED##*/}" >&2
    rc=$?
    if (( rc == 19 )); then access_denied ntfs-3g "$rc"; fi
    if (( rc == 14 )); then fail 7 'NTFS-3G meldet Code 14. Bei „Operation not permitted“ den Gerätezugriff prüfen. Andernfalls die genaue Treibermeldung beachten.'; fi
    (( rc == 0 )) || fail 7 "NTFS-3G hat den Mount abgebrochen (Code $rc)."
    # FUSE-T kann erst nach Rückkehr des Treibers sichtbar werden.
    # Bei der GUI den letzten Status an die Benutzer-App übergeben, statt
    # eine verspätete Sitzung allein wegen Zeitablaufs auszuhängen.
    local limit=16 detail= valid=0
    if [[ -n $GUI_UID && $BACKEND == fuse-t ]]; then limit=32; fi
    for (( i=0; i<limit; i++ )); do
        valid=0
        if refresh; then
            valid=1
            detail="Status $STATE"
            if [[ $STATE == owned-rw && $OWN_MP == "$CREATED" && $OWNER_BE == "$BACKEND" ]]; then
                if [[ -n $GUI_UID ]]; then
                    RESTORE=0; HAS_RECORD=0; CREATED=
                    printf 'NTFS-RW-GUI-MOUNT %s\n' "$OWN_MP"
                    return 0
                fi
                write_check || fail 7 'Dateitest fehlgeschlagen. Der neue Mount wird zurückgenommen.'
                RESTORE=0; HAS_RECORD=0; CREATED=
                printf 'Schreibtest erfolgreich. Mountpunkt: %s\n' "$OWN_MP"
                return 0
            fi
            if [[ $STATE == owned-ro ]]; then detail='Treiber meldet nur Lesezugriff.'; break; fi
        else
            detail=$REASON
            (( ! CHANGED )) || break
        fi
        if (( i == 3 || i == 15 )); then log "Warte auf Mount-Bestätigung · $detail"; fi
        if (( i+1 < limit )); then sleep 0.25; fi
    done
    if [[ -n $GUI_UID && $BACKEND == fuse-t && $valid == 1 && $STATE == stale &&
          $OWN_MP == "$CREATED" && $OWNER_BE == "$BACKEND" ]]; then
        log 'Treiber gestartet. Mount noch nicht sichtbar. Die App prüft erneut. Nicht abziehen.'
        printf 'NTFS-RW-GUI-PENDING %s\n' "$CREATED"
        RESTORE=0; HAS_RECORD=0; CREATED=
        exit 9
    fi
    fail 7 "Schreibmount nicht bestätigt · $detail"
}
check_siblings() {
    local file
    for file in "$RUN/ntfs-rw.$BASE_PARENT"s*.state "$RUN/ntfs-rw.$BASE_PARENT.state"; do
        if [[ -e $file && $file != "$RECORD" ]]; then
            fail 5 'Weitere FUSE-Sitzung auf demselben Laufwerk. Zuerst mit unmount trennen.'
        fi
    done
}
do_unmount() {
    case "$STATE" in
        offline) if [[ $ACTION == unmount ]]; then echo 'Kein zugeordneter Mount.'; return 0; fi ;;
        native-ro|native-stale|owned-ro|owned-rw|stale) ;;
        *) fail 4 'Fremder oder nicht zugeordneter Mount. Mit dem zuständigen Treiber aushängen.' ;;
    esac
    if [[ $ACTION == eject ]]; then
        check_siblings
        log "Auswerfen betrifft ALLE Volumes von /dev/$BASE_PARENT."
    fi
    if (( DRY )); then
        case "$STATE" in
            native-ro) echo "PLAN  diskutil unmount $NODE" ;;
            native-stale) echo "PLAN  diskutil unmount $NODE und danach die alte FUSE-T-Sitzung prüfen und bereinigen" ;;
            owned-*) echo "PLAN  sudo /sbin/umount $OWN_MP und Freigabe prüfen" ;;
            stale) echo "PLAN  Freigabe prüfen und verwaiste Sitzung entfernen" ;;
        esac
        [[ $ACTION != eject ]] || echo "PLAN  diskutil eject /dev/$BASE_PARENT"
        return 0
    fi
    begin_change
    [[ $ACTION != eject ]] || check_siblings
    case "$STATE" in
        native-ro|native-stale) diskutil unmount "$NODE" >&2 || busy ;;
        owned-*|stale) end_owned || busy ;;
    esac
    wait_offline || fail 5 "Trennung nicht bestätigt. $REASON Nicht abziehen."
    wait_free || busy
    if [[ $ACTION == eject ]]; then
        check_siblings
        refresh && [[ $STATE == offline && $INSIDE == false ]] || busy
        diskutil eject "/dev/$BASE_PARENT" >&2 || fail 5 'Auswerfen fehlgeschlagen. Andere Volumes prüfen. Nicht abziehen.'
        echo "Laufwerk /dev/$BASE_PARENT ausgeworfen."
    else
        echo "$NODE ausgehängt. Zum Abziehen das ganze Laufwerk mit eject auswerfen."
    fi
}
case "$ACTION" in
    mount) do_mount ;;
    probe) do_probe ;;
    copy) do_copy ;;
    unmount|eject) do_unmount ;;
    test)
        [[ $STATE == owned-rw ]] || fail 4 'Test nur auf einem von diesem Tool verwalteten RW-Mount möglich.'
        if (( DRY )); then echo "PLAN  Temporären Ordner und Datei unter $OWN_MP anlegen, Inhalt vergleichen und beide entfernen."
        else
            write_check || fail 7 'Schreibtest fehlgeschlagen. Mount bleibt unverändert.'
            echo 'Schreibtest erfolgreich. Testdatei wieder entfernt.'
        fi ;;
esac
