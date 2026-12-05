#!/bin/sh
# SimpleNvGpu — Copyright (c) 2026 ItzVyral. Licence non commerciale : voir LICENSE.md.
# SimpleNvGpu — rapport de diagnostic (à lancer sur le Hackintosh).
# Usage : sh tools/snvg-status.sh > rapport.txt

echo "=== Système ==="
sw_vers
uname -a
echo
echo "=== boot-args ==="
nvram boot-args 2>/dev/null || echo "(boot-args illisible)"
echo
echo "=== Kext chargé ? ==="
kmutil showloaded --list-only 2>/dev/null | grep -i simplenvgpu || echo "SimpleNvGpu NON chargé"
echo
echo "=== GPU NVIDIA dans l'IORegistry ==="
ioreg -l -w0 -r -c IOPCIDevice | grep -iE '"vendor-id" = <de100000>' -B2 -A25 | grep -E 'IOPCIDevice|device-id|class-code|IOName|pcidebug' || echo "aucun IOPCIDevice NVIDIA trouvé"
echo
echo "=== Instance SimpleNvGpu ==="
ioreg -l -w0 -r -c SimpleNvGpu | grep -E 'SimpleNv|SNG-' || echo "aucune instance"
echo
echo "=== Logs du boot courant ==="
log show --last boot --style compact --predicate 'eventMessage CONTAINS "SimpleNvGpu"' 2>/dev/null | tail -60
echo
echo "=== Panics récents ==="
ls -lt /Library/Logs/DiagnosticReports/ 2>/dev/null | grep -iE 'panic|kernel' | head -5 || echo "aucun"
echo
echo "=== snvgctl info ==="
SNVGCTL="$(dirname "$0")/snvgctl/snvgctl"
if [ -x "$SNVGCTL" ]; then sudo "$SNVGCTL" info; else echo "snvgctl non compilé (cd tools/snvgctl && make)"; fi
