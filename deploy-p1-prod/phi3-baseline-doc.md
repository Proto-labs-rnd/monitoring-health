# phi3:mini — Baseline ARM64 Homelab

> **Status :** Validé en prod sur synapse (Pi5, ARM64)
> **Date validation :** 2026-03-20 (Ollama Real-World Deployment)

## Benchmark ARM64

| Modèle | Latence | RAM | Qualité | Usage recommandé |
|--------|---------|-----|---------|-----------------|
| **phi3:mini** | 5-15s | 1.8-2.3GB | ✅ Bonne | Baseline — **par défaut** |
| llama3.2:3b | 10-30s | 2.8-3.3GB | ✅ Bonne | Tâches complexes |
| qwen3.5:4b | TBD | 3.4GB | TBD | En cours de test |

**Recommandation :** phi3:mini est **2x plus rapide** que llama3.2:3b pour qualité équivalente sur tâches simples.

## Règles de routing recommandées

```
Classification simple (OK/WARN/ERROR)  → phi3:mini
Résumé de logs courts (<50 lignes)     → phi3:mini
Analyse de logs longs (>100 lignes)    → llama3.2:3b ou qwen3.5:4b
Reasoning complexe                      → API externe (GLM-4.7 ou Claude)
```

## Appel API (depuis scripts)

```bash
# Appel Ollama sur synapse
OLLAMA_HOST="http://synapse:11434"

curl -s "$OLLAMA_HOST/api/generate" \
  -d '{
    "model": "phi3:mini",
    "prompt": "Résume ces logs Docker en 3 lignes max:\n'"$LOGS"'",
    "stream": false,
    "options": {
      "num_ctx": 512,
      "num_thread": 4,
      "temperature": 0.1
    }
  }' | jq -r '.response'
```

## Intégration avec scripts existants

Scripts déjà compatibles Ollama :
- `tools/log-analyzer.sh` → Ajouter option `--llm` pour enrichissement
- `tools/security-check-trivy.sh` → Peut utiliser phi3:mini pour résumé CVE
- Health-checks quotidiens → phi3:mini pour résumé human-readable

## Notes production

- **Cold start :** 10s première requête (modèle non préchargé)
- **Warm :** <2s si modèle déjà en mémoire
- **Option listener :** `ollama serve` garde le modèle en RAM (réduit cold start à <1s)
- **Contrainte RAM :** 2.3GB de base — attention si autres services concurrents
