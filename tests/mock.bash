# Nur für die temporäre Kopie im Smoke-Test. Keine Aufrufe von echten
# Verwaltungsprogrammen oder echten Blockgeräten. Eingabedaten sind synthetisch.
RUN="$BOX/state"
LIB="$BOX/Library"
VOLS="$BOX/Volumes"
uname() { echo Darwin; }
sw_vers() { echo 26.1; }
lsof() { return 1; }
umount() { return 99; }
sleep() { :; }
osascript() {
    [[ $1 == -e && $2 == *'choose file'* ]] || return 1
    [[ $SCENARIO != cancel_choose ]] || return 1
    printf '%s.\n' "$BOX/Foto & Grüße.bin"
}
# Ersatz für die hier verwendeten Aufrufe von stat -f auf dem Mac.
stat() {
    case "$2" in
        '%u:%Lp:%l:%d:%i:%z:%m:%c')
            case "$SCENARIO" in
                geometry_badowner) echo 501:644:1:10:771:98:1:1 ;;
                geometry_swapped) if [[ $(cat "$BOX/mode") == ro ]]; then echo 0:644:1:10:771:98:1:1; else echo 0:644:1:10:772:98:1:1; fi ;;
                *) echo 0:644:1:10:771:98:1:1 ;;
            esac ;;
        '%u:%d') if [[ $SCENARIO == geometry_foreign ]]; then echo 0:20; else echo 0:10; fi ;;
        '%u:%Lp') echo 0:755 ;;
        '%d')
            if [[ $3 == "$VOLS" || $SCENARIO == same_device ]]; then echo 10
            else echo 20; fi ;;
        '%u:%g:%Lp')
            if [[ $SCENARIO == wrong_owner && $3 == . ]]; then echo 0:0:755
            elif [[ $SCENARIO == public_work && $3 != . ]]; then echo "$EUID:20:755"
            elif [[ $SCENARIO == other_work && $3 != . ]]; then echo "0:0:700"
            else echo "$EUID:20:700"; fi ;;
        '%d:%i') [[ -d $3 ]] && echo 20:4555 ;;
        '%d:%i:%u:%l:%z')
            case "$SCENARIO" in
                wrong_handle) if [[ $# == 2 ]]; then echo "20:4000:$EUID:1:0"
                              else echo "20:4777:$EUID:1:0"; fi ;;
                hardlink) echo "20:4777:$EUID:2:0" ;;
                other_file) echo '20:4777:0:1:0' ;;
                nonempty) echo "20:4777:$EUID:1:9" ;;
                *) echo "20:4777:$EUID:1:0" ;;
            esac ;;
        '%d:%i:%u:%l')
            if [[ $SCENARIO == exchanged && -e $BOX/replaced ]]; then echo "20:4999:$EUID:1"
            else echo "20:4777:$EUID:1"; fi ;;
        '%u:%g:%Lp:%z') echo "$EUID:20:600:0" ;;
        '%d:%i:%z:%m:%c')
            if [[ $SCENARIO == changed_source && $# == 2 ]]; then echo 10:1112:8:1:1
            elif [[ $SCENARIO == same_volume_source ]]; then echo 20:1111:8:1:1
            else echo 10:1111:8:1:1; fi ;;
        *) echo "Ungültiges stat-Argument" >&2; return 1 ;;
    esac
}
mkdir() {
    if [[ $1 == ./NTFS-RW-Test-* ]]; then
        case "$SCENARIO" in
            wrong_owner|folder_denied) echo 'mkdir: Permission denied' >&2; return 1 ;;
            foreign_file) command mkdir "$1" && printf 'erhalten' > "$1/Schreibprobe.txt"; return ;;
            foreign_empty) command mkdir "$1" && : > "$1/Schreibprobe.txt"; return ;;
            foreign_link) command mkdir "$1" && ln -s "$BOX/fehlt" "$1/Schreibprobe.txt"; return ;;
            file_denied) command mkdir "$1" && command chmod 500 "$1"; return ;;
            folder_extra) command mkdir "$1" && printf 'bleibt' > "$1/Fremd.txt"; return ;;
        esac
    fi
    command mkdir "$@"
}
partial_open() {
    : > "$1" || return 1
    echo 'Permission denied' >&2
    return 1
}
mktemp() {
    if [[ $SCENARIO == old_mkstemp_denied && $1 != -d ]]; then
        echo 'mkstemp failed: Permission denied' >&2; return 1
    fi
    command mktemp "$@"
}
otool() {
    if [[ $SCENARIO == wronglib || $2 == *-macfuse/* ]]; then
        echo '/usr/local/lib/libfuse.2.dylib'
    else
        echo '@rpath/libfuse-t.dylib'
    fi
}
# Abbildung des verwendeten Teils von plutil -extract KEY raw -
plutil() {
    local row hit=1
    [[ $1 == -extract && $3 == raw && $4 == - ]] || return 9
    while IFS= read -r row; do
        if [[ $row == "$2="* ]]; then printf '%s\n' "${row#*=}"; hit=0; fi
    done
    return "$hit"
}
diskutil() {
    local media=true mounted=false mp= volrw=false internal=false kind=ntfs
    local mode parent=disk4 label='Archiv & Fotos' guid='12345678-ABCD-EFAB-CDEF-1234567890AB'
    local total=1024000 size=1024000 iosize=1024000 block=512 offset=1048576
    local part=AAAA0000-AAAA-0000-BBBB-111111111111
    mode=$(cat "$BOX/mode")
    case "$1" in
        list) printf 'AllDisks=4\nAllDisks.0=disk4\nAllDisks.1=disk4s1\nAllDisks.2=disk4s10\nAllDisks.3=disk5s1\n' ;;
        info)
            [[ $2 == -plist ]] || return 1
            case "$3" in
                /dev/disk4s1)
                    case "$mode" in
                        ro) mounted=true; mp='/Volumes/Archiv & Fotos' ;;
                        rw) mounted=true; mp='/Volumes/Archiv & Fotos'; volrw=true ;;
                        macfuse) kind=macfuse; mp=$(cat "$BOX/mp"); mounted=true; volrw=true ;;
                        changed) guid='12345678-ABCD-EFAB-CDEF-1234567890FF' ;;
                        gone) return 1 ;;
                    esac
                    case "$SCENARIO" in
                        geometry_*)
                            # Dieselbe MBR-Partition vor und nach einem
                            # nativen Lesemount, ohne das Feld Mounted.
                            part=; label=; offset=16777216; iosize=63847792640
                            size=$iosize; total=$iosize
                            if [[ $mode == ro ]]; then total=63847788544; fi
                            case "$SCENARIO" in
                                geometry_secondary) iosize= ;;
                                geometry_legacy) iosize=; size= ;;
                                geometry_malformed) iosize='broken' ;;
                                geometry_active) if [[ $mode == ro ]]; then mp=; fi ;;
                                geometry_nouuid) guid= ;;
                                geometry_badvol) volrw=true ;;
                            esac
                            if [[ $mode == off ]]; then
                                case "$SCENARIO" in
                                    geometry_size) iosize=63847796736 ;;
                                    geometry_offset) offset=16781312 ;;
                                    geometry_block) block=4096 ;;
                                    geometry_missing) iosize= ;;
                                    geometry_unsettled)
                                        if [[ ! -e $BOX/lagtest ]]; then touch "$BOX/lagtest"; iosize=; fi ;;
                                    geometry_missingoffset) offset= ;;
                                    geometry_uuid) guid='12345678-ABCD-EFAB-CDEF-1234567890EF' ;;
                                esac
                            fi ;;
                        protected) media=false ;;
                        unsettled)
                            if [[ $mode == off && ! -e $BOX/lagtest ]]; then
                                touch "$BOX/lagtest"; mp='/Volumes/Archiv & Fotos'; mounted=true
                            fi ;;
                        missing_first)
                            if [[ $mode == off && ! -e $BOX/lagtest ]]; then
                                touch "$BOX/lagtest"; kind=; guid=
                            fi ;;
                        blankuuid)
                            part=
                            if [[ $mode == off ]]; then guid=; fi ;;
                        switchfs)
                            if [[ $mode == off ]]; then kind=exfat; fi ;;
                        lockafter)
                            if [[ $mode == off ]]; then media=false; fi ;;
                        blanklabel) label= ;;
                        internal) internal=true ;;
                        exfat) kind=exfat ;;
                        nouuid) guid= ;;
                        malicious) label=$'Bilder\t$() ; >x ,allow_other' ;;
                        lostfs) if [[ $mode == fuse-t ]]; then kind=; label=; guid=; fi ;;
                        conflict) mounted=false; mp= ;;
                    esac ;;
                /dev/disk4s10) kind=exfat ;;
                /dev/disk5s1) parent=disk5; label='Zweite Platte'; guid= ;;
                *) kind=apfs ;;
            esac
            cat <<EOF
DeviceIdentifier=${3#/dev/}
DeviceNode=$3
ParentWholeDisk=$parent
FilesystemType=$kind
Content=Microsoft Basic Data
VolumeName=$label
DiskUUID=$part
VolumeUUID=$guid
WritableMedia=$media
WritableVolume=$volrw
$(if [[ $SCENARIO != geometry_* ]]; then echo "Mounted=$mounted"; fi)
MountPoint=$mp
Internal=$internal
TotalSize=$total
Size=$size
IOKitSize=$iosize
DeviceBlockSize=$block
PartitionMapPartitionOffset=$offset
DeviceTreePath=/test/path
EOF
            ;;
        unmount)
            echo "$*" >>"$BOX/calls"
            [[ $SCENARIO != busy ]] || return 1
            case "$SCENARIO" in
                change) echo changed >"$BOX/mode" ;;
                geometry_lostrecord) command rm "$BOX/state/ntfs-rw.disk4s1.state"; echo off >"$BOX/mode" ;;
                geometry_returned) echo fuse-t >"$BOX/mode" ;;
                gone) echo gone >"$BOX/mode" ;;
                remount) echo ro >"$BOX/mode" ;;
                *) echo off >"$BOX/mode" ;;
            esac ;;
        mount)
            echo "$*" >>"$BOX/calls"
            [[ $2 == readOnly && $3 == /dev/disk4s1 ]] || return 1
            echo ro >"$BOX/mode" ;;
        eject)
            echo "$*" >>"$BOX/calls"
            [[ $2 == /dev/disk4 && $SCENARIO != ejectfail ]] || return 1
            echo gone >"$BOX/mode" ;;
        *) echo "Unerwartet: $*" >&2; return 90 ;;
    esac
}
mount() {
    echo '/dev/disk0s1s1 on / (apfs, local, read-only)'
    echo '/dev/disk4s10 on /Volumes/Nachbar (exfat, local)'
    case "$(cat "$BOX/mode")" in
        ro) echo '/dev/disk4s1 on /Volumes/Archiv & Fotos (ntfs, local, read-only, noowners, fskit)'
            if [[ $SCENARIO == geometry_both ]]; then echo "fuse-t:/test on $(cat "$BOX/mp") (nfs, nosuid)"; fi ;;
        rw) echo '/dev/disk4s1 on /Volumes/Archiv & Fotos (ntfs, local, noowners)' ;;
        macfuse) echo "/dev/disk4s1 on $(cat "$BOX/mp") (macfuse, local, synchronous)" ;;
        fuse-t) echo "fuse-t:/test on $(cat "$BOX/mp") (nfs, nosuid)" ;;
        fallback) echo "fuse-t:/test on $(cat "$BOX/mp") (nfs, read-only)" ;;
        wrong) echo "fake:/test on $(cat "$BOX/mp") (nfs)" ;;
    esac
}
cmp() {
    [[ $SCENARIO != comparefail ]] && command cmp "$@" || return 1
    if [[ $SCENARIO == exchanged && $3 == */Schreibprobe.txt ]]; then
        command mv "$3" "$3.alt" && printf 'ausgetauscht' > "$3" && : > "$BOX/replaced"
    fi
}
sudo() {
    printf 'sudo %s\n' "$*" >>"$BOX/calls"
    if [[ $1 == -v ]]; then
        if [[ $SCENARIO == afterpassword ]]; then echo changed >"$BOX/mode"; fi
        [[ $SCENARIO != denied ]]
        return
    fi
    [[ $1 == -n ]] || return 91
    shift
    case "$1" in
        /usr/sbin/lsof)
            if [[ $SCENARIO == holder || $SCENARIO == geometry_busy ]]; then echo 8877; return 0; fi
            return 1 ;;
        /sbin/umount)
            [[ $2 == "$(cat "$BOX/mp")" && $SCENARIO != fusebusy ]] || return 1
            # Nach der Trennung bleiben Dateien auf dem simulierten
            # Datenträger. Der lokale Mountpunkt ist anschließend leer.
            if [[ -d $2 && -n $(ls -A "$2") ]]; then
                [[ $2 == "$VOLS/NTFS-disk4s1."* && ! -e $BOX/Medium ]] || return 1
                command mv "$2" "$BOX/Medium" && command mkdir "$2" || return 1
            fi
            echo off >"$BOX/mode" ;;
        "$PROBE")
            [[ $2 == --readwrite || $2 == --readonly ]] || return 92
            [[ $3 == /dev/disk4s1 ]] || return 93
            case "$SCENARIO" in
                eperm) echo "Error opening '/dev/disk4s1': Operation not permitted" >&2; return 14 ;;
                deniedopen) echo "Error opening '/dev/disk4s1': Permission denied" >&2; return 13 ;;
                busyopen) echo "Error opening '/dev/disk4s1': Resource busy" >&2; return 14 ;;
                hibernation) echo 'Windows is hibernated, refused to mount.' >&2; return 14 ;;
                switchafterprobe) echo changed > "$BOX/mode" ;;
            esac
            return "${PROBE_CODE:-0}" ;;
        "$DRIVER")
            echo "$3" >"$BOX/mp"
            [[ $2 == /dev/disk4s1 && $3 == "$VOLS/NTFS-disk4s1."* && $4 == -o && $5 == *norecover* ]] || return 93
            case "$SCENARIO" in
                driverfail) return 9 ;;
                fallback|wrong) echo "$SCENARIO" >"$BOX/mode" ;;
                nomount) : ;;
                *) echo "$BACKEND" >"$BOX/mode" ;;
            esac ;;
        /usr/bin/tee|/bin/mkdir|/bin/chmod|/bin/rm|/bin/rmdir|/usr/bin/mktemp)
            [[ ${!#} == "$BOX/"* ]] || return 94
            local tool=${1##*/}
            shift
            command "$tool" "$@" ;;
        *) echo "Nicht simuliert: $*" >&2; return 95 ;;
    esac
}
