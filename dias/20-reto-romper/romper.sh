#!/usr/bin/env bash
# Día 20: despliega la app del adviento en el namespace dia20... con algunas sorpresas.
# Los manifiestos van comprimidos a propósito: las fallas se encuentran mirando el cluster, no este archivo.
# Uso: ./romper.sh TU_USUARIO   (tu usuario de Docker Hub)
set -euo pipefail

usuario="${1:?Uso: ./romper.sh TU_USUARIO (tu usuario de Docker Hub)}"

kubectl create namespace dia20 --dry-run=client -o yaml | kubectl apply -f -

# Primero la quota, y se espera a que Kubernetes calcule su uso: sin eso, los Pods entran sin que la quota los cuente.
base64 -d <<'MANIFIESTOS' | gunzip | kubectl apply -f -
H4sIAAAAAAACAyWKuw2AMAwFe09hMQGfzltAQf8UWyJCJFEcmJ9fdbrTocTVqsechK+B9phUeDHP
Zw02n7mBDmtQNAgxJxwmHL7+mxeEJ2nE2JMXC++2oepL5pLVhbupoxtBB8wgagAAAA==
MANIFIESTOS
for _ in $(seq 1 30); do
  [ -n "$(kubectl -n dia20 get resourcequota cuota -o jsonpath='{.status.hard.pods}' 2>/dev/null)" ] && break
  sleep 1
done

base64 -d <<'MANIFIESTOS' | gunzip | sed "s#TU_USUARIO#${usuario}#g" | kubectl apply -f -
H4sIAAAAAAACA5VUwW7iMBC98xUjLr2sobSqhNJTpV1VSFWJCvSyWlVDMkusOrbXNrCs+vE7JiQE
0u6qPkTJeObNy5tno5XP5Lw0OoHNqPcqdZ5AavJeSQFzDJj0ADSWlECmJOlAh29vMeNgLvHqkkMK
l6R8TAZwRh2zvaUshgO5UmoM3OnecWlKTpp8RpnRuU9gxCn8GlBqphMLRKctgCxxxaHl2u+W5ncy
GlyP9/HMlCVG5t/7vuh/gb7I4nNbSEUQ3JpuITewXVEA8WsqQMzhCooQbDIcYr6JDcwQ3t6AssLA
hZcaHP/hmnzAi1vwisjCTQTR1P/RE0L0sCUcWuuHjXpfySqzKxnzHRHrbv9XkUFb6bWMjsFlhqzY
NX95UpQF46qKEkNWPLQgzkHiFEqrMNChoEUvLnVS263mhgcalejtccVVj4zrGozDyOaLl8Vscfc0
mTaCiwg/ahJJb46da6S7NH15/vY0m0wfmz2ADap1S7VqWeOCbyM0/FLeSWB8OT4mO8Kct7xPnVlS
0sKOrrin0A4xNoYigWFBqELx53SrC87BU3PfdBzTmGVGbiMz+qRT6jGczv9kXKIaQqOKaJjucwM6
Pg0tZc4Zagpb45jkavA69gNpjgZ/rLZSw07cvcPcG2XEP26Lmr2NEn3SwHbfdL6z5ONpn+gVH1TP
Z5KdVr1XP/vTmbLCEN0+H/Tq3F1ntmpJ+BfbYgKVNwUAAA==
MANIFIESTOS

echo
echo "Listo. La app quedó desplegada en el namespace dia20. ¿Funciona?"
echo "Prueba: kubectl -n dia20 logs cliente --tail=5"
