#!/usr/bin/env bash
# Funções compartilhadas pelos scripts SLSA (GitHub Actions).

slsa_die() {
  echo "::error::$*" >&2
  echo "ERRO: $*" >&2
  exit 1
}

# Remove credenciais ("user@") e barra final de URLs de repositório.
slsa_normalize_uri() {
  local u="${1%/}"
  printf '%s' "$u" | sed -E 's#^(https?://)[^/@]+@#\1#'
}

# URI do repositório da aplicação (derivada do contexto GitHub Actions).
slsa_source_uri() {
  local server="${GITHUB_SERVER_URL:-https://github.com}"
  local repo="${GITHUB_REPOSITORY:?GITHUB_REPOSITORY ausente}"
  slsa_normalize_uri "${server%/}/${repo}"
}

# Define TPL_URI, TPL_REF e TPL_COMMIT do repositório de workflows reutilizáveis (o "builder").
slsa_resolve_templates() {
  local server="${GITHUB_SERVER_URL:-https://github.com}"
  if [ -n "${TEMPLATES_URL:-}" ]; then
    TPL_URI="$(slsa_normalize_uri "$TEMPLATES_URL")"
  elif [ -n "${TEMPLATES_REPOSITORY:-}" ]; then
    TPL_URI="$(slsa_normalize_uri "${server%/}/${TEMPLATES_REPOSITORY}")"
  else
    TPL_URI="$(slsa_source_uri)"
  fi
  TPL_REF="${TEMPLATES_REF:-${GITHUB_REF:-}}"
  TPL_COMMIT="${TEMPLATES_VERSION:-${GITHUB_SHA:-}}"
  [ -n "$TPL_URI" ] || slsa_die "Não foi possível determinar o repositório de templates"
}

slsa_builder_id() { printf '%s/.github/workflows/ci.yml@%s' "$TPL_URI" "$TPL_REF"; }
slsa_build_type() { printf '%s/blob/main/docs/buildtype-v1.md' "$TPL_URI"; }

# Política sobre um statement in-toto (JSON em $1). Imprime uma violação por linha.
slsa_policy_violations() {
  jq -r \
    --arg bid "${POL_BUILDER_ID:-}" --arg bre "${POL_BUILDER_ID_REGEX:-}" \
    --arg bpx "${POL_BUILDER_PREFIX:-}" --arg brr "${POL_BUILDER_REF_REGEX:-}" \
    --arg su "${POL_SOURCE_URI:-}" --arg sr "${POL_SOURCE_REF:-}" --arg srr "${POL_SOURCE_REF_REGEX:-}" '
    (.predicate.runDetails.builder.id // "") as $b
    | (.predicate.buildDefinition.externalParameters.source.uri // "") as $u
    | (.predicate.buildDefinition.externalParameters.source.ref // "") as $r
    | [ (if .predicateType != "https://slsa.dev/provenance/v1" then "predicateType não é SLSA Provenance v1" else empty end),
        (if $bid != "" and $b != $bid then "builder.id esperado \"\($bid)\", obtido \"\($b)\"" else empty end),
        (if $bre != "" and ($b | test($bre) | not) then "builder.id \"\($b)\" não casa com /\($bre)/" else empty end),
        (if $bpx != "" and (($b | startswith($bpx) | not) or ($b[($bpx | length):] | test($brr) | not))
           then "builder.id \"\($b)\" não é \($bpx)<ref> com ref casando /\($brr)/" else empty end),
        (if $su != "" and $u != $su then "source.uri esperado \"\($su)\", obtido \"\($u)\"" else empty end),
        (if $sr != "" and $r != $sr then "source.ref esperado \"\($sr)\", obtido \"\($r)\"" else empty end),
        (if $srr != "" and ($r | test($srr) | not) then "source.ref \"\($r)\" não casa com /\($srr)/" else empty end)
      ] | .[]' <<<"$1"
}

slsa_policy_summary() {
  echo "OK  predicateType SLSA Provenance v1"
  [ -z "${POL_BUILDER_ID:-}" ]        || echo "OK  builder.id == $POL_BUILDER_ID"
  [ -z "${POL_BUILDER_ID_REGEX:-}" ]  || echo "OK  builder.id casa com /$POL_BUILDER_ID_REGEX/"
  [ -z "${POL_BUILDER_PREFIX:-}" ]    || echo "OK  builder.id = ${POL_BUILDER_PREFIX}<ref /${POL_BUILDER_REF_REGEX:-}/>"
  [ -z "${POL_SOURCE_URI:-}" ]        || echo "OK  source.uri == $POL_SOURCE_URI"
  [ -z "${POL_SOURCE_REF:-}" ]        || echo "OK  source.ref == $POL_SOURCE_REF"
  [ -z "${POL_SOURCE_REF_REGEX:-}" ]  || echo "OK  source.ref casa com /$POL_SOURCE_REF_REGEX/"
}

slsa_parse_policy_opt() {
  SHIFT_N=2
  case "$1" in
    --builder-id)        POL_BUILDER_ID="$2";;
    --builder-id-regex)  POL_BUILDER_ID_REGEX="$2";;
    --builder-ref-regex) POL_BUILDER_REF_REGEX="$2";;
    --source-uri)        POL_SOURCE_URI="$2";;
    --source-ref)        POL_SOURCE_REF="$2";;
    --source-ref-regex)  POL_SOURCE_REF_REGEX="$2";;
    *) return 1;;
  esac
}

slsa_finalize_policy() {
  if [ "${POL_BUILDER_ID:-}" = auto ]; then slsa_resolve_templates; POL_BUILDER_ID="$(slsa_builder_id)"; fi
  if [ -n "${POL_BUILDER_REF_REGEX:-}" ]; then
    slsa_resolve_templates; POL_BUILDER_PREFIX="$TPL_URI/.github/workflows/ci.yml@"
  fi
  [ -n "${POL_BUILDER_ID:-}${POL_BUILDER_ID_REGEX:-}${POL_BUILDER_REF_REGEX:-}" ] \
    || slsa_die "Informe --builder-id, --builder-id-regex ou --builder-ref-regex"
  if [ "${POL_SOURCE_URI:-}" = auto ]; then POL_SOURCE_URI="$(slsa_source_uri)"; fi
  [ -n "${POL_SOURCE_URI:-}" ] || slsa_die "--source-uri é obrigatório"
}
