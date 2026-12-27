#!/usr/bin/env bash
# Gera um statement in-toto v1 com predicado SLSA Provenance v1 (GitHub Actions).
#
# Uso (arquivos):
#   generate-provenance.sh --hashes-b64 <base64> --dist <dir> \
#     [--build-metadata <json>] [--byproducts <dir>]... --output <arquivo>
# Uso (imagem):
#   generate-provenance.sh --image-name <registry/repo> --image-digest sha256:<hex> \
#     [--hashes-b64 <base64> --dist <dir>] [--build-metadata <json>] [--byproducts <dir>]... --output <arquivo>
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"

hashes_b64="" dist="" metadata="" output="" image_name="" image_digest=""
byproduct_dirs=()
while [ $# -gt 0 ]; do
  case "$1" in
    --hashes-b64)     hashes_b64="$2"; shift 2;;
    --dist)           dist="$2"; shift 2;;
    --build-metadata) metadata="$2"; shift 2;;
    --byproducts)     byproduct_dirs+=("$2"); shift 2;;
    --output)         output="$2"; shift 2;;
    --image-name)     image_name="$2"; shift 2;;
    --image-digest)   image_digest="$2"; shift 2;;
    *) slsa_die "Argumento desconhecido: $1";;
  esac
done

if [ -n "$image_name$image_digest" ]; then
  [[ "$image_name" =~ ^[a-z0-9]([a-z0-9._:/-]*[a-z0-9])?$ ]] || slsa_die "--image-name inválido: '$image_name'"
  [[ "$image_digest" =~ ^sha256:[0-9a-f]{64}$ ]] || slsa_die "--image-digest inválido: '$image_digest'"
else
  [ -n "$hashes_b64" ] || slsa_die "--hashes-b64 vazio (saída 'hashes' do job build não recebida)"
fi
[ -z "$hashes_b64" ] || [ -d "$dist" ] || slsa_die "--dist inválido: $dist"
[ -n "$output" ]     || slsa_die "--output é obrigatório"
for v in GITHUB_REPOSITORY GITHUB_REF GITHUB_SHA GITHUB_RUN_ID; do
  [ -n "${!v:-}" ] || slsa_die "Variável $v ausente"
done

work="$(mktemp -d)"; trap 'rm -rf "$work"' EXIT

files='[]'
if [ -n "$hashes_b64" ]; then
  printf '%s' "$hashes_b64" | base64 -d > "$work/subjects.sha256" || slsa_die "hashes em base64 inválidos"
  grep -Evq '^[0-9a-f]{64}  [A-Za-z0-9._+-]+$' "$work/subjects.sha256" && slsa_die "Formato inesperado nos hashes recebidos"
  [ -s "$work/subjects.sha256" ] || slsa_die "Nenhum subject recebido"
  (cd "$dist" && sha256sum --quiet --strict -c "$work/subjects.sha256") \
    || slsa_die "Artefatos em $dist não conferem com os digests produzidos pelo build"
  expected_count="$(wc -l < "$work/subjects.sha256")"
  actual_count="$(find "$dist" -mindepth 1 -maxdepth 1 | wc -l)"
  [ "$expected_count" -eq "$actual_count" ] || slsa_die "dist contém $actual_count itens, mas o build declarou $expected_count"
  files="$(jq -R -s 'split("\n") | map(select(length>0) | capture("^(?<d>[0-9a-f]{64})  (?<n>.+)$") | {name:.n, digest:{sha256:.d}})' "$work/subjects.sha256")"
fi

if [ -n "$image_name" ]; then
  subjects="$(jq -n --arg n "$image_name" --arg d "${image_digest#sha256:}" '[{name:$n, digest:{sha256:$d}}]')"
  artifact_deps="$(jq -c 'map(.name = "dist/" + .name)' <<<"$files")"
else
  subjects="$files"
  artifact_deps='[]'
fi

byproducts='[]'
for d in "${byproduct_dirs[@]}"; do
  [ -d "$d" ] || continue
  while IFS= read -r -d '' f; do
    rel="$(basename "$d")/${f#"$d"/}"
    byproducts="$(jq -c --arg n "$rel" --arg h "$(sha256sum "$f" | cut -d' ' -f1)" '. + [{name:$n, digest:{sha256:$h}}]' <<<"$byproducts")"
  done < <(find "$d" -type f -print0 | sort -z)
done

inputs="${SLSA_INPUTS_JSON:-}"
[ -n "$inputs" ] && jq -e 'type=="object"' >/dev/null 2>&1 <<<"$inputs" || inputs='{}'

build_env='{}'
if [ -n "$metadata" ] && [ -f "$metadata" ]; then build_env="$(jq -c . "$metadata")"; fi

slsa_resolve_templates
source_uri="$(slsa_source_uri)"
finished="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
run_url="${source_uri}/actions/runs/${GITHUB_RUN_ID}"

mkdir -p "$(dirname "$output")"
jq -n \
  --argjson subjects "$subjects" \
  --argjson artifactDeps "$artifact_deps" \
  --argjson byproducts "$byproducts" \
  --argjson inputs "$inputs" \
  --argjson buildEnv "$build_env" \
  --arg buildType "$(slsa_build_type)" \
  --arg builderId "$(slsa_builder_id)" \
  --arg tplUri "$TPL_URI" --arg tplRef "$TPL_REF" --arg tplCommit "$TPL_COMMIT" \
  --arg srcUri "$source_uri" --arg srcRef "$GITHUB_REF" --arg srcCommit "$GITHUB_SHA" \
  --arg wfName "${GITHUB_WORKFLOW:-}" --arg wfRef "${GITHUB_WORKFLOW_REF:-}" \
  --arg runId "$GITHUB_RUN_ID" --arg runNumber "${GITHUB_RUN_NUMBER:-}" \
  --arg eventName "${GITHUB_EVENT_NAME:-}" --arg runUrl "$run_url" \
  --arg finished "$finished" \
  '{
    _type: "https://in-toto.io/Statement/v1",
    subject: $subjects,
    predicateType: "https://slsa.dev/provenance/v1",
    predicate: {
      buildDefinition: {
        buildType: $buildType,
        externalParameters: {
          workflow: {
            name: $wfName,
            ref: $wfRef
          },
          source: { uri: $srcUri, ref: $srcRef },
          inputs: $inputs
        },
        internalParameters: {
          eventName: $eventName,
          runNumber: $runNumber,
          environment: $buildEnv
        },
        resolvedDependencies: (
          [ { uri: ("git+" + $srcUri + "@" + $srcRef), digest: { gitCommit: $srcCommit } } ]
          + (if $tplUri != $srcUri and $tplCommit != ""
             then [ { uri: ("git+" + $tplUri + "@" + $tplRef), digest: { gitCommit: $tplCommit } } ]
             else [] end)
          + $artifactDeps
        )
      },
      runDetails: {
        builder: {
          id: $builderId,
          version: (if $tplCommit != "" then { "pipeline-templates": $tplCommit } else {} end)
        },
        metadata: {
          invocationId: $runUrl,
          finishedOn: $finished
        },
        byproducts: $byproducts
      }
    }
  }' > "$output"

echo "Proveniência gerada em $output"
jq '{subject, builder: .predicate.runDetails.builder, source: .predicate.buildDefinition.externalParameters.source}' "$output"
