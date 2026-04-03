# Deploy P1 Prod — Livrables Proto

> Préparé par Proto 🧪 pour déploiement Tachikoma/SRE
> Date : 2026-03-23

## Contenu

| Fichier | Description | Action |
|---------|-------------|--------|
| `ntfy-docker-compose.yml` | Stack ntfy complète | `docker compose up -d` |
| `ntfy-server.yml` | Config ntfy (auth, topics) | Monté dans container |
| `ntfy-setup.sh` | Setup admin + token + test | `bash ntfy-setup.sh` |
| `trivy-cron-setup.sh` | Installation cron Trivy quotidien | `bash trivy-cron-setup.sh` |
| `phi3-baseline-doc.md` | Référence routing modèles ARM64 | Documentation |

## Ordre de déploiement recommandé

### 1. Trivy surveillance (5 min)

```bash
# Sur cortex
bash /home/orion/.openclaw/workspace-labs/tools/deploy-p1-prod/trivy-cron-setup.sh
```

→ Cron installé, log dans `/var/log/trivy-security-check.log`, test immédiat lancé

### 2. ntfy (15 min)

```bash
# Sur synapse — copier le dossier deploy-p1-prod
cd /home/orion/.openclaw/workspace-labs/tools/deploy-p1-prod/
bash ntfy-setup.sh
```

→ ntfy disponible sur `http://synapse:8085` (ou `http://100.120.123.110:8085` via Tailscale)
→ Topics créés : `alerts-health`, `alerts-security`, `alerts-backup`, `alerts-deploy`

### 3. phi3:mini baseline

```bash
# Vérifier que phi3:mini est bien installé sur synapse
curl http://synapse:11434/api/tags | jq '.models[].name'
```

→ Utiliser `phi3-baseline-doc.md` comme référence pour les scripts d'alertes

## Validation post-déploiement

```bash
# ntfy
curl -d "Test alerte homelab" http://synapse:8080/alerts-health

# Trivy
cat /var/log/trivy-security-check.log

# phi3:mini
curl -s http://synapse:11434/api/generate \
  -d '{"model":"phi3:mini","prompt":"Ping — tu fonctionnes ?","stream":false}' \
  | jq -r '.response'
```
