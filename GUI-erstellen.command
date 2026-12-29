#!/bin/bash
# NTFS-RW 1.7.0 · Lokaler Bau. Führt weder die App noch die NTFS-CLI aus.
# Signaturprüfung und erster Start bleiben getrennt. Keine Änderungen an
# Gatekeeper, Quarantänemerkmalen, Dateifreigaben, Treibern oder Volumes.
set -euo pipefail
export PATH=/usr/bin:/bin:/usr/sbin:/sbin
unset CDPATH
umask 077
cd "$(dirname "$0")"
fail() { printf 'Fehler: %s\n' "$*" >&2; exit 1; }
[[ $(uname -s) == Darwin ]] || fail 'Zum Erstellen der App ist ein Mac erforderlich.'
[[ $EUID -ne 0 ]] || fail 'Bitte ohne sudo starten.'
case "$#" in
    0) : ;;
    1) [[ $1 == --no-open || $1 == --check-sources ]] || fail 'Unbekannte Option.' ;;
    *) fail 'Maximal eine Option möglich.' ;;
esac
[[ $(/usr/sbin/sysctl -in sysctl.proc_translated 2>/dev/null || true) != 1 ]] || fail 'Bitte den Skripteditor oder das Terminal nativ ohne Rosetta verwenden.'
case $(uname -m) in arm64|x86_64) arch=$(uname -m) ;; *) fail 'Unbekannte Architektur.' ;; esac
for file in main.swift ntfs-rw.sh NTFS-RW-Vorschau.html Info.plist NTFS-RW.icns; do
    [[ -f $file && -s $file && ! -L $file ]] || fail "Fehlende oder unerwartete Datei $file. Bitte das vollständige ZIP frisch entpacken."
done
# Die Prüfsummen gehören zur unveränderten Ausgabe 1.7.0. Die Prüfsumme
# dieses Bauhelfers kann mit dem Wert in README.md verglichen werden.
printf '1/3 · Prüfe die fünf Quelldateien für die App …\n'
if ! /usr/bin/shasum -a 256 -c - <<'NTFS_HASHES'
aa4ff0623a359d0beb3aa34fc30d108131d2945942b8a8d391b376a24183da35  main.swift
0998a63ce0f9fea6d8d10080e73e5845eb7aca204673b2d792bc7fcdbf98657b  ntfs-rw.sh
8e04c8342795dc34274ee48b3b991b00c549243ec1cce794433eef0757ce83f4  NTFS-RW-Vorschau.html
12ea39f4211af0b2d214eef4ced369ee1fa0456e9e0900d69b3639800741ea1b  Info.plist
c69c817c02b222a54fb9e68e83594d015b47174699642fbc9531e913e2ab22a2  NTFS-RW.icns
NTFS_HASHES
then
    fail 'Mindestens eine Quelldatei weicht von Ausgabe 1.7.0 ab. Keine App erstellt.'
fi
/bin/bash -n ntfs-rw.sh
/usr/bin/plutil -lint Info.plist
if [[ ${1:-} == --check-sources ]]; then
    printf 'Quellen geprüft. Keine App erstellt oder gestartet.\n'
    exit 0
fi
/usr/bin/xcode-select -p >/dev/null 2>&1 || fail 'Apples Command Line Tools mit Swift auf diesem Mac installieren und erneut starten.'
compiler=$(/usr/bin/xcrun --find swiftc) || fail 'Swift-Compiler fehlt. Die Apple Command Line Tools installieren.'
sdk=$(/usr/bin/xcrun --sdk macosx --show-sdk-path)
out="$PWD/NTFS-RW.app"
if [[ -e $out || -L $out ]]; then
    fail "NTFS-RW.app ist im Zielordner bereits vorhanden. Nichts überschrieben. Den Pfad im Finder prüfen · $out"
fi
tmp=$(/usr/bin/mktemp -d "$PWD/.ntfs-build.XXXXXXXX")
cleanup() {
    case "$tmp" in "$PWD"/.ntfs-build.????????) /bin/rm -rf -- "$tmp" ;; esac
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM HUP
bundle="$tmp/NTFS-RW.app"
mkdir -p "$bundle/Contents/MacOS" "$bundle/Contents/Resources"
cp Info.plist "$bundle/Contents/"
# Finder services and macOS permission prompts follow the system language.
resources="$bundle/Contents/Resources"
mkdir -p "$resources/en.lproj" "$resources/de.lproj"
cat > "$resources/en.lproj/ServicesMenu.strings" <<'EN_SERVICES'
"NTFS-RW – Zielordner merken" = "NTFS-RW – Remember Destination";
"NTFS-RW – Dateien kopieren" = "NTFS-RW – Copy Files";
EN_SERVICES
cat > "$resources/de.lproj/ServicesMenu.strings" <<'DE_SERVICES'
"NTFS-RW – Zielordner merken" = "NTFS-RW – Zielordner merken";
"NTFS-RW – Dateien kopieren" = "NTFS-RW – Dateien kopieren";
DE_SERVICES
cat > "$resources/en.lproj/InfoPlist.strings" <<'EN_INFO'
"NSRemovableVolumesUsageDescription" = "NTFS-RW opens your selected external NTFS drive to check access and copy the files you choose.";
"NSNetworkVolumesUsageDescription" = "FUSE-T presents the local NTFS drive as a network volume. NTFS-RW needs access to test writing and copy your files.";
"Dateien für den NTFS-Import" = "Files for NTFS transfer";
EN_INFO
cat > "$resources/de.lproj/InfoPlist.strings" <<'DE_INFO'
"NSRemovableVolumesUsageDescription" = "NTFS-RW öffnet das ausgewählte externe NTFS-Laufwerk, um den Zugriff zu prüfen und auf deinen Wunsch Dateien dorthin zu kopieren.";
"NSNetworkVolumesUsageDescription" = "FUSE-T zeigt das lokale NTFS-Volume als Netzwerkvolume an. NTFS-RW benötigt Zugriff für den Schreibtest und die Dateikopie.";
DE_INFO
for strings in "$resources"/*.lproj/*.strings; do /usr/bin/plutil -lint "$strings"; done

# Unveränderliche Quelltexte als rohe Swift-Zeichenketten kompilieren.
# Es werden zur Laufzeit keine Skripte aus dem Downloadordner geladen.
for src in ntfs-rw.sh NTFS-RW-Vorschau.html; do
    if grep -Fq '"""###' "$src" || grep -Fq '\###' "$src"; then fail 'Unzulässige Swift-Begrenzung in Quelldatei.'; fi
done
{
    printf '%s\n' 'enum Assets {' 'static let cli = ###"""'
    cat ntfs-rw.sh
    printf '\n%s\n%s\n' '"""###' 'static let ui = ###"""'
    cat NTFS-RW-Vorschau.html
    printf '\n%s\n%s\n' '"""###' '}'
} > "$tmp/Assets.swift"
printf '2/3 · Kompiliere NTFS-RW für %s …\n' "$arch"
"$compiler" -swift-version 5 -target "$arch-apple-macosx12.0" -sdk "$sdk" \
    -O -framework AppKit -framework WebKit main.swift "$tmp/Assets.swift" \
    -o "$bundle/Contents/MacOS/NTFS-RW"
# Lokale Ad-hoc-Signatur. Keine externe Zertifizierung, keine Übermittlung.
cp NTFS-RW.icns "$bundle/Contents/Resources/"
printf '3/3 · Signiere lokal und prüfe das App-Paket …\n'
[[ -x "$bundle/Contents/MacOS/NTFS-RW" ]] || fail 'App-Programm fehlt.'
/usr/bin/codesign --force --sign - --timestamp=none "$bundle"
/usr/bin/codesign --verify --strict --verbose=2 "$bundle"
# Ausschließlich statisch prüfen. Auch --no-open startet keinen Selbsttest.
# Das Paket vor jedem manuellen Start an seinem endgültigen Ort bereitstellen.
[[ ! -e $out && ! -L $out ]] || fail 'Ziel inzwischen belegt.'
/bin/mv -n "$bundle" "$out"
[[ ! -d $bundle ]] || fail 'Nichts überschrieben. Zielordner prüfen.'
printf 'Erstellt · %s\n' "$out"
printf 'Die App wurde nicht gestartet. Öffne sie bei Bedarf selbst im Finder.\n'
printf 'Die lokale Signatur ist keine Beglaubigung durch Apple. Hinweise stehen in README.md.\n'
