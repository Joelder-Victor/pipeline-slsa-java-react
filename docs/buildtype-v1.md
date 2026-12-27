# SLSA BuildType v1 – GitHub Actions Reusable Workflow (Java & TypeScript/React)

Este documento define o `buildType` emitido por `.github/workflows/ci.yml` nas atestações **SLSA Provenance v1** (`https://slsa.dev/provenance/v1`).

## Arquitetura SLSA Build L3

1. **Runner efêmero:** cada job roda em uma VM `ubuntu-latest` isolada e descartada ao final.
2. **Isolamento do builder:** o job `provenance` **não faz checkout do código da aplicação** — ele confere os digests SHA-256 produzidos pelo job `build` (e o digest da imagem no registry produzido pelo job `container`), gera o statement in-toto v1 e assina com a credencial isolada.
3. **Ferramentas pinadas por SHA-256:** `cosign`, `gitleaks` e `trivy` são instalados por `scripts/install-tools.sh` verificando o hash SHA-256 exato antes da execução.
4. **Build once:** a imagem de container não recompila o projeto; ela empacota o artefato já verificado do job `build` via BuildKit (`--build-context artifacts=...`).
5. **Deploy verificável pelo digest:** o workflow de CD (`.github/workflows/cd.yml`) valida a assinatura e a política SLSA (`builder.id`, `source.uri`, `source.ref` e `subject`) antes de implantar pelo `@sha256:...` no **Azure Container Apps** ou no **Render**.

## Estrutura do Statement

- `subject`: artefatos de `dist/` (modo arquivos) ou `<registry>/<repo>@sha256:<digest>` (modo imagem).
- `predicate.buildDefinition.externalParameters.source`: `{ uri, ref }` do repositório chamador.
- `predicate.buildDefinition.resolvedDependencies`: commit exato do código-fonte, commit do repositório de templates e (no modo imagem) digests dos artefatos de `dist/`.
- `predicate.runDetails.builder.id`: `<templates_url>/.github/workflows/ci.yml@<templates_ref>`.
- `predicate.runDetails.byproducts`: hashes SHA-256 dos relatórios do Gitleaks, Trivy e SBOM CycloneDX.
