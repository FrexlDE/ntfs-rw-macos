#!/bin/bash
# Nur lokale Konsistenzprüfung. Kein Gerät, Netzwerk oder Administratorzugriff.
set -euo pipefail
cd "$(dirname "$0")/.."
for src in *.command *.sh scripts/*.sh tests/*.sh tests/*.bash; do
    /bin/bash -n "$src"
done
for src in main.swift ntfs-rw.sh NTFS-RW-Vorschau.html Info.plist NTFS-RW.icns; do
    [[ -s "$src" && ! -L "$src" ]]
    digest=$(shasum -a 256 "$src")
    grep -Fxq "$digest" GUI-erstellen.command || { echo "Prüfsumme prüfen · $src" >&2; exit 1; }
done
h=$(shasum -a 256 GUI-erstellen.command)
grep -Fq "set expectedHash to \"${h%% *}\"" App-erstellen.applescript
grep -Fq "${h%% *}" README.md
grep -Fq "${h%% *}" README.de.md
echo 'Shell-Syntax und Prüfsummen stimmen.'
