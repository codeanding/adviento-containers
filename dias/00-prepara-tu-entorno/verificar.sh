#!/usr/bin/env bash
# Día 0: revisa que el entorno esté listo.
set -uo pipefail

ok=0
pass() { echo "✅ $1"; }
fail() { echo "❌ $1"; echo "   💡 $2"; ok=1; }

if command -v docker >/dev/null && docker info >/dev/null 2>&1; then
  pass "Docker está corriendo"
else
  fail "Docker no responde" "Abre Docker Desktop o Podman. En Codespaces, espera a que termine de crearse."
fi

if docker info 2>/dev/null | grep -q '^ *Username:'; then
  pass "Iniciaste sesión en Docker Hub"
else
  echo "⚠️  No iniciaste sesión en Docker Hub (opcional, pero te evita llegar al límite de descargas)"
  echo "   💡 Corre: docker login"
fi

if command -v kubectl >/dev/null; then
  minor="$(kubectl version --client -o json 2>/dev/null | sed -n 's/.*"minor": *"\([0-9]*\).*/\1/p' | head -1)"
  if [ "${minor:-0}" = "37" ]; then
    pass "kubectl v1.37"
  elif [ "${minor:-0}" = "36" ] || [ "${minor:-0}" = "38" ]; then
    echo "⚠️  kubectl v1.${minor}: funciona con el cluster 1.37, pero los ejercicios están probados con v1.37"
  else
    fail "kubectl no es v1.37 (tienes la 1.${minor:-?})" "El reto usa Kubernetes 1.37. Instala kubectl v1.37: https://kubernetes.io/docs/tasks/tools/"
  fi
else
  fail "No encontré kubectl" "Instálalo: https://kubernetes.io/docs/tasks/tools/"
fi

if command -v kind >/dev/null; then
  pass "kind instalado ($(kind version | cut -d' ' -f2))"
elif kubectl get nodes >/dev/null 2>&1; then
  echo "ℹ️  No hay kind (normal en Killercoda)"
else
  fail "No encontré kind" "Instálalo: https://kind.sigs.k8s.io/docs/user/quick-start/#installation"
fi

if ! kubectl get nodes >/dev/null 2>&1; then
  fail "No hay un cluster al que conectarse" "Crea uno con: kind create cluster"
else
  not_ready="$(kubectl get nodes --no-headers 2>/dev/null | awk '$2 != "Ready"' | wc -l | tr -d ' ')"
  if [ "$not_ready" = "0" ]; then
    pass "Tu cluster está listo ($(kubectl get nodes --no-headers | wc -l | tr -d ' ') nodo/s en Ready)"
  else
    fail "Hay nodos que no están en Ready" "Espera unos segundos y vuelve a correr la verificación."
  fi
fi

echo
if [ "$ok" = "0" ]; then
  echo "🎄 ¡Todo listo! Nos vemos el 1 de diciembre."
else
  echo "Arregla lo que está en ❌ y vuelve a correr: bash dias/00-prepara-tu-entorno/verificar.sh"
fi
exit "$ok"
