#!/usr/bin/env python3
"""Valida YAMLs, scripts shell e estrutura do repositório pipeline-slsa-java-react."""
import os
import subprocess
import sys
from pathlib import Path
import yaml

ROOT = Path(__file__).resolve().parent.parent
errors = []

# 1. Validar todos os arquivos YAML (exceto templates Go do Helm)
for path in sorted(ROOT.rglob("*.y*ml")):
    if "chart/templates" in path.as_posix() or ".git/" in path.as_posix():
        continue
    try:
        with path.open("r", encoding="utf-8") as f:
            yaml.safe_load(f)
    except Exception as exc:
        errors.append(f"YAML inválido em {path.relative_to(ROOT)}: {exc}")

# 2. Validar sintaxe bash -n e permissão +x em scripts/*.sh
for script in sorted((ROOT / "scripts").glob("*.sh")):
    if not os.access(script, os.X_OK):
        errors.append(f"Script sem permissão de execução (+x): {script.relative_to(ROOT)}")
    res = subprocess.run(["bash", "-n", str(script)], capture_output=True, text=True)
    if res.returncode != 0:
        errors.append(f"Erro de sintaxe bash em {script.relative_to(ROOT)}: {res.stderr.strip()}")

# 3. Garantir que apenas linguagens java e react-ts estão configuradas no ci.yml
ci_text = (ROOT / ".github/workflows/ci.yml").read_text(encoding="utf-8")
for forbidden in ("dotnet", "php", "python"):
    if f"language == '{forbidden}'" in ci_text:
        errors.append(f"Linguagem não suportada encontrada no ci.yml: {forbidden}")

if errors:
    for e in errors:
        print(f"ERRO: {e}", file=sys.stderr)
    sys.exit(1)

print("Repositório validado com sucesso (YAMLs, scripts bash e escopo Java/React-TS OK).")
