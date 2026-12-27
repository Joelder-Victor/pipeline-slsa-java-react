#!/usr/bin/env bash
# Instala ferramentas fixadas por versão e SHA-256 (rejeita se o hash divergir).
# Uso: install-tools.sh cosign gitleaks trivy helm
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"

[ "$(uname -s)-$(uname -m)" = "Linux-x86_64" ] \
  || slsa_die "Somente runners Linux x86_64 são suportados"

bin="${RUNNER_TEMP:-/tmp}/slsa-bin"
mkdir -p "$bin"

install_one() {
  local name="$1" version="$2" url="$3" sha256="$4" archive_path="$5"
  local tmp
  tmp="$(mktemp -d)"
  echo "Instalando ${name} ${version}..."
  curl -fsSL --retry 3 -o "$tmp/download" "$url"
  echo "${sha256}  $tmp/download" | sha256sum -c -
  if [ -n "$archive_path" ]; then
    tar -xzf "$tmp/download" -C "$tmp" "$archive_path"
    install -m 0755 "$tmp/$archive_path" "$bin/$name"
  else
    install -m 0755 "$tmp/download" "$bin/$name"
  fi
  rm -rf "$tmp"
}

for tool in "$@"; do
  case "$tool" in
    cosign)
      install_one cosign v3.1.7 \
        "https://github.com/sigstore/cosign/releases/download/v3.1.7/cosign-linux-amd64" \
        "51c91de4d1a42872db0067b48518175e8cb08f6c1d53c21bdc8cb1c552f53afe" ""
      ;;
    gitleaks)
      install_one gitleaks v8.30.1 \
        "https://github.com/gitleaks/gitleaks/releases/download/v8.30.1/gitleaks_8.30.1_linux_x64.tar.gz" \
        "551f6fc83ea457d62a0d98237cbad105af8d557003051f41f3e7ca7b3f2470eb" "gitleaks"
      ;;
    trivy)
      install_one trivy v0.77.0 \
        "https://github.com/aquasecurity/trivy/releases/download/v0.77.0/trivy_0.77.0_Linux-64bit.tar.gz" \
        "c9504e6ff8184b91e8e7266c84ad8538f76347f1e5488e07cb083855883cd9a6" "trivy"
      ;;
    helm)
      install_one helm v3.22.2 \
        "https://get.helm.sh/helm-v3.22.2-linux-amd64.tar.gz" \
        "ceb5ab7ba9f8e973a79c23fe68b5932dbf4f943cb2de0679aaf54e68794a9ffd" "linux-amd64/helm"
      ;;
    *)
      slsa_die "Ferramenta desconhecida: $tool"
      ;;
  esac
done

if [ -n "${GITHUB_PATH:-}" ]; then
  echo "$bin" >> "$GITHUB_PATH"
fi
echo "Ferramentas instaladas em $bin"
