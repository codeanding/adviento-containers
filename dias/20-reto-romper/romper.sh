#!/usr/bin/env bash
# Día 20: despliega la app del adviento en el namespace dia20... con algunas sorpresas.
# Los manifiestos van comprimidos a propósito: las fallas se encuentran mirando el cluster, no este archivo.
# Uso: ./romper.sh TU_USUARIO   (tu usuario de Docker Hub)
set -euo pipefail

usuario="${1:?Uso: ./romper.sh TU_USUARIO (tu usuario de Docker Hub)}"

kubectl create namespace dia20 --dry-run=client -o yaml | kubectl apply -f -
base64 -d <<'MANIFIESTOS' | gunzip | sed "s#TU_USUARIO#${usuario}#g" | kubectl apply -f -
H4sIAAAAAAACA5VUTW/aQBC98ytGXHLpQgiKipxTpFYRUhVcPnKJqmiwp3iVtXe7u0Cp8uM7i7Ex
mLTKHvwxO/Pe85tZo5FPZJ3URQSbQedVFmkEU3J6bRP6vtYeOzl5TNFj1AEoMKcIkn28fHMGEw6l
Em+uO85QEtIytGm4Axidugi6w25HCNHBS2yxTi9xKEmFp0ssAAqXpFzJYLU6ZlcCPNlcFuiZ6cFy
aUxW6nRGiS6CngGn8KNHWbCcUCBatAAyxxWHlmu3W+rf0aA3/LyPJzrPMSh/7rqs+wm6IgnXbSYV
gbdruoNUw3ZFHsSviQAxhxvIvDdRv4/pJhDoPry9ASWZhisnC7D8hWtyHq/uwCkiA7cBpKDuj5Zx
aIzr1+59IaP0LmfMCyZWbP93kUEb6ZWNlsFlguzYkN8cKUq8tmVFjj7JvjUgzkFCF3Kj0NOhoCEv
LHVS265mwoOM0vRmu8KqWsZ1NcahZfPFy2K2uJ+OJ7XhIsAP6kQqNkfmCuk+jl+evk5n48ljvQew
QbVuuFYuo613TYRaX8w7EYyuR8dkS5jylnOx1UuKGthhKh7IN0OMjT6LoJ8RKp/9Od1qg3PwdLhv
3z9qM7IbmdAHJ6Vqw2n/T9olyibUroha6T7Xo+XT0HDmXGFBfqsti1z1XkeuJ/VxwB/LrVjzJO4u
KHdaafGPv0Wl3gSLPjjAZk863xly4bSPixUfVMdnkietfC4/9qfVeYkh2jzvcLX+XWdj1bDwL8Z5
kKmlBQAA
MANIFIESTOS

echo
echo "Listo. La app quedó desplegada en el namespace dia20. ¿Funciona? 🙂"
echo "Prueba: kubectl -n dia20 logs cliente --tail=5"
