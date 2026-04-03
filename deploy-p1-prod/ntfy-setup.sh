#!/bin/bash
# ntfy-setup.sh
# Configure ntfy en prod avec auth et topics homelab
# Usage: bash ntfy-setup.sh [--admin-password PASSWORD]

NTFY_URL="http://localhost:8085"
ADMIN_PASS="${1:-$(openssl rand -hex 16)}"
TOPICS=("alerts-health" "alerts-security" "alerts-backup" "alerts-deploy")

echo "=== ntfy — Setup prod homelab ==="

# Démarrer le container
echo "► Démarrage ntfy..."
docker compose -f "$(dirname "$0")/ntfy-docker-compose.yml" up -d

sleep 3

# Créer l'utilisateur admin (sans -it pour compatibilité non-interactive)
echo "► Création utilisateur admin..."
echo "$ADMIN_PASS" | docker exec -i ntfy ntfy user add --role=admin admin
echo "   Password: $ADMIN_PASS"

# Créer un token pour les scripts
echo "► Création token scripts..."
docker exec ntfy ntfy token add admin

echo ""
echo "=== ntfy opérationnel ==="
echo "URL:    $NTFY_URL"
echo "Topics: ${TOPICS[*]}"
echo ""
echo "=== Test rapide ==="
curl -s -d "ntfy déployé sur homelab ✅" "$NTFY_URL/alerts-health" | jq .id 2>/dev/null || echo "(jq non installé, message envoyé)"

echo ""
echo "=== Prochaines étapes ==="
echo "1. Ouvrir $NTFY_URL dans le browser"
echo "2. S'abonner aux topics: ${TOPICS[*]}"
echo "3. Intégrer les scripts d'alertes existants (tools/alert-*.sh)"
