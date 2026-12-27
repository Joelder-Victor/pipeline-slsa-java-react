# Pipeline Padrão SLSA (GitHub Actions) – Java & TypeScript/React

Workflows reutilizáveis (**Reusable Workflows**) do **GitHub Actions** com geração e verificação de proveniência **SLSA Provenance v1** (Build L3), focados exclusivamente em **Java** (Maven/Gradle) e **TypeScript/React** (npm/pnpm/yarn).

## O que este repositório entrega

### CI (`.github/workflows/ci.yml`)
1. **Segurança – Gitleaks (`security-secrets`):** varre todo o histórico Git (`fetch-depth: 0`) atrás de segredos vazados e publica relatório SARIF.
2. **Segurança – Trivy SCA + SBOM (`security-sca`):** varre vulnerabilidades e misconfigs (reaproveitando cache Maven para evitar `429` do Maven Central) e gera **SBOM CycloneDX**.
3. **Build (`build`):**
   - `java`: JDK configurável (padrão 21), Maven (`mvn verify`) ou Gradle, cache de dependências, testes e coleta de `.jar/.war/.ear`.
   - `react-ts`: Node.js configurável (padrão 24), detecção automática por **lockfile obrigatório** (`npm`, `pnpm` ou `yarn`), cache, testes, build de produção e empacotamento `.zip` (SPA) ou `.tgz` (pacote).
   - Calcula os digests **SHA-256** de todos os artefatos produzidos.
4. **Container (`container`, opcional):** confere os digests dos artefatos do `build`, constrói a imagem via Docker BuildKit (`--build-context artifacts=...`, sem recompilar), publica no registry (**GHCR**, **Harbor** ou **ACR**) fora de PRs, consulta o digest imutável e roda **Trivy + SBOM** na imagem.
5. **Proveniência SLSA (`provenance`):** roda **isolado sem checkout do código da aplicação**, gera o statement in-toto v1 / SLSA Provenance v1 e assina via:
   - `keyless` *(padrão)*: Sigstore OIDC nativo do GitHub Actions (zero chaves para gerenciar);
   - `azureKeyVault`: chave EC P-256 no Azure Key Vault (`azurekms://...`) via OIDC;
   - `cosignKey`: chave privada via GitHub Secret (`COSIGN_PRIVATE_KEY` + `COSIGN_PASSWORD`).
6. **Verificação (`verify`):** valida assinatura criptográfica e política SLSA (`builder.id`, `source.uri`, `source.ref` e `subject`) nos artefatos e na imagem.

### CD (`.github/workflows/cd.yml`)
- **Verifica a proveniência SLSA da imagem antes de qualquer deploy** (usando `keyless` ou apenas a chave pública `COSIGN_PUBLIC_KEY`);
- Implanta no Kubernetes/AKS com **`helm upgrade --install --wait --atomic`** sempre pelo **digest imutável (`@sha256:...`)**;
- Integra com **GitHub Environments** (para aprovações manuais em `hml` e `prd`).

## Estrutura

```
.github/workflows/
├── ci.yml                  # Reusable workflow de CI (Java & React/TypeScript)
├── cd.yml                  # Reusable workflow de CD (Verify SLSA + Helm --atomic)
└── self-check.yml          # Validação automática deste repositório
scripts/
├── install-tools.sh        # cosign, gitleaks, trivy e helm pinados por SHA-256
├── generate-provenance.sh  # Gera statement in-toto / SLSA v1
├── sign-provenance.sh      # Assina (keyless, Azure Key Vault ou cosign key)
├── verify-provenance.sh    # Verifica artefatos (arquivos) + política SLSA
└── verify-image-provenance.sh # Verifica imagem no registry + política SLSA
examples/
├── java/                   # Dockerfile SLSA + exemplo de CI para Java
├── react-ts/               # Dockerfile SLSA (nginx sem root) + nginx.conf + exemplo de CI
└── deploy/                 # Exemplo de CD multi-ambiente + Chart Helm (com envFrom e CSI Driver)
```

## Uso rápido

### 1. Aplicação Java
Copie `examples/java/Dockerfile` para a raiz do seu projeto e `examples/java/ci.yml` para `.github/workflows/ci.yml`:

```yaml
jobs:
  ci:
    uses: Joelder-Victor/pipeline-slsa-java-react/.github/workflows/ci.yml@v1.0.0
    with:
      language: java
      language_version: "21"
      container_build: true
      container_registry: ghcr.io
      container_repository: meu-usuario/minha-api
      signing_mode: keyless
    secrets: inherit
```

### 2. Aplicação React + TypeScript
Copie `examples/react-ts/Dockerfile` e `examples/react-ts/nginx.conf` para a raiz do seu projeto e `examples/react-ts/ci.yml` para `.github/workflows/ci.yml`:

```yaml
jobs:
  ci:
    uses: Joelder-Victor/pipeline-slsa-java-react/.github/workflows/ci.yml@v1.0.0
    with:
      language: react-ts
      language_version: "24"
      container_build: true
      container_registry: ghcr.io
      container_repository: meu-usuario/meu-front
      signing_mode: keyless
    secrets: inherit
```

### 3. Deploy (CD) com Helm no Kubernetes/AKS
Veja o exemplo completo em `examples/deploy/cd.yml` (promoção `dsv` → `tst` → `hml` → `prd`) e o chart Helm em `examples/deploy/chart/` (já compatível com `imagePullSecrets`, `envFrom` e Azure Key Vault CSI Driver).

## Versionamento confiável
Sempre referencie uma **tag fixa** (`@v1.0.0`), nunca `@main`, nos repositórios das aplicações.
