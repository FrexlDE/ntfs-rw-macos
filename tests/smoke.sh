#!/bin/bash
# Läuft als normaler Benutzer. Testkopie mit Ersatzfunktionen für macOS.
# Kein sudo, kein Zugriff auf Geräte, keine Installation.
set -eu
cd "$(dirname "$0")/.."
[[ $EUID -ne 0 ]] || { echo 'Tests ohne root starten.' >&2; exit 1; }
BOX=$(mktemp -d /tmp/ntfs-rw-check.XXXXXXXX)
export BOX
trap 'case "$BOX" in /tmp/ntfs-rw-check.????????) rm -rf "$BOX" ;; esac' EXIT
trap 'exit 130' INT TERM HUP
bash -n ntfs-rw.sh
bash -n build-driver.sh
cp tests/mock.bash "$BOX/"
awk '
  /exec 3<>"\$file" \|\| \{/ {
      print "    if [[ $SCENARIO == partial_open ]]; then partial_open \"$file\"; else exec 3<>\"$file\"; fi || {"
      next
  }
  {print}
  /^LIB=\/Library$/ {print "source \"$BOX/mock.bash\" || exit 99"}
' ntfs-rw.sh >"$BOX/tool"
grep -q 'source "$BOX/mock.bash"' "$BOX/tool"
grep -Fq 'then partial_open' "$BOX/tool"
for lib in fuse-t macfuse; do
    d="$BOX/Library/NTFS-RW-$lib"
    mkdir -p "$d"
    printf '#!/bin/bash\necho "ntfs-3g 2026.12.17 external FUSE 29"\n' >"$d/ntfs-3g"
    cp "$d/ntfs-3g" "$d/ntfs-3g.probe"
    chmod 755 "$d/"*
done
export SCENARIO=ok PROBE_CODE=0
n=0
reset_disk() {
    rm -rf "$BOX/Volumes" "$BOX/state" "$BOX/Medium"
    mkdir "$BOX/Volumes" "$BOX/state"
    rm -f "$BOX/lagtest" "$BOX/replaced"
    echo "${1:-ro}" >"$BOX/mode"
    SCENARIO=ok; PROBE_CODE=0
}
abort_test() {
    echo "Fehlgeschlagener Test $n: $*" >&2
    cat "$BOX/output" "$BOX/errors" "$BOX/calls" >&2
    exit 1
}
check() {
    local want=$1 got=0
    shift
    n=$((n+1))
    : >"$BOX/calls"
    /bin/bash "$BOX/tool" "$@" >"$BOX/output" 2>"$BOX/errors" || got=$?
    [[ $want == "$got" ]] || abort_test "$SCENARIO / $* / erwartet $want, erhalten $got"
    echo "OK $n  $SCENARIO  $*"
}
unchanged() { [[ ! -s $BOX/calls ]] || abort_test 'unerwartete Aktion'; }
expect_mode() { [[ $(cat "$BOX/mode") == "$1" ]] || abort_test "Zustand $1 fehlt"; }
clean() {
    [[ -z $(ls -A "$BOX/Volumes") && -z $(ls -A "$BOX/state") ]] || abort_test 'Sitzungsreste'
}
has() { grep -Fq -- "$1" "$BOX/${2:-output}" || abort_test "Text fehlt: $1"; }
lacks() { if grep -Fq -- "$1" "$BOX/${2:-output}"; then abort_test "Nicht erwartet: $1"; fi; }
# Der Wert TotalSize ändert sich um genau 4096 Byte. Nur die konstante
# Gerätegeometrie und die richtige Kennung dürfen den Test bestehen.
card_uuid=12345678-ABCD-EFAB-CDEF-1234567890AB
card_snapshot="disk4s1|$card_uuid|-|63847792640|native-ro"
# Der alte FUSE-T-Mount ist weg, macOS hat dieselbe NTFS-Karte wieder
# lesend eingebunden. Die echte Sitzungsdatei wird hier nie verwendet.
old="$BOX/Volumes/NTFS-disk4s1.A7bM6zQ2"
record="$BOX/state/ntfs-rw.disk4s1.state"
old_card() {
    reset_disk
    SCENARIO=${1:-geometry_card}
    printf '%s\n' "$old" >"$BOX/mp"
    printf 'fuse-t disk4s1 63847792640 %s - %s\n\n' "$card_uuid" "$old" >"$record"
}
old_card; check 0 list --gui-list; has native-stale; unchanged
check 0 mount disk4s1 --dry-run; has 'Alte FUSE-T-Sitzung'; unchanged
check 4 mount disk4s1 --snapshot "$card_snapshot"; unchanged
check 0 unmount disk4s1 --dry-run; has 'Sitzung'; unchanged
check 0 unmount disk4s1 --expect-uuid "$card_uuid"; expect_mode off; clean
has 'Alte FUSE-T-Sitzung auf dem Mac bereinigt' errors; lacks '/sbin/umount' calls
old_card; mkdir "$old"; check 0 mount disk4s1 --snapshot "${card_snapshot%|*}|native-stale"
has 'Schreibtest erfolgreich'; expect_mode fuse-t
[[ ! -e $old && $(grep -c '^unmount /dev/disk4s1$' "$BOX/calls") == 1 ]] || abort_test 'Alte Sitzung falsch getrennt'
check 0 unmount disk4s1; clean
old_card; check 0 eject disk4s1 --whole-disk; expect_mode gone; clean
old_card; PROBE_CODE=15; check 6 mount disk4s1; has 'Lesemount wiederhergestellt' errors; expect_mode ro; clean
for fault in badowner nouuid badvol both; do
    old_card geometry_$fault; check 4 mount disk4s1; unchanged
    [[ -f $record ]] || abort_test 'Sitzung unerwartet entfernt'
done
for fault in busy swapped returned uuid foreign; do
    old_card geometry_$fault; mkdir "$old"; check 4 mount disk4s1
    [[ -f $record && -d $old ]] || abort_test 'Unsichere Bereinigung'
    lacks 'ntfs-3g.probe' calls; lacks '/sbin/umount' calls; lacks ' -o rw' calls
done
old_card geometry_lostrecord; check 4 mount disk4s1; lacks 'ntfs-3g.probe' calls
old_card; mkdir "$old"; echo erhalten >"$old/Fremd.txt"; check 4 mount disk4s1
[[ $(cat "$old/Fremd.txt") == erhalten && -f $record ]] || abort_test 'Fremde Datei betroffen'
old_card; ln -s "$BOX" "$old"; check 4 mount disk4s1; [[ -L $old && -f $record ]] || abort_test 'Link betroffen'
old_card; sed 's/63847792640/63847788544/' "$record" > "$record.tmp"; mv "$record.tmp" "$record"
check 4 unmount disk4s1; unchanged
old_card; echo rw >"$BOX/mode"; check 4 mount disk4s1; unchanged
old_card; echo off >"$BOX/mode"
check 0 unmount disk4s1 --expect-uuid "$card_uuid" --snapshot "${card_snapshot%|*}|stale"; clean
pic="$BOX/Foto & Grüße.bin"
printf 'abc\000\001\377\nxyz' > "$pic"
printf 'Neue Datei\n' > "$BOX/Dokument.txt"
mkdir "$BOX/alternativ"
printf 'andere Daten' > "$BOX/alternativ/Foto & Grüße.bin"
ln -s "$pic" "$BOX/Link"
printf 'ungültig' > "$BOX/Teil:Stream"
reset_disk; check 4 copy disk4s1 --file "$pic"; unchanged
check 2 copy disk4s1; unchanged
check 2 copy disk4s1 --file "$pic" --choose; unchanged
check 2 mount disk4s1 --file "$pic"; unchanged
check 2 mount disk4s1 --finder-compat --backend macfuse; unchanged
check 0 mount disk4s1 --finder-compat --dry-run; has ',nonamedattr,'; unchanged
check 0 mount disk4s1 --dry-run; lacks 'nonamedattr'; unchanged
reset_disk off; SCENARIO=geometry_card; check 0 mount disk4s1
mp=$(cat "$BOX/mp")
check 0 copy disk4s1 --file "$pic" --dry-run; has 'PLAN'; unchanged
# Der GUI-Dialog darf keinen neu erzeugten Mount unter gleichem Gerätenamen treffen.
check 4 copy disk4s1 --file "$pic" --expect-session "$mp.ersetzt"; has 'Sitzung hat sich geändert' errors; unchanged
check 4 test disk4s1 --expect-session "$mp.ersetzt"; unchanged
check 4 eject disk4s1 --whole-disk --expect-session "$mp.ersetzt"; unchanged
check 2 mount disk4s1 --expect-session "$mp"; unchanged
check 0 copy disk4s1 --file "$pic" --expect-session "$mp" --dry-run --snapshot "${card_snapshot%|*}|owned-rw" --expect-uuid "$card_uuid"; unchanged
check 4 copy disk4s1 --file "$pic" --expect-uuid 11223344; unchanged
check 4 copy disk4s1 --file "$BOX/Teil:Stream"; unchanged
check 4 copy disk4s1 --file "$BOX/Link"; unchanged
check 4 copy disk4s1 --file "$BOX/alternativ"; unchanged
check 4 copy disk4s1 --file "$BOX/nicht-vorhanden"; unchanged
[[ -z $(ls -A "$mp") ]] || abort_test 'Kopie vor der Freigabe'
check 0 copy disk4s1 --expect-uuid "$card_uuid" --choose; unchanged
has 'Kopie geprüft · 1 Datei(en)'; has 'bytegenau' errors
first=$(sed -n 's/^Zielordner · //p' "$BOX/output")
[[ $first == "$mp"/NTFS-Import-* ]] || abort_test 'Abweichender Zielordner'
cmp "$pic" "$first/Foto & Grüße.bin"
check 0 copy disk4s1 --file "$pic" --file "$BOX/Dokument.txt" --expect-session "$mp" --snapshot "${card_snapshot%|*}|owned-rw" --expect-uuid "$card_uuid"; unchanged
has "Prüfe Datei 2 von 2" errors
has 'Kopie geprüft · 2 Datei(en)'
second=$(sed -n 's/^Zielordner · //p' "$BOX/output")
[[ $first != "$second" ]] || abort_test 'Zielordner wiederverwendet'
cmp "$pic" "$second/Foto & Grüße.bin"; cmp "$BOX/Dokument.txt" "$second/Dokument.txt"
check 7 copy disk4s1 --file "$pic" --file "$BOX/alternativ/Foto & Grüße.bin"; unchanged
has 'Unerwartetes Ziel' errors; lacks 'Kopie geprüft'
cmp "$pic" "$first/Foto & Grüße.bin"
check 0 unmount disk4s1; clean
reset_disk off; check 0 mount disk4s1 --finder-compat; has ',nonamedattr,' calls
SCENARIO=cancel_choose; check 2 copy disk4s1 --choose; unchanged
for fault in changed_source same_volume_source comparefail hardlink; do
    SCENARIO=$fault; check 7 copy disk4s1 --file "$pic"; lacks 'Kopie geprüft'
    has 'Originale behalten' errors; unchanged; expect_mode fuse-t
done
SCENARIO=ok; check 0 unmount disk4s1; clean
reset_disk; SCENARIO=geometry_card
check 0 list --gui-list; has $'\textern\t63847792640\t-\ttrue\t-'; unchanged
check 0 mount disk4s1 --dry-run --snapshot "$card_snapshot"; unchanged
check 4 mount disk4s1 --snapshot "${card_snapshot/63847792640/63847788544}"; unchanged
check 0 mount disk4s1 --snapshot "$card_snapshot" --expect-uuid "$card_uuid"
has 'TotalSize 63847788544 → 63847792640' errors; has 'IOKitSize unverändert' errors
has 'Schreibtest erfolgreich'; expect_mode fuse-t
[[ $(grep -c '^unmount /dev/disk4s1$' "$BOX/calls") == 1 ]] || abort_test 'Doppelter Unmount'
check 0 list --gui-list; has 'owned-rw'; unchanged
check 0 test disk4s1 --expect-uuid "$card_uuid"; has 'Schreibtest erfolgreich'
check 0 eject disk4s1 --whole-disk --expect-uuid "$card_uuid"; expect_mode gone; clean
reset_disk off; SCENARIO=geometry_card
check 0 mount disk4s1 --expect-uuid "$card_uuid"; lacks 'unmount ' calls
check 0 unmount disk4s1; expect_mode off; clean
reset_disk; SCENARIO=geometry_card; PROBE_CODE=15
check 6 mount disk4s1; has 'Lesemount wiederhergestellt' errors; expect_mode ro; clean
reset_disk; SCENARIO=geometry_secondary; check 0 mount disk4s1
has '· Size unverändert' errors; check 0 unmount disk4s1; clean
reset_disk; SCENARIO=geometry_unsettled; check 0 mount disk4s1
has 'nach 2 Abfragen bestätigt' errors; check 0 unmount disk4s1; clean
for fault in size block offset missing missingoffset uuid legacy; do
    reset_disk; SCENARIO=geometry_$fault; check 4 mount disk4s1 --expect-uuid "$card_uuid"
    lacks 'ntfs-3g.probe' calls; lacks ' -o rw' calls; lacks 'mount readOnly' calls
    expect_mode off; clean
    case "$fault" in
        size) has 'IOKitSize von 63847792640 auf 63847796736' errors ;;
        legacy) has 'TotalSize von 63847788544 auf 63847792640' errors ;;
        offset) has 'Partitionsoffset hat sich geändert' errors ;;
        uuid) has 'Volume-UUID hat gewechselt' errors ;;
    esac
done
reset_disk; SCENARIO=geometry_malformed; check 4 mount disk4s1; unchanged
reset_disk; SCENARIO=geometry_active; check 4 mount disk4s1; unchanged
reset_disk
check 0 doctor; unchanged
snapshot='disk4s1|12345678-ABCD-EFAB-CDEF-1234567890AB|AAAA0000-AAAA-0000-BBBB-111111111111|1024000|native-ro'
check 0 list --gui-list; has $'\textern\t1024000\tAAAA0000-AAAA-0000-BBBB-111111111111\ttrue\t-'; unchanged
check 0 mount disk4s1 --dry-run --snapshot "$snapshot"; unchanged
check 4 mount disk4s1 --snapshot "${snapshot%|*}|offline"; unchanged
check 4 mount disk4s1 --snapshot "${snapshot/native-ro/foreign-rw}"; unchanged
check 4 mount disk4s1 --gui-uid 501 --snapshot "$snapshot"; unchanged
check 2 mount disk4s1 --gui-uid 0; unchanged
check 4 mount disk4s1 --snapshot "${snapshot/1024000/1024001}"; unchanged

mv "$BOX/Library/NTFS-RW-fuse-t" "$BOX/missing"
check 3 doctor; has 'build-driver.sh' errors; unchanged
check 3 mount disk4s1 --dry-run; has 'PLAN'; unchanged
check 3 mount disk4s1; unchanged; expect_mode ro
mv "$BOX/missing" "$BOX/Library/NTFS-RW-fuse-t"
check 0 list; has 'Archiv & Fotos'; has native-ro; has /dev/disk5s1; lacks disk4s10; unchanged
SCENARIO=malicious; check 0 list --no-header; has 'Bilder?$()'; unchanged
SCENARIO=ok; check 0 --dry-run mount /dev/disk4s1; has norecover; has 'diskutil unmount'; unchanged; clean
check 0 unmount disk4s1 --dry-run; unchanged
check 0 eject disk4s1 --dry-run --whole-disk; has 'eject /dev/disk4'; unchanged
check 2 eject disk4s1; unchanged
check 2 mount /dev/rdisk4s1; unchanged
check 2 mount 'disk4s1; exit'; unchanged
check 2 mount disk4s1 --force; unchanged
check 2 mount; unchanged
check 4 mount disk4s1 --expect-uuid 12345678; unchanged
check 4 mount disk4s10; unchanged
check 4 mount disk4; unchanged
for SCENARIO in protected internal exfat conflict; do check 4 mount disk4s1; unchanged; done
SCENARIO=wronglib; check 3 mount disk4s1; unchanged
SCENARIO=internal; check 0 mount disk4s1 --allow-internal --dry-run; unchanged
check 4 eject disk4s1 --allow-internal --whole-disk; unchanged
reset_disk rw; check 4 mount disk4s1; unchanged
reset_disk; SCENARIO=busy; check 5 mount disk4s1; expect_mode ro; clean; lacks 'ntfs-3g.probe' calls
SCENARIO=denied; check 5 mount disk4s1; lacks 'unmount ' calls; clean
SCENARIO=afterpassword; check 4 mount disk4s1; lacks 'unmount ' calls; clean
for SCENARIO in change gone remount; do
    echo ro >"$BOX/mode"; check 4 mount disk4s1; lacks 'mount readOnly' calls; lacks 'ntfs-3g.probe' calls; clean
done
reset_disk; SCENARIO=holder; check 5 mount disk4s1; lacks 'mount readOnly' calls; clean
reset_disk
for PROBE_CODE in 12 13 14 15 16 19; do
    rc=6; [[ $PROBE_CODE != 16 ]] || rc=5; [[ $PROBE_CODE != 19 ]] || rc=8
    check "$rc" mount disk4s1; has 'mount readOnly' calls; lacks ' -o rw' calls; expect_mode ro; clean
done
PROBE_CODE=0
for SCENARIO in driverfail fallback nomount comparefail; do
    check 7 mount disk4s1; expect_mode ro; has 'mount readOnly' calls; clean
done
reset_disk off; SCENARIO=driverfail; check 7 mount disk4s1; expect_mode off; lacks 'mount readOnly' calls; clean
reset_disk; SCENARIO=wrong; check 7 mount disk4s1; lacks 'mount readOnly' calls; lacks '/sbin/umount' calls
reset_disk; mkdir "$BOX/state/ntfs-rw.disk4.lock"; check 5 mount disk4s1; expect_mode ro
reset_disk; check 0 mount disk4s1; expect_mode fuse-t; has 'Schreibtest erfolgreich'; has 'norecover' calls
lacks 'remove_hiberfile' calls; lacks 'force' calls; lacks 'Archiv & Fotos' calls
[[ -z $(ls -A "$(cat "$BOX/mp")") ]] || abort_test 'Testdatei nicht aufgeräumt'
check 0 list; has 'owned-rw'; unchanged
check 0 mount disk4s1; unchanged
check 0 test disk4s1 --dry-run; unchanged
check 0 test disk4s1; unchanged
SCENARIO=fusebusy; check 5 unmount disk4s1; expect_mode fuse-t
SCENARIO=ok; check 0 unmount disk4s1; expect_mode off; clean
check 0 unmount disk4s1; unchanged
check 0 mount disk4s1 --backend macfuse; expect_mode macfuse
check 0 eject disk4s1 --whole-disk; expect_mode gone; has 'eject /dev/disk4' calls; clean
reset_disk; SCENARIO=lostfs; check 0 mount disk4s1
check 0 list; has 'Archiv & Fotos'; has '12345678-ABCD-EFAB-CDEF-1234567890AB'; has 'owned-rw'
check 0 unmount disk4s1; clean
reset_disk; SCENARIO=nouuid; check 0 mount disk4s1
echo off >"$BOX/mode"; check 0 unmount disk4s1; clean
reset_disk; touch "$BOX/state/ntfs-rw.disk4s2.state"; check 5 eject disk4s1 --whole-disk; unchanged
reset_disk; SCENARIO=ejectfail; check 5 eject disk4s1 --whole-disk; expect_mode off; clean
reset_disk; check 0 unmount disk4s1; expect_mode off; clean
check 4 test disk4s1; unchanged
# Fehler nach dem erfolgreichen Unmount. Kein blindes zweites Aushängen.
for scenario in unsettled missing_first; do
    reset_disk; SCENARIO=$scenario; check 0 mount disk4s1
    has 'nach 2 Abfragen bestätigt' errors; expect_mode fuse-t
    [[ $(grep -c '^unmount /dev/disk4s1$' "$BOX/calls") == 1 ]] || abort_test 'Doppelter Unmount'
    check 0 unmount disk4s1; clean
done
reset_disk; SCENARIO=blanklabel; check 0 mount disk4s1; expect_mode fuse-t
check 0 unmount disk4s1; clean
reset_disk; SCENARIO=blankuuid; check 4 mount disk4s1; has 'Volume-UUID fehlt' errors; lacks 'ntfs-3g.probe' calls; clean
reset_disk; SCENARIO=switchfs; check 4 mount disk4s1; has 'Dateisystem stimmt' errors; lacks 'mount readOnly' calls; lacks 'ntfs-3g.probe' calls
reset_disk; SCENARIO=lockafter; check 4 mount disk4s1; has 'Medium meldet Schreibschutz' errors; lacks 'ntfs-3g.probe' calls
reset_disk; SCENARIO=remount; check 4 mount disk4s1; has 'erneut einen NTFS-Lesemount' errors; lacks 'ntfs-3g.probe' calls
reset_disk; SCENARIO=change; check 4 mount disk4s1; has 'Volume-UUID hat gewechselt' errors; lacks 'ntfs-3g.probe' calls
reset_disk; SCENARIO=switchafterprobe; check 4 mount disk4s1; lacks ' -o rw' calls; lacks 'mount readOnly' calls
# Die Meldung beim Öffnen hat Vorrang vor Fehlercode 14.
reset_disk; SCENARIO=eperm; check 8 mount disk4s1; has 'Operation not permitted' errors; has 'Wechseldatenträger' errors
lacks 'Ruhezustand erkannt' errors; lacks ' -o rw' calls; expect_mode ro; clean
reset_disk off; SCENARIO=eperm; check 8 mount disk4s1; has 'Code 14' errors; lacks 'mount readOnly' calls; expect_mode off; clean
SCENARIO=deniedopen; check 8 mount disk4s1; has 'Permission denied' errors; lacks ' -o rw' calls; clean
SCENARIO=busyopen; check 5 mount disk4s1; has 'Gerät belegt' errors; lacks ' -o rw' calls; clean
SCENARIO=hibernation; check 6 mount disk4s1; has 'Windows fortsetzen' errors; lacks ' -o rw' calls; clean
SCENARIO=ok; PROBE_CODE=14; check 6 mount disk4s1; has 'uneindeutig' errors; lacks ' -o rw' calls; clean
reset_disk; check 4 probe disk4s1; unchanged
reset_disk off; check 0 probe disk4s1 --dry-run; has '--readonly'; unchanged
check 0 probe disk4s1; has 'Leseprüfung erfolgreich'; has 'ntfs-3g.probe --readonly' calls; lacks '--readwrite' calls; lacks 'unmount ' calls; expect_mode off; clean
check 4 probe disk4s1 --expect-uuid 11112222; unchanged
SCENARIO=eperm; check 8 probe disk4s1; has 'Operation not permitted' errors; lacks ' -o rw' calls; expect_mode off; clean
SCENARIO=internal; check 4 probe disk4s1 --allow-internal; unchanged
SCENARIO=holder; check 5 probe disk4s1; lacks 'ntfs-3g.probe' calls; expect_mode off; clean
# Der Schreibtest prüft denselben Benutzer, ein eigenes Dateisystem und
# das tatsächliche Anlegen, Schreiben, Vergleichen und Aufräumen.
reset_disk off; SCENARIO=old_mkstemp_denied; check 0 mount disk4s1
has 'Rechte · Volume UID' errors; has 'Rechte · Testordner' errors
has 'fmask=0177,dmask=0077' calls; lacks 'chmod 777' calls; lacks ' -o force' calls
[[ -z $(ls -A "$(cat "$BOX/mp")") ]] || abort_test 'Testordner blieb liegen'
check 0 unmount disk4s1; clean
reset_disk off; SCENARIO=wrong_owner; check 7 mount disk4s1
has 'UID 0 · GID 0 · Modus 755' errors; has 'weichen voneinander ab' errors
has 'FUSE-Volume sauber getrennt' errors; lacks 'Schreibtest erfolgreich'; expect_mode off; clean
reset_disk; SCENARIO=folder_denied; check 7 mount disk4s1
has 'Testordner konnte' errors; has 'Permission denied' errors; expect_mode ro; clean
reset_disk; SCENARIO=file_denied; check 7 mount disk4s1
has 'Testdatei konnte' errors; has 'Kein Dateieintrag sichtbar' errors
lacks 'Schreibtest erfolgreich'; expect_mode ro; clean
reset_disk; SCENARIO=partial_open; check 7 mount disk4s1
has 'Datei sichtbar · UID:GID:Modus:Bytes' errors; has 'Permission denied' errors
has 'Testordner bitte prüfen' errors; has 'FUSE-Volume sauber getrennt' errors
lacks 'Schreibtest erfolgreich'; lacks 'Directory not empty' errors; expect_mode ro; clean
test -f "$BOX"/Medium/NTFS-RW-Test-*/Schreibprobe.txt || abort_test 'Datei nach Öffnungsfehler entfernt'
test ! -s "$BOX"/Medium/NTFS-RW-Test-*/Schreibprobe.txt || abort_test 'Datei nach Fehler beschrieben'
for scenario in public_work other_work; do
    reset_disk; SCENARIO=$scenario; check 7 mount disk4s1
    has 'Testordner ist nicht privat' errors; lacks 'Öffne die neue Datei' errors; clean
done
for scenario in wrong_handle hardlink other_file nonempty; do
    reset_disk; SCENARIO=$scenario; check 7 mount disk4s1
    has 'Dateizuordnung' errors; lacks 'Schreibtest erfolgreich'
    test -f "$BOX"/Medium/NTFS-RW-Test-*/Schreibprobe.txt || abort_test 'Unklares Ziel entfernt'
    test ! -s "$BOX"/Medium/NTFS-RW-Test-*/Schreibprobe.txt || abort_test 'Unklares Ziel beschrieben'
done
reset_disk; SCENARIO=foreign_empty; check 7 mount disk4s1
has 'Unerwartetes Ziel' errors
test -f "$BOX"/Medium/NTFS-RW-Test-*/Schreibprobe.txt || abort_test 'Fremde leere Datei entfernt'
reset_disk; SCENARIO=foreign_link; check 7 mount disk4s1
has 'Unerwartetes Ziel' errors
test -L "$BOX"/Medium/NTFS-RW-Test-*/Schreibprobe.txt || abort_test 'Fremden Link entfernt'
[[ ! -e $BOX/fehlt ]] || abort_test 'Link gefolgt'
reset_disk; SCENARIO=exchanged; check 7 mount disk4s1
has 'Testdatei bitte prüfen' errors; lacks 'Schreibtest erfolgreich'
[[ $(cat "$BOX"/Medium/NTFS-RW-Test-*/Schreibprobe.txt) == ausgetauscht ]] || abort_test 'Austausch übersehen'
reset_disk; SCENARIO=same_device; check 7 mount disk4s1
has 'Kein eigenes Dateisystem' errors; lacks 'Rechte · Testordner' errors; expect_mode ro; clean
reset_disk; SCENARIO=foreign_file; check 7 mount disk4s1
has 'Unerwartetes Ziel' errors
[[ $(cat "$BOX"/Medium/NTFS-RW-Test-*/Schreibprobe.txt) == erhalten ]] || abort_test 'Fremdes Ziel überschrieben'
reset_disk; SCENARIO=folder_extra; check 7 mount disk4s1
has 'Testordner bitte prüfen' errors
[[ $(cat "$BOX"/Medium/NTFS-RW-Test-*/Fremd.txt) == bleibt ]] || abort_test 'Fremde Datei gelöscht'
reset_disk off; check 0 mount disk4s1; SCENARIO=folder_denied; check 7 test disk4s1
has 'Mount bleibt unverändert' errors; expect_mode fuse-t; unchanged
SCENARIO=ok; check 0 unmount disk4s1; clean
echo "$n simulierte CLI-Tests bestanden."
