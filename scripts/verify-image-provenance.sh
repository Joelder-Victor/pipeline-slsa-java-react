#!/usr/bin/env bash
# Verifica a proveniência SLSA de uma imagem de container (atestação no registry).
# Suporta chave própria (--key <cosign.pub|azurekms://...>) ou keyless (--keyless --cert-identity-regexp ...).
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"

image="" key="" keyless="false" cert_id_regexp="" cert_oidc_issuer="https://token.actions.githubusercontent.com"
while [ $# -gt 0 ]; do
  if slsa_parse_policy_opt "$@"; then shift "$SHIFT_N"; continue; fi
  case "$1" in
    --image)                image="$2"; shift 2;;
    --key)                  key="$2"; shift 2;;
    --keyless)              keyless="true"; shift 1;;
    --cert-identity-regexp) cert_id_regexp="$2"; shift 2;;
    --cert-oidc-issuer)     cert_oidc_issuer="$2"; shift 2;;
    *) slsa_die "Argumento desconhecido: $1";;
  esac
done

[[ "$image" =~ ^([^@[:space:]]+)@sha256:([0-9a-f]{64})$ ]] \
  || slsa_die "--image deve ser <repo>@sha256:<digest> (recebido: '$image')"
name="${BASH_REMATCH[1]}" digest="${BASH_REMATCH[2]}"
[ "$keyless" = "true" ] || [ -n "$key" ] || slsa_die "Informe --key ou --keyless"
command -v cosign >/dev/null || slsa_die "cosign não encontrado no PATH"
slsa_finalize_policy

verify_args=()
if [ "$keyless" = "true" ]; then
  [ -n "$cert_id_regexp" ] || slsa_die "--cert-identity-regexp é obrigatório no modo --keyless"
  verify_args+=(--certificate-identity-regexp "$cert_id_regexp" --certificate-oidc-issuer "$cert_oidc_issuer")
else
  verify_args+=(--key "$key" --insecure-ignore-tlog=true)
fi

work="$(mktemp -d)"; trap 'rm -rf "$work"' EXIT
if ! cosign verify-attestation --type slsaprovenance1 "${verify_args[@]}" \
      "$image" > "$work/attestations.jsonl" 2> "$work/cosign.log"; then
  cat "$work/cosign.log" >&2
  slsa_die "Nenhuma atestação SLSA válida para $image"
fi
echo "OK  assinatura da atestação ($image)"

accepted=0 n=0 reasons=""
while IFS= read -r line; do
  [ -n "$line" ] || continue
  n=$((n+1))
  st="$(jq -r '.payload' <<<"$line" | base64 -d)"
  if ! jq -e --arg d "$digest" 'any(.subject[]; .digest.sha256 == $d)' >/dev/null <<<"$st"; then
    reasons+="[$n] subject não contém o digest da imagem; "; continue
  fi
  v="$(slsa_policy_violations "$st")" || slsa_die "Falha ao avaliar a política"
  if [ -z "$v" ]; then accepted=1; statement="$st"; break; fi
  reasons+="[$n] $(echo "$v" | paste -sd ';' -); "
done < "$work/attestations.jsonl"
[ "$accepted" -eq 1 ] || slsa_die "Política violada para $image: ${reasons:-nenhuma atestação}"

echo "OK  subject sha256:$digest ($name)"
slsa_policy_summary
jq '{builder: .predicate.runDetails.builder.id, source: .predicate.buildDefinition.externalParameters.source,
     commit: .predicate.buildDefinition.resolvedDependencies[0].digest.gitCommit,
     run: .predicate.runDetails.metadata.invocationId}' <<<"$statement"
echo "Proveniência da imagem verificada com sucesso."
