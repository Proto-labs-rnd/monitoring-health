#!/bin/bash
# trivy-cron-setup.sh
# Installe le check Trivy en cron quotidien sur cortex et synapse
# Usage: bash trivy-cron-setup.sh

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CHECK_SCRIPT="/home/orion/.openclaw/workspace-labs/tools/security-check-trivy.sh"
CRON_JOB="0 8 * * * $CHECK_SCRIPT >> $HOME/trivy-security-check.log 2>&1"
LOG_FILE="$HOME/trivy-security-check.log"

echo "=== Trivy Surveillance — Installation cron ==="

# Vérifie que le script existe
if [[ ! -f "$CHECK_SCRIPT" ]]; then
    echo "❌ Script non trouvé: $CHECK_SCRIPT"
    exit 1
fi

chmod +x "$CHECK_SCRIPT"

# Ajoute la tâche cron si elle n'existe pas déjà
if crontab -l 2>/dev/null | grep -q "security-check-trivy"; then
    echo "⚠️  Cron déjà configuré — pas de doublon"
else
    (crontab -l 2>/dev/null; echo "$CRON_JOB") | crontab -
    echo "✅ Cron installé : tous les jours à 8h"
fi

# Crée le fichier de log (pas de sudo requis)
touch "$LOG_FILE"
echo "✅ Log file: $LOG_FILE"

echo ""
echo "=== Test immédiat ==="
bash "$CHECK_SCRIPT" --verbose

echo ""
echo "=== Installation terminée ==="
echo "Cron: $CRON_JOB"
echo "Log: $LOG_FILE"
