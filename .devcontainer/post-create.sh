#!/usr/bin/env bash
# Installs pinned versions so every Codespace gets the same tools all December.
# Kubernetes 1.38 ships on Dec 16: keep kubectl, kind and the CKA on 1.37.
set -euo pipefail

KIND_VERSION="v0.33.0"               # node image: Kubernetes v1.37
KUBECTL_VERSION="v1.37.3"
HELM_VERSION="v4.3.2"
CLOUD_PROVIDER_KIND_VERSION="0.12.0" # LoadBalancer and Gateway API for day 17
TRIVY_VERSION="0.76.2"               # never 0.69.4-0.69.6 (compromised in March 2026)
COSIGN_VERSION="v3.1.6"

case "$(uname -m)" in
  x86_64) arch="amd64"; trivy_arch="64bit" ;;
  aarch64 | arm64) arch="arm64"; trivy_arch="ARM64" ;;
  *) echo "Unsupported architecture: $(uname -m)" >&2; exit 1 ;;
esac

# Downloads retry: a network hiccup with GitHub shouldn't leave the Codespace without tools.
curl() { command curl --retry 4 --retry-delay 3 --retry-all-errors "$@"; }

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
cd "$tmp"

# codeanding CLI first (verifies each day), so it's there even if a later download fails.
# Always the latest: it is ours and gets fixes during December.
curl -fsSL https://adviento.codeanding.com/instalar | CODEANDING_INSTALL_DIR=/usr/local/bin sh

# kind
curl -fsSLo kind "https://kind.sigs.k8s.io/dl/${KIND_VERSION}/kind-linux-${arch}"
curl -fsSLo kind.sha256 "https://kind.sigs.k8s.io/dl/${KIND_VERSION}/kind-linux-${arch}.sha256sum"
echo "$(cut -d' ' -f1 kind.sha256)  kind" | sha256sum -c -
sudo install -m 0755 kind /usr/local/bin/kind

# kubectl
curl -fsSLo kubectl "https://dl.k8s.io/release/${KUBECTL_VERSION}/bin/linux/${arch}/kubectl"
echo "$(curl -fsSL "https://dl.k8s.io/release/${KUBECTL_VERSION}/bin/linux/${arch}/kubectl.sha256")  kubectl" | sha256sum -c -
sudo install -m 0755 kubectl /usr/local/bin/kubectl
# `k` as a real command, not only an alias: it works even in a terminal opened before this script ends.
sudo ln -sf /usr/local/bin/kubectl /usr/local/bin/k

# helm
helm_tgz="helm-${HELM_VERSION}-linux-${arch}.tar.gz"
curl -fsSLO "https://get.helm.sh/${helm_tgz}"
curl -fsSLO "https://get.helm.sh/${helm_tgz}.sha256sum"
sha256sum -c "${helm_tgz}.sha256sum"
tar -xzf "$helm_tgz"
sudo install -m 0755 "linux-${arch}/helm" /usr/local/bin/helm

# cloud-provider-kind
cpk_tgz="cloud-provider-kind_${CLOUD_PROVIDER_KIND_VERSION}_linux_${arch}.tar.gz"
cpk_base="https://github.com/kubernetes-sigs/cloud-provider-kind/releases/download/v${CLOUD_PROVIDER_KIND_VERSION}"
curl -fsSLO "${cpk_base}/${cpk_tgz}"
curl -fsSLo cpk-checksums.txt "${cpk_base}/cloud-provider-kind_${CLOUD_PROVIDER_KIND_VERSION}_checksums.txt"
grep " ${cpk_tgz}\$" cpk-checksums.txt | sha256sum -c -
tar -xzf "$cpk_tgz" cloud-provider-kind
sudo install -m 0755 cloud-provider-kind /usr/local/bin/cloud-provider-kind

# trivy (day 4)
trivy_tgz="trivy_${TRIVY_VERSION}_Linux-${trivy_arch}.tar.gz"
trivy_base="https://github.com/aquasecurity/trivy/releases/download/v${TRIVY_VERSION}"
curl -fsSLO "${trivy_base}/${trivy_tgz}"
curl -fsSLo trivy-checksums.txt "${trivy_base}/trivy_${TRIVY_VERSION}_checksums.txt"
grep " ${trivy_tgz}\$" trivy-checksums.txt | sha256sum -c -
tar -xzf "$trivy_tgz" trivy
sudo install -m 0755 trivy /usr/local/bin/trivy

# cosign (day 4)
cosign_base="https://github.com/sigstore/cosign/releases/download/${COSIGN_VERSION}"
curl -fsSLO "${cosign_base}/cosign-linux-${arch}"
curl -fsSLo cosign-checksums.txt "${cosign_base}/cosign_checksums.txt"
grep " cosign-linux-${arch}\$" cosign-checksums.txt | sha256sum -c -
sudo install -m 0755 "cosign-linux-${arch}" /usr/local/bin/cosign

# AWS CLI v2 and AWS Emulator (week 4, path A). dias/21-ecs-fargate/emulador.sh also installs them
# in Codespaces created before this was added.
case "$arch" in amd64) cli_arch="x86_64" ;; arm64) cli_arch="aarch64" ;; esac
curl -fsSLo awscliv2.zip "https://awscli.amazonaws.com/awscli-exe-linux-${cli_arch}.zip"
unzip -q awscliv2.zip
sudo ./aws/install
curl -fsSLo aws-emulator.deb "https://downloads.aws.com/aws-emulator/packages/aws-emulator/LTS/latest/aws-emulator_${arch}.deb"
sudo apt-get install -y ./aws-emulator.deb >/dev/null

cat >> ~/.bashrc <<'BASHRC'

alias k=kubectl
source <(kubectl completion bash)
complete -o default -F __start_kubectl k
source <(helm completion bash)
BASHRC

echo "Entorno listo: docker, kind ${KIND_VERSION}, kubectl ${KUBECTL_VERSION}, helm ${HELM_VERSION} cloud-provider-kind v${CLOUD_PROVIDER_KIND_VERSION}, trivy v${TRIVY_VERSION}, cosign ${COSIGN_VERSION}, $(aws --version | cut -d' ' -f1), AWS Emulator y $(codeanding version)."
