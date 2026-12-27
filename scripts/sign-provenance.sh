#!/usr/bin/env bash
# Assina o statement in-toto (envelope DSSE) e grava um bundle Sigstore ou anexa à imagem.
# Modos:
#   - Com chave (--key <cosign.key|azurekms://...>): assinatura offline (sem Rekor público).
#   - Keyless (--keyless): assinatura OIDC do GitHub Actions via Sigstore/Fulcio + Rekor.
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"

statement="" key="" bundle="" image="" keyless="false"
while [ $# -gt 0 ]; do
  case "$1" in
    --statement) statement="$2"; shift 2;;
    --key)       key="$2"; shift 2;;
    --keyless)   keyless="true"; shift 1;;
    --bundle)    bundle="$2"; shift 2;;
    --image)     image="$2"; shift 2;;
    *) slsa_die "Argumento desconhecido: $1";;
  esac
done

[ -f "$statement" ] || slsa_die "Statement não encontrado: $statement"
[ "$keyless" = "true" ] || [ -n "$key" ] || slsa_die "Informe --key ou --keyless"
[ -n "$bundle$image" ] || slsa_die "Informe --bundle (arquivos) ou --image (imagem)"
command -v cosign >/dev/null || slsa_die "cosign não encontrado no PATH"

work="$(mktemp -d)"; trap 'rm -rf "$work"' EXIT
key_args=()
if [ "$keyless" != "true" ]; then
  cosign signing-config create --out "$work/signing-config.json" >/dev/null
  key_args+=(--key "$key" --signing-config "$work/signing-config.json")
fi

if [ -n "$image" ]; then
  [[ "$image" =~ ^([^@[:space:]]+)@sha256:([0-9a-f]{64})$ ]] \
    || slsa_die "--image deve ser <repo>@sha256:<digest> (recebido: '$image')"
  jq -e --arg n "${BASH_REMATCH[1]}" --arg d "${BASH_REMATCH[2]}" \
    '.subject == [{name: $n, digest: {sha256: $d}}]' "$statement" >/dev/null \
    || slsa_die "O subject do statement não corresponde à imagem $image"
  jq '.predicate' "$statement" > "$work/predicate.json"
  cosign attest \
    --predicate "$work/predicate.json" \
    --type slsaprovenance1 \
    "${key_args[@]}" \
    --yes \
    "$image"
  echo "Atestação anexada a $image"
else
  cosign attest-blob \
    --statement "$statement" \
    "${key_args[@]}" \
    --bundle "$bundle" \
    --yes
  echo "Bundle assinado: $bundle"
fi
