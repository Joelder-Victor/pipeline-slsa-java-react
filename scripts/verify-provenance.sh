#!/usr/bin/env bash
# Verifica artefatos (arquivos) contra a proveniência SLSA assinada.
# Suporta chave própria (--key <cosign.pub|azurekms://...>) ou keyless (--keyless --cert-identity-regexp ...).
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"

bundle="" key="" dist="" keyless="false" cert_id_regexp="" cert_oidc_issuer="https://token.actions.githubusercontent.com"
while [ $# -gt 0 ]; do
  if slsa_parse_policy_opt "$@"; then shift "$SHIFT_N"; continue; fi
  case "$1" in
    --bundle)               bundle="$2"; shift 2;;
    --key)                  key="$2"; shift 2;;
    --keyless)              keyless="true"; shift 1;;
    --cert-identity-regexp) cert_id_regexp="$2"; shift 2;;
    --cert-oidc-issuer)     cert_oidc_issuer="$2"; shift 2;;
    --dist)                 dist="$2"; shift 2;;
    *) slsa_die "Argumento desconhecido: $1";;
  esac
done

[ -f "$bundle" ] || slsa_die "Bundle não encontrado: $bundle"
[ "$keyless" = "true" ] || [ -n "$key" ] || slsa_die "Informe --key ou --keyless"
[ -d "$dist" ]   || slsa_die "--dist inválido: $dist"
command -v cosign >/dev/null || slsa_die "cosign não encontrado no PATH"
slsa_finalize_policy

verify_args=()
if [ "$keyless" = "true" ]; then
  [ -n "$cert_id_regexp" ] || slsa_die "--cert-identity-regexp é obrigatório no modo --keyless"
  verify_args+=(--certificate-identity-regexp "$cert_id_regexp" --certificate-oidc-issuer "$cert_oidc_issuer")
else
  verify_args+=(--key "$key" --insecure-ignore-tlog=true)
fi

mapfile -d '' files < <(find "$dist" -mindepth 1 -maxdepth 1 -type f -print0 | sort -z)
[ "${#files[@]}" -gt 0 ] || slsa_die "Nenhum artefato em $dist"
for f in "${files[@]}"; do
  if ! out="$(cosign verify-blob-attestation \
      --bundle "$bundle" --type slsaprovenance1 \
      "${verify_args[@]}" "$f" 2>&1)"; then
    echo "$out" >&2
    slsa_die "Assinatura/digest inválido para $(basename "$f")"
  fi
  echo "OK  $(basename "$f")"
done

statement="$(jq -r '.dsseEnvelope.payload' "$bundle" | base64 -d)"
violations="$(slsa_policy_violations "$statement")" || slsa_die "Falha ao avaliar a política"
[ -z "$violations" ] || slsa_die "Política violada: $(echo "$violations" | paste -sd ';' -)"
slsa_policy_summary
n_subjects="$(jq '.subject | length' <<<"$statement")"
[ "$n_subjects" -eq "${#files[@]}" ] || slsa_die "Política violada: proveniência declara $n_subjects artefatos, mas $dist contém ${#files[@]}"
echo "OK  conjunto de artefatos completo ($n_subjects)"

echo "Proveniência verificada com sucesso."
