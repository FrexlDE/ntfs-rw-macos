#!/bin/bash
# Baut die beiden NTFS-Werkzeuge nativ für den aktuellen Mac. Kein sudo make.
# Aufruf: ./build-driver.sh [fuse-t|macfuse] oder ./build-driver.sh --build-only
set -euo pipefail
umask 077
export LC_ALL=C
die() { printf 'Fehler: %s\n' "$*" >&2; exit 1; }
backend=fuse-t
build_only=0
for arg in "$@"; do
    case "$arg" in
        fuse-t|macfuse) backend=$arg ;;
        --build-only) build_only=1 ;;
        -h|--help) echo "Aufruf: $0 [fuse-t|macfuse] [--build-only]"; exit 0 ;;
        *) die "Unbekanntes Argument $arg" ;;
    esac
done
[[ $(uname -s) == Darwin && $EUID -ne 0 ]] || die 'In einem normalen macOS-Terminal ohne sudo starten.'
case $(uname -m) in
    arm64)  brewroot=/opt/homebrew ;;
    x86_64) brewroot=/usr/local ;;
    *) die 'Apple Silicon oder Intel erforderlich.' ;;
esac
export PATH="$brewroot/bin:/usr/bin:/bin:/usr/sbin:/sbin"
[[ $(/usr/sbin/sysctl -in sysctl.proc_translated 2>/dev/null || true) != 1 ]] ||
    die 'Terminal ohne Rosetta öffnen, damit der Treiber nativ gebaut wird.'
xcode-select -p >/dev/null 2>&1 || die 'Zuerst xcode-select --install ausführen.'
command -v pkg-config >/dev/null || die 'pkg-config fehlt. Mit Homebrew installieren: brew install pkgconf'
case "$backend" in
    fuse-t) lib=fuse-t; hint='brew install --cask fuse-t' ;;
    macfuse) lib=fuse; hint='macFUSE von https://macfuse.io installieren' ;;
esac
inc=/usr/local/include/fuse
libdir=/usr/local/lib
[[ -r $inc/fuse.h && -r $libdir/lib$lib.dylib ]] || die "FUSE-2-Header oder Bibliothek fehlt. $hint"
prefix="/Library/NTFS-RW-$backend"
if (( ! build_only )) && [[ -e $prefix || -L $prefix ]]; then
    die "$prefix existiert bereits. Kein Überschreiben. Hinweise zum Update in README.md."
fi

# Quelle und SHA-256 aus https://github.com/tuxera/ntfs-3g/releases/tag/2026.12.17
version=2026.12.17
sha=dc40c20fbfc559629155980c58e71e3565a127775129715e765e6ec940f5b774
url="https://download.tuxera.com/opensource/ntfs-3g_ntfsprogs-$version.tgz"
tmp=$(/usr/bin/mktemp -d /private/tmp/ntfs-rw-build.XXXXXXXX) || exit 1
# Nur das eigene, zufällig erzeugte Bauverzeichnis. Niemals einen Mountpunkt löschen.
cleanup() {
    cd /
    case "$tmp" in /private/tmp/ntfs-rw-build.????????) /bin/rm -rf -- "$tmp" ;; esac
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM HUP
cd "$tmp"
printf 'Lade NTFS-3G %s für %s (%s).\n' "$version" "$backend" "$(uname -m)"
/usr/bin/curl --disable --proto '=https' --proto-redir '=https' --fail --location \
    --retry 2 --connect-timeout 20 --max-time 180 --output source.tgz "$url"
printf '%s  source.tgz\n' "$sha" | /usr/bin/shasum -a 256 -c - || die 'Prüfsumme falsch. Abbruch vor dem Entpacken.'
mkdir src pc
/usr/bin/tar -xzf source.tgz -C src --strip-components 1
[[ -x src/configure ]] || die 'Unerwartetes Quellarchiv.'

# configure sucht das Modul "fuse" mit der API-Version. Die Paketversion
# von FUSE-T ist eine andere Zahl. Nur für diesen Build die tatsächlichen
# Header-Makros auslesen und die passende Bibliothek mit einem Linktest prüfen.
cat > api.c <<'EOF_C'
#define FUSE_USE_VERSION 26
#include <fuse.h>
#include <stdio.h>
int main(void) {
    if (FUSE_MAJOR_VERSION != 2 || FUSE_MINOR_VERSION < 6 || fuse_version() < 26) return 1;
    printf("%d.%d.0\n", FUSE_MAJOR_VERSION, FUSE_MINOR_VERSION);
    return 0;
}
EOF_C
/usr/bin/clang -D_FILE_OFFSET_BITS=64 -I"$inc" api.c -L"$libdir" "-l$lib" \
    "-Wl,-rpath,$libdir" -o api
api=$(./api) || die 'FUSE-2-API ab Version 2.6 erforderlich.'
cat > pc/fuse.pc <<EOF_PC
Name: fuse
Description: $backend (local build)
Version: $api
Cflags: -I$inc -D_FILE_OFFSET_BITS=64
Libs: -L$libdir -l$lib -pthread
EOF_PC
export PKG_CONFIG_PATH="$tmp/pc"
unset FUSE_MODULE_CFLAGS FUSE_MODULE_LIBS
pkg-config --atleast-version=2.6.0 fuse || die 'FUSE-API nicht erkannt.'
cd src
# libntfs-3g in die Programme einbinden. Es werden weder Formatierungs-
# noch Reparaturprogramme oder systemweite Mount-Helper installiert.
CPPFLAGS="-I$inc -D_FILE_OFFSET_BITS=64" LDFLAGS="-L$libdir -Wl,-rpath,$libdir" \
    ./configure --prefix="$prefix" --exec-prefix="$prefix" --with-fuse=external \
    --disable-fuse3 --disable-library --disable-shared --enable-static \
    --disable-ntfsprogs --disable-plugins --disable-ldconfig --disable-mount-helper
/usr/bin/make -j 4 -C libntfs-3g
/usr/bin/make -j 4 -C src ntfs-3g ntfs-3g.probe
cd src
for bin in ntfs-3g ntfs-3g.probe; do
    deps=$(/usr/bin/otool -L "./$bin") || die "$bin ist keine ausführbare Mach-O-Datei."
    printf '%s\n' "$deps"
    [[ $deps != *libntfs-3g*.dylib* && $deps != *"$tmp/"* ]] || die "Temporäre Bibliotheksabhängigkeit bei $bin."
    if [[ $bin == ntfs-3g ]]; then
        [[ $deps == *"/lib$lib."* ]] || die "Falsche FUSE-Bibliothek für $backend."
    fi
done
info=$(./ntfs-3g --version 2>&1) || die 'Treiber kann nicht geladen werden.'
[[ $info == *"$version"* ]] || die 'Unerwartete Treiberversion.'
printf '%s\n' "$info"
if (( build_only )); then
    echo 'Bautest erfolgreich. Temporäre Dateien werden entfernt. Keine Installation.'
    exit 0
fi
printf 'Installiere zwei Programme nach %s. Bestehende Ordner bleiben unangetastet.\n' "$prefix"
# /Library ist das Standardverzeichnis für gemeinsam verwendete Komponenten.
# mkdir ohne -p scheitert auch bei einem gleichzeitig angelegten Symlink.
/usr/bin/sudo /bin/mkdir -m 755 "$prefix"
/usr/bin/sudo /usr/bin/install -o root -g wheel -m 755 ntfs-3g ntfs-3g.probe "$prefix/"
printf 'Fertig. Prüfung mit ./ntfs-rw.sh doctor --backend %s\n' "$backend"
